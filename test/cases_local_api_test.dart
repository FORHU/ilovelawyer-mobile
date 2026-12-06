import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/features/session/session_vault.dart';

class _EphemeralVault implements SessionVault {
  @override
  Future<SavedSession?> read() async => null;
  @override
  Future<void> write(SavedSession session) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  for (final tenant in ['KR', 'PH', 'UK']) {
    test(
      'local API: create and reopen $tenant case and overview',
      () async {
        final transport = http.Client();
        final session = SessionController(
          api: ApiClient(
            origin: 'http://127.0.0.1:48731',
            transport: transport,
          ),
          vault: _EphemeralVault(),
        );
        try {
          final fixture =
              jsonDecode(
                    (await transport.get(
                      Uri.http('127.0.0.1:48732', '/fixture/$tenant'),
                    )).body,
                  )
                  as Map;
          await session.signIn(
            tenant: tenant,
            email: fixture['email'],
            password: fixture['password'],
            remember: false,
          );
          final repo = CaseRepository(session.request);
          final areas = await repo.areas();
          expect(
            areas,
            isNotEmpty,
            reason: 'Seed at least one active area in the local tenant.',
          );
          final title = 'Mobile QA ${DateTime.now().microsecondsSinceEpoch}';
          final c = await repo.create(
            title: title,
            areas: [areas.first.code],
            jurisdiction: tenant == 'UK' ? 'Scotland' : null,
            outsideUk: false,
            where: '',
            notes: 'Fictional case for native QA.',
          );
          expect(c.title, title);
          expect((await repo.list()).map((c) => c.id), contains(c.id));
          expect((await repo.get(c.id)).notes, 'Fictional case for native QA.');
          expect((await repo.overview(c.id)).timeline, isEmpty);
        } finally {
          await session.signOut();
          session.dispose();
        }
      },
      skip: !const bool.fromEnvironment('MOBILE_LOCAL_CASES_E2E'),
    );
  }
}
