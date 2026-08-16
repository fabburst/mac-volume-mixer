//
//  ProcessTap.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

#if os(macOS)
import CoreAudio
@preconcurrency import AVFoundation

/// Debug-only tracing. Release builds must not litter a log file in every user's
/// `~/Library/Logs`, so this compiles away entirely outside DEBUG.
nonisolated enum MixerLog {
    static func write(_ message: String) {
        #if DEBUG
        let url = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Logs/MacVolumeMixerDebug.log")
        let line = "[\(Date())] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        lock.lock()
        defer { lock.unlock() }
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
        #endif
    }

    #if DEBUG
    private static let lock = NSLock()
    #endif
}

enum ProcessTapError: Error {
    case creationFailed(OSStatus)
    case missingTapUID
    case missingFormat
    case aggregateCreationFailed(OSStatus)
    case ioProcFailed(OSStatus)
    case startFailed(OSStatus)
    case converterCreationFailed
    case engineStartFailed
}

/// Captures one app's audio, mutes it at the source, and replays it through a
/// volume-controlled node — which is what makes a per-app slider possible at all.
///
/// Each tap owns its own `AVAudioEngine` so it can be routed to its own output device
/// independently of every other app.
///
/// Must be constructed off the main thread: `AVAudioEngine`'s graph calls can dispatch
/// synchronously to the main queue internally, which self-deadlocks if the caller *is*
/// the main thread.
/// `@unchecked Sendable`: instances are handed between the setup queue, the main queue and
/// the realtime IO thread, but each field has a single writer. `meterLevel` and the buffer
/// counters are written only on the IO thread and read elsewhere as a single word;
/// everything else is touched only on the main queue.
nonisolated final class ProcessTap: @unchecked Sendable {
    private let tapID: AudioObjectID
    private let aggregateDeviceID: AudioObjectID
    private var ioProcID: AudioDeviceIOProcID?
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let format: AVAudioFormat
    private let engineFormat: AVAudioFormat
    private let converter: AVAudioConverter
    private let name: String
    private var hasLoggedBufferFailure = false
    private var configObserver: NSObjectProtocol?

    /// Set when the replay path is beyond repair (its output device disappeared, say) and
    /// the whole tap needs rebuilding. Leaving a broken tap in place would keep the app
    /// muted at the source with nothing playing its audio back.
    private(set) var needsRebuild = false

    /// Whether audio is actually flowing back out. A stopped engine means the app is
    /// muted by our own tap and silent.
    var isRunning: Bool { engine.isRunning }

    /// Written on the realtime IO thread, read from the main actor for the meter.
    /// A single word is written atomically on ARM64, so a lock would only add
    /// priority-inversion risk on the audio thread for no correctness gain.
    private var meterLevel: Float = 0
    private var buffersReceived: Int = 0
    private var buffersWithSignal: Int = 0

    var volume: Float {
        get { playerNode.volume }
        set { playerNode.volume = newValue }
    }

    /// Most recent smoothed peak, 0...1.
    var level: Float { meterLevel }

    /// macOS does not report denied audio-capture permission as an error — it hands the
    /// tap a perfectly well-formed stream of digital silence forever. So the only way to
    /// tell "permission denied" from "app is genuinely quiet" is to watch for a tap that
    /// has run for a while without a single non-zero sample.
    var looksPermissionDenied: Bool {
        buffersReceived > 200 && buffersWithSignal == 0
    }

    init(processObjectIDs: [AudioObjectID], name: String, outputDeviceUID: String?) throws {
        self.name = name

        let description = CATapDescription()
        description.processes = processObjectIDs
        description.isMixdown = true
        description.isExclusive = false
        description.isMono = false
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped

        var newTapID: AudioObjectID = kAudioObjectUnknown
        var status = AudioHardwareCreateProcessTap(description, &newTapID)
        guard status == noErr else { throw ProcessTapError.creationFailed(status) }
        self.tapID = newTapID

        guard let tapUID = CoreAudioProcess.readTapUID(newTapID) else {
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.missingTapUID
        }

        guard var asbd = CoreAudioProcess.readTapFormat(newTapID),
              let avFormat = AVAudioFormat(streamDescription: &asbd) else {
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.missingFormat
        }
        self.format = avFormat

        // AVAudioEngine connections require its "standard" non-interleaved format; the tap
        // hands us interleaved samples, so everything is converted on the way through.
        guard let engineFormat = AVAudioFormat(standardFormatWithSampleRate: avFormat.sampleRate,
                                               channels: avFormat.channelCount),
              let converter = AVAudioConverter(from: avFormat, to: engineFormat) else {
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.converterCreationFailed
        }
        self.engineFormat = engineFormat
        self.converter = converter

        let aggregateUID = UUID().uuidString
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "MacVolumeMixer-\(name)-\(aggregateUID)",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]
            ]
        ]

        var newAggregateDeviceID: AudioObjectID = kAudioObjectUnknown
        status = AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &newAggregateDeviceID)
        guard status == noErr else {
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.aggregateCreationFailed(status)
        }
        self.aggregateDeviceID = newAggregateDeviceID

        // Route playback to the chosen device before the engine is pulled into existence.
        if let outputDeviceUID, let deviceID = AudioDevices.deviceID(forUID: outputDeviceUID) {
            do {
                try engine.outputNode.auAudioUnit.setDeviceID(deviceID)
            } catch {
                MixerLog.write("[\(name)] could not route to \(outputDeviceUID): \(error)")
            }
        }

        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: engineFormat)

        var newIOProcID: AudioDeviceIOProcID?
        status = AudioDeviceCreateIOProcIDWithBlock(&newIOProcID, newAggregateDeviceID, nil) { [weak self] _, inInputData, _, _, _ in
            self?.consume(inInputData)
        }
        guard status == noErr, let newIOProcID else {
            AudioHardwareDestroyAggregateDevice(newAggregateDeviceID)
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.ioProcFailed(status)
        }
        self.ioProcID = newIOProcID

        status = AudioDeviceStart(newAggregateDeviceID, newIOProcID)
        guard status == noErr else {
            AudioDeviceDestroyIOProcID(newAggregateDeviceID, newIOProcID)
            AudioHardwareDestroyAggregateDevice(newAggregateDeviceID)
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.startFailed(status)
        }

        do {
            try engine.start()
        } catch {
            MixerLog.write("[\(name)] engine.start() failed: \(error)")
            AudioDeviceStop(newAggregateDeviceID, newIOProcID)
            AudioDeviceDestroyIOProcID(newAggregateDeviceID, newIOProcID)
            AudioHardwareDestroyAggregateDevice(newAggregateDeviceID)
            AudioHardwareDestroyProcessTap(newTapID)
            throw ProcessTapError.engineStartFailed
        }
        playerNode.play()

        // Changing the output device (headphones in, AirPods connecting, a display with
        // speakers waking) tears down the engine's graph and stops it. The process tap
        // keeps muting the app at the source regardless, so without recovering here the
        // app just goes silent until something else rebuilds the tap.
        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            // Delivered on the main queue, and every touched member is confined to it.
            MainActor.assumeIsolated { self?.recoverFromConfigurationChange() }
        }
    }

    /// Rebuild the connection and restart. The graph is torn down by the configuration
    /// change, so reconnecting is required before the engine will run again.
    private func recoverFromConfigurationChange() {
        guard !needsRebuild else { return }
        engine.connect(playerNode, to: engine.mainMixerNode, format: engineFormat)
        do {
            try engine.start()
            playerNode.play()
            MixerLog.write("[\(name)] recovered after output device change")
        } catch {
            // Most likely the device this tap was pinned to is gone; let the mixer
            // rebuild the tap from scratch rather than leave the app muted.
            needsRebuild = true
            MixerLog.write("[\(name)] could not restart after device change: \(error)")
        }
    }

    private func consume(_ bufferList: UnsafePointer<AudioBufferList>) {
        guard let sourceBuffer = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: bufferList) else {
            if !hasLoggedBufferFailure {
                hasLoggedBufferFailure = true
                MixerLog.write("[\(name)] could not wrap tap buffer")
            }
            return
        }

        guard let outBuffer = AVAudioPCMBuffer(pcmFormat: engineFormat, frameCapacity: sourceBuffer.frameCapacity) else { return }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: outBuffer, error: &conversionError) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return sourceBuffer
        }

        guard status != .error else {
            if !hasLoggedBufferFailure {
                hasLoggedBufferFailure = true
                MixerLog.write("[\(name)] conversion failed: \(conversionError?.localizedDescription ?? "unknown")")
            }
            return
        }

        updateMeter(with: outBuffer)
        playerNode.scheduleBuffer(outBuffer, completionHandler: nil)
    }

    /// Peak of the buffer, then an asymmetric smoothing: jump up instantly so transients
    /// register, fall slowly so the meter doesn't strobe.
    private func updateMeter(with buffer: AVAudioPCMBuffer) {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        var peak: Float = 0
        for channel in 0..<Int(buffer.format.channelCount) {
            let samples = channels[channel]
            for frame in stride(from: 0, to: Int(buffer.frameLength), by: 8) {
                peak = max(peak, abs(samples[frame]))
            }
        }

        // Track raw signal (before the volume scaling below) to tell a denied capture
        // permission apart from an app that simply isn't making noise.
        buffersReceived += 1
        if peak > 0 { buffersWithSignal += 1 }

        // Scale by the node's own volume so the meter shows what you actually hear.
        peak *= playerNode.volume
        meterLevel = peak > meterLevel ? peak : meterLevel * 0.82
    }

    func stop() {
        if let configObserver {
            NotificationCenter.default.removeObserver(configObserver)
            self.configObserver = nil
        }
        if let ioProcID {
            AudioDeviceStop(aggregateDeviceID, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, ioProcID)
            self.ioProcID = nil
        }
        AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
        AudioHardwareDestroyProcessTap(tapID)
        playerNode.stop()
        engine.stop()
    }

    deinit {
        stop()
    }
}
#endif
