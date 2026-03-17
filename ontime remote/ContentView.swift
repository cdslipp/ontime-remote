// ContentView.swift
// iOS target only

import SwiftUI

struct ContentView: View {

    @StateObject private var wsManager = OntimeWSManager()
    @StateObject private var bridge = WatchBridge.shared

    @State private var ipInput: String = ""
    @State private var showingSettings = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {

                // MARK: Connection Status Banner
                statusBanner

                // MARK: Timer Preview (so you can confirm it's working on phone too)
                if let state = wsManager.timerState {
                    timerPreview(state)
                } else {
                    placeholderTimer
                }

                Spacer()

                // MARK: Watch status
                watchStatus

                Spacer()
            }
            .padding()
            .navigationTitle("Ontime")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        ipInput = wsManager.serverIP
                        showingSettings = true
                    } label: {
                        Image(systemName: "gear")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsSheet(
                    ipInput: $ipInput,
                    onSave: {
                        wsManager.serverIP = ipInput
                        showingSettings = false
                        wsManager.connect()
                    },
                    onCancel: { showingSettings = false }
                )
            }
            .onAppear {
                setupBridge()
                if !wsManager.serverIP.isEmpty {
                    wsManager.connect()
                } else {
                    showingSettings = true
                }
            }
        }
    }

    // MARK: - Subviews

    private var statusBanner: some View {
        HStack {
            Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
            Text(wsManager.connectionStatus.label)
                .font(.subheadline)
            Spacer()
            if wsManager.connectionStatus == .disconnected {
                Button("Connect") { wsManager.connect() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var statusColor: Color {
        switch wsManager.connectionStatus {
        case .connected:               return .green
        case .connecting, .reconnecting: return .orange
        default:                       return .red
        }
    }

    private func timerPreview(_ state: OntimeTimerState) -> some View {
        VStack(spacing: 8) {
            if !wsManager.eventTitle.isEmpty {
                Text(wsManager.eventTitle)
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }

            Text(formatTimer(state.current))
                .font(.system(size: 64, weight: .thin, design: .monospaced))
                .foregroundStyle(state.isOvertime ? .red : .primary)

            Text(state.playback?.uppercased() ?? "STOPPED")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var placeholderTimer: some View {
        VStack(spacing: 8) {
            Text("--:--")
                .font(.system(size: 64, weight: .thin, design: .monospaced))
                .foregroundStyle(.secondary)
            Text("No event running")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var watchStatus: some View {
        HStack {
            Image(systemName: bridge.watchReachable ? "applewatch" : "applewatch.slash")
                .foregroundStyle(bridge.watchReachable ? .green : .secondary)
            Text(bridge.watchReachable ? "Watch connected" : "Watch not reachable")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Bridge Setup

    private func setupBridge() {
        // Wire: WebSocket updates → Watch
        wsManager.onStateUpdate = { state, title in
            WatchBridge.shared.sendTimerState(state, eventTitle: title)
        }

        // Wire: Watch commands → WebSocket
        WatchBridge.shared.onCommand = { command in
            self.wsManager.send(command: command)
        }
    }
}

// MARK: - Settings Sheet

struct SettingsSheet: View {
    @Binding var ipInput: String
    let onSave: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("e.g. 192.168.1.42", text: $ipInput)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Ontime Server IP")
                } footer: {
                    Text("Ontime runs on port 4001 by default. Enter just the IP address.")
                }

                Section {
                    Text("ws://\(ipInput.isEmpty ? "<ip>" : ipInput):4001/ws")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fontDesign(.monospaced)
                } header: {
                    Text("Will connect to")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save & Connect", action: onSave)
                        .disabled(ipInput.isEmpty)
                }
            }
        }
    }
}
