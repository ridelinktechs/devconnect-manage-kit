# Changelog

## 1.0.0 (2026-12-06)

First release of the native iOS SDK (Swift Package Manager, iOS 14+; CocoaPods from this repository, iOS 15+), tagged `ios-1.0.0`.

- **Connection** (protocol v2): `URLSessionWebSocketTask` client with
  handshake (`platform: "ios"`), pairing check (HMAC proof of the desktop's
  `pairingCode`), trust levels (local / paired / not paired), heartbeat,
  reconnect backoff (1 s → 30 s, ±20 %), a pending queue capped at 1,000
  messages and 5 MB, acknowledged chunks for messages over 256 KB, and
  `command_ack` / `command_rejected` answers with `correlationId`.
- **Discovery**: Simulator → this Mac; device → cached host (machine id
  checked), UDP beacon, then a Wi-Fi /24 scan that only accepts DevConnect.
- **Logs** (`log/debug/info/warn/error`), optional stdout/stderr capture.
- **Network**: URLSession capture (`enableNetworkCapture`,
  `installNetworkCapture(in:)`), capped bodies, mock rules with audit,
  throttling, replay and edit & resend, request/response breakpoints.
- **Crashes**: uncaught exceptions and fatal signals recorded to a file and
  reported on the next connection; `reportError`.
- **Storage**: UserDefaults observation and editing, Keychain reporter
  (values masked), custom `StorageAdapter`s and `StorageReporter`.
- **Database**: SQLite browser and SQL queries (`registerDatabase`).
- **State, display, async operations, benchmarks, custom commands,
  performance monitor, memory leak reports.**
- **Layout inspector**: key window screenshot and UIView tree; secure text
  never leaves the device.
- **Desktop commands**: open URL (own schemes and universal links); reload,
  hot restart and dev menu answer `unsupported`.
