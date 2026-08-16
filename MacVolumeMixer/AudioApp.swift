//
//  AudioApp.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

import SwiftUI

struct AudioApp: Identifiable, Equatable {
    var id: String { bundleID }
    let name: String
    let bundleID: String
    let color: Color
    let icon: Image?

    /// The level the user set. Independent of mute/solo/duck, which scale it on the way out.
    var volume: Double
    var isMuted: Bool = false
    /// True while Mac Volume Mixer is actually tapping this app — i.e. it is making sound right now.
    var isActive: Bool = false
    /// Smoothed output level, 0...1, for the meter.
    var level: Double = 0
    /// Output device UID this app is routed to, or nil for the system default.
    var outputDeviceUID: String?
}
