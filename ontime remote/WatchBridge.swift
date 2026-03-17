// WatchBridge.swift
// iOS target only
// Receives timer state from OntimeWSManager and forwards to Apple Watch
// Also receives commands from watch and forwards to OntimeWSManager

import Foundation
import WatchConnectivity

class WatchBridge: NSObject, WCSessionDelegate, ObservableObject {

    static let shared = WatchBridge()

    private var session: WCSession?
    var onCommand: ((OntimeCommand) -> Void)?   // called when watch sends a command

    @Published var watchReachable: Bool = false

    // MARK: - Setup

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        session = WCSession.default
        session?.delegate = self
        session?.activate()
    }

    // MARK: - Send timer state to watch

    /// Called by OntimeWSManager on every timer update.
    /// Uses updateApplicationContext for continuous timer state (best-effort, no queue).
    func sendTimerState(_ state: OntimeTimerState, eventTitle: String) {
        guard let session, session.activationState == .activated else { return }

        guard let encoded = try? JSONEncoder().encode(state) else { return }

        let context: [String: Any] = [
            WCMessageKey.timerState:  encoded,
            WCMessageKey.eventTitle:  eventTitle,
            WCMessageKey.connected:   true
        ]

        // updateApplicationContext: watch gets latest state when it wakes
        do {
            try session.updateApplicationContext(context)
        } catch {
            print("WatchBridge context error: \(error)")
        }

        // Also sendMessage when watch is actively open for real-time updates
        if session.isReachable {
            session.sendMessage(context, replyHandler: nil) { error in
                print("WatchBridge sendMessage error: \(error)")
            }
        }
    }

    /// Tell the watch the phone lost its Ontime connection
    func sendDisconnected() {
        guard let session, session.activationState == .activated else { return }
        let context: [String: Any] = [WCMessageKey.connected: false]
        try? session.updateApplicationContext(context)
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        DispatchQueue.main.async {
            self.watchReachable = session.isReachable
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.watchReachable = session.isReachable
        }
    }

    // Receive commands from watch (start / pause / stop etc)
    func session(_ session: WCSession,
                 didReceiveMessage message: [String: Any]) {
        guard let commandRaw = message[WCMessageKey.command] as? String,
              let command = OntimeCommand(rawValue: commandRaw) else { return }

        DispatchQueue.main.async {
            self.onCommand?(command)
        }
    }

    func session(_ session: WCSession,
                 didReceiveMessage message: [String: Any],
                 replyHandler: @escaping ([String: Any]) -> Void) {
        self.session(session, didReceiveMessage: message)
        replyHandler([:])
    }

    // Required on iOS
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()  // re-activate for Apple Watch switching
    }
}
