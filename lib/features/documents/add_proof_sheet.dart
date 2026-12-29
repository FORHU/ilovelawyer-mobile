import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'proof_date.dart';
import '../cases/evidence_card.dart';
import '../cases/voice_intake.dart';
import 'gallery_sheet.dart';
import 'media_library.dart';
import 'proof_camera.dart';
import 'proof_memo.dart';
import 'proof_viewer.dart';
import 'staged_proof.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker;
import '../../core/network/api_client.dart';
import '../../design_system/brand_sheet.dart';
import '../../design_system/theme.dart';
import '../../design_system/toast.dart';
import 'documents_repository.dart';
import 'proof_email_picker.dart';

/// Where the sheet starts when a suggestion's own button opened it, as the web's suggestion card
/// does: a file picker, the memo recorder, Gmail, or a saved email (PDF or text). [photos],
/// [audio] and [files] open those pages of the sheet.
enum ProofStart { file, memo, email, savedEmail, photos, audio, files }

/// Puts a document that came from a picked folder into a top-level folder of that name, made
/// if the case doesn't have one yet.
Future<void> placeInFolder(
  DocumentsRepository documents,
  String caseId,
  String documentId,
  String folderName,
) async {
  final existing = await documents.folders(caseId, null);
  final folder =
      existing.where((f) => f.name == folderName).firstOrNull ??
      await documents.createFolderIn(caseId, folderName, null);
  await documents.moveToFolder(caseId, [documentId], folder.id);
}

Future<bool> showAddProofSheet(
  BuildContext context, {
  required DocumentsRepository documents,
  required String caseId,
  required String tenant,
  String? suggestionId,
  bool stagingOnly = false,
  bool addOriginalEmail = false,
  ProofStart? start,
  Future<bool> Function(BuildContext)? confirmRecording,
}) async {
  var changed = false;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 220),
      reverseDuration: Duration(milliseconds: 180),
    ),
    builder: (sheet) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(sheet).height * .9,
      ),
      child: AddProofSheet(
        documents: documents,
        caseId: caseId,
        tenant: tenant,
        suggestionId: suggestionId,
        stagingOnly: stagingOnly,
        addOriginalEmail: addOriginalEmail,
        start: start,
        confirmRecording: confirmRecording,
        onSaved: () => changed = true,
      ),
    ),
  );
  return changed;
}

/// The Add proof sheet: Photos & videos, Audio & voice notes, Files, and Gmail (KR: a saved
/// email), each opening its own page in the sheet, then the privacy line. From the evidence step
/// ([stagingOnly]) what's added goes to the evidence space and the sheet closes; from the
/// Documents tab each item is explained here and saved to the case.
class AddProofSheet extends StatefulWidget {
  const AddProofSheet({
    super.key,
    required this.documents,
    required this.caseId,
    required this.tenant,
    required this.onSaved,
    this.suggestionId,
    this.stagingOnly = false,
    this.addOriginalEmail = false,
    this.start,
    this.confirmRecording,
  });
  final DocumentsRepository documents;
  final ProofStart? start;
  final String caseId, tenant;
  final String? suggestionId;
  final VoidCallback onSaved;
  final bool stagingOnly, addOriginalEmail;
  final Future<bool> Function(BuildContext)? confirmRecording;
  @override
  State<AddProofSheet> createState() => _AddProofState();
}

class _Transfer {
  _Transfer(XFile file, this.folder) : evidence = PendingEvidence(file, null);
  final PendingEvidence evidence;
  final String? folder;
  final control = UploadControl();
  double progress = 0;
  bool failed = false;
}

class _AddProofState extends State<AddProofSheet> {
  final transfers = <_Transfer>[];
  final edits = <String, String>{};
  final savedNotes = <String, String>{};
  List<Map<String, dynamic>> drafts = [];
  final dictatedRevisions = <String, int>{};
  final dates = <String, ProofDate?>{};
  final photos = ValueNotifier<List<MediaItem>>(const []);
  final recordings = ValueNotifier<List<MediaItem>>(const []);
  final recent = ValueNotifier<Set<String>>(const {});
  Future<bool>? audioAccess;
  String? openId;
  Timer? nextPoll;
  int pollsLeft = 8;
  int revision = 0;
  bool busy = true;
  String? error;
  bool interruptedCamera = false;

  /// The sheet itself, to push and pop its pages from any page (the first page's context is
  /// gone while another page shows).
  final sheet = GlobalKey<BrandSheetState>();

  String? get cameraMarker {
    final user = widget.documents.currentUserId?.call();
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        user == null ||
        user.isEmpty) {
      return null;
    }
    return 'proofCamera:${jsonEncode([widget.tenant, user, widget.caseId, widget.suggestionId])}';
  }

  bool get kr => widget.tenant == 'KR';
  bool get korean => Localizations.localeOf(context).languageCode == 'ko';
  String get base =>
      '/client/cases/${Uri.encodeComponent(widget.caseId)}/evidence/drafts';
  String t(String en, String ko) => korean ? ko : en;

  @override
  void initState() {
    super.initState();
    run(() async {
      final marker = cameraMarker;
      if (marker != null) {
        final preferences = await SharedPreferences.getInstance();
        if (mounted &&
            cameraMarker == marker &&
            preferences.getBool(marker) == true) {
          setState(() => interruptedCamera = true);
        }
      }
      if (mounted) await refresh();
      if (!mounted) return;
      if (widget.addOriginalEmail) {
        await addEmail();
      } else {
        switch (widget.start) {
          case ProofStart.file:
            await pick();
          case ProofStart.memo:
            await recordMemo();
          case ProofStart.email:
            await addEmail();
          case ProofStart.savedEmail:
            await pickSavedEmail();
          case ProofStart.photos:
            WidgetsBinding.instance.addPostFrameCallback((_) => openPhotos());
          case ProofStart.audio:
            WidgetsBinding.instance.addPostFrameCallback((_) => openAudio());
          case ProofStart.files:
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => openFilesPage(),
            );
          case null:
            break;
        }
      }
    });
  }

  @override
  void dispose() {
    nextPoll?.cancel();
    for (final x in transfers) {
      x.control.cancel();
    }
    photos.dispose();
    recordings.dispose();
    recent.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final revisionAtStart = revision;
    final rows = await widget.documents.request('GET', base) as List;
    if (!mounted || revisionAtStart != revision) return;
    setState(() {
      drafts = rows.cast<Map<String, dynamic>>().toList();
      dates.removeWhere(
        (id, choice) => !drafts.any(
          (d) => d['id'] == id && suggestedProofDate(d) == choice,
        ),
      );
    });
    scheduleRefresh();
  }

  void scheduleRefresh() {
    nextPoll?.cancel();
    // Dates and the AI's question (backend B4) are both written a few seconds after an upload.
    if (pollsLeft <= 0 ||
        !drafts.any(
          (d) => d['dateSuggestion'] == null || d['question'] == null,
        )) {
      return;
    }
    nextPoll = Timer(const Duration(seconds: 4), () async {
      if (!mounted) return;
      if (busy) {
        scheduleRefresh();
        return;
      }
      pollsLeft--;
      try {
        await refresh();
      } catch (_) {
        if (mounted) scheduleRefresh();
      }
    });
  }

  Future<void> run(Future<void> Function() work) async {
    revision++;
    nextPoll?.cancel();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiException
              ? e.message
              : t(
                  'Could not finish. Please try again.',
                  '완료하지 못했습니다. 다시 시도해 주세요.',
                ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        scheduleRefresh();
      }
    }
  }

  Future<void> upload(_Transfer transfer) async {
    setState(() => transfer.failed = false);
    try {
      await widget.documents.upload(
        widget.caseId,
        transfer.evidence,
        transfer.control,
        evidenceDraft: true,
        suggestionId: widget.suggestionId,
        progress: (sent, size) {
          if (mounted && size > 0) {
            setState(() => transfer.progress = sent / size);
          }
        },
        confirming: () {},
      );
      final id = transfer.evidence.stagedId;
      if (id != null) {
        StagedProof.instance.remember(
          id,
          transfer.evidence.file,
          folder: transfer.folder,
        );
      }
      if (mounted) setState(() => transfers.remove(transfer));
    } catch (_) {
      if (mounted) setState(() => transfer.failed = true);
      rethrow;
    }
  }

  /// The system file picker ("Browse this device").
  Future<void> pick() async {
    final files = await openFiles();
    unawaited(RecentFiles.add(files));
    await stageFiles(files);
  }

  /// The camera, as the gallery's first tile. A marker survives Android stopping the app while
  /// the camera is open, so the sheet can offer the retake next time.
  Future<void> camera() async {
    final marker = cameraMarker;
    final preferences = marker == null
        ? null
        : await SharedPreferences.getInstance();
    if (!mounted || marker != cameraMarker) return;
    if (marker != null) await preferences!.setBool(marker, true);
    if (!mounted) return;
    final image = await openProofCamera(context, korean: korean);
    if (marker != null) await preferences!.remove(marker);
    if (!mounted) return;
    setState(() => interruptedCamera = false);
    await stageFiles([?image]);
  }

  Future<void> stageFiles(List<XFile> files, {String? folder}) async {
    if (!mounted || files.isEmpty) return;
    pollsLeft = 8;
    var failed = false;
    for (final file in files) {
      if (!mounted) return;
      final transfer = _Transfer(file, folder);
      setState(() => transfers.add(transfer));
      try {
        await upload(transfer);
      } catch (_) {
        // Each unsuccessful item keeps its retry state. Continue with the rest.
        failed = true;
      }
    }
    if (mounted) await refresh();
    // From the evidence step, what's added is explained there: the sheet's job is done.
    if (mounted && widget.stagingOnly && !failed) {
      await Navigator.of(context).maybePop();
    }
  }

  Future<void> recordMemo() async {
    final clip = await showDialog<XFile>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const ProofMemo(),
    );
    if (clip != null && mounted) await stageFiles([clip]);
  }

  /// A saved copy of an email, as a PDF or text file.
  Future<void> pickSavedEmail() async {
    final files = await openFiles(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Email',
          extensions: ['pdf', 'txt', 'eml'],
          mimeTypes: ['application/pdf', 'text/plain', 'message/rfc822'],
          uniformTypeIdentifiers: ['com.adobe.pdf', 'public.plain-text'],
        ),
      ],
    );
    await stageFiles(files);
  }

  Future<void> addEmail() async {
    if (kr) {
      final choose = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(t('Add a saved email', '저장한 이메일 추가')),
          content: Text(
            t(
              'Choose a saved PDF or text copy of the email.',
              'PDF 또는 텍스트로 저장한 이메일을 선택해 주세요.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(t('Cancel', '취소')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(t('Choose file', '파일 선택')),
            ),
          ],
        ),
      );
      if (choose == true && mounted) await pickSavedEmail();
      return;
    }
    final staged = await pickProofEmail(
      context,
      widget.documents,
      widget.caseId,
      widget.suggestionId,
      tenant: widget.tenant,
    );
    if (staged && mounted) {
      await refresh();
      if (mounted && widget.stagingOnly) await Navigator.of(context).maybePop();
    }
  }

  Future<void> saveNote(Map<String, dynamic> draft) async {
    final id = draft['id'] as String;
    final path = '$base/${Uri.encodeComponent(id)}';
    final note = edits[id];
    if (note != null && note != (savedNotes[id] ?? draft['note'] ?? '')) {
      await widget.documents.request(
        'PATCH',
        '$path/note',
        body: {'note': note},
      );
      savedNotes[id] = note;
    }
  }

  Future<void> closeSpace() async {
    for (final draft in drafts) {
      await saveNote(draft);
    }
    if (mounted) await Navigator.of(context).maybePop();
  }

  Future<void> save(Map<String, dynamic> draft) async {
    if (widget.stagingOnly) return closeSpace();
    await saveNote(draft);
    final id = draft['id'] as String;
    final path = '$base/${Uri.encodeComponent(id)}';
    final saved = await widget.documents.request(
      'POST',
      '$path/confirm',
      body: proofDateConfirmation(dates[id], draft),
    );
    widget.onSaved();
    final folder = StagedProof.instance.of(id)?.folder;
    final documentId = saved is Map ? saved['id'] : null;
    if (folder != null && documentId is String) {
      try {
        await placeInFolder(
          widget.documents,
          widget.caseId,
          documentId,
          folder,
        );
      } catch (_) {
        // It's on the case; only the folder didn't take. The Documents tab can still move it.
      }
    }
    StagedProof.instance.forget(id);
    if (mounted) {
      setState(() {
        drafts.removeWhere((d) => d['id'] == id);
        edits.remove(id);
        dates.remove(id);
        if (openId == id) openId = null;
      });
    }
    if (mounted) showToast(context, t('Saved to case', '사건에 저장했습니다'));
  }

  // ---- pages ----

  void push(SheetPage page) {
    sheet.currentState?.push(page);
  }

  void back() {
    sheet.currentState?.back();
  }

  /// The system photo picker: the way in when photo access is refused.
  Future<void> systemPhotos() async {
    final files = await ImagePicker().pickMultipleMedia();
    await stageFiles(files);
  }

  Future<void> openPhotos() async {
    if (await mediaLibrary.hasAccess()) {
      push(photosPage());
      return;
    }
    push(
      SheetPage(
        title: t('Photos & videos', '사진 및 동영상'),
        body: (_) => MediaAccessPage(
          korean: korean,
          audio: false,
          onAllow: () async {
            final granted = await mediaLibrary.requestAccess();
            if (!mounted) return;
            back();
            if (granted) {
              push(photosPage());
            } else {
              await run(systemPhotos);
            }
          },
          onSystemPicker: () {
            back();
            run(systemPhotos);
          },
        ),
      ),
    );
  }

  SheetPage photosPage() => SheetPage(
    title: t('Photos & videos', '사진 및 동영상'),
    body: (_) => GalleryGrid(
      selection: photos,
      korean: korean,
      added: {for (final d in drafts) d['name'] as String},
      onCamera: () {
        back();
        run(camera);
      },
    ),
    footer: (_) => PickFooter(
      selection: photos,
      buttonKey: const ValueKey('gallery-add'),
      label: (picked) {
        final n = picked.length;
        final videos = picked.where((p) => p.video).length;
        if (n == 0) return t('Add photos', '사진 추가');
        if (videos == n) {
          return t(n == 1 ? 'Add 1 video' : 'Add $n videos', '동영상 $n개 추가');
        }
        if (videos == 0) {
          return t(n == 1 ? 'Add 1 photo' : 'Add $n photos', '사진 $n장 추가');
        }
        return t('Add $n items', '$n개 추가');
      },
      onAdd: (picked) async {
        photos.value = const [];
        back();
        await run(() async {
          final files = await Future.wait(picked.map((p) => p.file()));
          await stageFiles(files.nonNulls.toList());
        });
      },
    ),
  );

  void openAudio() {
    audioAccess ??= mediaLibrary.hasAccess(audio: true);
    push(
      SheetPage(
        title: t('Audio & voice notes', '오디오 및 음성 메모'),
        body: (_) => audioPage(),
        footer: (_) => PickFooter(
          selection: recordings,
          buttonKey: const ValueKey('audio-add'),
          label: (picked) => picked.isEmpty
              ? t('Add recordings', '녹음 추가')
              : t(
                  picked.length == 1
                      ? 'Add 1 recording'
                      : 'Add ${picked.length} recordings',
                  '녹음 ${picked.length}개 추가',
                ),
          onAdd: (picked) async {
            recordings.value = const [];
            back();
            await run(() async {
              final files = await Future.wait(picked.map((p) => p.file()));
              await stageFiles(files.nonNulls.toList());
            });
          },
        ),
      ),
    );
  }

  Future<void> audioFiles() async {
    final files = await openFiles(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Audio',
          extensions: [
            'mp3',
            'm4a',
            'wav',
            'aac',
            'ogg',
            'opus',
            'amr',
            'flac',
          ],
          mimeTypes: ['audio/*'],
        ),
      ],
    );
    await stageFiles(files);
  }

  Widget audioPage() {
    final b = Brand.of(context);
    return Column(
      key: const ValueKey('audio-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: b.noticeSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            kr
                ? t(
                    'Only add recordings you were part of. Recording other people’s conversation without them can be against the law.',
                    '내가 참여한 대화의 녹음만 올려 주세요. 다른 사람들끼리의 대화를 몰래 녹음하는 것은 불법일 수 있어요.',
                  )
                : t(
                    'Only add recordings you made lawfully, such as calls or meetings you were part of.',
                    '내가 참여한 통화나 회의처럼 합법적으로 녹음한 파일만 올려 주세요.',
                  ),
            style: TextStyle(fontSize: 13, height: 1.45, color: b.text),
          ),
        ),
        const SizedBox(height: 8),
        _SourceRow(
          key: const ValueKey('audio-record'),
          icon: Icons.mic_none,
          title: t('Record a voice memo', '음성 메모 녹음'),
          hint: t(
            'Say what you remember, in your own words',
            '기억나는 내용을 직접 말해 주세요',
          ),
          onTap: busy
              ? null
              : () {
                  back();
                  run(recordMemo);
                },
        ),
        const Divider(),
        FutureBuilder<bool>(
          future: audioAccess,
          builder: (context, snapshot) {
            if (snapshot.data == true) {
              return AudioList(selection: recordings, korean: korean);
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const LinearProgressIndicator();
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t('Recordings on this phone', '이 휴대폰의 녹음'),
                  style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
                ),
                const SizedBox(height: 6),
                OutlinedButton(
                  key: const ValueKey('audio-allow'),
                  onPressed: () async {
                    final granted = await mediaLibrary.requestAccess(
                      audio: true,
                    );
                    if (!mounted) return;
                    if (granted) {
                      setState(() => audioAccess = Future.value(true));
                    } else {
                      back();
                      await run(audioFiles);
                    }
                  },
                  child: Text(
                    t('Show recordings from this phone', '이 휴대폰의 녹음 보기'),
                  ),
                ),
                TextButton(
                  key: const ValueKey('audio-files'),
                  onPressed: () {
                    back();
                    run(audioFiles);
                  },
                  child: Text(t('Choose from files instead', '대신 파일에서 고르기')),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> wholeFolder() async {
    final folder = await pickFolder();
    if (!mounted) return;
    if (folder == null) {
      if (defaultTargetPlatform != TargetPlatform.android) {
        showToast(
          context,
          t('Folders can be added on Android.', 'Android에서 폴더를 추가할 수 있어요.'),
        );
      }
      return;
    }
    await stageFiles(folder.files, folder: folder.name);
  }

  void openFilesPage() => push(
    SheetPage(
      title: t('Files', '파일'),
      body: (_) => filesPage(),
      footer: (_) => ValueListenableBuilder<Set<String>>(
        valueListenable: recent,
        builder: (context, picked, _) => picked.isEmpty
            ? const SizedBox.shrink()
            : FilledButton(
                key: const ValueKey('files-add'),
                onPressed: () async {
                  final files = await RecentFiles.load();
                  final chosen = files
                      .where((f) => picked.contains(f.path))
                      .toList();
                  recent.value = const {};
                  back();
                  await run(() => stageFiles(chosen));
                },
                child: Text(
                  t(
                    picked.length == 1
                        ? 'Add 1 file'
                        : 'Add ${picked.length} files',
                    '파일 ${picked.length}개 추가',
                  ),
                ),
              ),
      ),
    ),
  );

  Widget filesPage() {
    final b = Brand.of(context);
    return Column(
      key: const ValueKey('files-page'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SourceRow(
          key: const ValueKey('files-browse'),
          icon: Icons.folder_open,
          title: t('Browse this device', '이 기기에서 찾아보기'),
          hint: t('PDFs, Word documents, spreadsheets', 'PDF, 워드 문서, 스프레드시트'),
          onTap: busy
              ? null
              : () {
                  back();
                  run(pick);
                },
        ),
        _SourceRow(
          key: const ValueKey('files-folder'),
          icon: Icons.drive_folder_upload_outlined,
          title: t('Upload a whole folder', '폴더째 올리기'),
          hint: t('Keeps the folder’s name on your case', '폴더 이름 그대로 사건에 정리돼요'),
          onTap: busy
              ? null
              : () {
                  back();
                  run(wholeFolder);
                },
        ),
        FutureBuilder<List<XFile>>(
          future: RecentFiles.load(),
          builder: (context, snapshot) {
            final files = snapshot.data ?? const <XFile>[];
            if (files.isEmpty) return const SizedBox.shrink();
            return ValueListenableBuilder<Set<String>>(
              valueListenable: recent,
              builder: (context, picked, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 4),
                    child: Text(
                      t('Recent files', '최근 파일'),
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                  ),
                  for (final f in files)
                    CheckboxListTile(
                      key: ValueKey('recent-file-${f.name}'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: picked.contains(f.path),
                      onChanged: (on) => recent.value = on == true
                          ? {...picked, f.path}
                          : ({...picked}..remove(f.path)),
                      title: Text(
                        f.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      secondary: _Badge(f.name),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Future<void> view(Map<String, dynamic> draft) async {
    final local = StagedProof.instance.of(draft['id'] as String);
    if (local == null) return;
    await showProofViewer(
      context,
      ProofViewerItem(
        name: draft['name'] as String,
        source: draft['source'] as String?,
        bytes: local.file.readAsBytes,
        localPath: () async => local.file.path,
        note: edits[draft['id']] ?? draft['note'] as String?,
      ),
    );
  }

  Future<void> dictate(Map<String, dynamic> draft) async {
    if (await widget.confirmRecording!(context) != true || !mounted) return;
    final id = draft['id'] as String;
    final note = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => VoiceIntake(
        korean: korean,
        initialText: edits[id] ?? draft['note'] as String? ?? '',
        maxLength: 500,
        request: widget.documents.request,
        createRecorder: createMicrophoneRecorder,
        isNote: true,
      ),
    );
    if (note != null && mounted) {
      setState(() {
        edits[id] = note;
        dictatedRevisions[id] = (dictatedRevisions[id] ?? 0) + 1;
      });
    }
  }

  Widget home(BuildContext c) {
    final b = Brand.of(context);
    final cardsHere = !widget.stagingOnly;
    final open =
        openId ??
        drafts
            // Saved notes only: a card mustn't close under the first letter typed into it.
            .where((d) => (d['note'] as String? ?? '').trim().isEmpty)
            .map((d) => d['id'] as String)
            .firstOrNull ??
        drafts.map((d) => d['id'] as String).firstOrNull;
    return Column(
      key: const ValueKey('add-proof-home'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (interruptedCamera)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              t(
                'Camera capture was interrupted. Tap Camera to retake the photo for this case.',
                '촬영이 중단되었습니다. 카메라를 눌러 이 사건에 추가할 사진을 다시 촬영하세요.',
              ),
            ),
          ),
        for (final (key, icon, title, hint, onTap) in [
          (
            'photos',
            Icons.photo_library_outlined,
            t('Photos & videos', '사진 및 동영상'),
            t('From your gallery, or take one now', '갤러리에서 고르거나 지금 촬영하기'),
            openPhotos,
          ),
          (
            'audio',
            Icons.graphic_eq,
            t('Audio & voice notes', '오디오 및 음성 메모'),
            t(
              'Recordings, or a memo in your own words',
              '녹음 파일이나 직접 말하는 음성 메모',
            ),
            openAudio,
          ),
          (
            'files',
            Icons.folder_open,
            t('Files', '파일'),
            t('PDFs, documents, a whole folder', 'PDF, 문서, 폴더 전체'),
            openFilesPage,
          ),
          (
            'email',
            Icons.email_outlined,
            kr ? '저장한 이메일' : 'Gmail',
            kr
                ? 'PDF 또는 텍스트로 저장한 메일'
                : t('Emails about your case', '사건과 관련된 메일'),
            () => run(addEmail),
          ),
        ])
          _SourceRow(
            key: Key('proof-source-$key'),
            icon: icon,
            title: title,
            hint: hint,
            onTap: busy ? null : onTap,
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.lock_outline, size: 15, color: b.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  t(
                    'Only you can see what you add. Your lawyer sees it once you share your case.',
                    '추가한 자료는 나만 볼 수 있어요. 사건을 공유하면 변호사도 볼 수 있어요.',
                  ),
                  style: TextStyle(fontSize: 12.5, color: b.muted),
                ),
              ),
            ],
          ),
        ),
        if (kr)
          Padding(
            padding: const EdgeInsets.fromLTRB(25, 2, 4, 4),
            child: Text(
              '업로드 전에 주민등록번호를 지워 주세요. 원본 파일은 업로드한 그대로 저장됩니다.',
              key: const ValueKey('proof-resident-number'),
              style: TextStyle(fontSize: 12.5, color: b.muted),
            ),
          ),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(
              onPressed: busy ? null : () => run(refresh),
              child: Text(t('Refresh', '새로고침')),
            ),
          ),
        // Keyed by the transfer: two picks can share a file name.
        for (final transfer in transfers)
          KeyedSubtree(
            key: ObjectKey(transfer),
            child: transfer.failed
                ? Container(
                    key: ValueKey(
                      'proof-failed-${transfer.evidence.file.name}',
                    ),
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: b.dangerSoft,
                      border: Border.all(color: b.dangerLine),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            t(
                              'Couldn’t upload ${transfer.evidence.file.name}.',
                              '${transfer.evidence.file.name}을(를) 올리지 못했어요.',
                            ),
                            style: TextStyle(color: b.danger, fontSize: 13.5),
                          ),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => run(() async {
                                  await upload(transfer);
                                  await refresh();
                                }),
                          child: Text(t('Retry', '다시 시도')),
                        ),
                      ],
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          transfer.evidence.file.name,
                          style: TextStyle(fontSize: 13, color: b.text),
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: transfer.progress,
                          minHeight: 4,
                          color: b.highlight,
                          backgroundColor: b.line,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ],
                    ),
                  ),
          ),
        if (cardsHere && drafts.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final draft in drafts)
            EvidenceCard(
              key: ValueKey(draft['id']),
              item: draft,
              korean: korean,
              open: open == draft['id'],
              enabled: !busy,
              onToggle: () => setState(
                () => openId = open == draft['id'] ? '' : draft['id'] as String,
              ),
              note: edits[draft['id']],
              noteRevision: dictatedRevisions[draft['id']] ?? 0,
              onNoteChanged: (s) => edits[draft['id'] as String] = s,
              onView: StagedProof.instance.of(draft['id'] as String) == null
                  ? null
                  : () => view(draft),
              onFindEmail: () => run(addEmail),
              onDictate:
                  widget.tenant != 'PH' && widget.confirmRecording != null
                  ? () => run(() => dictate(draft))
                  : null,
              onAnswer: (answer) => run(
                () => answerProofQuestion(
                  draft,
                  answer,
                  request: widget.documents.request,
                  draftsPath: base,
                  update: (change) {
                    if (mounted) setState(change);
                  },
                ),
              ),
              extra: ProofDateChoice(
                draft: draft,
                chosen: dates[draft['id']],
                onChanged: busy
                    ? null
                    : (choice) =>
                          setState(() => dates[draft['id'] as String] = choice),
              ),
              action: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FilledButton(
                  onPressed: busy ? null : () => run(() => save(draft)),
                  child: Text(t('Save to case', '사건에 저장')),
                ),
              ),
            ),
          TextButton.icon(
            onPressed: busy
                ? null
                : () => run(() async {
                    pollsLeft = 8;
                    await refresh();
                  }),
            icon: const Icon(Icons.refresh),
            label: Text(t('Refresh proof details', '자료 정보 새로고침')),
          ),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: busy
                ? null
                : widget.stagingOnly
                ? () => run(closeSpace)
                : () => Navigator.of(context).maybePop(),
            child: Text(t('Done', '완료')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color:
        Theme.of(context).bottomSheetTheme.backgroundColor ??
        Brand.of(context).canvas,
    child: BrandSheet(
      key: sheet,
      onClose: widget.stagingOnly
          ? () => run(closeSpace)
          : () => Navigator.of(context).maybePop(),
      page: SheetPage(title: t('Add proof', '증거 추가'), body: home),
    ),
  );
}

/// PDF, DOC or XLS, on a recent file.
class _Badge extends StatelessWidget {
  const _Badge(this.name);
  final String name;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final extension = name.split('.').last.toLowerCase();
    final (label, color) = switch (extension) {
      'pdf' => ('PDF', const Color(0xffc0392b)),
      'doc' || 'docx' => ('DOC', const Color(0xff2b5797)),
      'xls' || 'xlsx' || 'csv' => ('XLS', const Color(0xff1e7145)),
      _ => (extension.toUpperCase(), b.muted),
    };
    return Container(
      width: 40,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label.length > 4 ? label.substring(0, 4) : label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// One way to add proof, as the design's sheet rows: a gold icon tile, the name and what it takes.
class _SourceRow extends StatelessWidget {
  const _SourceRow({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
  });
  final IconData icon;
  final String title, hint;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 62),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: b.accent.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 20, color: b.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                    Text(
                      hint,
                      style: TextStyle(fontSize: 12.5, color: b.muted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: b.faint),
            ],
          ),
        ),
      ),
    );
  }
}
