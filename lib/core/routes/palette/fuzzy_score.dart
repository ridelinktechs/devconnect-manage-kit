/// How well [query] matches [text]: null when its letters (spaces left out)
/// don't all appear in [text] in order, ignoring case; higher for a match as
/// one piece, at word starts, in runs, and in shorter texts.
int? fuzzyScore(String query, String text) {
  final q = query.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (q.isEmpty) return 0;
  final t = text.toLowerCase();
  var score = 0;
  var from = 0;
  var run = 0;
  for (var i = 0; i < q.length; i++) {
    final at = t.indexOf(q[i], from);
    if (at < 0) return null;
    final wordStart = at == 0 || !_isWordChar(t.codeUnitAt(at - 1));
    run = at == from && i > 0 ? run + 1 : 0;
    score += 1 + (wordStart ? 6 : 0) + run * 3;
    from = at + 1;
  }
  final phrase = query.toLowerCase().trim();
  if (t.contains(phrase)) score += t.startsWith(phrase) ? 30 : 20;
  return score - t.length ~/ 16;
}

bool _isWordChar(int c) =>
    (c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x7a) || c > 0x7f;
