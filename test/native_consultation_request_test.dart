import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';

void main() {
  for (final tenant in ['UK', 'KR']) {
    testWidgets(
      '$tenant consultation requests require separate current choices before submission',
      (t) async {
        final posts = <Map>[];
        Future<dynamic> api(String m, String path, {Object? body}) async {
          if (path == '/client/cases') {
            return <Map<String, dynamic>>[
              {'id': 'c', 'title': 'Deposit'},
            ];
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
            home: ConsultationRequestPage(
              request: api,
              tenant: tenant,
              caseId: 'c',
              lawyer: {'id': 'l', 'name': 'Kim'},
            ),
          ),
        );
        await t.pumpAndSettle();
        final send = find.widgetWithText(FilledButton, 'Send request');
        expect(t.widget<FilledButton>(send).onPressed, isNull);
        final checks = find.byType(CheckboxListTile);
        for (var i = 0; i < (tenant == 'KR' ? 2 : 1); i++) {
          await t.ensureVisible(checks.at(i));
          await t.tap(checks.at(i));
          await t.pumpAndSettle();
        }
        await t.ensureVisible(send);
        await t.tap(send);
        await t.pumpAndSettle();
        expect(posts.single['lawyerId'], 'l');
        expect(posts.single['consentVersion'], 'v4');
        if (tenant == 'KR') {
          expect(posts.single['sharing'], {
            'version': 'sharing1',
            'purposes': ['PARTIES', 'AREA'],
            'names': [],
          });
        } else {
          expect(posts.single.containsKey('sharing'), isFalse);
        }
        expect(find.text('Withdraw request'), findsOneWidget);
      },
    );
  }
}
