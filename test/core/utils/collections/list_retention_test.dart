import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/utils/collections/list_retention.dart';

void main() {
  test('past the cap, the oldest tenth of it goes at once', () {
    final kept = truncateList(List.generate(101, (i) => i), 100);
    expect(kept, List.generate(90, (i) => i + 11));
    final grown = [...kept, 101];
    expect(identical(truncateList(grown, 100), grown), isTrue);
    expect(identical(truncateList(grown, null), grown), isTrue);
  });

  test('entries shouldDrop picks go first, then the oldest', () {
    final list = List.generate(11, (i) => i);
    expect(truncateList(list, 10, shouldDrop: (i) => i.isOdd), [
      0,
      2,
      4,
      5,
      6,
      7,
      8,
      9,
      10,
    ]);
    expect(truncateList(list, 10, shouldDrop: (i) => i > 9), [
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      9,
    ]);
  });
}
