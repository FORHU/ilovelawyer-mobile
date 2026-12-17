import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';

import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/conversation_repository.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/case_graph_page.dart';
import 'package:ilovelawyer_mobile/features/graph/force_layout.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_groups.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_repository.dart';
import 'package:ilovelawyer_mobile/features/graph/graph_settings.dart';
import 'package:ilovelawyer_mobile/features/graph/reply_pack.dart';
import 'package:ilovelawyer_mobile/features/graph/thumb_cache.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

import 'graph_fixtures.dart';

/// A made-up case on a fake API: its graph and its documents, which a test can change.
class FakeCase {
  Object graph = graphJson(
    [
      node('d1', 'Tenancy agreement.pdf'),
      node(
        'd2',
        'Deposit receipt.jpg',
        entities: [entity('p1', 'Maria Santos')],
      ),
    ],
    edges: [edge('l1', 'd1', 'd2')],
  );
  List<Json> documents = [doc('d1', 'READY'), doc('d2', 'READY')];
  int graphCalls = 0;

  /// Each document's links, as GET .../documents/:id/connections answers.
  Map<String, List<Json>> connections = {};

  /// Each document's local graph, by depth.
  Map<String, Object> local = {};

  /// Each file's bytes by document id, for the cards' previews; a file not here fails to load.
  Map<String, Uint8List> files = {};

  /// The case map as GET .../map answers it; none (the route fails) by default.
  Object? map;

  /// The case's chat, as its messages; and whether the next question fails.
  final chat = <Json>[];
  bool chatFails = false;
  int consentAsked = 0;

  Json conversation() => {
    'id': 't1',
    'caseId': 'c1',
    'messages': chat,
    'documents': <Json>[],
  };

  /// Every call, as "METHOD path".
  final calls = <String>[];
  final bodies = <String, Object?>{};

  static Json doc(String id, String status) => {
    'id': id,
    'name': '$id.pdf',
    'status': status,
    'uploadedAt': '2026-12-01T09:00:00.000Z',
  };

  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add('$method $path');
    bodies['$method $path'] = body;
    final linked = RegExp(
      r'^/client/cases/c1/documents/([^/]+)/connections$',
    ).firstMatch(path);
    if (linked != null) return {'connections': connections[linked[1]] ?? []};
    final original = RegExp(
      r'^/client/cases/c1/documents/([^/]+)/url$',
    ).firstMatch(path);
    if (original != null) return {'url': '/files/${original[1]}'};
    final near = RegExp(
      r'^/client/cases/c1/documents/([^/]+)/local-graph\?depth=(\d)$',
    ).firstMatch(path);
    if (near != null) {
      final g = local['${near[1]}/${near[2]}'];
      if (g is Exception) throw g;
      if (g != null) return g;
    }
    if (method == 'PATCH' &&
        path.startsWith('/client/cases/c1/document-links/')) {
      return {'ok': true};
    }
    if (path == '/client/cases/c1/documents/graph') {
      graphCalls++;
      final g = graph;
      if (g is Exception) throw g;
      return g;
    }
    if (path.startsWith('/client/cases/c1/map')) {
      if (method == 'POST') return {'previousVisitAt': null};
      final m = map;
      if (m == null) throw StateError('No case map');
      if (m is Exception) throw m;
      return m;
    }
    if (method == 'POST' && path == '/client/conversations') {
      return conversation();
    }
    if (method == 'POST' &&
        path == '/client/conversations/t1/turns?viewCaseId=c1') {
      if (chatFails) throw StateError('Chat is down');
      final sent = body as Map;
      chat
        ..add({
          'id': sent['id'],
          'role': 'user',
          'text': sent['text'] ?? '',
          'documentIds': sent['documentIds'] ?? <String>[],
        })
        ..add({
          'id': 'reply-${chat.length}',
          'role': 'assistant',
          'text': 'The receipt shows the deposit was paid.',
        });
      return conversation();
    }
    if (path == '/client/cases/c1') return {'documents': documents};
    if (path == '/client/cases/c1/documents/folders') {
      return {'folders': <String>[]};
    }
    throw StateError('Unexpected $method $path');
  }
}

/// The files' bytes, as storage would send them.
http.Client storage(FakeCase fake) => MockClient((request) async {
  final id = request.url.pathSegments.last;
  final bytes = fake.files[id];
  return bytes == null
      ? http.Response('', 404)
      : http.Response.bytes(bytes, 200);
});

/// Previews kept in memory, as the phone's cache folder would keep them.
class MemoryThumbStore implements ThumbStore {
  final kept = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String key) async => kept[key];
  @override
  Future<void> write(String key, Uint8List bytes) async => kept[key] = bytes;
}

/// Reply packs kept in memory, as the phone's settings would keep them.
class MemoryPackStore implements ReplyPackStore {
  final kept = <String, String>{};
  @override
  Future<String?> read(String key) async => kept[key];
  @override
  Future<void> write(String key, String value) async => kept[key] = value;
}

Widget app(
  FakeCase fake, {
  GraphAvailability? availability,
  Future<void> Function(BuildContext, String, String)? openOriginal,
  GraphLayout? layout,
  bool filipino = false,
  Locale? locale,
  GraphPrefs? prefs,
  GroupMode groupMode = defaultGroupMode,
  String? name,
  DateTime Function()? clock,
  bool chat = false,
  ReplyPackStore? packStore,
}) {
  final graphPrefs =
      prefs ?? (GraphPrefs(stored: false)..groupMode = groupMode);
  final router = GoRouter(
    initialLocation: '/cases/c1/graph',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const Text('Home')),
      GoRoute(
        path: '/cases/:id/graph',
        builder: (_, s) => CaseGraphPage(
          caseId: s.pathParameters['id']!,
          graphs: GraphRepository(fake.request),
          documents: DocumentsRepository(
            request: fake.request,
            apiOrigin: Uri.parse('https://api.example.test'),
            clientWebOrigin: () => Uri.parse('https://client.example.test'),
            storageClient: () => storage(fake),
          ),
          tenant: 'UK',
          availability: availability,
          layout: layout ?? (input) async => runLayout(input),
          clock: clock ?? () => DateTime.utc(2026, 12, 1, 9, 5),
          timeZone: () => 'UTC',
          loadName: name == null ? null : () async => name,
          thumbStore: MemoryThumbStore(),
          packStore: packStore ?? MemoryPackStore(),
          openOriginal: openOriginal,
          filipino: filipino,
          prefs: graphPrefs,
          conversations: chat ? ConversationRepository(fake.request) : null,
          confirmConsent: chat
              ? (_) async {
                  fake.consentAsked++;
                  return true;
                }
              : null,
        ),
      ),
    ],
  );
  return MaterialApp.router(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(extensions: const [Brand.light]),
    routerConfig: router,
  );
}

/// Lets the loads, the layout and the first fit run; the orb's pulse never settles.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
