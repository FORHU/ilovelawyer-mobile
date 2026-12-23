import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:ilovelawyer_mobile/features/cases/case_followup.dart';
import 'package:ilovelawyer_mobile/features/cases/reading_case.dart';
import 'package:ilovelawyer_mobile/features/documents/add_proof_sheet.dart';
import 'package:ilovelawyer_mobile/features/documents/documents_repository.dart';
import 'package:ilovelawyer_mobile/features/documents/media_library.dart';
import 'package:ilovelawyer_mobile/features/documents/proof_camera.dart';
import 'package:ilovelawyer_mobile/features/documents/proof_viewer.dart';
import 'package:ilovelawyer_mobile/features/documents/staged_proof.dart';
import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Phase 4 of the Talk & Snap redesign: the evidence cards, the add-proof sheet's pages, the
// in-app gallery, the cropping camera, the proof viewer and "Reading your case".

Widget app(Widget home) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: home,
);

class FakePlayer implements ProofPlayer {
  final seeks = <Duration>[];
  final _position = ValueNotifier(Duration.zero);
  @override
  ValueListenable<Duration> get position => _position;
  @override
  Duration get duration => const Duration(seconds: 90);
  @override
  bool playing = false;
  @override
  double get aspectRatio => 1;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> play() async => playing = true;
  @override
  Future<void> pause() async => playing = false;
  @override
  Future<void> seekTo(Duration to) async {
    seeks.add(to);
    _position.value = to;
  }

  @override
  Widget view() => const SizedBox.shrink();
  @override
  Future<void> dispose() async {}
}

class FakeLibrary implements MediaLibrary {
  FakeLibrary({this.access = true, this.grant = false, this.items = const []});
  bool access;
  final bool grant;
  final List<MediaItem> items;
  var requests = 0;
  @override
  Future<bool> hasAccess({bool audio = false}) async => access;
  @override
  Future<bool> requestAccess({bool audio = false}) async {
    requests++;
    return access = grant;
  }

  @override
  Future<List<MediaItem>> recent({bool audio = false, int count = 60}) async =>
      items;
}

MediaItem media(String id, String name, {bool video = false}) => MediaItem(
  id: id,
  name: name,
  video: video,
  duration: video ? const Duration(seconds: 12) : Duration.zero,
  file: () async => XFile.fromData(
    Uint8List.fromList([1, 2, 3]),
    name: name,
    path: '/phone/$name',
  ),
);

DocumentsRepository repo(List<String> calls) => DocumentsRepository(
  apiOrigin: Uri.parse('http://localhost'),
  clientWebOrigin: () => Uri.parse('http://localhost'),
  request: (method, path, {body}) async {
    calls.add('$method $path');
    if (method == 'GET' && path.endsWith('/evidence/drafts')) return [];
    // Uploads fail here: what matters is which files the sheet tried to add.
    throw StateError('offline');
  },
);

Future<void> openSheet(WidgetTester tester, List<String> calls) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    app(
      Scaffold(
        body: AddProofSheet(
          documents: repo(calls),
          caseId: 'c',
          tenant: 'UK',
          start: ProofStart.photos,
          onSaved: () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late MediaLibrary original;
  setUp(() {
    original = mediaLibrary;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => mediaLibrary = original);

  group('add proof sheet', () {
    testWidgets('the gallery adds the ticked photos and videos together', (
      tester,
    ) async {
      mediaLibrary = FakeLibrary(
        items: [media('a', 'a.jpg'), media('b', 'b.mp4', video: true)],
      );
      final calls = <String>[];
      await openSheet(tester, calls);
      expect(find.byKey(const ValueKey('gallery-grid')), findsOneWidget);
      expect(find.byKey(const ValueKey('gallery-camera')), findsOneWidget);
      // A video shows its length.
      expect(find.text('0:12'), findsOneWidget);
      expect(find.text('Add photos'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('gallery-item-a')));
      await tester.pump();
      expect(find.text('Add 1 photo'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('gallery-item-b')));
      await tester.pump();
      expect(find.text('Add 2 items'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('gallery-add')));
      await tester.pumpAndSettle();
      // Back on the sheet's first page, sending both files.
      expect(find.byKey(const ValueKey('proof-source-photos')), findsOneWidget);
      expect(find.textContaining('a.jpg'), findsWidgets);
      expect(find.textContaining('b.mp4'), findsWidgets);
    });

    testWidgets('refused photo access falls back to the system picker', (
      tester,
    ) async {
      final library = FakeLibrary(access: false, grant: false);
      mediaLibrary = library;
      final picker = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/image_picker'),
        (call) async {
          picker.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/image_picker'),
          null,
        ),
      );
      await openSheet(tester, []);
      expect(find.byKey(const ValueKey('media-access')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('media-allow')));
      await tester.pumpAndSettle();
      expect(library.requests, 1);
      expect(find.byKey(const ValueKey('gallery-grid')), findsNothing);
      expect(picker, isNotEmpty);
    });

    testWidgets('granted photo access opens the gallery', (tester) async {
      final library = FakeLibrary(
        access: false,
        grant: true,
        items: [media('a', 'a.jpg')],
      );
      mediaLibrary = library;
      await openSheet(tester, []);
      await tester.tap(find.byKey(const ValueKey('media-allow')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('gallery-item-a')), findsOneWidget);
    });

    testWidgets('back returns from a page to the sheet\'s first page', (
      tester,
    ) async {
      mediaLibrary = FakeLibrary(access: false);
      await openSheet(tester, []);
      expect(find.byKey(const ValueKey('media-access')), findsOneWidget);
      await tester.tap(find.byKey(const Key('brand-sheet-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-access')), findsNothing);
      expect(find.byKey(const ValueKey('proof-source-photos')), findsOneWidget);
      expect(find.byKey(const ValueKey('proof-source-files')), findsOneWidget);
    });
  });

  group('evidence step', () {
    Future<List<String>> proof(
      WidgetTester tester, {
      List<Map<String, dynamic>> drafts = const [],
    }) async {
      final calls = <String>[];
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          CaseProof(
            caseId: 'case-1',
            tenant: 'PH',
            openClient: (_) async => true,
            request: (method, path, {body}) async {
              calls.add('$method $path ${body ?? ''}');
              if (path.endsWith('/drafts')) return drafts;
              if (path.endsWith('/evidence-suggestions')) {
                return {'suggestions': []};
              }
              if (method == 'PATCH') return {};
              return {'documents': <Map>[]};
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return calls;
    }

    testWidgets('Upload stays off until something is added', (tester) async {
      await proof(tester);
      final upload = tester.widget<FilledButton>(
        find.byKey(const Key('proof-upload')),
      );
      expect(upload.onPressed, isNull);
      expect(find.text('Upload to my case'), findsOneWidget);
    });

    testWidgets('Done saves the note and opens the next item to explain', (
      tester,
    ) async {
      final calls = await proof(
        tester,
        drafts: [
          {'id': 'd1', 'name': 'lease.pdf', 'note': null},
          {'id': 'd2', 'name': 'photo.jpg', 'note': null},
        ],
      );
      // The first item to explain starts open.
      expect(find.byKey(const ValueKey('evidence-note-d1')), findsOneWidget);
      expect(find.byKey(const ValueKey('evidence-note-d2')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('evidence-note-d1')),
        'The signed lease',
      );
      await tester.pump();
      await tester.ensureVisible(
        find.byKey(const ValueKey('evidence-done-d1')),
      );
      await tester.tap(find.byKey(const ValueKey('evidence-done-d1')));
      await tester.pumpAndSettle();
      expect(
        calls.where((c) => c.startsWith('PATCH') && c.contains('d1')),
        isNotEmpty,
      );
      expect(find.byKey(const ValueKey('evidence-note-d1')), findsNothing);
      expect(find.byKey(const ValueKey('evidence-note-d2')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('proof-upload')))
            .onPressed,
        isNotNull,
      );
      expect(find.text('Upload 2 items to my case'), findsOneWidget);
    });
  });

  testWidgets('the viewer seeks the recording to a tapped transcript line', (
    tester,
  ) async {
    final player = FakePlayer();
    final before = createProofPlayer;
    createProofPlayer = (_) => player;
    addTearDown(() => createProofPlayer = before);
    await tester.pumpWidget(
      app(
        const ProofViewer(
          item: ProofViewerItem(
            name: 'call.m4a',
            localPath: _path,
            note: 'The landlord’s call',
            transcript: [
              TranscriptLine(Duration.zero, 'Hello, it’s about the flat.'),
              TranscriptLine(Duration(seconds: 42), 'You have to leave.'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer-waveform')), findsOneWidget);
    expect(find.text('0:42'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('transcript-1')));
    await tester.pump();
    expect(player.seeks, [const Duration(seconds: 42)]);
    await tester.tap(find.byKey(const ValueKey('viewer-play')));
    await tester.pump();
    expect(player.playing, isTrue);
  });

  group('ParsedEmail', () {
    test('reads the headers, the plain text, attachments and the thread', () {
      const raw =
          'From: Landlord <l@example.test>\r\n'
          'Subject: Notice to\r\n'
          '  leave\r\n'
          'Date: Mon, 4 May 2026 09:00:00 +0100\r\n'
          'Content-Type: multipart/mixed; boundary="XYZ"\r\n'
          '\r\n'
          '--XYZ\r\n'
          'Content-Type: text/plain\r\n'
          '\r\n'
          'Please leave by June.\r\n'
          'On 1 May, you wrote:\r\n'
          '> Can I stay?\r\n'
          '--XYZ\r\n'
          'Content-Type: application/pdf; name="notice.pdf"\r\n'
          'Content-Disposition: attachment; filename="notice.pdf"\r\n'
          '\r\n'
          'JVBERi0=\r\n'
          '--XYZ--\r\n';
      final email = ParsedEmail.parse(raw);
      expect(email.from, 'Landlord <l@example.test>');
      expect(email.subject, 'Notice to leave');
      expect(email.date, startsWith('Mon, 4 May 2026'));
      expect(email.body, startsWith('Please leave by June.'));
      expect(email.attachments, ['notice.pdf']);
      expect(email.thread, 2);
    });

    test('text that is not an email is shown as it is', () {
      final email = ParsedEmail.parse('just a note');
      expect(email.from, isNull);
      expect(email.body, 'just a note');
    });
  });

  test('the camera keeps what is inside the gold corners', () {
    final photo = img.Image(width: 100, height: 100);
    final cropped = img.decodeImage(
      cropToFrame(Uint8List.fromList(img.encodePng(photo))),
    )!;
    expect([cropped.width, cropped.height], [86, 76]);
    // Something that isn't an image is left as it was.
    final junk = Uint8List.fromList([1, 2, 3]);
    expect(cropToFrame(junk), same(junk));
  });

  group('Reading your case', () {
    testWidgets('shows what was sent, then moves on by itself', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        app(
          ReadingCase(
            kinds: const {ProofKind.photo, ProofKind.email},
            items: 3,
            korean: false,
            onDone: () => done++,
          ),
        ),
      );
      expect(find.text('Reading your case'), findsOneWidget);
      expect(find.byKey(const ValueKey('reading-count')), findsOneWidget);
      expect(find.byIcon(Icons.image_outlined), findsOneWidget);
      expect(find.byIcon(Icons.email_outlined), findsOneWidget);
      expect(find.byIcon(Icons.videocam_outlined), findsNothing);
      await tester.pump(ReadingCase.length);
      expect(done, 1);
    });

    testWidgets('Skip moves on once', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        app(
          ReadingCase(
            kinds: const {ProofKind.audio},
            items: 1,
            korean: false,
            onDone: () => done++,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('reading-skip')));
      await tester.pump(ReadingCase.length);
      expect(done, 1);
    });
  });
}

Future<String> _path() async => '/phone/call.m4a';
