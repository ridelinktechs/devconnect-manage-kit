import 'dart:async';

enum CommandStatus { acked, result, rejected, timedOut }

/// How a device answered a command: [reason] comes with a rejection,
/// [payload] with a result message (query rows, a snapshot, ...).
///
/// Old SDKs never answer, so [CommandStatus.timedOut] means "sent, no
/// answer", not failure.
class CommandResult {
  final CommandStatus status;
  final String? reason;
  final Map<String, dynamic>? payload;

  const CommandResult(this.status, {this.reason, this.payload});
}

/// A device refused or failed command [command] (`client:command_rejected`).
class CommandRejection {
  final String deviceId;
  final String command;
  final String reason;

  /// The id of the command refused, when the SDK echoes it.
  final String? correlationId;

  const CommandRejection({
    required this.deviceId,
    required this.command,
    required this.reason,
    this.correlationId,
  });
}

/// Commands sent to devices that still wait for an answer, by command id.
class CommandTracker {
  final _pending =
      <
        String,
        ({String deviceId, Completer<CommandResult> done, Timer timer})
      >{};

  /// Completes with [complete]'s result for command [id], or as timed out
  /// after [timeout].
  Future<CommandResult> track(String id, String deviceId, Duration timeout) {
    final done = Completer<CommandResult>();
    _pending[id] = (
      deviceId: deviceId,
      done: done,
      timer: Timer(
        timeout,
        () =>
            complete(id, deviceId, const CommandResult(CommandStatus.timedOut)),
      ),
    );
    return done.future;
  }

  /// Settles command [id] when the answer comes from the device it went to.
  void complete(String? id, String deviceId, CommandResult result) {
    final pending = _pending[id];
    if (pending == null || pending.deviceId != deviceId) return;
    _pending.remove(id);
    pending.timer.cancel();
    pending.done.complete(result);
  }

  /// Stops the timers; pending commands never complete.
  void dispose() {
    for (final pending in _pending.values) {
      pending.timer.cancel();
    }
    _pending.clear();
  }
}
