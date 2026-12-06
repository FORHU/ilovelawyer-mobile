import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/core/network/api_client.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('the native microphone records WAV for the in-app story editor', (
    tester,
  ) async {
    var receivedAudio = false;
    final repo = CaseRepository((method, path, {body}) async {
      if (path == '/client/case-areas') return [];
      if (path == '/client/dictations') {
        final wav = (body as DictationUpload).wav;
        expect(wav.length, greaterThan(44));
        expect(String.fromCharCodes(wav.take(4)), 'RIFF');
        expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
        receivedAudio = true;
        return {'id': 'device-clip'};
      }
      if (path == '/client/dictations/device-clip') {
        return {
          'status': 'COMPLETED',
          'text': 'Synthetic provider response for device QA.',
        };
      }
      fail('Unexpected request $method $path');
    });
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreateCase(
          tenant: 'KR',
          repo: repo,
          initialDraft: const IntakeDraft(),
          openClient: (_) async => fail('Intake opened the website'),
          onCreated: (_, _) => fail('Submitted without user action'),
        ),
      ),
    );
    Future<Finder> visible(String key) async {
      final found = find.byKey(Key(key));
      final end = DateTime.now().add(const Duration(seconds: 45));
      while (found.evaluate().isEmpty && DateTime.now().isBefore(end)) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(found, findsOneWidget);
      return found;
    }

    await tester.tap(await visible('voice-start'));
    final stop = await visible('voice-stop');
    expect(find.text('Download speech language'), findsNothing);
    expect(receivedAudio, isFalse);
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(stop);
    final editor = await visible('voice-text');
    expect(receivedAudio, isTrue);
    await tester.enterText(editor, 'Reviewed story from the device.');
    await tester.tap(await visible('voice-continue'));
    final title = await visible('case-title');
    expect(
      tester.widget<TextField>(title).controller!.text,
      'Reviewed story from the device.',
    );
  });
}
