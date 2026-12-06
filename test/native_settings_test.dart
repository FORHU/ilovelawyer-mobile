import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/settings/native_settings.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';

class _Session extends Fake implements SessionController {
  final writes = <Map>[];
  bool first = true;
  @override
  String get tenantCode => 'UK';
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/users/me') {
      return {'name': 'Fixture client', 'email': 'fixture@example.invalid'};
    }
    if (path == '/users/me/privacy-complaints') {
      writes.add(body as Map);
      if (first) {
        first = false;
        throw StateError('simulated lost response');
      }
      return {'id': 'receipt-2'};
    }
    throw StateError(path);
  }
}

void main() {
  for (final market in ['KR', 'UK', 'PH']) {
    for (final path in ['terms', 'privacy', 'refunds']) {
      testWidgets('$market $path renders native policy text', (t) async {
        await t.pumpWidget(
          MaterialApp(
            home: NativePolicyPage(tenant: market, path: path),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(SelectionArea), findsOneWidget);
        expect(find.byType(Text).evaluate().length, greaterThan(4));
        expect(t.takeException(), isNull);
      });
    }
  }
  testWidgets('profile shows actual returned name and email', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: NativeSettingsPage(
          session: _Session(),
          tenant: 'UK',
          section: 'profile',
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Fixture client'), findsOneWidget);
    expect(find.text('fixture@example.invalid'), findsOneWidget);
  });
  testWidgets(
    'privacy complaint retry preserves request id and shows API receipt',
    (t) async {
      final session = _Session();
      await t.pumpWidget(
        MaterialApp(
          home: NativeSettingsPage(
            session: session,
            tenant: 'UK',
            section: 'terms',
          ),
        ),
      );
      await t.enterText(find.byType(TextField), 'Synthetic test concern');
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
      await t.tap(find.text('Send request'));
      await t.pumpAndSettle();
      expect(session.writes.first, equals(session.writes.last));
      expect(session.writes.first['requestId'], isNotEmpty);
      expect(find.textContaining('receipt-2'), findsOneWidget);
    },
  );
}
