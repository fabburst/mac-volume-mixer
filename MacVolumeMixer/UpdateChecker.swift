//
//  UpdateChecker.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

#if os(macOS)
import AppKit
import Combine
import Foundation

/// Checks GitHub Releases for a newer version and surfaces it — it deliberately does not
/// install anything.
///
/// Mac Volume Mixer is ad-hoc signed, and macOS ties privacy permissions to the signing identity, so
/// a silent in-place update would look like a brand new app to the system: the
/// audio-capture grant would be dropped and Mac Volume Mixer would go quiet with no explanation. A
/// manual update keeps the user in the loop, so re-granting permission makes sense to them.
@MainActor
final class UpdateChecker: ObservableObject {
    struct Release {
        let version: String
        let url: URL
    }

    @Published private(set) var availableUpdate: Release?
    @Published private(set) var isChecking = false
    @Published private(set) var lastCheck: Date?

    private let feedURL = URL(string: "https://api.github.com/repos/fabburst/mac-volume-mixer/releases/latest")!
    private var timer: Timer?

    /// The version this build reports, e.g. "1.0".
    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    init() {
        Task { await check() }
        // Daily is plenty for an app people leave running for weeks.
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60 * 24, repeats: true) { _ in
            Task { @MainActor [weak self] in await self?.check() }
        }
    }

    deinit {
        timer?.invalidate()
    }

    func check() async {
        guard !isChecking else { return }
        isChecking = true
        defer {
            isChecking = false
            lastCheck = Date()
        }

        var request = URLRequest(url: feedURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String,
                  let page = json["html_url"] as? String,
                  let url = URL(string: page) else { return }

            let latest = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            availableUpdate = Self.isNewer(latest, than: Self.currentVersion)
                ? Release(version: latest, url: url)
                : nil
        } catch {
            // A failed check is not worth bothering anyone about; try again tomorrow.
            MixerLog.write("update check failed: \(error.localizedDescription)")
        }
    }

    func openReleasePage() {
        guard let update = availableUpdate else { return }
        NSWorkspace.shared.open(update.url)
    }

    /// Numeric component-wise compare, so 1.10 correctly beats 1.9 (a string compare
    /// would not) and differing component counts still work ("1.1" vs "1.1.2").
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let candidateParts = candidate.split(separator: ".").map { Int($0) ?? 0 }
        let currentParts = current.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(candidateParts.count, currentParts.count) {
            let lhs = index < candidateParts.count ? candidateParts[index] : 0
            let rhs = index < currentParts.count ? currentParts[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }
}
#endif
