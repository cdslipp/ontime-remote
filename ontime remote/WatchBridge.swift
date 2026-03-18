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

    // Throttle state
    private var lastSendTime: TimeInterval = 0
    private var lastPlayback: String? = nil
    private var pendingContext: [String: Any]? = nil
    private var throttleTimer: Timer? = nil
    private var lastContextTime: TimeInterval = 0

    // MARK: - Setup

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        session = WCSession.default
        session?.delegate = self
        session?.activate()
    }

    // MARK: - Send timer snapshot to watch (throttled)

    private let sendInterval: TimeInterval = 0.250   // 4 Hz max for sendMessage
    private let contextInterval: TimeInterval = 1.0   // 1 Hz max for updateApplicationContext

    func sendTimerSnapshot(_ snapshot: TimerSnapshot, eventTitle: String, nextEventTitle: String) {
        guard let session, session.activationState == .activated else { return }
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }

        let context: [String: Any] = [
            WCMessageKey.timerSnapshot: encoded,
            WCMessageKey.eventTitle:    eventTitle,
            WCMessageKey.nextEventTitle: nextEventTitle,
            WCMessageKey.connected:     true
        ]

        let now = Date().timeIntervalSince1970
        let playbackChanged = snapshot.timerState.playback != lastPlayback
        lastPlayback = snapshot.timerState.playback

        // Playback state changes (play/pause/stop) bypass the throttle
        if playbackChanged || (now - lastSendTime) >= sendInterval {
            sendToWatch(context, session: session)
            lastSendTime = now
            throttleTimer?.invalidate()
            throttleTimer = nil
            pendingContext = nil
        } else {
            // Stash for trailing-edge delivery
            pendingContext = context
            if throttleTimer == nil {
                let remaining = sendInterval - (now - lastSendTime)
                throttleTimer = Timer.scheduledTimer(withTimeInterval: remaining, repeats: false) { [weak self] _ in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, let pending = self.pendingContext, let session = self.session else { return }
                        self.sendToWatch(pending, session: session)
                        self.lastSendTime = Date().timeIntervalSince1970
                        self.pendingContext = nil
                        self.throttleTimer = nil
                    }
                }
            }
        }

        // updateApplicationContext at max 1 Hz (for cold-start / background delivery)
        if (now - lastContextTime) >= contextInterval {
            do {
                try session.updateApplicationContext(context)
            } catch {
                print("WatchBridge context error: \(error)")
            }
            lastContextTime = now
        }
    }

    private func sendToWatch(_ context: [String: Any], session: WCSession) {
        guard session.isReachable else { return }
        session.sendMessage(context, replyHandler: nil) { error in
            print("WatchBridge sendMessage error: \(error)")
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
