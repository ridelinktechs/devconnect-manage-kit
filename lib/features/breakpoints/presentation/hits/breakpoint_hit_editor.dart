import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../core/theme/color_tokens.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../models/network/breakpoint.dart';
import '../../../mock_server/presentation/editor/body_field.dart';
import '../../../network_inspector/presentation/edit/header_rows.dart';
import '../../../network_inspector/presentation/shared/detect_blob_payload.dart';
import '../../provider/breakpoint_providers.dart';
import 'hit_countdown.dart';

const _methods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'];

/// How the editor lets a paused request go: `continue` or `abort`, with
/// the edits for its request or response.
typedef ResumeHit =
    void Function(
      String action, {
      Map<String, dynamic>? request,
      Map<String, dynamic>? response,
    });

/// A paused request to edit before it goes on: at the request stage its
/// method, URL, headers and body; at the response stage the answer's
/// status, headers and body. A binary body, shown as a placeholder, can't
/// be edited and goes on as the app has it.
class BreakpointHitEditor extends StatefulWidget {
  final BreakpointHit hit;
  final String deviceName;
  final ResumeHit onResume;

  const BreakpointHitEditor({
    super.key,
    required this.hit,
    required this.deviceName,
    required this.onResume,
  });

  @override
  State<BreakpointHitEditor> createState() => _BreakpointHitEditorState();
}

class _BreakpointHitEditorState extends State<BreakpointHitEditor> {
  late final bool _atResponse = widget.hit.stage == 'response';
  late final Map<String, dynamic> _original = _atResponse
      ? widget.hit.response ?? const {}
      : widget.hit.request;
  late String _method = widget.hit.method;
  late final _url = TextEditingController(text: widget.hit.url);
  late final _status = TextEditingController(
    text: '${_original['status'] ?? ''}',
  );
  late final _headers = HeaderRows({
    if (_original['headers'] case final Map h)
      for (final MapEntry(:key, :value) in h.entries) '$key': '$value',
  });
  late final _binary = detectBlobPayload(_original['body']).$1 != null;
  late final _body = TextEditingController(
    text: editableBody(_original['body']),
  );

  @override
  void dispose() {
    _url.dispose();
    _status.dispose();
    _headers.dispose();
    _body.dispose();
    super.dispose();
  }

  String? get _statusError {
    final code = int.tryParse(_status.text.trim());
    return code == null || code < 100 || code > 599
        ? S.of(context).breakpointStatusInvalid
        : null;
  }

  String? get _urlError {
    final uri = Uri.tryParse(_url.text.trim());
    return uri != null && uri.hasScheme && uri.hasAuthority
        ? null
        : S.of(context).breakpointUrlInvalid;
  }

  /// The changed fields; null while one of them can't be sent.
  Map<String, dynamic>? get _edits {
    if (_atResponse ? _statusError != null : _urlError != null) return null;
    return breakpointEdits(
      _original,
      method: _atResponse ? null : _method,
      url: _atResponse ? null : _url.text.trim(),
      status: _atResponse ? int.parse(_status.text.trim()) : null,
      headers: _headers.value,
      body: _binary ? editableBody(_original['body']) : _body.text,
    );
  }

  void _continueWith(Map<String, dynamic> edits) => widget.onResume(
    'continue',
    request: _atResponse ? null : edits,
    response: _atResponse ? edits : null,
  );

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    final hit = widget.hit;
    final edits = _edits;
    void changed() => setState(() {});
    final mono = chromeMono(context, size: 12.5, color: p.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(LucideIcons.octagonPause, size: 16, color: p.accent),
                  const SizedBox(width: 8),
                  Text(
                    _atResponse
                        ? S.of(context).breakpointPausedAtResponse
                        : S.of(context).breakpointPausedAtRequest,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '${widget.deviceName} · ',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ),
                  Flexible(
                    child: HitCountdown(
                      receivedAt: hit.receivedAt,
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ),
                ],
              ),
              if (_atResponse) ...[
                const SizedBox(height: 6),
                SelectableText('${hit.method} ${hit.url}', style: mono),
              ],
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_atResponse)
                TextField(
                  controller: _status,
                  style: mono,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: S.of(context).asyncMetaStatus,
                    errorText: _statusError,
                  ),
                  onChanged: (_) => changed(),
                )
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButton<String>(
                      value: _method,
                      items: [
                        for (final m in {..._methods, _method})
                          DropdownMenuItem(value: m, child: Text(m)),
                      ],
                      onChanged: (m) => setState(() => _method = m ?? _method),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _url,
                        style: mono,
                        decoration: InputDecoration(
                          labelText: 'URL',
                          errorText: _urlError,
                        ),
                        onChanged: (_) => changed(),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 16),
              Text(S.of(context).headers, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              HeaderRowsEditor(headers: _headers, onChanged: changed),
              const SizedBox(height: 12),
              if (_binary)
                Text(
                  S.of(context).breakpointBinaryBody(_original['body']),
                  style: TextStyle(fontSize: 12, color: p.textMuted),
                )
              else
                BodyField(
                  controller: _body,
                  label: _atResponse ? S.of(context).networkResponseBodyLabel : S.of(context).networkRequestBodyLabel,
                  onChanged: (_) => changed(),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => widget.onResume('abort'),
                icon: const Icon(LucideIcons.ban, size: 14),
                label: Text(S.of(context).breakpointAbort),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ColorTokens.error,
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => widget.onResume('continue'),
                icon: const Icon(LucideIcons.play, size: 14),
                label: Text(S.of(context).breakpointContinue),
              ),
              FilledButton.icon(
                onPressed: edits == null || edits.isEmpty
                    ? null
                    : () => _continueWith(edits),
                icon: const Icon(LucideIcons.squarePen, size: 14),
                label: Text(S.of(context).breakpointContinueWithEdits),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
