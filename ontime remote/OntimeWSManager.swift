// OntimeWSManager.swift
// iOS target only

import Foundation
import Combine

@MainActor
class OntimeWSManager: ObservableObject {

    // MARK: - Published State

    @Published var timerSnapshot: TimerSnapshot? = nil
    @Published var connectionStatus: ConnectionStatus = .disconnected
    @Published var eventTitle: String = ""
    @Published var nextEventTitle: String = ""
    @Published var selectedEventId: String? = nil
    @Published var rundownEvents: [RundownEntry] = []
    @Published var serverIP: String = "" {
        didSet { UserDefaults.standard.set(serverIP, forKey: "ontimeServerIP") }
    }

    /// Convenience accessor for backward compatibility
    var timerState: OntimeTimerState? { timerSnapshot?.timerState }

    // MARK: - Internal

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession = .shared
    private var reconnectTimer: Timer?
    private var pingTimer: Timer?
    private var lastNumEvents: Int? = nil
    private var hasFetchedRundown = false

    var onStateUpdate: ((TimerSnapshot, String, String) -> Void)?  // callback → WatchBridge

    // MARK: - Init

    init() {
        serverIP = UserDefaults.standard.string(forKey: "ontimeServerIP") ?? ""
    }

    // MARK: - Connection

    func connect() {
        guard !serverIP.isEmpty else {
            connectionStatus = .error("No server IP set")
            return
        }

        let urlString = "ws://\(serverIP):4001/ws"
        guard let url = URL(string: urlString) else {
            connectionStatus = .error("Invalid URL")
            return
        }

        disconnect(reconnect: false)
        connectionStatus = .connecting
        hasFetchedRundown = false

        webSocketTask = urlSession.webSocketTask(with: url)
        webSocketTask?.resume()

        receiveMessages()
        startPing()
    }

    func disconnect(reconnect: Bool = false) {
        pingTimer?.invalidate()
        reconnectTimer?.invalidate()
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil

        if !reconnect {
            connectionStatus = .disconnected
        }
    }

    // MARK: - Receive Loop

    private func receiveMessages() {
        webSocketTask?.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }

                switch result {
                case .success(let message):
                    if self.connectionStatus != .connected {
                        self.connectionStatus = .connected
                    }
                    self.handleMessage(message)
                    self.receiveMessages() // keep listening

                case .failure(let error):
                    self.connectionStatus = .error(error.localizedDescription)
                    self.scheduleReconnect()
                }
            }
        }
    }

    private func handleMessage(_ message: URLSessionWebSocketTask.Message) {
        var text: String?
        switch message {
        case .string(let str):  text = str
        case .data(let data):   text = String(data: data, encoding: .utf8)
        @unknown default:       return
        }

        guard let text, let data = text.data(using: .utf8) else { return }

        guard let envelope = try? JSONDecoder().decode(WSEnvelope.self, from: data) else { return }

        switch envelope.tag {
        case "runtime-data":
            let localReceiveTime = Date().timeIntervalSince1970 * 1000

            if let payload = try? JSONDecoder().decode(RuntimeDataMessage<RuntimePayload>.self, from: data).payload {
                // Timer state → snapshot
                if let timer = payload.timer {
                    let clock = payload.clock ?? 0
                    let snapshot = TimerSnapshot(
                        timerState: timer,
                        serverClock: clock,
                        localReceiveTime: localReceiveTime
                    )
                    timerSnapshot = snapshot
                }

                // Current event title
                if let title = payload.eventNow?.title {
                    eventTitle = title
                }

                // Current event ID
                if let id = payload.eventNow?.id {
                    selectedEventId = id
                }

                // Next event title
                if let title = payload.eventNext?.title {
                    nextEventTitle = title
                }

                // Fetch rundown on first successful message
                if !hasFetchedRundown {
                    hasFetchedRundown = true
                    Task { await self.fetchRundown() }
                }

                // Re-fetch rundown if numEvents changes
                if let numEvents = payload.runtime?.numEvents {
                    if let last = lastNumEvents, last != numEvents {
                        Task { await self.fetchRundown() }
                    }
                    lastNumEvents = numEvents
                }

                // Single callback after all fields are updated
                if let snapshot = timerSnapshot {
                    onStateUpdate?(snapshot, eventTitle, nextEventTitle)
                }
            }

        default:
            break
        }
    }

    // MARK: - Fetch Rundown via HTTP

    func fetchRundown() async {
        guard !serverIP.isEmpty else { return }
        let urlString = "http://\(serverIP):4001/data/rundown"
        guard let url = URL(string: urlString) else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let response = try JSONDecoder().decode(RundownResponse.self, from: data)
            let events = response.order
                .compactMap { id in response.rundown.first(where: { $0.id == id }) }
                .filter { $0.type == "event" && $0.skip != true }
            rundownEvents = events
        } catch {
            print("Rundown fetch error: \(error)")
        }
    }

    // MARK: - Send Commands

    func send(command: OntimeCommand) {
        applyOptimisticUpdate(for: command)

        let payload: [String: Any]

        switch command {
        case .start:
            payload = ["tag": "start", "payload": ["next": true]]
        case .pause:
            payload = ["tag": "pause"]
        case .stop:
            payload = ["tag": "stop"]
        case .reload:
            payload = ["tag": "reload"]
        case .addTime:
            payload = ["tag": "addTime", "payload": 60000]   // 1 minute in ms
        case .removeTime:
            payload = ["tag": "removeTime", "payload": 60000]
        }

        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: data, encoding: .utf8) else { return }

        webSocketTask?.send(.string(text)) { error in
            if let error {
                print("WS send error: \(error)")
            }
        }
    }

    // MARK: - Optimistic Updates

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
        timerSnapshot = TimerSnapshot(
            timerState: state,
            serverClock: snapshot.serverClock,
            localReceiveTime: Date().timeIntervalSince1970 * 1000
        )
    }

    // MARK: - Ping / Reconnect

    private func startPing() {
        pingTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let task = self?.webSocketTask else { return }
                task.sendPing { error in
                    if let error {
                        print("Ping failed: \(error)")
                        Task { @MainActor [weak self] in
                            self?.scheduleReconnect()
                        }
                    }
                }
            }
        }
    }

    private func scheduleReconnect() {
        connectionStatus = .reconnecting
        disconnect(reconnect: true)
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.connect()
            }
        }
    }
}

// MARK: - Connection Status

enum ConnectionStatus: Equatable {
    case disconnected
    case connecting
    case connected
    case reconnecting
    case error(String)

    var label: String {
        switch self {
        case .disconnected:  return "Disconnected"
        case .connecting:    return "Connecting..."
        case .connected:     return "Connected"
        case .reconnecting:  return "Reconnecting..."
        case .error(let e):  return "Error: \(e)"
        }
    }

    var color: String {
        switch self {
        case .connected:     return "green"
        case .connecting,
             .reconnecting:  return "orange"
        default:             return "red"
        }
    }
}

// MARK: - Decoding Helpers

private struct WSEnvelope: Decodable {
    let tag: String
}

private struct RuntimeDataMessage<T: Decodable>: Decodable {
    let tag: String
    let payload: T?
}

private struct RuntimePayload: Decodable {
    let timer: OntimeTimerState?
    let clock: Double?
    let eventNow: EventInfo?
    let eventNext: EventInfo?
    let runtime: RuntimeInfo?
}

private struct EventInfo: Decodable {
    let id: String?
    let title: String?
}

private struct RuntimeInfo: Decodable {
    let numEvents: Int?
}

// MARK: - Rundown HTTP Response

private struct RundownResponse: Decodable {
    let order: [String]
    let rundown: [RundownEntry]
}
