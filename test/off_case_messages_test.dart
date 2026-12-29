import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/case_interview.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/off_case_messages.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  group('withOffCase', () {
    test('puts kept-off messages back in order, marked', () {
      final merged = withOffCase(
        [
          {
            'id': 'm1',
            'role': 'user',
            'text': 'Deposit',
            'createdAt': '2026-12-28T10:00:00Z',
          },
          {
            'id': 'a1',
            'role': 'ai',
            'text': 'Noted',
            'createdAt': '2026-12-28T10:00:05Z',
          },
        ],
        [
          {
            'id': 'm2',
            'role': 'user',
            'text': 'What is a tort?',
            'offCaseReason': 'general',
            'createdAt': '2026-12-28T10:01:00Z',
          },
          {
            'id': 'a2',
            'role': 'assistant',
            'text': 'A civil wrong.',
            'replyToId': 'm2',
            'offCaseReason': 'general',
            'createdAt': '2026-12-28T10:01:05Z',
          },
        ],
      );
      expect([for (final m in merged) m['id']], ['m1', 'a1', 'm2', 'a2']);
      expect(merged[2]['offCase'], isTrue);
      expect(merged[2]['offCaseReason'], 'general');
      expect(merged[3]['role'], 'ai');
      expect(merged[3].containsKey('offCaseReason'), isFalse);
    });

    test('marks a partly added message on the case with what was left out', () {
      final merged = withOffCase(
        [
          {
            'id': 'm1',
            'role': 'user',
            'text': 'My landlord kept it. Also my phone number is…',
            'createdAt': '2026-12-28T10:00:00Z',
          },
        ],
        [
          {
            'id': 'a1',
            'role': 'assistant',
            'text': 'Thanks.',
            'replyToId': 'm1',
            'offCaseReason': 'partial',
            'leftOut': 'my phone number',
            'createdAt': '2026-12-28T10:00:05Z',
          },
        ],
      );
      expect(merged.first['offCaseReason'], 'partial');
      expect(merged.first['leftOut'], 'my phone number');
      expect(merged.first['offCase'], isNull);
    });

    test('a recorded note is never an answer', () {
      expect(isRecordedNote({'role': 'ai', 'replyUnavailable': true}), isTrue);
      expect(isRecordedNote({'role': 'ai'}), isFalse);
      expect(
        isRecordedNote({'role': 'user', 'replyUnavailable': true}),
        isFalse,
      );
    });
  });

  testWidgets('says why a message is off the case and adds it on tap', (
    tester,
  ) async {
    final calls = <String>[];
    var added = false;
    final repo = CaseRepository((method, path, {body}) async {
      calls.add('$method $path');
      if (method == 'POST' && path.endsWith('/add')) {
        added = true;
        return {'messageId': 'm2'};
      }
      if (method != 'GET') return {};
      if (path.endsWith('/messages?account=true')) {
        return {
          'replying': false,
          'messages': [
            {
              'id': 'm1',
              'role': 'user',
              'text': 'Deposit kept',
              'replyStatus': 'DONE',
              'createdAt': '2026-12-28T10:00:00Z',
            },
            {
              'id': 'n1',
              'role': 'ai',
              'text': 'Your message was recorded.',
              'replyUnavailable': true,
              'createdAt': '2026-12-28T10:00:05Z',
            },
            if (added)
              {
                'id': 'm2',
                'role': 'user',
                'text': 'What is a tort?',
                'replyStatus': 'DONE',
                'createdAt': '2026-12-28T10:01:00Z',
              },
          ],
          'accountMessages': [
            if (!added)
              {
                'id': 'm2',
                'role': 'user',
                'text': 'What is a tort?',
                'offCaseReason': 'general',
                'createdAt': '2026-12-28T10:01:00Z',
              },
          ],
        };
      }
      return null;
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: brandTheme(brightness: Brightness.dark),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CaseInterview(
            id: 'c1',
            repo: repo,
            tenant: 'UK',
            placeKnown: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('recorded-note-n1')), findsOneWidget);
    expect(
      find.text('Not added to your case. It looked like a general question.'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('add-to-case-m2')));
    await tester.pumpAndSettle();
    expect(calls, contains('POST /client/cases/c1/messages/m2/add'));
    expect(find.byKey(const ValueKey('add-to-case-m2')), findsNothing);
  });
}
