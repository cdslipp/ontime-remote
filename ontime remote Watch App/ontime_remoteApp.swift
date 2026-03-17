//
//  ontime_remoteApp.swift
//  ontime remote Watch App
//
//  Created by Cameron Slipp on 2026-03-16.
//

import SwiftUI

@main
struct ontime_remote_Watch_AppApp: App {

    // Activate WCSession as early as possible
    @StateObject private var session = WatchSessionManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(session)
        }
    }
}
