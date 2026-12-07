import 'package:flutter_test/flutter_test.dart';

import 'package:devconnect_manage_tool/features/settings/presentation/tips/inline_code.dart';

List<String> _code(String text) => [
  for (final (isCode, piece) in splitInlineCode(text))
    if (isCode) piece,
];

void main() {
  test('guide prose marks names, calls, addresses and backticks as code', () {
    expect(
      _code(
        "Call DevConnect.start in application(_:didFinishLaunchingWithOptions:), "
        "or in your App's init() with SwiftUI",
      ),
      [
        'DevConnect.start',
        'application(_:didFinishLaunchingWithOptions:)',
        'init()',
      ],
    );
    expect(_code('pass pairingCode on an iPhone over Wi-Fi with iOS 14'), [
      'pairingCode',
    ]);
    expect(_code('Add NSLocalNetworkUsageDescription to Info.plist'), [
      'NSLocalNetworkUsageDescription',
      'Info.plist',
    ]);
    expect(_code('reach 10.0.2.2:9090 or localhost, then run `pod install`'), [
      '10.0.2.2:9090',
      'localhost',
      'pod install',
    ]);
    expect(_code('e.g. a device(s) on macOS with gRPC and cURL'), isEmpty);
  });

  test('splitting keeps the text in order, without the backticks', () {
    expect(
      splitInlineCode(
        'Call DevConnect.start() then `pod install`.',
      ).map((p) => p.$2).join(),
      'Call DevConnect.start() then pod install.',
    );
  });
}
