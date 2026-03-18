// WatchSessionManager.swift
// watchOS target only

import Foundation
import WatchConnectivity
import SwiftUI

@MainActor
class WatchSessionManager: NSObject, ObservableObject {

    static let shared = WatchSessionManager()

    // MARK: - Published State (drives the watch UI)

    @Published var timerSnapshot: TimerSnapshot? = nil
    @Published var eventTitle: String = ""
    @Published var nextEventTitle: String = ""
    @Published var isPhoneConnected: Bool = false
    @Published var sessionReachable: Bool = false

    /// Convenience accessor
    var timerState: OntimeTimerState? { timerSnapshot?.timerState }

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

        // Optimistic UI update so the watch feels responsive
        applyOptimisticUpdate(for: command)

        let message: [String: Any] = [WCMessageKey.command: command.rawValue]
        WCSession.default.sendMessage(message, replyHandler: nil) { error in
            print("Watch sendMessage error: \(error)")
        }
    }

    /// Apply an immediate local state change so buttons feel instant.
    /// The real server state will overwrite this shortly after.
    private func applyOptimisticUpdate(for command: OntimeCommand) {
        guard let snapshot = timerSnapshot else { return }
        var state = snapshot.timerState
        switch command {
        case .start:      state.playback = "play"
        case .pause:      state.playback = "pause"
        case .stop:       state.playback = "stop"
        case .addTime:    state.current = (state.current ?? 0) + 60_000
        case .removeTime: state.current = (state.current ?? 0) - 60_000
        default:          return
        }
        // Rebuild snapshot with updated state but preserve timing
        timerSnapshot = TimerSnapshot(
            timerState: state,
            serverClock: snapshot.serverClock,
            localReceiveTime: Date().timeIntervalSince1970 * 1000
        )
    }

    // MARK: - Handle incoming context/message

    fileprivate func applyContext(_ context: [String: Any]) {
        if let connectedRaw = context[WCMessageKey.connected] as? Bool {
            isPhoneConnected = connectedRaw
        }

        if let titleRaw = context[WCMessageKey.eventTitle] as? String {
            eventTitle = titleRaw
        }

        if let nextTitleRaw = context[WCMessageKey.nextEventTitle] as? String {
            nextEventTitle = nextTitleRaw
        }

        // Prefer TimerSnapshot (new format)
        // Use phone's localReceiveTime directly — both devices have NTP-synced clocks,
        // so preserving the phone's timestamp lets interpolation account for WC transit time.
        if let snapshotData = context[WCMessageKey.timerSnapshot] as? Data,
           let snapshot = try? JSONDecoder().decode(TimerSnapshot.self, from: snapshotData) {
            timerSnapshot = snapshot
        }
        // Fallback to legacy OntimeTimerState
        else if let stateData = context[WCMessageKey.timerState] as? Data,
                let state = try? JSONDecoder().decode(OntimeTimerState.self, from: stateData) {
            timerSnapshot = TimerSnapshot(
                timerState: state,
                serverClock: 0,
                localReceiveTime: Date().timeIntervalSince1970 * 1000
            )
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

            let ctx = session.receivedApplicationContext
            if !ctx.isEmpty { applyContext(ctx) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in
            sessionReachable = session.isReachable
        }
    }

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

    nonisolated func session(_ session: WCSession,
                 didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor in
            applyContext(applicationContext)
        }
    }
}
