//
//  GlassEffectView.swift
//  MacVolumeMixer
//

#if os(macOS)
import SwiftUI
import AppKit

/// Bridges AppKit's real system glass material into SwiftUI. Used as the mixer panel's
/// `.background()` so it reads as an actual macOS surface instead of a painted rectangle.
struct GlassEffectView: NSViewRepresentable {
    var cornerRadius: CGFloat = 0
    var style: NSGlassEffectView.Style = .regular

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.cornerRadius = cornerRadius
        view.style = style
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        nsView.cornerRadius = cornerRadius
        nsView.style = style
    }
}
#endif
