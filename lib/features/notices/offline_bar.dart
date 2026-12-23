import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../../design_system/theme.dart';

/// Whether the phone has a network, from the system. Starts as online, so a phone that can't
/// say never shows the bar.
Stream<bool> phoneOnline() async* {
  final connectivity = Connectivity();
  bool online(List<ConnectivityResult> r) =>
      r.isEmpty || r.any((c) => c != ConnectivityResult.none);
  try {
    yield online(await connectivity.checkConnectivity());
  } catch (_) {
    return;
  }
  yield* connectivity.onConnectivityChanged
      .map(online)
      .handleError((Object _) {});
}

/// A dark bar across the top of the app while the phone is offline. What's below moves down
/// under it instead of hiding behind it.
class OfflineBar extends StatefulWidget {
  const OfflineBar({super.key, required this.online, required this.child});

  /// Network changes; true when online.
  final Stream<bool> online;
  final Widget child;

  @override
  State<OfflineBar> createState() => _OfflineBarState();
}

class _OfflineBarState extends State<OfflineBar> {
  StreamSubscription<bool>? _sub;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(OfflineBar old) {
    super.didUpdateWidget(old);
    if (old.online != widget.online) _listen();
  }

  void _listen() {
    _sub?.cancel();
    _sub = widget.online.listen((online) {
      if (mounted && _offline == online) setState(() => _offline = !online);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_offline) return widget.child;
    final ko = Localizations.maybeLocaleOf(context)?.languageCode == 'ko';
    final top = MediaQuery.paddingOf(context).top;
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          container: true,
          child: Material(
            key: const Key('offline-bar'),
            color: ink,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, top + 8, 16, 9),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off, size: 16, color: Colors.white),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ko
                          ? '오프라인 상태입니다. 변경 내용을 저장해 두었다가 다시 연결되면 동기화합니다.'
                          : "You're offline. We'll save your changes and sync when you're back.",
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}
