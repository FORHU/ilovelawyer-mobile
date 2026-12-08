import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/lawyers/consultation_request.dart';
import 'package:ilovelawyer_mobile/features/lawyers/evidence.dart';
import 'package:ilovelawyer_mobile/features/session/session_controller.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const origin = String.fromEnvironment('MOBILE_API_ORIGIN');
  const clientOrigin = String.fromEnvironment(
    'CONSENT_QA_CLIENT_ORIGIN',
    defaultValue: origin,
  );
  const email = String.fromEnvironment('CONSENT_QA_EMAIL');
  const password = String.fromEnvironment('CONSENT_QA_PASSWORD');
  const caseId = String.fromEnvironment('CONSENT_QA_CASE_ID');
  const lawyerId = String.fromEnvironment('CONSENT_QA_LAWYER_ID');
  const documentId = String.fromEnvironment('CONSENT_QA_DOCUMENT_ID');

  testWidgets(
    'loopback KR client sends only the reviewed scoped selection',
    (t) async {
      for (final value in [origin, clientOrigin]) {
        final uri = Uri.parse(value);
        expect(uri.scheme, 'http');
        expect(uri.host, anyOf('127.0.0.1', '10.0.2.2'));
        expect(uri.hasPort, isTrue);
      }
      expect(
        [
          email,
          password,
          caseId,
          lawyerId,
          documentId,
        ].every((v) => v.isNotEmpty),
        isTrue,
        reason: 'Use a disposable synthetic fixture define file.',
      );
      final session = SessionController.production();
      final evidence = EvidenceRepository(session);
      addTearDown(() {
        evidence.dispose();
        session.dispose();
      });
      await session.signIn(
        tenant: 'KR',
        email: email,
        password: password,
        remember: false,
      );
      final lawyer =
          await session.request('GET', '/client/lawyers/$lawyerId')
              as Map<String, dynamic>;
      final docs = DocumentsRepository(
        request: session.request,
        apiOrigin: session.apiOrigin,
        clientWebOrigin: () => Uri.parse(clientOrigin),
      );
      final preview = await session.request(
        'GET',
        '/client/cases/${Uri.encodeComponent(caseId)}/consultation-preview',
      );
      final ids = (preview['documents'] as List)
          .map((doc) => doc['id'] as String)
          .toList();
      expect(ids, contains(documentId));
      const requestPath = '/client/lawyer-requests/';
      Map<String, dynamic>? savedDetail;
      await t.pumpWidget(
        EvidenceScope(
          repository: evidence,
          child: MaterialApp(
            locale: const Locale('ko'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ConsultationRequestPage(
              request: (method, path, {body}) async {
                final response = await session.request(
                  method,
                  path,
                  body: body,
                );
                final uri = Uri.parse(path);
                if (method == 'GET' &&
                    uri.path.startsWith(requestPath) &&
                    uri.pathSegments.length == 3 &&
                    response is Map<String, dynamic> &&
                    response.containsKey('approvalConsentState')) {
                  savedDetail = response;
                }
                return response;
              },
              tenant: 'KR',
              caseId: caseId,
              lawyer: lawyer,
              documents: docs,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      Future<void> tap(String key) async {
        final item = find.byKey(ValueKey(key));
        if (item.evaluate().isEmpty) {
          final scrollable = find.byType(Scrollable).first;
          t.state<ScrollableState>(scrollable).position.jumpTo(0);
          await t.pump();
          await t.scrollUntilVisible(item, 220, scrollable: scrollable);
        }
        await t.ensureVisible(item);
        await t.tap(item);
        await t.pumpAndSettle();
      }

      await tap('preview-file-$documentId');
      final original = find.text('ALPHA-A1-1111');
      expect(original, findsOneWidget);
      Navigator.of(t.element(original)).pop();
      await t.pumpAndSettle();
      await tap('select-all-files');
      for (final id in ids.where((id) => id != documentId)) {
        await tap('share-file-$id');
      }
      await tap('share-conversation');
      for (final purpose in [
        'CASE_AREA',
        'CONFLICT_NAMES',
        'REQUEST_SENSITIVE',
        'approval-APPROVAL_CASE',
        'approval-APPROVAL_SENSITIVE',
      ]) {
        await tap('permission-$purpose');
      }
      await tap('submit-consultation');
      // The network request may still be pending after the last scheduled frame.
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (savedDetail == null && DateTime.now().isBefore(deadline)) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(
        savedDetail,
        isNotNull,
        reason: 'Send must load the saved request.',
      );
      final detail = savedDetail!;
      expect(detail['id'], isNotEmpty);
      expect(detail['requestedLawyer']['id'], lawyerId);
      expect(detail['approvalConsented'], true);
      expect(detail['approvalConsentState']['sharedDocumentIds'], [documentId]);
      expect(detail['approvalConsentState']['shareConversation'], true);
      await t.pumpWidget(const SizedBox());
      await t.pump();
    },
    skip: origin.isEmpty,
  );
}
