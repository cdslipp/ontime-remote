// EventListView.swift
// iOS target only

import SwiftUI

struct EventListView: View {
    let events: [RundownEntry]
    let activeEventId: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(events) { event in
                eventRow(event)
                if event.id != events.last?.id {
                    Divider()
                        .padding(.leading, 12)
                }
            }
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func eventRow(_ event: RundownEntry) -> some View {
        let isActive = event.id == activeEventId
        return HStack(spacing: 10) {
            // Colour bar
            RoundedRectangle(cornerRadius: 2)
                .fill(event.colour.map { Color(hex: $0) } ?? Color.gray)
                .frame(width: 4, height: 36)

            // Title + time info
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.subheadline)
                    .fontWeight(isActive ? .semibold : .regular)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let cue = event.cue, !cue.isEmpty {
                        Text(cue)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Text(formatTimeOfDay(event.timeStart))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let dur = event.duration {
                        Text(formatDuration(dur))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            // Active indicator
            if isActive {
                Circle()
                    .fill(.green)
                    .frame(width: 8, height: 8)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(isActive ? Color.green.opacity(0.08) : Color.clear)
    }
}
