import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/features/documents/case_documents.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

final origin = Uri.parse('https://api.example.test/api');

Map<String, dynamic> missing({String? filledBy}) => {
  'gaps': [
    {
      'id': 'gap-1',
      'label': 'Bank statement',
      'detail': 'showing the deposit',
      'filledByDocumentId': filledBy,
    },
    {'id': 'gap-2', 'label': 'Tenancy agreement'},
  ],
  'suggestion': filledBy == null
      ? {'gapId': 'gap-1', 'message': 'Add your bank statement from May.'}
      : null,
};

void main() {
  test('reads the gaps and the suggested one', () async {
    final repo = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => origin,
      request: (method, path, {body}) async {
        expect('$method $path', 'GET /client/cases/c1/missing-evidence');
        return missing();
      },
    );
    final result = await repo.missingEvidence('c1');
    expect(result!.gaps.map((g) => g.label), [
      'Bank statement',
      'Tenancy agreement',
    ]);
    expect(result.next?.id, 'gap-1');
    expect(result.message, 'Add your bank statement from May.');
  });

  test('no gaps where the API refuses them', () async {
    final repo = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => origin,
      request: (method, path, {body}) async => throw Exception('403'),
    );
    expect(await repo.missingEvidence('c1'), isNull);
  });

  testWidgets(
    'the banner uploads a file for the suggested gap and the row shows what it was for',
    (tester) async {
      Object? confirmed;
      var filled = false;
      final repo = DocumentsRepository(
        apiOrigin: origin,
        clientWebOrigin: () => origin,
        storageClient: () => MockClient((_) async => http.Response('', 200)),
        request: (method, path, {body}) async {
          if (path.endsWith('/missing-evidence')) {
            return missing(filledBy: filled ? 'doc-1' : null);
          }
          if (path.endsWith('/folders')) return {'folders': []};
          if (path.endsWith('/archived')) return [];
          if (method == 'GET' && path == '/client/cases/c1') {
            return {
              'documents': [
                if (filled)
                  {'id': 'doc-1', 'name': 'may.pdf', 'status': 'READY'},
              ],
            };
          }
          if (method == 'GET') return [];
          if (path.endsWith('/presign')) {
            return {'key': 'k1', 'uploadUrl': 'https://storage.example.test/p'};
          }
          confirmed = body;
          filled = true;
          return {'id': 'doc-1'};
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CaseDocuments(
            caseId: 'c1',
            repository: repo,
            tenant: 'UK',
            inCaseWorkspace: true,
            pickFiles: () async => [
              XFile.fromData(
                Uint8List.fromList([1, 2, 3]),
                name: 'may.pdf',
                // XFile.fromData names a file from its path, split on the platform's own
                // separator.
                path:
                    '${Platform.pathSeparator}files${Platform.pathSeparator}may.pdf',
                mimeType: 'application/pdf',
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('evidence-gap-banner')), findsOneWidget);
      expect(
        find.textContaining('Add your bank statement from May.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('evidence-gap-gmail')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('evidence-gap-upload')));
      await tester.pumpAndSettle();
      expect(confirmed, {
        'key': 'k1',
        'name': 'may.pdf',
        'contentType': 'application/pdf',
        'fileSize': 3,
        'missingEvidenceId': 'gap-1',
      });
      // Once filled, the banner goes and the file says which ask it answered.
      expect(find.byKey(const ValueKey('evidence-gap-banner')), findsNothing);
      expect(find.text('Added for: Bank statement'), findsWidgets);
    },
  );

  testWidgets('KR has no Gmail button on the banner', (tester) async {
    final repo = DocumentsRepository(
      apiOrigin: origin,
      clientWebOrigin: () => origin,
      request: (method, path, {body}) async {
        if (path.endsWith('/missing-evidence')) return missing();
        if (path.endsWith('/folders')) return {'folders': []};
        if (method == 'GET' && path == '/client/cases/c1') {
          return {'documents': []};
        }
        return [];
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CaseDocuments(
          caseId: 'c1',
          repository: repo,
          tenant: 'KR',
          inCaseWorkspace: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('evidence-gap-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('evidence-gap-gmail')), findsNothing);
  });
}
