import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/core/routes/palette/fuzzy_score.dart';
import 'package:devconnect_manage_tool/core/routes/reveal.dart';

void main() {
  group('fuzzyScore', () {
    test('matches letters in order, ignoring case and spaces', () {
      expect(fuzzyScore('cnsl', 'Console'), isNotNull);
      expect(fuzzyScore('get users', 'GET https://api.test/users'), isNotNull);
      expect(fuzzyScore('lsnoc', 'Console'), isNull);
      expect(fuzzyScore('xyz', 'Console'), isNull);
      expect(fuzzyScore('', 'anything'), 0);
    });

    test('ranks a whole word and a prefix above scattered letters', () {
      final prefix = fuzzyScore('net', 'Network')!;
      final inside = fuzzyScore('net', 'Clear the internet cache')!;
      final scattered = fuzzyScore('net', 'Nothing else today')!;
      expect(prefix, greaterThan(inside));
      expect(inside, greaterThan(scattered));
    });

    test('ranks a shorter text above a longer one with the same match', () {
      expect(
        fuzzyScore('state', 'State')!,
        greaterThan(fuzzyScore('state', 'State around this time of day')!),
      );
    });
  });

  group('nearestAtOrBefore', () {
    // (id, device, time), in arrival order.
    const requests = [
      ('r1', 'a', 100),
      ('r2', 'b', 450),
      ('r3', 'a', 400),
      ('r4', 'a', 400),
      ('r5', 'a', 900),
    ];
    String? nearest(int at, {String device = 'a'}) => nearestAtOrBefore(
      requests,
      at,
      fromDevice: (r) => r.$2 == device,
      timeOf: (r) => r.$3,
    )?.$1;

    test('picks the device\'s last entry at or before the time', () {
      expect(nearest(500), 'r4', reason: 'a tie goes to the later arrival');
      expect(nearest(400), 'r4');
      expect(nearest(150), 'r1');
      expect(nearest(10000), 'r5');
      expect(nearest(500, device: 'b'), 'r2');
    });

    test('falls back to the first one after, then to nothing', () {
      expect(nearest(50), 'r1');
      expect(nearest(500, device: 'c'), isNull);
    });
  });
}
