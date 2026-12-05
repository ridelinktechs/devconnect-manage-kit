import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/components/lists/read_row.dart';

void main() {
  late List<String> rows;
  late StateSetter update;
  late ScrollController controller;

  Future<void> mount(WidgetTester tester) async {
    rows = [for (var i = 0; i < 200; i++) 'row $i'];
    controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            update = setState;
            return ListView.builder(
              controller: controller,
              itemExtent: 20,
              itemCount: rows.length,
              itemBuilder: (_, i) => Text(rows[i], key: ValueKey(rows[i])),
            );
          },
        ),
      ),
    );
    controller.jumpTo(1010);
    await tester.pump();
  }

  /// [change] to the rows, keeping the one being read in place.
  Future<void> change(WidgetTester tester, List<String> next) async {
    final read = readRowOf(
      controller,
      extent: 20,
      count: rows.length,
      idAt: (i) => rows[i],
    );
    update(() => rows = next);
    keepReadRow(
      controller,
      read,
      extent: 20,
      indexOf: (id) => rows.indexOf(id! as String),
    );
    await tester.pump();
  }

  testWidgets('rows dropped or added before the one being read leave it '
      'where it was', (tester) async {
    await mount(tester);
    final top = tester.getTopLeft(find.text('row 51')).dy;

    await change(tester, rows.sublist(30));
    expect(tester.getTopLeft(find.text('row 51')).dy, top);

    await change(tester, ['late 1', 'late 2', ...rows]);
    expect(tester.getTopLeft(find.text('row 51')).dy, top);
  });

  testWidgets('when the row being read is dropped, nothing moves', (
    tester,
  ) async {
    await mount(tester);

    await change(tester, rows.sublist(60));
    expect(controller.offset, 1010);
  });
}
