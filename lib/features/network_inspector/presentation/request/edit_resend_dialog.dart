import 'package:flutter/material.dart';

import '../../../../core/theme/chrome_palette.dart';
import '../../../../models/network/network_entry.dart';
import '../../../mock_server/presentation/editor/body_field.dart';
import '../../provider/network_control.dart';
import '../edit/header_rows.dart';

const _methods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'];

/// Edit & resend: [entry]'s request to change before the app sends it
/// again; the edits, or null when cancelled.
Future<ReplayEdit?> showEditResendDialog(
  BuildContext context,
  NetworkEntry entry,
) => showDialog<ReplayEdit>(
  context: context,
  builder: (_) => EditResendDialog(entry: entry),
);

class EditResendDialog extends StatefulWidget {
  final NetworkEntry entry;

  const EditResendDialog({super.key, required this.entry});

  @override
  State<EditResendDialog> createState() => _EditResendDialogState();
}

class _EditResendDialogState extends State<EditResendDialog> {
  late String _method = widget.entry.method.toUpperCase();
  late final _url = TextEditingController(text: widget.entry.url);
  late final _headers = HeaderRows(widget.entry.requestHeaders);
  late final _body = TextEditingController(
    text: editableBody(widget.entry.requestBody),
  );

  @override
  void dispose() {
    _url.dispose();
    _headers.dispose();
    _body.dispose();
    super.dispose();
  }

  String? get _urlError {
    final uri = Uri.tryParse(_url.text.trim());
    return uri != null && uri.hasScheme && uri.hasAuthority
        ? null
        : 'Enter a full URL, e.g. https://api.example.com/users';
  }

  void _send() => Navigator.pop<ReplayEdit>(context, (
    method: _method,
    url: _url.text.trim(),
    headers: _headers.value,
    body: _body.text,
  ));

  @override
  Widget build(BuildContext context) {
    final p = ChromePalette.of(context);
    void changed() => setState(() {});
    return AlertDialog(
      title: const Text('Edit & resend'),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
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
                      style: chromeMono(context, size: 12.5, color: p.text),
                      decoration: InputDecoration(
                        labelText: 'URL',
                        errorText: _urlError,
                        errorMaxLines: 2,
                      ),
                      onChanged: (_) => changed(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Headers', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              HeaderRowsEditor(headers: _headers, onChanged: changed),
              const SizedBox(height: 12),
              if (!widget.entry.bodyReplayable)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    "The captured body isn't what the app sent (cut or "
                    'binary): the app sends the text below instead.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ),
              BodyField(
                controller: _body,
                label: 'Request body',
                onChanged: (_) => changed(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _urlError == null ? _send : null,
          child: const Text('Send'),
        ),
      ],
    );
  }
}
