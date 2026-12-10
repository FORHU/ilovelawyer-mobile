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
  unreadableFileNotices();
}

/// FORHU/ilovelawyer-client#316: name the uploaded files the lawyer will not
/// receive, in a toast that stays until dismissed, without blocking Send.
void unreadableFileNotices() {
  const en = Locale('en'), ko = Locale('ko');
  const copy = {
    'lead': {
      'en':
          'Some of your uploaded documents cannot be read and will not be sent to the lawyer. Please upload a supported file format or replace the affected documents if you want the lawyer to review them.',
      'ko':
          '업로드한 일부 서류를 읽을 수 없어 변호사에게 전송되지 않습니다. 변호사가 검토하기를 원하시면 지원되는 파일 형식으로 올리거나 해당 서류를 교체해 주세요.',
    },
    'pendingLead': {
      'en':
          'Some of your selected documents are still being read and may not be sent to the lawyer.',
      'ko': '선택한 일부 서류를 아직 읽는 중이어서 변호사에게 전송되지 않을 수 있습니다.',
    },
    'CORRUPTED': {'en': 'damaged', 'ko': '손상됨'},
    'UNSUPPORTED': {'en': 'unsupported file type', 'ko': '지원되지 않는 파일 형식'},
    'PROCESSING_FAILED': {
      'en':
          "We couldn't process this file. Try again or upload it again from Documents.",
      'ko': '이 파일을 처리하지 못했습니다. 서류 탭에서 다시 시도하거나 파일을 다시 올려 주세요.',
    },
    'PENDING': {
      'en': 'still being read, may not be sent',
      'ko': '아직 읽는 중, 전송되지 않을 수 있음',
    },
    'send': {'en': 'Send request', 'ko': '상담 요청 보내기'},
    'open': {'en': 'Open Documents', 'ko': '서류 보기'},
  };

  Map<String, dynamic> file(String id, String name, String reason) => {
    'id': id,
    'name': name,
    'reason': reason,
  };

  Future<List<Map>> open(
    WidgetTester t, {
    required String tenant,
    required Locale locale,
    List<Map<String, dynamic>>? excluded,
    bool phFails = false,
    List<String>? calls,
  }) async {
    t.view.physicalSize = const Size(560, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final posts = <Map>[];
    Future<dynamic> api(String m, String path, {Object? body}) async {
      calls?.add('$m $path');
      if (path == '/client/cases') {
        return <Map<String, dynamic>>[
          {'id': 'c', 'title': 'Deposit'},
        ];
      }
      if (path == '/client/cases/c/consultation-preview') {
        expect(tenant, isNot('PH'));
        return <String, dynamic>{
          'summary': 'Summary',
          'requestSummary': 'Brief',
          'caseAreas': ['Housing'],
          'summaryVersion': 'v1',
          // FAILED files never come back as documents; PENDING ones do.
          'documents': [
            <String, dynamic>{'id': 'a', 'name': 'Deposit.pdf'},
            <String, dynamic>{'id': 'b', 'name': 'Lease.txt'},
          ],
          'excludedDocuments': ?excluded,
        };
      }
      if (path == '/client/cases/c/excluded-documents') {
        expect(tenant, 'PH');
        if (phFails) throw const ApiException(500, 'down');
        return <String, dynamic>{'excludedDocuments': ?excluded};
      }
      if (path.contains('/eligibility?')) return {'eligible': true};
      if (path.contains('/consent?')) {
        return <String, dynamic>{
          'version': 'v4',
          'workflow': tenant == 'KR' ? 'KR_DIRECT' : 'DIRECT',
          'consentText': 'Current wording',
          'sharingVersion': 'sharing1',
          'permissions': <Map<String, dynamic>>[
            {'purpose': 'PARTIES', 'text': 'Party names'},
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
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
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
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    return posts;
  }

  final notice = find.byKey(const Key('unreadable-files-notice'));
  Finder inNotice(String text) =>
      find.descendant(of: notice, matching: find.text(text));
  Future<void> toggle(WidgetTester t, Key key) async {
    // Flip the control directly: the notice may cover the end of the form.
    final tile = t.widget<CheckboxListTile>(find.byKey(key));
    tile.onChanged!(!(tile.value ?? false));
    await t.pumpAndSettle();
  }

  Future<void> agree(WidgetTester t, String tenant) => toggle(
    t,
    ValueKey(tenant == 'KR' ? 'permission-PARTIES' : 'permission-consent'),
  );

  for (final locale in [en, ko]) {
    final l = locale.languageCode;
    String c(String key) => copy[key]![l]!;

    for (final tenant in ['UK', 'KR']) {
      testWidgets(
        '$tenant/$l: notice names unreadable files, keeps Send enabled, and omits them from sharedDocumentIds',
        (t) async {
          final posts = await open(
            t,
            tenant: tenant,
            locale: locale,
            excluded: [
              file('b', 'Lease.txt', 'PENDING'),
              file('x1', 'Scan.pdf', 'CORRUPTED'),
              file('x2', 'Voice.webm', 'UNSUPPORTED'),
              file('x3', 'Photo.heic', 'PROCESSING_FAILED'),
              file('x4', 'Old.pdf', 'CORRUPTED'),
            ],
          );
          expect(notice, findsOneWidget);
          expect(inNotice(c('lead')), findsOneWidget);
          expect(inNotice('• Scan.pdf — ${c('CORRUPTED')}'), findsOneWidget);
          expect(
            inNotice('• Voice.webm — ${c('UNSUPPORTED')}'),
            findsOneWidget,
          );
          expect(
            inNotice('• Photo.heic — ${c('PROCESSING_FAILED')}'),
            findsOneWidget,
          );
          // Every file is named: there is no "+N more" cap.
          expect(inNotice('• Old.pdf — ${c('CORRUPTED')}'), findsOneWidget);
          expect(find.textContaining('+1'), findsNothing);
          expect(inNotice(c('open')), findsOneWidget);
          // The PENDING file is not selected, so it is not listed.
          expect(find.textContaining('Lease.txt —'), findsNothing);

          // Selecting the PENDING file adds it and the toast is shown again.
          await toggle(t, const ValueKey('share-file-b'));
          expect(notice, findsOneWidget);
          expect(inNotice('• Lease.txt — ${c('PENDING')}'), findsOneWidget);
          expect(inNotice('• Old.pdf — ${c('CORRUPTED')}'), findsOneWidget);
          // Deselecting removes it.
          await toggle(t, const ValueKey('share-file-b'));
          expect(find.textContaining('Lease.txt —'), findsNothing);
          expect(inNotice('• Old.pdf — ${c('CORRUPTED')}'), findsOneWidget);

          // It does not close on a timer.
          await t.pump(const Duration(minutes: 5));
          await t.pumpAndSettle();
          expect(notice, findsOneWidget);

          await toggle(t, const Key('select-all-files'));
          await agree(t, tenant);
          final send = find.widgetWithText(FilledButton, c('send'));
          expect(t.widget<FilledButton>(send).onPressed, isNotNull);
          t.widget<FilledButton>(send).onPressed!();
          await t.pumpAndSettle();
          expect(posts.single['sharedDocumentIds']..sort(), ['a', 'b']);
          // Once sent, the notice for the form is gone.
          expect(notice, findsNothing);
        },
      );
    }

    testWidgets(
      'UK/$l: a long list scrolls inside a bounded notice and keeps its actions',
      (t) async {
        await open(
          t,
          tenant: 'UK',
          locale: locale,
          excluded: [
            for (var i = 1; i <= 12; i++)
              file('x$i', 'File$i.pdf', 'PROCESSING_FAILED'),
          ],
        );
        final list = find.byKey(const Key('unreadable-files-list'));
        expect(
          find.descendant(of: list, matching: find.byType(Scrollable)),
          findsOneWidget,
        );
        final box = t.getRect(list);
        expect(box.height, lessThanOrEqualTo(200));
        final position = t
            .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)),
            )
            .position;
        expect(position.maxScrollExtent, greaterThan(0));
        final last = '• File12.pdf — ${c('PROCESSING_FAILED')}';
        bool visible(String text) {
          final f = inNotice(text);
          if (f.evaluate().isEmpty) return false;
          final r = t.getRect(f);
          return r.top >= box.top - 0.5 && r.bottom <= box.bottom + 0.5;
        }

        expect(visible('• File1.pdf — ${c('PROCESSING_FAILED')}'), isTrue);
        expect(visible(last), isFalse);
        await t.drag(list, const Offset(0, -2000));
        await t.pumpAndSettle();
        expect(visible(last), isTrue);
        expect(inNotice(c('open')), findsOneWidget);
        expect(
          find.descendant(of: notice, matching: find.byType(IconButton)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'UK/$l: a selected PENDING file alone uses the still-being-read lead, and dismissal sticks',
      (t) async {
        await open(
          t,
          tenant: 'UK',
          locale: locale,
          excluded: [file('b', 'Lease.txt', 'PENDING')],
        );
        expect(notice, findsNothing);
        await toggle(t, const ValueKey('share-file-b'));
        expect(inNotice(c('pendingLead')), findsOneWidget);
        expect(inNotice('• Lease.txt — ${c('PENDING')}'), findsOneWidget);
        expect(find.text(c('lead')), findsNothing);
        await t.tap(
          find.descendant(of: notice, matching: find.byType(IconButton)),
        );
        await t.pumpAndSettle();
        expect(notice, findsNothing);
        // Unrelated changes do not bring a dismissed notice back.
        await toggle(t, const Key('share-conversation'));
        expect(notice, findsNothing);
        // A change to the affected files does.
        await toggle(t, const ValueKey('share-file-b'));
        await toggle(t, const ValueKey('share-file-b'));
        expect(inNotice('• Lease.txt — ${c('PENDING')}'), findsOneWidget);
      },
    );

    testWidgets(
      'UK/$l: no notice when the API has no excludedDocuments field',
      (t) async {
        final posts = await open(t, tenant: 'UK', locale: locale);
        expect(notice, findsNothing);
        await toggle(t, const Key('select-all-files'));
        await agree(t, 'UK');
        await t.tap(find.widgetWithText(FilledButton, c('send')));
        await t.pumpAndSettle();
        expect(posts.single['sharedDocumentIds']..sort(), ['a', 'b']);
      },
    );

    testWidgets('PH/$l: the notice comes from excluded-documents', (t) async {
      final calls = <String>[];
      final posts = await open(
        t,
        tenant: 'PH',
        locale: locale,
        calls: calls,
        excluded: [
          file('p', 'Receipt.jpg', 'PENDING'),
          file('x', 'Scan.pdf', 'CORRUPTED'),
        ],
      );
      expect(calls, contains('GET /client/cases/c/excluded-documents'));
      expect(
        calls.where((call) => call.contains('consultation-preview')),
        isEmpty,
      );
      expect(inNotice(c('lead')), findsOneWidget);
      // PH sends every file, so files still being read are always listed.
      expect(inNotice('• Receipt.jpg — ${c('PENDING')}'), findsOneWidget);
      expect(inNotice('• Scan.pdf — ${c('CORRUPTED')}'), findsOneWidget);
      await agree(t, 'PH');
      final send = find.widgetWithText(FilledButton, c('send'));
      expect(t.widget<FilledButton>(send).onPressed, isNotNull);
      t.widget<FilledButton>(send).onPressed!();
      await t.pumpAndSettle();
      expect(posts, hasLength(1));
    });

    testWidgets(
      'PH/$l: a failed excluded-documents call does not block the request',
      (t) async {
        final posts = await open(
          t,
          tenant: 'PH',
          locale: locale,
          phFails: true,
          excluded: [file('x', 'Scan.pdf', 'CORRUPTED')],
        );
        expect(notice, findsNothing);
        await agree(t, 'PH');
        await t.tap(find.widgetWithText(FilledButton, c('send')));
        await t.pumpAndSettle();
        expect(posts, hasLength(1));
      },
    );
  }
}
