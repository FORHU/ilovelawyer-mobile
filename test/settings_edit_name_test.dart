import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/settings/native_settings.dart';

class _Session extends Fake implements SessionController {
  final calls = <String>[];
  String name = 'Fixture client';
  @override
  String get tenantCode => 'UK';
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add('$method $path${body == null ? '' : ' $body'}');
    if (path == '/users/me' && method == 'PATCH') {
      name = (body as Map)['name'] as String;
    }
    if (path == '/users/me') {
      return {'name': name, 'email': 'fixture@example.invalid'};
    }
    throw StateError(path);
  }
}

void main() {
  testWidgets('a client edits their name in Settings > Profile', (t) async {
    final session = _Session();
    await t.pumpWidget(
      MaterialApp(
        home: NativeSettingsPage(
          session: session,
          tenant: 'UK',
          section: 'profile',
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('profile-edit-name')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('profile-name')), '  ');
    await t.pump();
    expect(
      t
          .widget<FilledButton>(find.byKey(const ValueKey('profile-name-save')))
          .onPressed,
      isNull,
    );
    await t.enterText(
      find.byKey(const ValueKey('profile-name')),
      ' Ana Reyes ',
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('profile-name-save')));
    await t.pumpAndSettle();
    expect(session.calls, contains('PATCH /users/me {name: Ana Reyes}'));
    expect(find.text('Ana Reyes'), findsOneWidget);
  });
}
