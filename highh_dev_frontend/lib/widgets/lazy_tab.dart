import 'package:flutter/material.dart';

/// TabBarView builds every child in `children:` immediately, even ones
/// off-screen — so a chat tab's login+socket-connect, or a files tab's
/// Firestore listener, would otherwise fire the moment the dashboard
/// opens, competing with the data the user is actually looking at.
///
/// LazyTab defers building [builder] until [index] becomes the active
/// tab at least once. After that, the built widget stays in the tree
/// (TabBarView keeps the same child instances across tab switches), so
/// there's no reconnect cost on switching back and forth.
class LazyTab extends StatefulWidget {
  final int index;
  final WidgetBuilder builder;

  const LazyTab({super.key, required this.index, required this.builder});

  @override
  State<LazyTab> createState() => _LazyTabState();
}

class _LazyTabState extends State<LazyTab> {
  bool _activated = false;
  TabController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = DefaultTabController.of(context);
    if (!identical(controller, _controller)) {
      _controller?.removeListener(_onTabChange);
      _controller = controller;
      _controller?.addListener(_onTabChange);
      _checkActive();
    }
  }

  void _onTabChange() => _checkActive();

  void _checkActive() {
    if (_controller != null && _controller!.index == widget.index && !_activated) {
      setState(() => _activated = true);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTabChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_activated) {
      // Cheap placeholder — no listeners, no network calls, near-zero cost.
      return const SizedBox.shrink();
    }
    return widget.builder(context);
  }
}
