import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/network/api_client.dart';
import 'documents_repository.dart';

Future<bool> pickProofEmail(
  BuildContext context,
  DocumentsRepository documents,
  String caseId,
  String? suggestionId,
) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _ProofEmailPage(
          documents: documents,
          caseId: caseId,
          suggestionId: suggestionId,
        ),
      ),
    ) ??
    false;

class _ProofEmailPage extends StatefulWidget {
  const _ProofEmailPage({
    required this.documents,
    required this.caseId,
    required this.suggestionId,
  });
  final DocumentsRepository documents;
  final String caseId;
  final String? suggestionId;
  @override
  State<_ProofEmailPage> createState() => _EmailState();
}

class _EmailState extends State<_ProofEmailPage> {
  final query = TextEditingController();
  final parts = <String>{};
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? message;
  bool busy = false, includeEmail = true, needsConnection = false;
  String? error;
  String t(String en, String ko) =>
      Localizations.localeOf(context).languageCode == 'ko' ? ko : en;
  @override
  void initState() {
    super.initState();
    search();
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      needsConnection = false;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(() {
          needsConnection =
              e is ApiException &&
              const {
                'GMAIL_NOT_CONNECTED',
                'GMAIL_RECONNECT_REQUIRED',
                'GMAIL_CONSENT_REQUIRED',
                'CONSENT_REQUIRED',
              }.contains(e.code);
          error = e is ApiException
              ? e.message
              : t(
                  'Unable to load email. Please try again.',
                  '이메일을 불러오지 못했습니다. 다시 시도해 주세요.',
                );
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> search() => run(() async {
    final response = await widget.documents.request(
      'GET',
      '/client/gmail/messages?limit=20&q=${Uri.encodeQueryComponent(query.text.trim())}',
    );
    if (mounted) {
      setState(
        () =>
            rows = (response['messages'] as List).cast<Map<String, dynamic>>(),
      );
    }
  });
  Future<void> open(String id) => run(() async {
    final data = await widget.documents.request(
      'GET',
      '/client/gmail/messages/${Uri.encodeComponent(id)}',
    );
    if (mounted) {
      setState(() {
        message = data;
        includeEmail = true;
        parts.clear();
      });
    }
  });
  Future<void> stage() => run(() async {
    await widget.documents.request(
      'POST',
      '/client/cases/${Uri.encodeComponent(widget.caseId)}/evidence/drafts/gmail',
      body: {
        'messageId': message!['id'],
        'includeEmail': includeEmail,
        'attachmentPartIds': parts.toList(),
        'missingEvidenceId': ?widget.suggestionId,
      },
    );
    if (mounted) Navigator.pop(context, true);
  });
  @override
  Widget build(BuildContext context) {
    final selected = message;
    return Scaffold(
      appBar: AppBar(title: Text(t('Add email', '이메일 추가'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            if (needsConnection)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () async {
                        await context.push(
                          '/settings?section=connected-accounts',
                        );
                        if (mounted) await search();
                      },
                child: Text(t('Connect Gmail', 'Gmail 연결')),
              ),
            if (selected == null) ...[
              TextField(
                controller: query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => search(),
                decoration: InputDecoration(
                  labelText: t('Search Gmail', 'Gmail 검색'),
                  suffixIcon: IconButton(
                    onPressed: busy ? null : search,
                    icon: const Icon(Icons.search),
                  ),
                ),
              ),
              if (!busy && error == null && rows.isEmpty)
                Text(t('No matching messages', '일치하는 이메일이 없습니다')),
              for (final row in rows)
                ListTile(
                  title: Text(
                    row['subject'] as String? ?? t('No subject', '제목 없음'),
                  ),
                  subtitle: Text(row['from'] as String? ?? ''),
                  onTap: busy ? null : () => open(row['id'] as String),
                ),
            ] else ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: busy ? null : () => setState(() => message = null),
                  child: Text(t('Back to messages', '메시지 목록')),
                ),
              ),
              CheckboxListTile(
                title: Text(
                  selected['subject'] as String? ?? t('Email message', '이메일'),
                ),
                subtitle: Text(selected['from'] as String? ?? ''),
                value: includeEmail,
                onChanged: busy
                    ? null
                    : (v) => setState(() => includeEmail = v ?? false),
              ),
              for (final part
                  in (selected['attachments'] as List? ?? [])
                      .cast<Map<String, dynamic>>()
                      .where((a) => a['inline'] != true))
                CheckboxListTile(
                  title: Text(part['filename'] as String),
                  value: parts.contains(part['partId']),
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          if (v == true) {
                            parts.add(part['partId'] as String);
                          } else {
                            parts.remove(part['partId']);
                          }
                        }),
                ),
              FilledButton(
                onPressed: busy || (!includeEmail && parts.isEmpty)
                    ? null
                    : stage,
                child: Text(t('Add to proof drafts', '증거 초안에 추가')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
