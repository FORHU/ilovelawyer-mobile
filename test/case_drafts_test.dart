import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ilovelawyer_mobile/features/cases/case_drafts.dart';
import 'package:ilovelawyer_mobile/features/cases/case_repository.dart';
import 'package:ilovelawyer_mobile/features/cases/create_case.dart';
import 'package:ilovelawyer_mobile/features/landing/intake_draft.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records what New case asks of the drafts, without touching the disk.
class FakeDrafts extends CaseDrafts {
  FakeDrafts([List<SavedCaseDraft> list = const []]) : rows = [...list];
  final List<SavedCaseDraft> rows;
  final saved = <(SavedCaseDraft, List<XFile>)>[];
  final madeIds = <String>[], deleted = <String>[];

  @override
  List<SavedCaseDraft> get all => rows;

  @override
  Future<void> save(SavedCaseDraft draft, List<XFile> picked) async {
    saved.add((draft, picked));
  }

  @override
  Future<void> made(String id) async => madeIds.add(id);

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
    rows.removeWhere((d) => d.id == id);
    notifyListeners();
  }
}

void main() {
  late Directory temp;
  late Directory picks;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('drafts');
    picks = await Directory.systemTemp.createTemp('picks');
  });
  tearDown(() async {
    for (final d in [temp, picks]) {
      if (await d.exists()) await d.delete(recursive: true);
    }
  });

  CaseDrafts store() => CaseDrafts(folder: () async => temp);
  // Joined as the drafts join them: a file's name is read from the last part of its path.
  final sep = Platform.pathSeparator;
  Directory root() => Directory('${temp.path}${sep}case_drafts');
  Future<XFile> pick(String name, String text) async {
    final f = File('${picks.path}$sep$name');
    await f.writeAsString(text);
    return XFile(f.path, name: name);
  }

  SavedCaseDraft draft(String id, {String title = 'Deposit not returned'}) =>
      SavedCaseDraft(
        id: id,
        updatedAt: DateTime(2026, 12, 18, 9, 30),
        mode: 'form',
        title: title,
        notes: 'Landlord kept the deposit.',
        areas: const ['HOUSING'],
        people: const [('Mr Lee', 'Opposing party')],
        region: 'England',
        budget: 'Not sure',
      );

  test(
    'a draft is saved with its files, comes back after a restart, and deletes',
    () async {
      final first = store();
      await first.sync('UK/1');
      final receipt = await pick('receipt.pdf', 'paid 900');
      await first.save(draft('d1'), [receipt]);

      // The picked file can go away: the draft keeps its own copy.
      await File(receipt.path).delete();

      final again = store();
      await again.sync('UK/1');
      final back = again.byId('d1')!;
      expect(back.title, 'Deposit not returned');
      expect(back.mode, 'form');
      expect(back.areas, ['HOUSING']);
      expect(back.people, [('Mr Lee', 'Opposing party')]);
      expect(back.region, 'England');
      expect(back.files.single.$2, 'receipt.pdf');
      expect(back.files.single.$1, startsWith('${root().path}${sep}d1$sep'));
      expect(await File(back.files.single.$1).readAsString(), 'paid 900');

      await again.delete('d1');
      expect(again.all, isEmpty);
      expect(await Directory('${root().path}${sep}d1').exists(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(CaseDrafts.storageKey), isNull);
    },
  );

  test('saving again keeps copied files once and drops removed ones', () async {
    final drafts = store();
    await drafts.sync('UK/1');
    final a = await pick('a.pdf', 'A'), b = await pick('b.pdf', 'B');
    await drafts.save(draft('d1'), [a, b]);
    final kept = drafts.byId('d1')!.pickedFiles;
    // New case passes back the copies it was given, minus the one taken out.
    await drafts.save(draft('d1'), [kept.first]);
    final files = await Directory(
      '${root().path}${sep}d1',
    ).list(recursive: true).where((e) => e is File).toList();
    expect(files, hasLength(1));
    expect(drafts.byId('d1')!.files.single.$2, 'a.pdf');
    // The name New case shows and uploads is the one picked.
    expect(drafts.byId('d1')!.pickedFiles.single.name, 'a.pdf');

    // A new file added beside the kept one gets a folder of its own.
    final c = await pick('a.pdf', 'C');
    await drafts.save(draft('d1'), [drafts.byId('d1')!.pickedFiles.single, c]);
    final both = drafts.byId('d1')!.pickedFiles;
    expect(both.map((f) => f.name), ['a.pdf', 'a.pdf']);
    expect(await File(both[0].path).readAsString(), 'A');
    expect(await File(both[1].path).readAsString(), 'C');
  });

  test('a draft with nothing in it is not kept', () async {
    final drafts = store();
    await drafts.sync('UK/1');
    await drafts.save(draft('d1'), []);
    expect(drafts.all, hasLength(1));
    await drafts.save(
      SavedCaseDraft(id: 'd1', updatedAt: DateTime.now(), mode: 'story'),
      [],
    );
    expect(drafts.all, isEmpty);
    expect(await Directory('${root().path}${sep}d1').exists(), isFalse);
  });

  test('another account never sees a draft', () async {
    final first = store();
    await first.sync('UK/1');
    await first.save(draft('d1'), [await pick('x.pdf', 'x')]);

    final other = store();
    await other.sync('UK/2');
    expect(other.all, isEmpty);
    expect(await root().exists(), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(CaseDrafts.storageKey), isNull);
  });

  test('signing out deletes the drafts and their files', () async {
    final drafts = store();
    await drafts.sync('UK/1');
    await drafts.save(draft('d1'), [await pick('x.pdf', 'x')]);
    await drafts.sync(null);
    expect(drafts.all, isEmpty);
    expect(await root().exists(), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(CaseDrafts.storageKey), isNull);
  });

  test('starting signed out keeps the last account\'s drafts', () async {
    final first = store();
    await first.sync('UK/1');
    await first.save(draft('d1'), []);

    final start = store();
    await start.sync(null);
    await start.sync('UK/1');
    expect(start.byId('d1'), isNotNull);
  });

  test(
    'a made case leaves the list but keeps its files until the next start',
    () async {
      final drafts = store();
      await drafts.sync('UK/1');
      await drafts.save(draft('d1'), [await pick('x.pdf', 'x')]);
      await drafts.save(draft('d2', title: 'Second'), []);
      final file = drafts.byId('d1')!.files.single.$1;

      await drafts.made('d1');
      expect(drafts.all.map((d) => d.id), ['d2']);
      expect(await File(file).exists(), isTrue);

      final next = store();
      await next.sync('UK/1');
      expect(next.all.map((d) => d.id), ['d2']);
      expect(await Directory('${root().path}${sep}d1').exists(), isFalse);
    },
  );

  test('a broken saved index is ignored', () async {
    SharedPreferences.setMockInitialValues({
      CaseDrafts.storageKey: jsonEncode({
        'owner': 'UK/1',
        'drafts': [
          {'id': 'bad'},
          draft('ok').toJson(),
        ],
      }),
    });
    final drafts = store();
    await drafts.sync('UK/1');
    expect(drafts.all.map((d) => d.id), ['ok']);
  });

  test('titles and dates read as on the web', () async {
    await initializeDateFormatting('en');
    SavedCaseDraft titled(String t) => SavedCaseDraft(
      id: 'd',
      updatedAt: DateTime(2026),
      mode: 'form',
      title: t,
    );
    expect(draftTitle(titled('  ')), 'Untitled draft');
    expect(draftTitle(titled(''), korean: true), '제목 없는 초안');
    expect(draftTitle(titled('Rent\n  arrears')), 'Rent arrears');
    final long = draftTitle(titled('a' * 120));
    expect(long.runes.length, 80);
    expect(long, endsWith('…'));
    final now = DateTime(2026, 12, 18, 16);
    expect(
      draftWhen(DateTime(2026, 12, 18, 9, 5), now: now, locale: 'en'),
      '09:05',
    );
    expect(
      draftWhen(DateTime(2026, 11, 5, 9), now: now, locale: 'en'),
      'Nov 5',
    );
  });

  Widget app(Widget home) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: home)),
  );

  testWidgets('Cases lists drafts to continue or delete', (tester) async {
    final drafts = FakeDrafts([
      draft('d1').copyWith(files: [('/x/0_a.pdf', 'a.pdf')]),
    ]);
    final continued = <String>[];
    await tester.pumpWidget(
      app(
        CaseDraftsSection(
          drafts: drafts,
          onContinue: (d) => continued.add(d.id),
        ),
      ),
    );
    expect(find.text('Drafts · not created yet'), findsOneWidget);
    expect(find.text('Deposit not returned'), findsOneWidget);
    expect(find.textContaining('1 file'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('draft-continue-d1')));
    expect(continued, ['d1']);

    await tester.tap(find.byKey(const ValueKey('draft-delete-d1')));
    await tester.pumpAndSettle();
    expect(find.text('Delete this draft?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(drafts.deleted, isEmpty);

    await tester.tap(find.byKey(const ValueKey('draft-delete-d1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('draft-delete-confirm')));
    await tester.pumpAndSettle();
    expect(drafts.deleted, ['d1']);
    expect(find.byKey(const Key('case-drafts')), findsNothing);
  });

  testWidgets('no drafts shows nothing', (tester) async {
    await tester.pumpWidget(
      app(CaseDraftsSection(drafts: FakeDrafts(), onContinue: (_) {})),
    );
    expect(find.byKey(const Key('case-drafts')), findsNothing);
  });

  CaseRepository repo() => CaseRepository((method, path, {body}) async {
    if (path == '/client/case-areas') {
      return [
        {'code': 'HOUSING', 'name': 'Housing'},
      ];
    }
    return {'id': 'case-1'};
  });

  Future<void> openCase(
    WidgetTester tester,
    FakeDrafts drafts, {
    SavedCaseDraft? saved,
    VoidCallback? onSavedAsDraft,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CreateCase(
          tenant: 'UK',
          repo: repo(),
          initialDraft: const IntakeDraft(),
          preferForm: true,
          pickFiles: () async => [],
          openClient: (_) async => true,
          onCreated: (_, _) {},
          drafts: drafts,
          saved: saved,
          onSavedAsDraft: onSavedAsDraft,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('leaving New case keeps what was written as a draft', (
    tester,
  ) async {
    final drafts = FakeDrafts();
    var told = 0;
    await openCase(tester, drafts, onSavedAsDraft: () => told++);
    await tester.enterText(find.byKey(const Key('case-title')), 'Unpaid wages');
    await tester.pumpWidget(const SizedBox());
    expect(drafts.saved, hasLength(1));
    expect(drafts.saved.single.$1.title, 'Unpaid wages');
    expect(drafts.saved.single.$1.mode, 'form');
    expect(told, 1);
  });

  testWidgets('leaving an empty New case keeps nothing', (tester) async {
    final drafts = FakeDrafts();
    await openCase(tester, drafts);
    await tester.pumpWidget(const SizedBox());
    expect(drafts.saved, isEmpty);
  });

  testWidgets('a saved draft opens where it was left and saves under its id', (
    tester,
  ) async {
    final drafts = FakeDrafts();
    await openCase(tester, drafts, saved: draft('d7'));
    final field = tester.widget<TextField>(find.byKey(const Key('case-title')));
    expect(field.controller!.text, 'Deposit not returned');
    await tester.pumpWidget(const SizedBox());
    expect(drafts.saved.single.$1.id, 'd7');
    expect(drafts.saved.single.$1.areas, ['HOUSING']);
  });

  testWidgets('going to the background saves the draft', (tester) async {
    final drafts = FakeDrafts();
    await openCase(tester, drafts);
    await tester.enterText(find.byKey(const Key('case-title')), 'Noise');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    expect(drafts.saved.single.$1.title, 'Noise');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
}
