import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/scroll/smooth_scroll_controller.dart';
import '../misc/jump_to_latest_fab.dart';

/// Keeps a page's list on its newest entry while [following], as the
/// Console does: scrolling away stops following, coming back to the newest
/// entry (or the toolbar's toggle) resumes it. The list keeps its entries
/// oldest first and flips its axis for newest-on-top ([LatestEdge]), so new
/// entries never move the rows being read.
mixin FollowLatest<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final listController = SmoothScrollController();
  bool following = true;
  bool _moving = false;
  bool _userScrolling = false;

  @override
  void initState() {
    super.initState();
    listController.addListener(_onScroll);
  }

  @override
  void dispose() {
    listController.dispose();
    super.dispose();
  }

  /// "Jump to latest" and scrolling back to the newest entry resume.
  void _onScroll() {
    if (following || _userScrolling || !listController.hasClients) return;
    if (listController.position.atLatest) setState(() => following = true);
  }

  bool _onUserScroll(UserScrollNotification n) {
    if (n.depth != 0) return false;
    _userScrolling = n.direction != ScrollDirection.idle;
    if (_userScrolling && following) {
      setState(() => following = false);
    } else if (!_userScrolling) {
      _onScroll();
    }
    return false;
  }

  /// [list], with the user's own scrolling stopping [following].
  Widget followingList(Widget list) =>
      NotificationListener<UserScrollNotification>(
        onNotification: _onUserScroll,
        child: list,
      );

  /// Brings the newest entry into view once the list has laid out what
  /// just arrived, while following.
  void showNewest() {
    if (!following || _moving) return;
    _moving = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !following || !listController.hasClients) {
        _moving = false;
        return;
      }
      final position = listController.position;
      if (position.atLatest) {
        _moving = false;
        return;
      }
      listController
          .animateTo(
            position.maxScrollExtent,
            duration: const Duration(milliseconds: 100),
            curve: Curves.easeOut,
          )
          .whenComplete(() {
            _moving = false;
            if (mounted) showNewest();
          });
    });
  }

  /// The toolbar's auto-scroll toggle.
  void toggleFollowing() {
    if (following) {
      holdStill();
    } else {
      setState(() => following = true);
      showNewest();
    }
  }

  /// Stops following and any scroll in flight, e.g. when a row is picked.
  void holdStill() {
    if (!following) return;
    setState(() => following = false);
    if (listController.hasClients) {
      listController.jumpTo(listController.offset);
    }
  }
}
