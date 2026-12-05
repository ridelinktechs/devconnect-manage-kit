import 'package:flutter/widgets.dart';

/// The row at the start of a list's view: its index and id.
typedef ReadRow = ({int index, Object? id});

/// The row at the start of [controller]'s view among [count] rows [extent]
/// tall, to keep in place with [keepReadRow] across a change.
ReadRow? readRowOf(
  ScrollController controller, {
  required double extent,
  required int count,
  required Object? Function(int index) idAt,
}) {
  if (!controller.hasClients || count == 0 || extent <= 0) return null;
  final index = (controller.position.pixels / extent).floor().clamp(
    0,
    count - 1,
  );
  return (index: index, id: idAt(index));
}

/// Leaves [row] where it was when rows before it came or went, a limit
/// dropping the oldest, say: the offset moves by [extent] per row it moved.
/// A scroll in flight carries on from there; a row that's gone moves
/// nothing.
void keepReadRow(
  ScrollController controller,
  ReadRow? row, {
  required double extent,
  required int Function(Object? id) indexOf,
}) {
  if (row == null || !controller.hasClients) return;
  final now = indexOf(row.id);
  if (now < 0 || now == row.index) return;
  controller.position.correctBy((now - row.index) * extent);
}
