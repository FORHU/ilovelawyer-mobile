import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

// Push notifications from ilovelawyer-api's PushSvc (FCM HTTP v1): a lawyer's answer to a request,
// a story or files read, account notices. The API sends the title and a lock-screen line only;
// what happened stays behind sign-in, in the app. Each phone registers its FCM token for the
// signed-in client (PUT /client/push-devices) and subscribes to its market's topic
// ("kr-clients"), which tells an open app to check the privacy and AI provider notices again.
//
// Firebase is configured from the build (--dart-define FIREBASE_*), as Sentry is. A build without
// them (local runs, tests) has no push: everything here does nothing.

/// The Firebase project's values for this build. All of them, or push stays off.
class PushConfig {
  const PushConfig({
    required this.apiKey,
    required this.projectId,
    required this.senderId,
    required this.androidAppId,
    required this.iosAppId,
  });

  /// From --dart-define: FIREBASE_API_KEY, FIREBASE_PROJECT_ID, FIREBASE_MESSAGING_SENDER_ID,
  /// FIREBASE_ANDROID_APP_ID and FIREBASE_IOS_APP_ID (the Firebase console's app settings).
  static const fromEnvironment = PushConfig(
    apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
    projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
    senderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
    androidAppId: String.fromEnvironment('FIREBASE_ANDROID_APP_ID'),
    iosAppId: String.fromEnvironment('FIREBASE_IOS_APP_ID'),
  );
  final String apiKey, projectId, senderId, androidAppId, iosAppId;

  String get appId =>
      defaultTargetPlatform == TargetPlatform.iOS ? iosAppId : androidAppId;

  bool get complete =>
      apiKey.isNotEmpty &&
      projectId.isNotEmpty &&
      senderId.isNotEmpty &&
      appId.isNotEmpty;
}

/// A message's data, as PushSvc sends it: link, notificationId, type, tenant and userId; or, on
/// the market's topic, type "notices-changed" with kind "privacy" or "ai".
typedef PushData = Map<String, String>;

/// What the registrar needs of FCM; [FirebasePushMessaging] in the app, a fake in tests.
abstract class PushMessaging {
  /// Asks to show notifications (Android 13+, iOS). False when the client said no.
  Future<bool> requestPermission();

  /// Whether notifications may show now, without asking (the client may have changed it in the
  /// phone's settings since).
  Future<bool> permitted();
  Future<String?> token();
  Stream<String> get tokenRefresh;

  /// Messages that arrive while the app is open (nothing shows in the tray then).
  Stream<PushData> get foreground;

  /// A notification the client tapped while the app was in the background.
  Stream<PushData> get opened;

  /// The notification that started the app, if one did.
  Future<PushData?> initialMessage();
  Future<void> subscribe(String topic);
  Future<void> unsubscribe(String topic);

  /// Drops this phone's token, so a send to it fails and the API forgets it.
  Future<void> deleteToken();
}

class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging._();

  /// Firebase started for this build, or null when it isn't configured or couldn't start.
  static Future<FirebasePushMessaging?> start([
    PushConfig config = PushConfig.fromEnvironment,
  ]) async {
    if (kIsWeb || !config.complete) return null;
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return null;
    }
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: FirebaseOptions(
            apiKey: config.apiKey,
            appId: config.appId,
            messagingSenderId: config.senderId,
            projectId: config.projectId,
            iosBundleId: 'com.forhu.ilovelawyer',
          ),
        );
      }
      // iOS shows nothing for a message that arrives while the app is open: the bell has it.
      await FirebaseMessaging.instance
          .setForegroundNotificationPresentationOptions(
            alert: false,
            badge: false,
            sound: false,
          );
      return FirebasePushMessaging._();
    } catch (_) {
      return null;
    }
  }

  FirebaseMessaging get _fcm => FirebaseMessaging.instance;

  // The token calls below are deprecated in favour of registering by Firebase Installation ID
  // (register, onRegistered, unregister). The API's PushSvc sends to FCM registration tokens, and
  // turning on FID registration turns the token calls off, so the app stays on tokens until the
  // API sends by FID.

  static PushData _data(RemoteMessage m) => {
    for (final e in m.data.entries)
      if (e.value != null) e.key: '${e.value}',
  };

  static bool _allowed(NotificationSettings settings) =>
      settings.authorizationStatus == AuthorizationStatus.authorized ||
      settings.authorizationStatus == AuthorizationStatus.provisional;

  @override
  Future<bool> requestPermission() async =>
      _allowed(await _fcm.requestPermission());

  @override
  Future<bool> permitted() async =>
      _allowed(await _fcm.getNotificationSettings());

  @override
  Future<String?> token() async {
    // On iOS the FCM token needs the APNs token, which can come a moment after launch.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      for (var i = 0; i < 10 && await _fcm.getAPNSToken() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    // ignore: deprecated_member_use
    return _fcm.getToken();
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefresh => _fcm.onTokenRefresh;
  @override
  Stream<PushData> get foreground => FirebaseMessaging.onMessage.map(_data);
  @override
  Stream<PushData> get opened =>
      FirebaseMessaging.onMessageOpenedApp.map(_data);
  @override
  Future<PushData?> initialMessage() async {
    final m = await _fcm.getInitialMessage();
    return m == null ? null : _data(m);
  }

  @override
  Future<void> subscribe(String topic) => _fcm.subscribeToTopic(topic);
  @override
  Future<void> unsubscribe(String topic) => _fcm.unsubscribeFromTopic(topic);
  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _fcm.deleteToken();
}

/// Pages of the app a push may open, as the API's CLIENT_LINK. Anything else opens the cases.
final pushLinkPattern = RegExp(r'^/(?:cases|notifications|settings)(?:[/?]|$)');

/// The topic every signed-in phone of a market listens to (the API's clientTopic).
String pushTopic(String tenant) => '${tenant.toLowerCase()}-clients';

/// Keeps this phone's push registration in step with the session: registered for the client who
/// is signed in, removed when they sign out.
class PushRegistrar {
  PushRegistrar({
    required this.messaging,
    required this.request,
    required this.account,
    required this.locale,
    required this.onOpen,
    required this.onNoticesChanged,
    this.onNotification,
    this.platform,
    this.installationId,
  });

  final PushMessaging messaging;
  final Future<dynamic> Function(String method, String path, {Object? body})
  request;

  /// The signed-in client as (tenant, userId), or null.
  final (String, String)? Function() account;

  /// The app's language for the lock-screen line: ko or en.
  final String Function() locale;

  /// Opens a page the push links to, already checked against [pushLinkPattern].
  final void Function(String link) onOpen;

  /// The market's notices changed ("privacy" or "ai"): check them again.
  final void Function(String kind) onNoticesChanged;

  /// A notification arrived while the app is open (the bell can read again).
  final VoidCallback? onNotification;

  /// ANDROID or IOS; from the device when not given.
  final String? platform;

  /// This installation's id; kept in the phone's preferences when not given.
  final Future<String> Function()? installationId;

  static const _idKey = 'push-installation-id';
  (String, String)? _registered;
  String? _topic;
  bool _asked = false;
  final _subscriptions = <StreamSubscription>[];

  Future<String> _installation() async {
    if (installationId case final id?) return id();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_idKey);
    if (saved != null) return saved;
    final id = const Uuid().v4();
    await prefs.setString(_idKey, id);
    return id;
  }

  String get _platform =>
      platform ??
      (defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID');

  /// Listens for messages and opens the one that started the app. Call once.
  Future<void> start() async {
    _subscriptions
      ..add(messaging.foreground.listen(_arrived))
      ..add(messaging.opened.listen(_tapped))
      ..add(messaging.tokenRefresh.listen((_) => _register(force: true)));
    await sync();
    final first = await messaging.initialMessage();
    if (first != null) _tapped(first);
  }

  Future<void>? _syncing;

  /// After a sign-in, sign-out or account switch. One at a time: a change while one runs is
  /// taken up when it ends.
  Future<void> sync() =>
      _syncing ??= _syncUntilSettled().whenComplete(() => _syncing = null);

  Future<void> _syncUntilSettled() async {
    for (var round = 0; round < 3; round++) {
      final target = account();
      await _sync();
      if (account() == target) return;
    }
  }

  Future<void> _sync() async {
    final now = account();
    if (now == _registered) return;
    final was = _registered;
    if (was != null) await _forgetTopic();
    _registered = null;
    if (was != null && now == null) {
      // Signed out without signOut() (the session ended): the API can't be asked any more, so
      // the token goes, and a send to it fails and is forgotten there.
      try {
        await messaging.deleteToken();
      } catch (_) {}
    }
    if (now != null) await _register();
  }

  Future<void> _register({bool force = false}) async {
    final now = account();
    if (now == null || (!force && now == _registered)) return;
    try {
      // Asked once; after that only checked, so a no isn't asked again at every sign-in.
      final allowed = _asked
          ? await messaging.permitted()
          : await messaging.requestPermission();
      _asked = true;
      if (!allowed) return;
      final token = await messaging.token();
      if (token == null || token.length < 20) return;
      await request(
        'PUT',
        '/client/push-devices',
        body: {
          'installationId': await _installation(),
          'token': token,
          'platform': _platform,
          'locale': locale() == 'ko' ? 'ko' : 'en',
        },
      );
      _registered = now;
      final topic = pushTopic(now.$1);
      await messaging.subscribe(topic);
      _topic = topic;
    } catch (_) {
      // Best effort: the bell still has every notification.
    }
  }

  Future<void> _forgetTopic() async {
    final topic = _topic;
    _topic = null;
    if (topic == null) return;
    try {
      await messaging.unsubscribe(topic);
    } catch (_) {}
  }

  /// Before signing out, while the session can still ask: this phone stops getting this client's
  /// notifications. Never throws.
  Future<void> signOut() async {
    final was = _registered;
    _registered = null;
    await _forgetTopic();
    if (was == null) return;
    try {
      await request(
        'DELETE',
        '/client/push-devices/${Uri.encodeComponent(await _installation())}',
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
    try {
      await messaging.deleteToken();
    } catch (_) {}
  }

  /// Only for the client signed in now: a phone shared by two accounts may still hold the other's.
  bool _forThisAccount(PushData data) {
    final now = account();
    if (now == null) return false;
    final tenant = data['tenant'];
    final user = data['userId'];
    return (tenant == null || tenant == now.$1) &&
        (user == null || user == now.$2);
  }

  void _arrived(PushData data) {
    if (data['type'] == 'notices-changed') {
      final kind = data['kind'];
      if ((kind == 'privacy' || kind == 'ai') &&
          (data['tenant'] == null || data['tenant'] == account()?.$1)) {
        onNoticesChanged(kind!);
      }
      return;
    }
    if (_forThisAccount(data)) onNotification?.call();
  }

  void _tapped(PushData data) {
    if (data['type'] == 'notices-changed' || !_forThisAccount(data)) return;
    final link = data['link'];
    onOpen(link != null && pushLinkPattern.hasMatch(link) ? link : '/cases');
  }

  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    _subscriptions.clear();
  }
}
