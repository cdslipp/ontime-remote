// OntimeWSManager.swift
// iOS target only

import Foundation
import Combine

@MainActor
class OntimeWSManager: ObservableObject {

    // MARK: - Published State

    @Published var timerState: OntimeTimerState? = nil
    @Published var connectionStatus: ConnectionStatus = .disconnected
    @Published var eventTitle: String = ""
    @Published var serverIP: String = "" {
        didSet { UserDefaults.standard.set(serverIP, forKey: "ontimeServerIP") }
    }

    // MARK: - Internal

    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession = .shared
    private var reconnectTimer: Timer?
    private var pingTimer: Timer?

    var onStateUpdate: ((OntimeTimerState, String) -> Void)?  // callback → WatchBridge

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

        webSocketTask = urlSession.webSocketTask(with: url)
        webSocketTask?.resume()

        connectionStatus = .connected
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
            // Timer updates (full or partial)
            if let timer = envelope.timerPayload(from: data) {
                timerState = timer
                onStateUpdate?(timer, eventTitle)
            }
            // Event title (present in full snapshots)
            if let title = envelope.eventNowTitle(from: data) {
                eventTitle = title
                if let state = timerState {
                    onStateUpdate?(state, title)
                }
            }

        default:
            break
        }
    }

    // MARK: - Send Commands

    func send(command: OntimeCommand) {
        let payload: [String: Any]

        switch command {
        case .start:
            payload = ["tag": "start"]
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

    var color: String {  // for SwiftUI Color(named:) or use switch in view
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

    func timerPayload(from data: Data) -> OntimeTimerState? {
        // runtime-data payload may contain timer directly or nested
        if let msg = try? JSONDecoder().decode(RuntimeDataMessage<RuntimePayload>.self, from: data) {
            return msg.payload?.timer
        }
        return nil
    }

    func eventNowTitle(from data: Data) -> String? {
        if let msg = try? JSONDecoder().decode(RuntimeDataMessage<RuntimePayload>.self, from: data) {
            return msg.payload?.eventNow?.title
        }
        return nil
    }
}

private struct RuntimeDataMessage<T: Decodable>: Decodable {
    let tag: String
    let payload: T?
}

private struct RuntimePayload: Decodable {
    let timer: OntimeTimerState?
    let eventNow: EventNow?
}

private struct EventNow: Decodable {
    let title: String?
}
