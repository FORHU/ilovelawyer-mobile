import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  for (final tenant in ['UK', 'KR']) {
    testWidgets(
      '$tenant consultation requests require separate current choices before submission',
      (t) async {
        t.view.physicalSize = const Size(560, 1800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final posts = <Map>[];
        var version = 1;
        Future<dynamic> api(String m, String path, {Object? body}) async {
          if (path == '/client/cases') {
            return <Map<String, dynamic>>[
              {'id': 'c', 'title': 'Deposit'},
            ];
          }
          if (path == '/client/cases/c/consultation-preview') {
            return <String, dynamic>{
              'summary': 'Summary $version',
              'requestSummary': tenant == 'KR'
                  ? 'KR initial brief'
                  : 'Summary $version',
              'caseAreas': ['Housing'],
              'summaryVersion': 'v$version',
              'documents': [
                <String, dynamic>{'id': 'a', 'name': 'Deposit.pdf'},
                <String, dynamic>{'id': 'b', 'name': 'Lease.txt'},
              ],
            };
          }
          if (path == '/client/cases/c/documents/b/url') {
            return {'url': '/files/test-lease'};
          }
          if (path.contains('/eligibility?')) return {'eligible': true};
          if (path.contains('/consent?')) {
            expect(path, contains('selective=true'));
            return <String, dynamic>{
              'version': 'v4',
              'workflow': tenant == 'KR' ? 'KR_DIRECT' : 'DIRECT',
              'consentText': 'Current wording',
              'sharingVersion': 'sharing1',
              'permissions': <Map<String, dynamic>>[
                {'purpose': 'PARTIES', 'text': 'Party names'},
                {'purpose': 'AREA', 'text': 'Case area'},
              ],
            };
          }
          if (path == '/client/lawyers/l') {
            return <String, dynamic>{
              'id': 'l',
              'name': 'Kim',
              'registrationNumber': 'REG',
            };
          }
          if (path == '/client/lawyer-requests' && m == 'POST') {
            posts.add(body as Map);
            if (tenant == 'UK' && version == 1) {
              version = 2;
              throw const ApiException(409, 'changed', code: 'SUMMARY_CHANGED');
            }
            return {'id': 'r'};
          }
          if (path == '/client/lawyer-requests/r') {
            return <String, dynamic>{
              'id': 'r',
              'status': 'REQUESTED',
              'requestedLawyer': {'id': 'l', 'name': 'Kim'},
            };
          }
          fail('$m $path');
        }

        await t.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: ConsultationRequestPage(
              request: api,
              tenant: tenant,
              caseId: 'c',
              lawyer: {'id': 'l', 'name': 'Kim'},
              documents: DocumentsRepository(
                request: api,
                apiOrigin: Uri.parse('https://api.example.test'),
                clientWebOrigin: () => Uri.parse('https://client.example.test'),
                storageClient: () => MockClient((request) async {
                  expect(request.url.path, '/files/test-lease');
                  return http.Response('Private lease contents', 200);
                }),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final send = find.widgetWithText(FilledButton, 'Send request');
        expect(find.text('Summary 1'), findsOneWidget);
        if (tenant == 'KR') {
          expect(find.text('KR initial brief'), findsOneWidget);
          expect(find.text('Housing'), findsOneWidget);
          expect(
            find.text('Case summary · Available after approval'),
            findsOneWidget,
          );
        }
        expect(t.widget<FilledButton>(send).onPressed, isNull);
        Future<void> tap(Finder control) async {
          await t.ensureVisible(control);
          await t.tap(control);
          await t.pumpAndSettle();
        }

        final conversation = find.byKey(const Key('share-conversation'));
        expect(t.widget<CheckboxListTile>(conversation).value, isFalse);
        final file = find.byKey(const ValueKey('share-file-a'));
        expect(t.widget<CheckboxListTile>(file).value, isFalse);
        final second = find.byKey(const ValueKey('share-file-b'));
        final selectAll = find.byKey(const Key('select-all-files'));
        await tap(selectAll);
        expect(t.widget<CheckboxListTile>(file).value, isTrue);
        expect(t.widget<CheckboxListTile>(second).value, isTrue);
        expect(t.widget<CheckboxListTile>(conversation).value, isFalse);
        await tap(selectAll);
        expect(t.widget<CheckboxListTile>(file).value, isFalse);
        expect(t.widget<CheckboxListTile>(second).value, isFalse);
        await tap(file);
        expect(t.widget<CheckboxListTile>(selectAll).value, isNull);
        await tap(find.byKey(const ValueKey('preview-file-b')));
        expect(find.text('Private lease contents'), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
        expect(t.widget<CheckboxListTile>(file).value, isTrue);
        expect(t.widget<CheckboxListTile>(second).value, isFalse);
        expect(t.widget<CheckboxListTile>(conversation).value, isFalse);
        await tap(file);
        final noteDisclosure = find.text(
          'Your chosen lawyer will receive this note after approval.',
        );
        expect(noteDisclosure, tenant == 'UK' ? findsOneWidget : findsNothing);
        if (tenant == 'UK') {
          await t.enterText(
            find.widgetWithText(TextField, 'Note for your lawyer (optional)'),
            '  Please call tomorrow.  ',
          );
          await tap(file);
          await tap(conversation);
          await t.enterText(
            find.widgetWithText(
              TextField,
              'Names for the conflict check (optional, one per line)',
            ),
            'Opposing Person',
          );
        }
        Future<void> agree() async {
          for (final key
              in (tenant == 'KR' ? ['PARTIES', 'AREA'] : ['consent'])) {
            await tap(find.byKey(ValueKey('permission-$key')));
          }
        }

        await agree();
        await tap(send);
        if (tenant == 'UK') {
          expect(find.text('Summary 2'), findsOneWidget);
          expect(t.widget<FilledButton>(send).onPressed, isNull);
          expect(posts.length, 1);
          await agree();
          await tap(send);
          expect(posts.length, 2);
          expect(posts.last['summaryVersion'], 'v2');
          expect(posts.last['sharedDocumentIds'], ['a']);
          expect(posts.last['conflictNames'], ['Opposing Person']);
          expect(posts.last['shareConversation'], isTrue);
        } else {
          expect(posts.single['sharedDocumentIds'], isEmpty);
          expect(posts.single['shareConversation'], isFalse);
        }
        expect(
          posts.last['note'],
          tenant == 'UK' ? 'Please call tomorrow.' : '',
        );
        expect(posts.last['lawyerId'], 'l');
        expect(posts.last['consentVersion'], 'v4');
        if (tenant == 'KR') {
          expect(posts.single['sharing'], {
            'version': 'sharing1',
            'purposes': ['PARTIES', 'AREA'],
            'names': [],
          });
        } else {
          expect(posts.last.containsKey('sharing'), isFalse);
        }
        expect(find.text('Withdraw request'), findsOneWidget);
      },
    );
  }
}
