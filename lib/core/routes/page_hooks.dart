import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The route path of the page a widget is on, so it can register what the
/// shell's keyboard shortcuts reach there.
class PagePath extends InheritedWidget {
  final String path;

  const PagePath({super.key, required this.path, required super.child});

  static String? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PagePath>()?.path;

  @override
  bool updateShouldNotify(PagePath oldWidget) => path != oldWidget.path;
}

/// What the shell's shortcuts reach on each page, by route path: the search
/// boxes ⌘F focuses (the first one mounted), and what Esc closes (true when
/// something was open).
abstract final class PageHooks {
  static final searchFields = <String, List<FocusNode>>{};
  static final closeDetail = <String, bool Function()>{};

  /// ⌘ keys a page answers itself while it's shown (the layout canvas's
  /// ⌘1 and ⌘2), which the shell then leaves alone.
  static final ownKeys = <String, Set<LogicalKeyboardKey>>{};
}

/// How [key] pressed with ⌘ / Ctrl reads in a tooltip.
String commandLabel(String key) => Platform.isMacOS ? '⌘$key' : 'Ctrl+$key';

/// An entry a page should show: the page at [path] selects entry [id] and
/// scrolls to it, then calls [RevealNotifier.done].
typedef Reveal = ({String path, String id});

/// Asks a page to select one of its entries, e.g. from the command palette
/// or from an error's "around this time" buttons.
final revealProvider = NotifierProvider<RevealNotifier, Reveal?>(
  RevealNotifier.new,
);

class RevealNotifier extends Notifier<Reveal?> {
  @override
  Reveal? build() => null;

  void show(String path, String id) => state = (path: path, id: id);

  void done() => state = null;
}
