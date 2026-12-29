import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:ilovelawyer_mobile/features/documents/proof_memo.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_recorder.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/documents/add_proof_sheet.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';

class _MemoRecorder implements VoiceRecorder {
  bool recording = false;
  @override
  Stream<double> get inputLevels => const Stream.empty();
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start() async {
    recording = true;
  }

  @override
  Future<Uint8List> stop() async {
    recording = false;
    return Uint8List.fromList([82, 73, 70, 70]);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets(
    'voice evidence is returned as an original only after placing it',
    (tester) async {
      final recorder = _MemoRecorder();
      XFile? chosen;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await showDialog<XFile>(
                  context: context,
                  builder: (_) => ProofMemo(createRecorder: () => recorder),
                );
              },
              child: const Text('Open memo'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open memo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start recording'));
      await tester.pumpAndSettle();
      expect(recorder.recording, isTrue);
      await tester.tap(find.text('Stop recording'));
      await tester.pumpAndSettle();
      expect(chosen, isNull);
      await tester.tap(find.text('Place in evidence space'));
      await tester.pumpAndSettle();
      expect(chosen!.name, endsWith('.wav'));
      expect(chosen!.mimeType, 'audio/wav');
      expect(await chosen!.readAsBytes(), [82, 73, 70, 70]);
    },
  );
  testWidgets(
    'interrupted camera offers a retake only to its original account, case and proof prompt',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'proofCamera:["UK","owner","case","prompt"]': true,
      });
      String user = 'other';
      final repo = DocumentsRepository(
        currentUserId: () => user,
        apiOrigin: Uri.parse('http://localhost'),
        clientWebOrigin: () => Uri.parse('http://localhost'),
        request: (method, path, {body}) async {
          expect(method, 'GET');
          return <Map<String, dynamic>>[];
        },
      );
      Future<void> open(String tenant, String caseId, String? prompt) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AddProofSheet(
                key: UniqueKey(),
                documents: repo,
                caseId: caseId,
                tenant: tenant,
                suggestionId: prompt,
                onSaved: () => fail('Unexpected upload'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final hint = find.textContaining('Tap Camera to retake');
      await open('UK', 'case', 'prompt');
      expect(hint, findsNothing);
      user = 'owner';
      await open('UK', 'other', 'prompt');
      expect(hint, findsNothing);
      await open('UK', 'case', null);
      expect(hint, findsNothing);
      await open('KR', 'case', 'prompt');
      expect(hint, findsNothing);
      await open('UK', 'case', 'prompt');
      expect(hint, findsOneWidget);
    },
  );
  testWidgets(
    'saving a note and retrying a failed confirmation keeps the same proof draft',
    (tester) async {
      const base = '/client/cases/c/evidence/drafts';
      var confirmations = 0;
      var notes = 0;
      var saved = false;
      final repo = DocumentsRepository(
        apiOrigin: Uri.parse('http://localhost'),
        clientWebOrigin: () => Uri.parse('http://localhost'),
        request: (method, path, {body}) async {
          if (method == 'GET' && path == base) {
            return [
              {'id': 'd', 'name': 'Lease.pdf', 'note': null},
            ];
          }
          if (method == 'PATCH' && path == '$base/d/note') {
            expect(body, {'note': 'Signed copy'});
            notes++;
            return null;
          }
          expect([method, path], ['POST', '$base/d/confirm']);
          expect(body, {'eventDate': null});
          confirmations++;
          if (confirmations == 1) throw StateError('interrupted response');
          return {'id': 'original'};
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddProofSheet(
              documents: repo,
              caseId: 'c',
              tenant: 'UK',
              onSaved: () => saved = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Signed copy');
      await tester.tap(find.text('Save to case'));
      await tester.pumpAndSettle();
      expect(saved, false);
      await tester.tap(find.text('Save to case'));
      await tester.pumpAndSettle();
      expect([notes, confirmations, saved], [1, 2, true]);
      expect(find.text('Lease.pdf'), findsNothing);
    },
  );

  for (final select in [true, false]) {
    testWidgets('late proof date is optional on save (selected: $select)', (
      tester,
    ) async {
      // A phone-tall screen: the source rows push the staged file down the sheet.
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var reads = 0;
      Object? confirmed;
      final repo = DocumentsRepository(
        apiOrigin: Uri.parse('http://localhost'),
        clientWebOrigin: () => Uri.parse('http://localhost'),
        request: (method, path, {body}) async {
          if (method == 'GET') {
            reads++;
            return [
              <String, dynamic>{
                'id': 'd',
                'name': 'Receipt.pdf',
                'dateSuggestion': reads == 1
                    ? null
                    : {'date': '2026-04-07', 'purpose': 'Deposit paid'},
              },
            ];
          }
          expect(path, '/client/cases/c/evidence/drafts/d/confirm');
          confirmed = body;
          return {};
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AddProofSheet(
              documents: repo,
              caseId: 'c',
              tenant: 'UK',
              onSaved: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final choice = find.byKey(const ValueKey('proof-date-d'));
      expect(choice, findsNothing);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(choice).value, isFalse);
      if (select) {
        // The source rows push the staged file down the sheet.
        await tester.ensureVisible(choice);
        await tester.tap(choice);
        await tester.pump();
      }
      await tester.ensureVisible(find.text('Save to case'));
      await tester.tap(find.text('Save to case'));
      await tester.pumpAndSettle();
      expect(
        confirmed,
        select
            ? {
                'events': [
                  {'date': '2026-04-07', 'purpose': 'Deposit paid'},
                ],
                'eventDate': '2026-04-07',
                'eventPurpose': 'Deposit paid',
              }
            : {'eventDate': null},
      );
      expect(find.text('Receipt.pdf'), findsNothing);
    });
  }
}
