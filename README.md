# Ontime Remote

An iOS + Apple Watch remote control for [Ontime](https://getontime.no) — a time-keeping application for live events.

## How it works

The iPhone app connects to an Ontime server via WebSocket and displays the current timer. It relays timer state to the paired Apple Watch over WatchConnectivity. The watch app provides a glanceable timer display and playback controls (start, pause, stop, ±1 min).

## Setup

1. Open `ontime remote.xcodeproj` in Xcode
2. Run the iOS app and enter your Ontime server's IP address
3. The watch app will receive timer data automatically when paired

## Requirements

- Xcode 16+
- iOS 18+ / watchOS 11+
- An Ontime server running on your network (default port 4001)
