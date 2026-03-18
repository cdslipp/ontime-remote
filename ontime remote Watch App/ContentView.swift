// ContentView.swift
// watchOS target only

import SwiftUI

struct ContentView: View {

    @StateObject private var session = WatchSessionManager.shared

    var body: some View {
        if session.isPhoneConnected || session.timerState != nil {
            TabView {
                TimerDisplayPage(session: session)
                ControlsPage(session: session)
            }
            .tabViewStyle(.verticalPage)
        } else {
            DisconnectedView(sessionReachable: session.sessionReachable)
        }
    }
}

// MARK: - Page 1: Glanceable Timer

struct TimerDisplayPage: View {
    @ObservedObject var session: WatchSessionManager

    var body: some View {
        VStack(spacing: 4) {
            // Current event title
            if !session.eventTitle.isEmpty {
                Text(session.eventTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            // Interpolated countdown timer
            if let snapshot = session.timerSnapshot,
               snapshot.timerState.playbackState == .playing || snapshot.timerState.playbackState == .rolling {
                TimelineView(.periodic(from: .now, by: 0.1)) { context in
                    Text(formatTimer(snapshot.interpolatedCurrent()))
                        .font(.system(size: 52, weight: .thin, design: .monospaced))
                        .foregroundStyle(timerColor(for: snapshot))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
            } else {
                Text(formatTimer(session.timerState?.current))
                    .font(.system(size: 52, weight: .thin, design: .monospaced))
                    .foregroundStyle(staticTimerColor)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }

            // Next event
            if !session.nextEventTitle.isEmpty {
                Text("NEXT: \(session.nextEventTitle)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, 4)
    }

    private func timerColor(for snapshot: TimerSnapshot) -> Color {
        if let current = snapshot.interpolatedCurrent(), current < 0 { return .red }
        switch snapshot.timerState.playbackState {
        case .playing, .rolling: return .green
        case .paused:            return .orange
        default:                 return .secondary
        }
    }

    private var staticTimerColor: Color {
        guard let state = session.timerState else { return .secondary }
        if state.isOvertime { return .red }
        if state.playbackState == .paused { return .orange }
        if state.playbackState == .stopped { return .secondary }
        return .primary
    }
}

// MARK: - Page 2: Controls

struct ControlsPage: View {
    @ObservedObject var session: WatchSessionManager

    var body: some View {
        VStack(spacing: 6) {
            // Small context timer at top
            if let snapshot = session.timerSnapshot,
               snapshot.timerState.playbackState == .playing || snapshot.timerState.playbackState == .rolling {
                TimelineView(.periodic(from: .now, by: 1.0)) { _ in
                    Text(formatTimer(snapshot.interpolatedCurrent()))
                        .font(.system(size: 20, weight: .light, design: .monospaced))
                        .foregroundStyle(contextTimerColor(for: snapshot))
                }
            } else {
                Text(formatTimer(session.timerState?.current))
                    .font(.system(size: 20, weight: .light, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 2)

            // Primary controls row
            HStack(spacing: 8) {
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
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
    }

    private var isPlaying: Bool {
        session.timerState?.playback == "play"
    }

    private func contextTimerColor(for snapshot: TimerSnapshot) -> Color {
        if let current = snapshot.interpolatedCurrent(), current < 0 { return .red }
        return .secondary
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
