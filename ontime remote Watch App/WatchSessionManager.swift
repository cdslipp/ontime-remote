// WatchSessionManager.swift
// watchOS target only

import Foundation
import WatchConnectivity
import SwiftUI

@MainActor
class WatchSessionManager: NSObject, ObservableObject {

    static let shared = WatchSessionManager()

    // MARK: - Published State (drives the watch UI)

    @Published var timerState: OntimeTimerState? = nil
    @Published var eventTitle: String = ""
    @Published var isPhoneConnected: Bool = false
    @Published var sessionReachable: Bool = false

    // MARK: - Setup

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: - Send command to phone

    func sendCommand(_ command: OntimeCommand) {
        guard WCSession.default.isReachable else {
            print("Watch: phone not reachable to send command \(command.rawValue)")
            return
        }

        let message: [String: Any] = [WCMessageKey.command: command.rawValue]
        WCSession.default.sendMessage(message, replyHandler: nil) { error in
            print("Watch sendMessage error: \(error)")
        }
    }

    // MARK: - Handle incoming context/message

    fileprivate func applyContext(_ context: [String: Any]) {
        if let connectedRaw = context[WCMessageKey.connected] as? Bool {
            isPhoneConnected = connectedRaw
        }

        if let titleRaw = context[WCMessageKey.eventTitle] as? String {
            eventTitle = titleRaw
        }

        if let stateData = context[WCMessageKey.timerState] as? Data,
           let state = try? JSONDecoder().decode(OntimeTimerState.self, from: stateData) {
            timerState = state
        }
    }
}

// MARK: - WCSessionDelegate

extension WatchSessionManager: WCSessionDelegate {

    nonisolated func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        Task { @MainActor in
            sessionReachable = session.isReachable

            // Apply last-known context immediately on activation
            // so the timer shows something even if phone isn't active
            let ctx = session.receivedApplicationContext
            if !ctx.isEmpty { applyContext(ctx) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            sessionReachable = session.isReachable
        }
    }

    // Real-time updates when both apps are foregrounded
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor in
            applyContext(message)
        }
    }

    nonisolated func session(_ session: WCSession,
                 didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        Task { @MainActor in
            applyContext(message)
        }
        replyHandler([:])
    }

    // Background / best-effort context updates
    nonisolated func session(_ session: WCSession,
                 didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            applyContext(applicationContext)
        }
    }
}
