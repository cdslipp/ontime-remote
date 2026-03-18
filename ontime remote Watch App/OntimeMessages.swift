// OntimeMessages.swift
// Shared between iOS and watchOS targets
//
// ⚠️ This file is duplicated in both "ontime remote/" and "ontime remote Watch App/"
// because Xcode 16 file-system-synchronized groups compile only files in their own directory.
// Keep both copies in sync when making changes.

import Foundation
import SwiftUI

// MARK: - Ontime Timer State (from WebSocket)

struct OntimeTimerState: Codable {
    var current: Double?        // running countdown in ms (nil when stopped)
    let duration: Double?       // event duration in ms
    let elapsed: Double?        // elapsed time in ms
    var playback: String?       // "play" | "pause" | "armed" | "stop" | "roll"
    let startedAt: Double?
    let expectedFinish: Double?
    let finishedAt: Double?
    let addedTime: Double?

    var playbackState: PlaybackState {
        switch playback {
        case "play":  return .playing
        case "pause": return .paused
        case "roll":  return .rolling
        case "armed": return .armed
        default:      return .stopped
        }
    }

    var isOvertime: Bool {
        guard let current else { return false }
        return current < 0
    }
}

enum PlaybackState: String {
    case playing = "play"
    case paused  = "pause"
    case stopped = "stop"
    case armed   = "armed"
    case rolling = "roll"
}

// MARK: - Timer Snapshot (wraps timer state with timing info for interpolation)

struct TimerSnapshot: Codable {
    let timerState: OntimeTimerState
    let serverClock: Double       // server ms-from-midnight
    let localReceiveTime: Double  // local Date().timeIntervalSince1970 * 1000

    /// Returns the interpolated current value. When playing, accounts for time elapsed
    /// since we received the snapshot so the countdown appears smooth.
    func interpolatedCurrent() -> Double? {
        guard let current = timerState.current else { return nil }
        let playback = timerState.playbackState
        guard playback == .playing || playback == .rolling else { return current }
        let elapsed = Date().timeIntervalSince1970 * 1000 - localReceiveTime
        return current - elapsed
    }
}

// MARK: - Rundown Models

struct RundownEntry: Codable, Identifiable {
    let id: String
    let type: String
    let title: String
    let timeStart: Double?
    let timeEnd: Double?
    let duration: Double?
    let note: String?
    let colour: String?
    let cue: String?
    let skip: Bool?
}

// MARK: - WatchConnectivity Message Keys

enum WCMessageKey {
    static let timerSnapshot = "timerSnapshot"  // Data (encoded TimerSnapshot)
    static let timerState   = "timerState"      // Data (encoded OntimeTimerState) - legacy
    static let command      = "command"          // String command from watch → phone
    static let connected    = "connected"        // Bool: is phone connected to Ontime?
    static let eventTitle   = "eventTitle"       // String: current event name
    static let nextEventTitle = "nextEventTitle" // String: next event name
}

// MARK: - Watch → Phone Commands

enum OntimeCommand: String {
    case start    = "start"
    case pause    = "pause"
    case stop     = "stop"
    case reload   = "reload"
    case addTime  = "addTime"       // +1 minute
    case removeTime = "removeTime"  // -1 minute
}

// MARK: - WebSocket Message Envelope

struct WSMessage: Decodable {
    let type: String
    let payload: WSPayload?
}

enum WSPayload: Decodable {
    case timerState(OntimeTimerState)
    case raw([String: AnyCodable])
    case unknown

    init(from decoder: Decoder) throws {
        // We handle this manually per message type
        self = .unknown
    }
}

// MARK: - Helpers

/// Format milliseconds to MM:SS or -MM:SS for overtime
func formatTimer(_ ms: Double?) -> String {
    guard let ms else { return "--:--" }
    let absMs = abs(ms)
    let totalSeconds = Int(ceil(absMs / 1000))
    let minutes = totalSeconds / 60
    let seconds = totalSeconds % 60
    let prefix = ms < 0 ? "-" : ""
    return String(format: "%@%02d:%02d", prefix, minutes, seconds)
}

/// Format milliseconds-from-midnight to HH:MM
func formatTimeOfDay(_ ms: Double?) -> String {
    guard let ms else { return "--:--" }
    let totalSeconds = Int(ms / 1000)
    let hours = (totalSeconds / 3600) % 24
    let minutes = (totalSeconds % 3600) / 60
    return String(format: "%02d:%02d", hours, minutes)
}

/// Format milliseconds duration to H:MM or M:SS depending on magnitude
func formatDuration(_ ms: Double?) -> String {
    guard let ms else { return "" }
    let totalSeconds = Int(ms / 1000)
    if totalSeconds >= 3600 {
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        return String(format: "%d:%02d", hours, minutes)
    }
    let minutes = totalSeconds / 60
    let seconds = totalSeconds % 60
    return String(format: "%d:%02d", minutes, seconds)
}

// MARK: - Color from hex string

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var rgb: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&rgb)
        let r = Double((rgb >> 16) & 0xFF) / 255
        let g = Double((rgb >> 8) & 0xFF) / 255
        let b = Double(rgb & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

// Simple AnyCodable for flexible JSON decoding
struct AnyCodable: Codable {
    let value: Any

    init(_ value: Any) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let int = try? container.decode(Int.self) { value = int }
        else if let double = try? container.decode(Double.self) { value = double }
        else if let string = try? container.decode(String.self) { value = string }
        else if let bool = try? container.decode(Bool.self) { value = bool }
        else { value = NSNull() }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch value {
        case let int as Int: try container.encode(int)
        case let double as Double: try container.encode(double)
        case let string as String: try container.encode(string)
        case let bool as Bool: try container.encode(bool)
        default: try container.encodeNil()
        }
    }
}
