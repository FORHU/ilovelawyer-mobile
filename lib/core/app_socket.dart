import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

// Live updates, as the client web app gets them: ilovelawyer-api's socket.io puts each account
// in its own room and sends it events as they happen, so a screen can refresh right away
// instead of waiting for its next poll. Screens keep a slow poll as the fallback.
//
//   chat:done | chat:error | chat:cancelled | chat:voice-transcribed  { caseId, messageId, … }
//   client-request:updated  { requestId, status, updatedAt }
//   engagement:message      { requestId, claimId, message }

/// One event from the API, by name, with its payload.
typedef LiveEvent = ({String name, Map<String, dynamic> data});

/// The connection the events travel on. A test passes a fake.
abstract class LiveConnection {
  void onConnect(void Function() handler);
  void onDisconnect(void Function() handler);

  /// A refused or failed connection; it tries again by itself.
  void onConnectError(void Function() handler);
  void onEvent(void Function(String name, Object? data) handler);
  void connect();
  void dispose();
}

/// The API's socket.io, signed in with the session's access token as it stands at each
/// (re)connection.
class SocketLiveConnection implements LiveConnection {
  SocketLiveConnection(Uri origin, String? Function() token)
    : socket = io.io(
        origin.toString(),
        io.OptionBuilder()
            .setTransports(['websocket'])
            .disableAutoConnect()
            .enableReconnection()
            .enableForceNew()
            .build(),
      ) {
    socket.auth = (void Function(Object?) send) => send({'token': token()});
  }
  final io.Socket socket;
  @override
  void onConnect(void Function() handler) => socket.onConnect((_) => handler());
  @override
  void onDisconnect(void Function() handler) =>
      socket.onDisconnect((_) => handler());
  @override
  void onConnectError(void Function() handler) =>
      socket.onConnectError((_) => handler());
  @override
  void onEvent(void Function(String, Object?) handler) =>
      socket.onAny((event, data) => handler(event, data));
  @override
  void connect() => socket.connect();
  @override
  void dispose() => socket.dispose();
}

/// The signed-in account's live events. It connects while someone is signed in and the app is
/// in front, and drops the connection when the app goes to the background or they sign out.
class AppSocket extends ChangeNotifier with WidgetsBindingObserver {
  AppSocket({required this.account, required this.open, this.refresh}) {
    WidgetsBinding.instance.addObserver(this);
  }

  /// Who is signed in, as tenant and user id, or null.
  final String? Function() account;
  final LiveConnection Function() open;

  /// Renews the access token after a refused connection.
  final Future<void> Function()? refresh;

  final _events = StreamController<LiveEvent>.broadcast();
  LiveConnection? _connection;
  String? _account;
  bool _connected = false, _background = false, _refreshing = false;

  Stream<LiveEvent> get events => _events.stream;

  /// True while events can arrive, so a screen can poll less often.
  bool get connected => _connected;

  /// Call when the session changes: a new account gets its own connection.
  void sync() {
    final next = _background ? null : account();
    if (next == _account && (_connection != null) == (next != null)) return;
    _close();
    _account = next;
    if (next == null) return;
    final c = _connection = open();
    c.onConnect(() => _set(c, true));
    c.onDisconnect(() => _set(c, false));
    c.onConnectError(() {
      _set(c, false);
      unawaited(_renew());
    });
    c.onEvent((name, data) {
      if (!identical(c, _connection) || _events.isClosed) return;
      _events.add((
        name: name,
        data: data is Map ? data.cast<String, dynamic>() : const {},
      ));
    });
    c.connect();
  }

  void _set(LiveConnection c, bool value) {
    if (!identical(c, _connection) || _connected == value) return;
    _connected = value;
    notifyListeners();
  }

  /// An expired token is the usual reason a connection is refused; any authorized request
  /// renews it, and the next try sends the new one.
  Future<void> _renew() async {
    if (_refreshing || refresh == null) return;
    _refreshing = true;
    try {
      await refresh!();
    } catch (_) {
    } finally {
      _refreshing = false;
    }
  }

  void _close() {
    _connection?.dispose();
    _connection = null;
    _account = null;
    if (_connected) {
      _connected = false;
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final background =
        state == AppLifecycleState.paused || state == AppLifecycleState.hidden;
    if (background == _background) return;
    _background = background;
    sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close();
    _events.close();
    super.dispose();
  }
}

/// Gives the screens below it the app's live events.
class LiveUpdates extends InheritedNotifier<AppSocket> {
  const LiveUpdates({
    super.key,
    required AppSocket socket,
    required super.child,
  }) : super(notifier: socket);

  /// The live events, or null where the app runs without them (tests, the web).
  static AppSocket? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LiveUpdates>()?.notifier;
}
