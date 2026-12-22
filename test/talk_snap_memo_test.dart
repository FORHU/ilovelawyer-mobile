import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/design_system/theme.dart';
import 'package:ilovelawyer_mobile/features/cases/voice_recorder.dart';
import 'package:ilovelawyer_mobile/features/documents/proof_memo.dart';

class _Recorder implements VoiceRecorder {
  @override
  Stream<double> get inputLevels => const Stream.empty();
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start() async {}
  @override
  Future<Uint8List> stop() async => Uint8List.fromList([82, 73, 70, 70]);
  @override
  Future<void> dispose() async {}
}

// Phase 7b of the Talk & Snap redesign: the voice memo (design screen 32).
void main() {
  for (final brightness in Brightness.values) {
    testWidgets('the memo starts and stops from a big mic that turns red while '
        'it listens (${brightness.name})', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: brandTheme(brightness: brightness),
          home: Scaffold(body: ProofMemo(createRecorder: _Recorder.new)),
        ),
      );
      expect(find.text('Record a voice memo'), findsOneWidget);
      final mic = find.byKey(const Key('memo-mic'));
      final b = Brand.of(t.element(mic));
      expect(t.widget<Material>(mic).color, b.accent);
      expect(t.getSize(mic), const Size(88, 88));
      await t.tap(mic);
      await t.pump();
      expect(t.widget<Material>(mic).color, b.danger);
      expect(find.text('● Listening · 0:00'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(find.text('● Listening · 0:02'), findsOneWidget);
      await t.tap(mic);
      await t.pump();
      expect(find.text('Recording ready · 0:02'), findsOneWidget);
      expect(find.text('Place in evidence space'), findsOneWidget);
    });
  }
}
