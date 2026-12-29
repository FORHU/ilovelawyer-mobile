import 'package:flutter/material.dart';

import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import '../cases/client_shell.dart';
import 'document_views.dart' show fileDay;
import 'documents_repository.dart';

// What others said about a file, under its Feed post: the assistant's question when it was added
// and the client's tap answer (B4), then each lawyer's comments with the client's answers and a
// reply box while that lawyer is still on the case (B6).

/// "✦ The assistant asked …" and the client's answer, once they've answered.
class FeedQuestion extends StatelessWidget {
  const FeedQuestion({super.key, required this.file});
  final EvidenceFile file;
  @override
  Widget build(BuildContext context) {
    final question = file.question, answer = file.answer;
    if (question == null || answer == null) return const SizedBox.shrink();
    final b = Brand.of(context);
    return Column(
      key: ValueKey('feed-question-${file.id}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label(context, '✦ The assistant asked', '✦ AI의 질문'),
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: b.accent,
          ),
        ),
        const SizedBox(height: 2),
        Text(question, style: TextStyle(fontSize: 13.5, color: b.text)),
        const SizedBox(height: 2),
        Text(
          label(context, 'You answered: $answer', '내 답변: $answer'),
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: b.text,
          ),
        ),
      ],
    );
  }
}

/// The lawyers' comments on one file, each with the client's answers under it, and Reply while
/// that lawyer is still on the case.
class FeedComments extends StatefulWidget {
  const FeedComments({
    super.key,
    required this.documentId,
    required this.comments,
    required this.onReply,
  });
  final String documentId;

  /// This file's comments, oldest first.
  final List<DocumentComment> comments;

  /// Sends the client's answer to [to]. Throws when the API refuses: an [ApiException] with
  /// DOCUMENT_COMMENTS_CLOSED once that lawyer is off the case.
  final Future<void> Function(DocumentComment to, String body) onReply;

  @override
  State<FeedComments> createState() => _FeedCommentsState();
}

/// The longest answer the API takes.
const commentMaxLength = 2000;

class _FeedCommentsState extends State<FeedComments> {
  final _text = TextEditingController();
  String? _replyingTo, _error;
  bool _sending = false;

  /// Comments the API said can't be answered any more, since the list was loaded.
  final _closed = <String>{};

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String t(String en, String ko) => label(context, en, ko);

  Future<void> _send(DocumentComment to) async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onReply(to, body);
      if (!mounted) return;
      _text.clear();
      setState(() => _replyingTo = null);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (e.code == 'DOCUMENT_COMMENTS_CLOSED') {
          _closed.add(to.id);
          _replyingTo = null;
        } else {
          _error = t(
            'Couldn’t send your answer. Try again.',
            '답변을 보내지 못했습니다. 다시 시도하세요.',
          );
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = t(
            'Couldn’t send your answer. Try again.',
            '답변을 보내지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final asked = [
      for (final c in widget.comments)
        if (c.byLawyer) c,
    ];
    if (asked.isEmpty) return const SizedBox.shrink();
    return Column(
      key: ValueKey('feed-comments-${widget.documentId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in asked) ...[const SizedBox(height: 8), _thread(c)],
      ],
    );
  }

  Widget _thread(DocumentComment c) {
    final b = Brand.of(context);
    final answers = [
      for (final r in widget.comments)
        if (!r.byLawyer && r.replyTo == c.id) r,
    ];
    final open = c.canReply && !_closed.contains(c.id);
    final small = TextStyle(fontSize: 12, color: b.muted);
    return Container(
      key: ValueKey('comment-${c.id}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: b.accent.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: c.author.isEmpty ? t('Your lawyer', '변호사') : c.author,
                  style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
                ),
                TextSpan(
                  text: [
                    '',
                    t('your lawyer', '담당 변호사'),
                    if (c.createdAt case final at?) fileDay(context, at),
                  ].join(' · '),
                  style: small,
                ),
              ],
            ),
            style: const TextStyle(fontSize: 12.5),
          ),
          const SizedBox(height: 3),
          Text(
            c.body,
            style: TextStyle(fontSize: 14, height: 1.45, color: b.text),
          ),
          for (final r in answers)
            Padding(
              key: ValueKey('comment-${r.id}'),
              padding: const EdgeInsets.only(left: 12, top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('You', '나'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: b.text,
                    ),
                  ),
                  Text(
                    r.body,
                    style: TextStyle(fontSize: 14, height: 1.45, color: b.text),
                  ),
                ],
              ),
            ),
          if (_replyingTo == c.id) ...[
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('comment-reply-field-${c.id}'),
              controller: _text,
              enabled: !_sending,
              autofocus: true,
              minLines: 1,
              maxLines: 5,
              maxLength: commentMaxLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: t('Answer your lawyer', '변호사에게 답하기'),
                isDense: true,
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(fontSize: 12.5, color: b.danger)),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  key: ValueKey('comment-cancel-${c.id}'),
                  onPressed: _sending
                      ? null
                      : () => setState(() {
                          _replyingTo = null;
                          _error = null;
                        }),
                  child: Text(t('Cancel', '취소')),
                ),
                ListenableBuilder(
                  listenable: _text,
                  builder: (context, _) => FilledButton(
                    key: ValueKey('comment-send-${c.id}'),
                    onPressed: _sending || _text.text.trim().isEmpty
                        ? null
                        : () => _send(c),
                    child: Text(
                      _sending ? t('Sending…', '보내는 중…') : t('Send', '보내기'),
                    ),
                  ),
                ),
              ],
            ),
          ] else if (open)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: ValueKey('comment-reply-${c.id}'),
                onPressed: () => setState(() {
                  _text.clear();
                  _replyingTo = c.id;
                  _error = null;
                }),
                child: Text(t('Reply', '답하기')),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Text(
                t(
                  'This lawyer is no longer on your case, so you can’t answer here.',
                  '이 변호사는 더 이상 사건을 맡고 있지 않아 여기서 답할 수 없습니다.',
                ),
                key: ValueKey('comment-closed-${c.id}'),
                style: small,
              ),
            ),
        ],
      ),
    );
  }
}
