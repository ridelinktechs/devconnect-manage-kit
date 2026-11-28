import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../l10n/generated/app_localizations.dart';

/// How long a device holds a request at a breakpoint unless told
/// otherwise: the SDKs' default `breakpointTimeoutMs`.
const breakpointHoldMs = 60000;

/// "Resumes on its own in 42 s", counting down from [receivedAt] to the
/// SDK's timeout, after which the app sends the request on unchanged.
class HitCountdown extends StatefulWidget {
  final int receivedAt;
  final TextStyle? style;

  const HitCountdown({super.key, required this.receivedAt, this.style});

  @override
  State<HitCountdown> createState() => _HitCountdownState();
}

class _HitCountdownState extends State<HitCountdown> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left =
        (widget.receivedAt +
            breakpointHoldMs -
            DateTime.now().millisecondsSinceEpoch) ~/
        1000;
    return Text(
      left > 0 ? S.of(context).breakpointResumesIn(left) : S.of(context).breakpointResuming,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
  }
}
