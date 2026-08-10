//
//  ContentView.swift
//  Fader
//
//  Created by Meer Patel on 8/6/26.
//

import SwiftUI
#if os(macOS)
import AppKit
#endif

struct ContentView: View {
    @ObservedObject var mixer: ProcessAudioMixer

    var body: some View {
        island
            .environment(\.colorScheme, .dark)
            .animation(.spring(response: 0.42, dampingFraction: 0.82), value: mixer.apps.map(\.id))
    }

    private var island: some View {
        Group {
            if mixer.needsAudioPermission {
                permissionPrompt
            } else if mixer.apps.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 9) {
                        ForEach(mixer.apps) { app in
                            VolumeRow(app: app, mixer: mixer, volume: mixer.volumeBinding(for: app))
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)),
                                    removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 16)
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            #if os(macOS)
            GlassEffectView(cornerRadius: 24)
            #else
            Color.black
            #endif
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .top) { duckingBanner }
    }

    @ViewBuilder
    private var duckingBanner: some View {
        if mixer.isDucking {
            Text("Ducking")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(.white.opacity(0.85)))
                .padding(.top, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: mixer.isDucking)
        }
    }

    /// macOS answers a denied capture permission with silence rather than an error, so
    /// without this the app just looks broken. Say what is wrong and how to fix it.
    private var permissionPrompt: some View {
        VStack(spacing: 14) {
            Image(systemName: "waveform.badge.exclamationmark")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.white.opacity(0.7))

            VStack(spacing: 6) {
                Text("Fader can't hear your apps")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)

                Text("macOS needs permission to record system audio before Fader can control each app's volume.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                openAudioCaptureSettings()
            } label: {
                Text("Open Settings")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(.white))
            }
            .buttonStyle(.plain)

            Text("Then quit and reopen Fader.")
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.4))
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openAudioCaptureSettings() {
        #if os(macOS)
        // Process taps are gated by "Screen & System Audio Recording", not Microphone —
        // deep-linking to Privacy_Microphone sent users to a toggle that does nothing for
        // this permission, leaving the app stuck on this screen no matter what they granted.
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        if let url { NSWorkspace.shared.open(url) }
        #endif
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "speaker.wave.2")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.white.opacity(0.25))
            Text("Nothing running")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A row that *is* the slider: the whole capsule fills with the app's colour as you drag
/// anywhere across it. Works whether or not the app is currently making sound — the value
/// is remembered and applied the moment that app starts playing.
struct VolumeRow: View {
    let app: AudioApp
    @ObservedObject var mixer: ProcessAudioMixer
    @Binding var volume: Double

    @State private var isHovering = false
    @State private var isDragging = false

    private let height: CGFloat = 60
    private let radius: CGFloat = 18

    private var isSoloed: Bool { mixer.soloedBundleID == app.bundleID }
    private var isSilenced: Bool {
        app.isMuted || (mixer.soloedBundleID != nil && !isSoloed)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Color.white.opacity(isHovering || isDragging ? 0.10 : 0.06)

                // The gradient spans the whole row and is masked to the filled portion, so
                // turning it up reveals progressively brighter colour rather than just more
                // of a flat block. Overall vividness also scales with the level.
                LinearGradient(
                    colors: [app.color.opacity(0.35), app.color.opacity(0.75), app.color],
                    startPoint: .leading, endPoint: .trailing
                )
                .frame(width: geo.size.width)
                .mask(alignment: .leading) {
                    Rectangle().frame(width: max(0, geo.size.width * volume))
                }
                .opacity(fillOpacity)

                content
            }
            .overlay(alignment: .bottomLeading) { meter(width: geo.size.width) }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        // No animation while dragging — the fill must track the cursor exactly.
                        isDragging = true
                        volume = min(max(0, value.location.x / geo.size.width), 1)
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(isSoloed ? 0.5 : 0), lineWidth: 1.5)
        }
        .scaleEffect(isDragging ? 0.985 : (isHovering ? 1.012 : 1))
        .onHover { isHovering = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isHovering)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isDragging)
        .animation(.smooth(duration: 0.3), value: app.isActive)
        .animation(.smooth(duration: 0.2), value: isSilenced)
        .contextMenu { contextMenu }
    }

    private var fillOpacity: Double {
        guard !isSilenced else { return 0.08 }
        let base = app.isActive ? 0.35 : 0.18
        let range = app.isActive ? 0.35 : 0.18
        return base + range * volume
    }

    /// Live output level, drawn as a hairline along the bottom edge so it never competes
    /// with the volume fill behind it.
    @ViewBuilder
    private func meter(width: CGFloat) -> some View {
        if app.isActive && !isSilenced {
            Capsule()
                .fill(.white.opacity(0.85))
                .frame(width: max(0, width * min(app.level * 1.6, 1)), height: 2.5)
                .padding(.horizontal, 2)
                .padding(.bottom, 2)
                .animation(.linear(duration: 1.0 / 24.0), value: app.level)
        }
    }

    private var content: some View {
        HStack(spacing: 13) {
            Button {
                mixer.toggleMute(app)
            } label: {
                icon
            }
            .buttonStyle(.plain)
            .help(app.isMuted ? "Unmute" : "Mute")

            Text(app.name)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(app.isActive ? 0.95 : 0.55))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 6)

            if isSoloed {
                Text("SOLO")
                    .font(.system(size: 8.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(.white.opacity(0.9)))
            }

            Text("\(Int(volume * 100))")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: volume * 100))
                .foregroundStyle(.white.opacity(app.isActive ? 0.7 : 0.4))
        }
        .padding(.horizontal, 16)
    }

    private var icon: some View {
        ZStack {
            Group {
                if let icon = app.icon {
                    icon.resizable()
                } else {
                    Image(systemName: "app.dashed")
                        .resizable()
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .aspectRatio(contentMode: .fit)
            .frame(width: 28, height: 28)
            .saturation(app.isActive && !isSilenced ? 1 : 0.15)
            .opacity(isSilenced ? 0.3 : (app.isActive ? 1 : 0.5))

            if app.isMuted {
                Image(systemName: "speaker.slash.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button(app.isMuted ? "Unmute" : "Mute") { mixer.toggleMute(app) }
        Button(isSoloed ? "Unsolo" : "Solo") { mixer.toggleSolo(app) }

        Divider()

        Menu("Output Device") {
            Button {
                mixer.setOutputDevice(nil, for: app)
            } label: {
                Label("System Default", systemImage: app.outputDeviceUID == nil ? "checkmark" : "")
            }
            ForEach(mixer.outputDevices) { device in
                Button {
                    mixer.setOutputDevice(device.uid, for: app)
                } label: {
                    Label(device.name, systemImage: app.outputDeviceUID == device.uid ? "checkmark" : "")
                }
            }
        }

        Divider()

        Button("Set to 100%") { volume = 1 }
        Button("Set to 50%") { volume = 0.5 }
    }
}

#Preview {
    ContentView(mixer: ProcessAudioMixer())
        .frame(width: 344, height: 520)
}
