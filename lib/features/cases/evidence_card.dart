import 'dart:io' show File;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import '../documents/staged_proof.dart';

/// Where an item is: on the case already, explained, or waiting for the client's words.
enum ProofStatus { needsNote, explained, uploaded }

/// Saves the client's tap answer to the AI's question about a staged file (backend B4), or null
/// to take it back, at `PUT [draftsPath]/<id>/answer`. The card shows it at once: [update] makes
/// each change (the screen's setState, when still mounted). If the API refuses, the question goes
/// back as it was and the error is rethrown for the screen to show.
Future<void> answerProofQuestion(
  Map<String, dynamic> draft,
  String? answer, {
  required Future<dynamic> Function(String method, String path, {Object? body})
  request,
  required String draftsPath,
  required void Function(VoidCallback change) update,
}) async {
  final before = draft['question'];
  if (before is! Map) return;
  update(() => draft['question'] = {...before, 'answer': answer});
  try {
    final result = await request(
      'PUT',
      '$draftsPath/${Uri.encodeComponent(draft['id'] as String)}/answer',
      body: {'answer': answer},
    );
    final saved = result is Map ? result['question'] : null;
    if (saved is Map) update(() => draft['question'] = saved);
  } catch (_) {
    update(() => draft['question'] = before);
    rethrow;
  }
}

/// Copies the AI's question and description from [latest] (the drafts as the API lists them now)
/// onto the same drafts in [shown] that have no question yet: the AI writes them a few seconds
/// after an upload. Returns whether any arrived.
bool takeProofQuestions(List<Map<String, dynamic>> shown, Iterable latest) {
  var arrived = false;
  for (final row in latest.whereType<Map>()) {
    if (row['question'] == null) continue;
    final draft = shown.where((d) => d['id'] == row['id']).firstOrNull;
    if (draft == null || draft['question'] != null) continue;
    draft['question'] = row['question'];
    draft['aiDescription'] = row['aiDescription'];
    arrived = true;
  }
  return arrived;
}

/// The assistant's question about an item (backend B4): its text, the tap answers, and the
/// answer chosen. The block hides when there is none (the AI found nothing to ask, or hasn't yet).
class ProofQuestion {
  const ProofQuestion(this.text, this.answers, {this.answer});
  final String text;
  final List<String> answers;
  final String? answer;

  static ProofQuestion? from(Object? json) {
    if (json is! Map) return null;
    final text = json['text'];
    final answers = json['answers'];
    if (text is! String || text.isEmpty || answers is! List) return null;
    return ProofQuestion(
      text,
      answers.whereType<String>().toList(),
      answer: json['answer'] as String?,
    );
  }
}

/// One piece of proof as a card that opens in place: the thumbnail (opens the viewer), its
/// name, where it came from and when, and a status dot. Open, it asks "What is this?" with
/// starter chips for its kind, then the assistant's question and the AI's description where
/// there are any, and for a screenshot "Find the original email". Done collapses it.
class EvidenceCard extends StatefulWidget {
  const EvidenceCard({
    super.key,
    required this.item,
    required this.open,
    required this.onToggle,
    required this.korean,
    this.status,
    this.note,
    this.onNoteChanged,
    this.onDone,
    this.onView,
    this.onFindEmail,
    this.onDictate,
    this.onAnswer,
    this.onRemove,
    this.extra,
    this.action,
    this.enabled = true,
    this.noteRevision = 0,
  });

  /// The draft or document: id, name, note, source, createdAt, and (backend B4) question
  /// and aiDescription.
  final Map<String, dynamic> item;
  final bool open, korean, enabled;
  final VoidCallback onToggle;
  final ProofStatus? status;

  /// The note as edited so far; defaults to the item's own.
  final String? note;
  final ValueChanged<String>? onNoteChanged;

  /// Done: the note is kept and the card closes (the screen opens the next one).
  final VoidCallback? onDone;
  final VoidCallback? onView, onFindEmail, onDictate, onRemove;
  final ValueChanged<String?>? onAnswer;

  /// Shown under the note, e.g. the date choice.
  final Widget? extra;

  /// Replaces Done, e.g. "Save to case".
  final Widget? action;

  /// Bumped when the note was replaced from outside (dictation), to refill the box.
  final int noteRevision;

  @override
  State<EvidenceCard> createState() => _EvidenceCardState();
}

class _EvidenceCardState extends State<EvidenceCard> {
  late final note = TextEditingController(text: current);
  bool changing = false;

  String get id => widget.item['id'] as String;
  String get name => widget.item['name'] as String? ?? '';
  String get current => widget.note ?? widget.item['note'] as String? ?? '';
  ProofKind get kind =>
      proofKindOf(name, source: widget.item['source'] as String?);
  String t(String en, String ko) => widget.korean ? ko : en;

  @override
  void didUpdateWidget(EvidenceCard old) {
    super.didUpdateWidget(old);
    if (old.noteRevision != widget.noteRevision && note.text != current) {
      note.text = current;
    }
  }

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  ProofStatus get status =>
      widget.status ??
      (current.trim().isNotEmpty
          ? ProofStatus.explained
          : ProofStatus.needsNote);

  List<String> get starters => switch (kind) {
    ProofKind.photo => [
      t('This shows ', '이 사진은 '),
      t('I took this on ', '찍은 날짜는 '),
      t('This is a screenshot of ', '이것은 다음 화면의 캡처예요: '),
    ],
    ProofKind.video => [
      t('This video shows ', '이 영상은 '),
      t('I recorded this on ', '녹화한 날짜는 '),
    ],
    ProofKind.audio => [
      t('This is a recording of ', '이것은 다음의 녹음이에요: '),
      t('The people speaking are ', '말하는 사람은 '),
    ],
    ProofKind.email => [
      t('This email is from ', '이 메일은 다음 사람이 보냈어요: '),
      t('They sent this after ', '이 메일을 받은 건 '),
    ],
    ProofKind.document => [
      t('This is my ', '이것은 제 '),
      t('I got this on ', '받은 날짜는 '),
      t('It matters because ', '중요한 이유는 '),
    ],
  };

  void write(String value) {
    widget.onNoteChanged?.call(value);
    setState(() {});
  }

  void start(String phrase) {
    final text = note.text.trimRight();
    note.text = text.isEmpty ? phrase : '$text $phrase';
    note.selection = TextSelection.collapsed(offset: note.text.length);
    write(note.text);
  }

  String get sourceLine {
    final from = switch (widget.item['source']) {
      'GMAIL' => 'Gmail',
      _ => switch (kind) {
        ProofKind.photo => t('Photo', '사진'),
        ProofKind.video => t('Video', '동영상'),
        ProofKind.audio => t('Recording', '녹음'),
        ProofKind.email => t('Email', '이메일'),
        ProofKind.document => t('File', '파일'),
      },
    };
    final created = DateTime.tryParse(
      widget.item['createdAt'] as String? ?? '',
    );
    if (created == null) return from;
    final local = created.toLocal();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final date = widget.korean
        ? '${local.month}월 ${local.day}일'
        : '${local.day} ${months[local.month - 1]}';
    return '$from · $date';
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final question = ProofQuestion.from(widget.item['question']);
    final ai = widget.item['aiDescription'] as String?;
    final (dot, label) = switch (status) {
      ProofStatus.needsNote => (b.accent, t('Needs a note', '메모 필요')),
      ProofStatus.explained => (b.success, t('Explained', '설명 완료')),
      ProofStatus.uploaded => (b.muted, t('Uploaded', '업로드됨')),
    };
    return Padding(
      key: ValueKey('evidence-card-$id'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: b.canvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: widget.open ? b.accent.withValues(alpha: .6) : b.line,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              key: ValueKey('evidence-toggle-$id'),
              borderRadius: BorderRadius.circular(16),
              onTap: widget.enabled ? widget.onToggle : null,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    _Thumb(
                      key: ValueKey('evidence-thumb-$id'),
                      id: id,
                      kind: kind,
                      onTap: widget.onView,
                      label: t('Open $name', '$name 열기'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: b.text,
                            ),
                          ),
                          Text(
                            sourceLine,
                            style: TextStyle(fontSize: 12.5, color: b.muted),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: dot,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                label,
                                key: ValueKey('note-status-$id'),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: dot,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (widget.onRemove != null)
                      IconButton(
                        key: ValueKey('evidence-remove-$id'),
                        tooltip: t('Remove from evidence space', '증거 공간에서 제거'),
                        icon: Icon(Icons.close, size: 18, color: b.muted),
                        onPressed: widget.enabled ? widget.onRemove : null,
                      ),
                    Icon(
                      widget.open ? Icons.expand_less : Icons.expand_more,
                      color: b.faint,
                    ),
                  ],
                ),
              ),
            ),
            if (widget.open)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t(
                        'What is this? In your own words',
                        '이건 무엇인가요? 편하게 적어 주세요',
                      ),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: b.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      key: ValueKey('evidence-note-$id'),
                      controller: note,
                      enabled: widget.enabled,
                      maxLength: 500,
                      minLines: 3,
                      maxLines: 6,
                      onChanged: write,
                      decoration: InputDecoration(
                        hintText: t(
                          'Who, what and when. A sentence is enough.',
                          '누가, 무엇을, 언제. 한 문장이면 충분해요.',
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (i, phrase) in starters.indexed)
                          _Pill(
                            key: ValueKey('evidence-starter-$id-$i'),
                            label: '${phrase.trim()}…',
                            onTap: widget.enabled ? () => start(phrase) : null,
                          ),
                        if (widget.onDictate != null)
                          _Pill(
                            key: ValueKey('evidence-dictate-$id'),
                            icon: Icons.mic_none,
                            label: t('Say it', '말로 하기'),
                            onTap: widget.enabled ? widget.onDictate : null,
                          ),
                      ],
                    ),
                    if (question != null) ...[
                      const SizedBox(height: 14),
                      _Spark(t('The assistant asks', '어시스턴트의 질문')),
                      const SizedBox(height: 4),
                      Text(
                        question.text,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.45,
                          color: b.text,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (question.answer != null && !changing)
                        Row(
                          children: [
                            Icon(
                              Icons.check_circle,
                              size: 16,
                              color: b.success,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                question.answer!,
                                style: TextStyle(fontSize: 14, color: b.text),
                              ),
                            ),
                            TextButton(
                              key: ValueKey('evidence-answer-change-$id'),
                              onPressed: widget.enabled
                                  ? () => setState(() => changing = true)
                                  : null,
                              child: Text(t('Change', '바꾸기')),
                            ),
                          ],
                        )
                      else
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final (i, answer) in question.answers.indexed)
                              _Pill(
                                key: ValueKey('evidence-answer-$id-$i'),
                                label: answer,
                                onTap: widget.enabled && widget.onAnswer != null
                                    ? () {
                                        setState(() => changing = false);
                                        widget.onAnswer!(answer);
                                      }
                                    : null,
                              ),
                          ],
                        ),
                    ],
                    if (ai != null && ai.trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _Spark(t('AI description', 'AI 설명')),
                      const SizedBox(height: 4),
                      Text(
                        ai,
                        key: ValueKey('evidence-ai-$id'),
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: b.text,
                        ),
                      ),
                      Text(
                        t(
                          'Written by AI from the file. It can be wrong: your own words count more.',
                          'AI가 파일을 보고 쓴 설명이에요. 틀릴 수 있으니 직접 쓴 설명이 더 중요해요.',
                        ),
                        style: TextStyle(fontSize: 12, color: b.muted),
                      ),
                    ],
                    if (widget.onFindEmail != null && looksLikeScreenshot(name))
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: ValueKey('evidence-find-email-$id'),
                          onPressed: widget.enabled ? widget.onFindEmail : null,
                          icon: const Icon(Icons.email_outlined, size: 18),
                          label: Text(
                            t('Find the original email', '원본 이메일 찾기'),
                          ),
                        ),
                      ),
                    ?widget.extra,
                    const SizedBox(height: 8),
                    widget.action ??
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: FilledButton(
                            key: ValueKey('evidence-done-$id'),
                            onPressed: widget.enabled ? widget.onDone : null,
                            child: Text(t('Done', '완료')),
                          ),
                        ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "✦ The assistant asks", "✦ AI description".
class _Spark extends StatelessWidget {
  const _Spark(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Text(
      '✦ $label',
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        letterSpacing: .2,
        color: b.accent,
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.label, this.onTap, this.icon});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Material(
      color: b.sunk,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: b.text),
                const SizedBox(width: 4),
              ],
              Text(label, style: TextStyle(fontSize: 13, color: b.text)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The card's 48 px thumbnail: the photo itself where this phone staged it, else the kind's
/// icon. Tapping it opens the viewer.
class _Thumb extends StatelessWidget {
  const _Thumb({
    super.key,
    required this.id,
    required this.kind,
    required this.label,
    this.onTap,
  });
  final String id, label;
  final ProofKind kind;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final local = StagedProof.instance.of(id);
    final Widget picture = kind == ProofKind.photo && local != null && !kIsWeb
        ? Image.file(
            File(local.file.path),
            fit: BoxFit.cover,
            cacheWidth: 144,
            errorBuilder: (_, _, _) => _icon(b),
          )
        : _icon(b);
    return Semantics(
      button: onTap != null,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(width: 48, height: 48, child: picture),
        ),
      ),
    );
  }

  Widget _icon(Brand b) => ColoredBox(
    color: b.accentSoft,
    child: Icon(
      switch (kind) {
        ProofKind.photo => Icons.image_outlined,
        ProofKind.video => Icons.videocam_outlined,
        ProofKind.audio => Icons.graphic_eq,
        ProofKind.email => Icons.email_outlined,
        ProofKind.document => Icons.description_outlined,
      },
      color: b.accent,
      size: 22,
    ),
  );
}
