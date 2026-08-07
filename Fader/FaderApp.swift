//
//  FaderApp.swift
//  Fader
//
//  Created by Meer Patel on 8/6/26.
//

import SwiftUI

@main
struct FaderApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

    var body: some Scene {
        #if os(macOS)
        Settings {
            EmptyView()
        }
        #else
        WindowGroup {
            ContentView(mixer: ProcessAudioMixer())
        }
        #endif
    }
}
