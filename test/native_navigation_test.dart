import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ilovelawyer_mobile/app/client_app.dart';
import 'package:ilovelawyer_mobile/features/session/account_flow_page.dart';
import 'package:ilovelawyer_mobile/features/settings/native_policy.dart';

void main() {
  testWidgets(
    'KR start opens actual native signup and policy, returns to the same draft',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(const ClientApp(connectAccount: false));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        if (f.hitTestable().evaluate().isEmpty) {
          await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
          await t.pumpAndSettle();
        }
        await t.tap(f);
        await t.pump();
        await t.pump(const Duration(milliseconds: 500));
      }

      await tap(find.byKey(const Key('web-search-submit')).first);
      await tap(find.byKey(const Key('web-register')));
      expect(
        t.widget<AccountFlowPage>(find.byType(AccountFlowPage)).tenant,
        'KR',
      );
      // From the Welcome, sign-up opens on the one-tap choices.
      expect(find.byType(TextFormField), findsNothing);
      await tap(find.text('이메일로 계속하기'));
      await t.enterText(find.byType(TextFormField).first, 'Test surname');
      await tap(find.text('이용약관 보기'));
      final policy = t.widget<NativePolicyPage>(find.byType(NativePolicyPage));
      expect(policy.path, '/terms');
      expect(policy.agree, true);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Test surname'), findsOneWidget);
    },
  );
}
