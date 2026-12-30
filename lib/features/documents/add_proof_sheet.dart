import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'proof_date.dart';
import '../cases/voice_intake.dart';
import 'proof_memo.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import 'documents_repository.dart';
import 'proof_email_picker.dart';

/// Where the sheet starts when a suggestion's own button opened it, as the web's suggestion card
/// does: a file picker, the memo recorder, Gmail, or a saved email (PDF or text).
enum ProofStart { file, memo, email, savedEmail }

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
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: .85,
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
  _Transfer(XFile file) : evidence = PendingEvidence(file, null);
  final PendingEvidence evidence;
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
  final dates = <String, List<ProofDate>>{};
  Timer? nextPoll;
  int pollsLeft = 8;
  int revision = 0;
  bool busy = true;
  String? error;
  bool interruptedCamera = false;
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

  String get base =>
      '/client/cases/${Uri.encodeComponent(widget.caseId)}/evidence/drafts';
  String t(String en, String ko) =>
      Localizations.localeOf(context).languageCode == 'ko' ? ko : en;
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
    super.dispose();
  }

  Future<void> refresh() async {
    final revisionAtStart = revision;
    final rows = await widget.documents.request('GET', base) as List;
    if (!mounted || revisionAtStart != revision) return;
    setState(() {
      drafts = rows.cast<Map<String, dynamic>>().toList();
      // Only the ticks the files still offer stay.
      for (final id in [...dates.keys]) {
        final draft = drafts.where((d) => d['id'] == id).firstOrNull;
        final kept = draft == null
            ? const <ProofDate>[]
            : stillOffered(dates[id], draft);
        if (kept.isEmpty) {
          dates.remove(id);
        } else {
          dates[id] = kept;
        }
      }
    });
    scheduleRefresh();
  }

  void scheduleRefresh() {
    nextPoll?.cancel();
    if (pollsLeft <= 0 || !drafts.any((d) => suggestedProofDates(d).isEmpty)) {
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
      if (mounted) setState(() => transfers.remove(transfer));
    } catch (_) {
      if (mounted) setState(() => transfer.failed = true);
      rethrow;
    }
  }

  Future<void> pick([ImageSource? source]) async {
    final List<XFile> files;
    if (source == ImageSource.camera) {
      final marker = cameraMarker;
      final preferences = marker == null
          ? null
          : await SharedPreferences.getInstance();
      if (!mounted || marker != cameraMarker) return;
      if (marker != null) await preferences!.setBool(marker, true);
      if (!mounted || marker != cameraMarker) return;
      final image = await ImagePicker().pickImage(source: ImageSource.camera);
      if (!mounted || marker != cameraMarker) return;
      if (marker != null) await preferences!.remove(marker);
      if (!mounted || marker != cameraMarker) return;
      setState(() => interruptedCamera = false);
      files = [?image];
    } else if (source == ImageSource.gallery) {
      final image = await ImagePicker().pickImage(source: ImageSource.gallery);
      files = [?image];
    } else {
      files = await openFiles();
    }
    await stageFiles(files);
  }

  Future<void> stageFiles(List<XFile> files) async {
    if (!mounted || files.isEmpty) return;
    pollsLeft = 8;
    for (final file in files) {
      if (!mounted) return;
      final transfer = _Transfer(file);
      setState(() => transfers.add(transfer));
      try {
        await upload(transfer);
      } catch (_) {
        // Each unsuccessful item keeps its retry state. Continue with the rest.
      }
    }
    if (mounted) await refresh();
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
          extensions: ['pdf', 'txt'],
          mimeTypes: ['application/pdf', 'text/plain'],
          uniformTypeIdentifiers: ['com.adobe.pdf', 'public.plain-text'],
        ),
      ],
    );
    await stageFiles(files);
  }

  Future<void> addEmail() async {
    if (widget.tenant == 'KR') {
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
    if (staged && mounted) await refresh();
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
    if (mounted) Navigator.pop(context);
  }

  Future<void> save(Map<String, dynamic> draft) async {
    if (widget.stagingOnly) return closeSpace();
    await saveNote(draft);
    final id = draft['id'] as String;
    final path = '$base/${Uri.encodeComponent(id)}';
    await widget.documents.request(
      'POST',
      '$path/confirm',
      body: proofDateConfirmation(dates[id], draft),
    );
    widget.onSaved();
    if (mounted) {
      setState(() {
        drafts.removeWhere((d) => d['id'] == id);
        edits.remove(id);
        dates.remove(id);
      });
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t('Saved to case', '사건에 저장했습니다'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ListView(
        children: [
          Text(
            t('Add proof', '증거 추가'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          if (interruptedCamera)
            Text(
              t(
                'Camera capture was interrupted. Tap Camera to retake the photo for this case.',
                '촬영이 중단되었습니다. 카메라를 눌러 이 사건에 추가할 사진을 다시 촬영하세요.',
              ),
            ),
          // The design's source list: one row each, with what it takes.
          for (final (key, icon, title, hint, onTap) in [
            (
              'camera',
              Icons.camera_alt_outlined,
              t('Camera', '카메라'),
              t('Take a photo of a paper or a screen', '서류나 화면을 촬영하기'),
              () => pick(ImageSource.camera),
            ),
            (
              'gallery',
              Icons.photo_library_outlined,
              t('Gallery', '사진 보관함'),
              t('Photos and videos already on your phone', '휴대폰에 있는 사진과 동영상'),
              () => pick(ImageSource.gallery),
            ),
            (
              'files',
              Icons.folder_open,
              t('Files', '파일'),
              t('PDFs, Word documents, spreadsheets', 'PDF, 워드 문서, 스프레드시트'),
              () => pick(null),
            ),
            (
              'memo',
              Icons.mic_none,
              t('Voice memo', '음성 메모'),
              t(
                'Say what you remember, in your own words',
                '기억나는 내용을 직접 말해 주세요',
              ),
              recordMemo,
            ),
            (
              'email',
              Icons.email_outlined,
              t('Email', '이메일'),
              t('A message about your case', '사건과 관련된 메일'),
              () async {
                await addEmail();
              },
            ),
          ])
            _SourceRow(
              key: Key('proof-source-$key'),
              icon: icon,
              title: title,
              hint: hint,
              onTap: busy ? null : () => run(onTap),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
            child: Text(
              t(
                'Everything stays in your evidence space until you upload it.',
                '올리기 전까지는 모두 증거 공간에만 있어요.',
              ),
              style: TextStyle(fontSize: 12.5, color: Brand.of(context).muted),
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
          for (final transfer in transfers)
            ListTile(
              title: Text(transfer.evidence.file.name),
              subtitle: transfer.failed
                  ? Text(t('Upload interrupted', '업로드가 중단되었습니다'))
                  : LinearProgressIndicator(value: transfer.progress),
              trailing: transfer.failed
                  ? TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              await upload(transfer);
                              await refresh();
                            }),
                      child: Text(t('Retry', '다시 시도')),
                    )
                  : null,
            ),
          for (final draft in drafts)
            Card(
              key: ValueKey(draft['id']),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft['name'] as String,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    TextFormField(
                      key: ValueKey((
                        draft['id'],
                        dictatedRevisions[draft['id']],
                      )),
                      maxLength: 500,
                      initialValue:
                          edits[draft['id']] ?? draft['note'] as String? ?? '',
                      enabled: !busy,
                      onChanged: (s) => edits[draft['id'] as String] = s,
                      decoration: InputDecoration(
                        labelText: t('Note (optional)', '메모 (선택 사항)'),
                      ),
                    ),
                    if (widget.tenant != 'PH' &&
                        widget.confirmRecording != null)
                      TextButton.icon(
                        icon: const Icon(Icons.mic_none),
                        label: Text(t('Dictate note', '메모 받아쓰기')),
                        onPressed: busy
                            ? null
                            : () => run(() async {
                                if (await widget.confirmRecording!(context) !=
                                        true ||
                                    !context.mounted) {
                                  return;
                                }
                                final id = draft['id'] as String;
                                final note = await showModalBottomSheet<String>(
                                  context: context,
                                  isScrollControlled: true,
                                  useSafeArea: true,
                                  isDismissible: false,
                                  enableDrag: false,
                                  builder: (_) => VoiceIntake(
                                    korean:
                                        Localizations.localeOf(
                                          context,
                                        ).languageCode ==
                                        'ko',
                                    initialText:
                                        edits[id] ??
                                        draft['note'] as String? ??
                                        '',
                                    maxLength: 500,
                                    request: widget.documents.request,
                                    createRecorder: createMicrophoneRecorder,
                                    isNote: true,
                                  ),
                                );
                                if (note != null && mounted) {
                                  setState(() {
                                    edits[id] = note;
                                    dictatedRevisions[id] =
                                        (dictatedRevisions[id] ?? 0) + 1;
                                  });
                                }
                              }),
                      ),
                    if (RegExp(
                      r'\.(png|jpe?g|heic|webp)$',
                      caseSensitive: false,
                    ).hasMatch(draft['name'] as String))
                      TextButton.icon(
                        onPressed: busy ? null : () => run(addEmail),
                        icon: const Icon(Icons.email_outlined),
                        label: Text(t('Add the original email', '원본 이메일 추가')),
                      ),
                    if (!widget.stagingOnly)
                      ProofDateChoice(
                        draft: draft,
                        chosen: dates[draft['id']],
                        onChanged: busy
                            ? null
                            : (choice) => setState(
                                () => dates[draft['id'] as String] = choice,
                              ),
                      ),
                    TextButton(
                      onPressed: busy ? null : () => run(() => save(draft)),
                      child: Text(
                        widget.stagingOnly
                            ? t('Place in evidence space', '증거 공간에 넣기')
                            : t('Save to case', '사건에 저장'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (drafts.isNotEmpty)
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
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy
                  ? null
                  : widget.stagingOnly
                  ? () => run(closeSpace)
                  : () => Navigator.pop(context),
              child: Text(t('Done', '완료')),
            ),
          ),
        ],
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
