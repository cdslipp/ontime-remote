// ContentView.swift
// watchOS target only

import SwiftUI

struct ContentView: View {

    @StateObject private var session = WatchSessionManager.shared

    var body: some View {
        if session.isPhoneConnected || session.timerState != nil {
            TimerView(session: session)
        } else {
            DisconnectedView(sessionReachable: session.sessionReachable)
        }
    }
}

// MARK: - Main Timer View

struct TimerView: View {
    @ObservedObject var session: WatchSessionManager

    var body: some View {
        VStack(spacing: 4) {

            // Event title
            if !session.eventTitle.isEmpty {
                Text(session.eventTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            // Timer display
            Text(formatTimer(session.timerState?.current))
                .font(.system(size: 44, weight: .thin, design: .monospaced))
                .foregroundStyle(timerColor)
                .minimumScaleFactor(0.5)
                .lineLimit(1)

            // Playback status
            Text(playbackLabel)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)

            Spacer(minLength: 4)

            // Controls
            controlButtons
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }

    // MARK: Controls

    private var controlButtons: some View {
        VStack(spacing: 6) {
            // Primary controls row
            HStack(spacing: 8) {
                // Start / Pause toggle
                Button {
                    let isPlaying = session.timerState?.playback == "play"
                    session.sendCommand(isPlaying ? .pause : .start)
                } label: {
                    Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 16))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(isPlaying ? .orange : .green)

                // Stop
                Button {
                    session.sendCommand(.stop)
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 16))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }

            // Time adjustment row
            HStack(spacing: 8) {
                Button {
                    session.sendCommand(.removeTime)
                } label: {
                    Text("-1m")
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    session.sendCommand(.addTime)
                } label: {
                    Text("+1m")
                        .font(.system(size: 13, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: Helpers

    private var isPlaying: Bool {
        session.timerState?.playback == "play"
    }

    private var timerColor: Color {
        guard let state = session.timerState else { return .secondary }
        if state.isOvertime { return .red }
        if state.playback == "pause" { return .orange }
        return .primary
    }

    private var playbackLabel: String {
        switch session.timerState?.playback {
        case "play":   return "▶ RUNNING"
        case "pause":  return "⏸ PAUSED"
        case "roll":   return "⟳ ROLL"
        case "armed":  return "ARMED"
        default:       return "STOPPED"
        }
    }
}

// MARK: - Disconnected View

struct DisconnectedView: View {
    let sessionReachable: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)

            Text(sessionReachable ? "Waiting for Ontime..." : "Open iPhone app")
                .font(.system(size: 13))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}
