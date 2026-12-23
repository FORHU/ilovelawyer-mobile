import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/network/api_client.dart';
import '../../design_system/status_tag.dart';
import '../../design_system/theme.dart';
import 'documents_repository.dart';

// The client's Gmail, read-only, as the client web app's gmail-import-modal.tsx,
// suggestions-view.tsx and add-to-case-panel.tsx. Search it (or, where the AI is open, let the
// AI suggest emails about the case), open an email, and tick the email itself (as a PDF) and any
// attachments. Two ways in: the proof flow stages them as drafts to review
// (/evidence/drafts/gmail); the Documents tab adds them to the case straight away (/gmail-imports).

/// Opened from proof: what's ticked becomes drafts to review. True when something was staged.
Future<bool> pickProofEmail(
  BuildContext context,
  DocumentsRepository documents,
  String caseId,
  String? suggestionId, {
  String? tenant,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GmailEmailPage(
          documents: documents,
          caseId: caseId,
          suggestionId: suggestionId,
          tenant: tenant,
        ),
      ),
    ) ??
    false;

/// Opened from Documents: what's ticked is added to the case. True when something was added.
/// With [missingEvidenceId], what's added answers that evidence gap.
Future<bool> importFromGmail(
  BuildContext context,
  DocumentsRepository documents,
  String caseId, {
  required String tenant,
  String? missingEvidenceId,
}) async =>
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GmailEmailPage(
          documents: documents,
          caseId: caseId,
          suggestionId: missingEvidenceId,
          tenant: tenant,
          import: true,
        ),
      ),
    ) ??
    false;

/// Gmail is offered on the UK and PH sites; KR clients add a saved copy of an email instead.
bool gmailOffered(String? tenant) => tenant == 'UK' || tenant == 'PH';

/// "Suggest by AI" is the AI's, so only where it's open and Gmail is offered: the UK.
bool gmailSuggestionsOffered(String? tenant) => tenant == 'UK';

/// The one-time explanation before the first Gmail search: seen once on this phone.
const gmailConsentKey = 'gmailConsentSeen';

Future<bool> _consentSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(gmailConsentKey) ??
        false;
  } catch (_) {
    return false;
  }
}

String _extensionOf(String name) =>
    name.contains('.') ? name.split('.').last.toLowerCase() : '';

class GmailEmailPage extends StatefulWidget {
  const GmailEmailPage({
    super.key,
    required this.documents,
    required this.caseId,
    this.suggestionId,
    this.tenant,
    this.import = false,
  });
  final DocumentsRepository documents;
  final String caseId;
  final String? suggestionId;
  final String? tenant;

  /// Adds to the case straight away, rather than staging proof drafts.
  final bool import;
  @override
  State<GmailEmailPage> createState() => _EmailState();
}

enum _View { search, suggestions, message }

class _EmailState extends State<GmailEmailPage> {
  final query = TextEditingController();
  final parts = <String>{};
  List<Map<String, dynamic>> rows = [];
  Map<String, dynamic>? message;
  _View view = _View.search;

  /// "Suggest by AI": its matches and how many emails it looked at, kept until asked again.
  List<Map<String, dynamic>>? matches;
  int searched = 0;

  /// The file types a case takes (GET /client/limits); null until known, when nothing's held back.
  Set<String>? extensions;

  /// The documents an import added.
  List<Map<String, dynamic>>? added;
  bool busy = false, includeEmail = true, needsConnection = false;
  String? error;

  /// Whether the one-time explanation was seen (null while it's checked), and whether it was
  /// seen just now, so the connect step needn't repeat it.
  bool? consented;
  bool justConsented = false;

  /// The emails ticked in the list, to add all at once without opening each.
  final ticked = <String>{};

  /// The design's quick filters, as Gmail search operators.
  bool withFiles = false, lastYear = false, hidePromotions = false;
  String get gmailQuery => [
    query.text.trim(),
    if (withFiles) 'has:attachment',
    if (lastYear) 'newer_than:1y',
    if (hidePromotions) '-category:promotions',
  ].where((part) => part.isNotEmpty).join(' ');
  String t(String en, String ko) =>
      Localizations.localeOf(context).languageCode == 'ko' ? ko : en;
  String get casePath => '/client/cases/${Uri.encodeComponent(widget.caseId)}';

  @override
  void initState() {
    super.initState();
    // Nothing is read from Gmail until the client has seen what we do with it.
    _consentSeen().then((seen) {
      if (!mounted) return;
      setState(() => consented = seen);
      if (seen) search();
    });
    widget.documents
        .request('GET', '/client/limits')
        .then(
          (v) {
            final list = v is Map && v['upload'] is Map
                ? v['upload']['extensions']
                : null;
            if (list is List && mounted) {
              setState(() => extensions = {...list.whereType<String>()});
            }
          },
          onError: (_) {
            // Unknown: offer every attachment; the API still checks.
          },
        );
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
      '/client/gmail/messages?limit=20&q=${Uri.encodeQueryComponent(gmailQuery)}',
    );
    if (mounted) {
      setState(
        () =>
            rows = (response['messages'] as List).cast<Map<String, dynamic>>(),
      );
    }
  });

  /// Shows the AI's suggestions, asking for them the first time (or again with [again]).
  Future<void> suggest({bool again = false}) async {
    setState(() => view = _View.suggestions);
    if (matches != null && !again) return;
    await run(() async {
      final data = await widget.documents.request(
        'POST',
        '$casePath/gmail-suggestions',
      );
      if (!mounted) return;
      setState(() {
        matches = data is Map && data['matches'] is List
            ? (data['matches'] as List)
                  .whereType<Map>()
                  .map((m) => m.cast<String, dynamic>())
                  .toList()
            : const [];
        searched = data is Map && data['searched'] is int
            ? data['searched'] as int
            : 0;
      });
    });
  }

  bool canAdd(Map<String, dynamic> part) {
    final known = extensions;
    return known == null ||
        known.contains(_extensionOf(part['filename'] as String? ?? ''));
  }

  List<Map<String, dynamic>> filesOf(Map<String, dynamic> m) => [
    for (final a in (m['attachments'] as List? ?? const []).whereType<Map>())
      if (a['inline'] != true) a.cast<String, dynamic>(),
  ];

  _View? from;
  Future<void> open(String id) => run(() async {
    final data = await widget.documents.request(
      'GET',
      '/client/gmail/messages/${Uri.encodeComponent(id)}',
    );
    if (mounted) {
      setState(() {
        from = view;
        view = _View.message;
        message = data;
        includeEmail = true;
        parts.clear();
        // Adding to the case starts with every attachment it can take ticked, as on the web.
        if (widget.import) {
          parts.addAll([
            for (final a in filesOf(data))
              if (canAdd(a)) a['partId'] as String,
          ]);
        }
      });
    }
  });

  Future<void> stage() => run(() async {
    final chosen = [
      for (final a in filesOf(message!))
        if (parts.contains(a['partId']) && canAdd(a)) a['partId'],
    ];
    final body = {
      'messageId': message!['id'],
      'includeEmail': includeEmail,
      'attachmentPartIds': chosen,
      'missingEvidenceId': ?widget.suggestionId,
    };
    if (!widget.import) {
      await widget.documents.request(
        'POST',
        '$casePath/evidence/drafts/gmail',
        body: body,
      );
      if (mounted) Navigator.pop(context, true);
      return;
    }
    final result = await widget.documents.request(
      'POST',
      '$casePath/gmail-imports',
      body: body,
    );
    if (mounted) {
      setState(
        () => added = result is Map && result['documents'] is List
            ? (result['documents'] as List)
                  .whereType<Map>()
                  .map((d) => d.cast<String, dynamic>())
                  .toList()
            : const [],
      );
    }
  });

  Future<void> agree() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(
        gmailConsentKey,
        true,
      );
    } catch (_) {
      // Not remembered: it's asked again next time, which is harmless.
    }
    if (!mounted) return;
    setState(() {
      consented = true;
      justConsented = true;
    });
    await search();
  }

  /// Adds every ticked email: each as a PDF with the attachments a case can take, the same
  /// choice an opened email starts with when it's added to the case.
  Future<void> addTicked() => run(() async {
    final docs = <Map<String, dynamic>>[];
    for (final id in [...ticked]) {
      final full = await widget.documents.request(
        'GET',
        '/client/gmail/messages/${Uri.encodeComponent(id)}',
      );
      final body = {
        'messageId': id,
        'includeEmail': true,
        'attachmentPartIds': [
          for (final a in filesOf((full as Map).cast<String, dynamic>()))
            if (canAdd(a)) a['partId'],
        ],
        'missingEvidenceId': ?widget.suggestionId,
      };
      final result = await widget.documents.request(
        'POST',
        widget.import
            ? '$casePath/gmail-imports'
            : '$casePath/evidence/drafts/gmail',
        body: body,
      );
      if (mounted) setState(() => ticked.remove(id));
      if (result is Map && result['documents'] is List) {
        docs.addAll(
          (result['documents'] as List).whereType<Map>().map(
            (d) => d.cast<String, dynamic>(),
          ),
        );
      }
    }
    if (!mounted) return;
    if (!widget.import) {
      Navigator.pop(context, true);
    } else {
      setState(() => added = docs);
    }
  });

  Widget row(Map<String, dynamic> row, {Widget? extra}) {
    final b = Brand.of(context);
    final id = row['id'] as String;
    final names = (row['attachmentNames'] as List? ?? const [])
        .whereType<String>()
        .toList();
    final subject = row['subject'] as String? ?? t('No subject', '제목 없음');
    return InkWell(
      key: ValueKey('gmail-row-$id'),
      onTap: busy ? null : () => open(id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    subject,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: b.text,
                    ),
                  ),
                  if (row['from'] case final String from)
                    Text(from, style: TextStyle(fontSize: 13, color: b.muted)),
                  if (names.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Icon(Icons.attach_file, size: 13, color: b.muted),
                          Expanded(
                            child: Text(
                              names.join(', '),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: b.muted),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ?extra,
                ],
              ),
            ),
            // Tick to pick it without opening it; tap the row to read it first.
            Semantics(
              label: t('Pick $subject', '$subject 선택'),
              child: Checkbox(
                key: ValueKey('gmail-tick-$id'),
                value: ticked.contains(id),
                onChanged: busy
                    ? null
                    : (on) => setState(
                        () => on == true ? ticked.add(id) : ticked.remove(id),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget matchNote(Map<String, dynamic> m) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          if (m['relevance'] == 'high')
            StatusTag(t('Likely related', '관련 가능성 높음'), tone: TagTone.ok)
          else
            StatusTag(t('Possibly related', '관련 가능성 있음')),
          if (m['reason'] case final String reason)
            Text(reason, style: TextStyle(fontSize: 12.5, color: b.text)),
        ],
      ),
    );
  }

  Widget sectionLabel(String text, Key key) => Padding(
    key: key,
    padding: const EdgeInsets.only(top: 16, bottom: 2),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: .8,
        color: Brand.of(context).muted,
      ),
    ),
  );

  Widget filters() {
    Widget chip(String key, String label, bool on, ValueChanged<bool> set) =>
        FilterChip(
          key: ValueKey(key),
          label: Text(label),
          selected: on,
          onSelected: busy
              ? null
              : (value) {
                  setState(() => set(value));
                  search();
                },
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          chip(
            'gmail-filter-attachments',
            t('Has attachments', '첨부파일 있음'),
            withFiles,
            (v) => withFiles = v,
          ),
          chip(
            'gmail-filter-recent',
            t('Last 12 months', '최근 12개월'),
            lastYear,
            (v) => lastYear = v,
          ),
          chip(
            'gmail-filter-promotions',
            t('Hide promotions', '프로모션 숨기기'),
            hidePromotions,
            (v) => hidePromotions = v,
          ),
        ],
      ),
    );
  }

  /// The search list: what the AI suggested for the case (once asked), then the other emails.
  List<Widget> listView() {
    final suggested = matches ?? const <Map<String, dynamic>>[];
    final suggestedIds = {for (final m in suggested) m['id']};
    final others = [
      for (final r in rows)
        if (!suggestedIds.contains(r['id'])) r,
    ];
    return [
      if (suggested.isNotEmpty) ...[
        sectionLabel(
          t('Suggested for your case', '사건에 맞는 추천'),
          const ValueKey('gmail-suggested-section'),
        ),
        for (final m in suggested) row(m, extra: matchNote(m)),
        if (others.isNotEmpty)
          sectionLabel(
            t('Other emails', '다른 이메일'),
            const ValueKey('gmail-other-section'),
          ),
      ],
      for (final r in others) row(r),
    ];
  }

  Widget suggestCard() {
    final b = Brand.of(context);
    return Container(
      key: const ValueKey('gmail-suggest-card'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: b.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: b.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  t(
                    'Let AI find emails about this case',
                    'AI가 이 사건에 관한 이메일을 찾도록 하기',
                  ),
                  style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            t(
              'The AI uses what it knows about your case to search your Gmail, then reads only the sender, subject and a short preview of what it finds. Nothing is added to your case until you choose it.',
              'AI가 사건에 대해 아는 내용으로 Gmail을 검색한 뒤, 찾은 이메일의 보낸 사람, 제목, 짧은 미리보기만 읽습니다. 직접 선택하기 전에는 아무것도 사건에 추가되지 않습니다.',
            ),
            style: TextStyle(fontSize: 12, height: 1.5, color: b.muted),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('gmail-suggest'),
            onPressed: busy ? null : suggest,
            icon: const Icon(Icons.auto_awesome, size: 16),
            label: Text(
              matches != null
                  ? t('See AI suggestions', 'AI 추천 보기')
                  : t('Suggest by AI', 'AI로 추천받기'),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> suggestionsView() {
    final b = Brand.of(context);
    final found = matches ?? const [];
    return [
      Row(
        children: [
          TextButton.icon(
            key: const ValueKey('gmail-back-to-search'),
            onPressed: busy ? null : () => setState(() => view = _View.search),
            icon: const Icon(Icons.arrow_back, size: 16),
            label: Text(t('Back to search', '검색으로 돌아가기')),
          ),
          const Spacer(),
          if (!busy)
            OutlinedButton.icon(
              key: const ValueKey('gmail-suggest-again'),
              onPressed: () => suggest(again: true),
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(t('Suggest again', '다시 추천받기')),
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(Icons.auto_awesome, size: 16, color: b.accent),
            const SizedBox(width: 8),
            Text(
              t('Suggested by AI', 'AI 추천'),
              style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
            ),
          ],
        ),
      ),
      if (busy)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            t(
              'Looking through your Gmail for emails about this case…\nThis can take up to half a minute.',
              'Gmail에서 이 사건에 관한 이메일을 찾고 있습니다…\n최대 30초 정도 걸릴 수 있습니다.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.6, color: b.muted),
          ),
        )
      else if (matches == null)
        const SizedBox.shrink()
      else if (found.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(
            searched > 0
                ? t(
                    'The AI didn’t find emails about this case among the $searched it looked at. Try searching yourself, or tell the AI more about who’s involved.',
                    'AI가 살펴본 이메일 $searched개 중에서 이 사건에 관한 이메일을 찾지 못했습니다. 직접 검색하거나, 관련된 사람에 대해 AI에게 더 알려 주세요.',
                  )
                : t(
                    'The AI didn’t find emails about this case. Try searching yourself, or tell the AI more about who’s involved.',
                    'AI가 이 사건에 관한 이메일을 찾지 못했습니다. 직접 검색하거나, 관련된 사람에 대해 AI에게 더 알려 주세요.',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, height: 1.6, color: b.muted),
          ),
        )
      else ...[
        Text(
          t(
            '${found.length} of the $searched emails it looked at. The AI can miss emails or include unrelated ones, so check before adding.',
            '살펴본 이메일 $searched개 중 ${found.length}개입니다. AI가 이메일을 놓치거나 관련 없는 이메일을 포함할 수 있으니 추가하기 전에 확인하세요.',
          ),
          style: TextStyle(fontSize: 12, color: b.muted),
        ),
        for (final m in found) row(m, extra: matchNote(m)),
      ],
    ];
  }

  List<Widget> messageView(Map<String, dynamic> selected) {
    final b = Brand.of(context);
    final files = filesOf(selected);
    final chosen = [
      for (final a in files)
        if (parts.contains(a['partId']) && canAdd(a)) a,
    ];
    final count = (includeEmail ? 1 : 0) + chosen.length;
    Widget option({
      required Key key,
      required bool checked,
      required bool enabled,
      required ValueChanged<bool> onChanged,
      required IconData icon,
      required String title,
      required String detail,
    }) => InkWell(
      key: key,
      onTap: busy || !enabled ? null : () => onChanged(!checked),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Checkbox(
                value: checked,
                onChanged: busy || !enabled
                    ? null
                    : (v) => onChanged(v ?? false),
              ),
            ),
            Icon(icon, size: 16, color: b.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                checked: checked,
                enabled: enabled,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(color: enabled ? b.text : b.muted),
                    ),
                    Text(
                      detail,
                      style: TextStyle(fontSize: 12, color: b.muted),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const ValueKey('gmail-back'),
          onPressed: busy
              ? null
              : () => setState(() {
                  view = from ?? _View.search;
                  message = null;
                }),
          icon: const Icon(Icons.arrow_back, size: 16),
          label: Text(
            from == _View.suggestions
                ? t('Back to suggestions', '추천 목록으로')
                : t('Back to messages', '메시지 목록'),
          ),
        ),
      ),
      Text(
        selected['subject'] as String? ?? t('Email message', '이메일'),
        style: display(19).copyWith(color: b.text),
      ),
      if (selected['from'] case final String sender)
        Text(sender, style: TextStyle(fontSize: 13, color: b.muted)),
      const SizedBox(height: 14),
      Text(
        widget.import
            ? t('Add to this case', '이 사건에 추가')
            : t('Add to proof drafts', '증거 초안에 추가'),
        style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
      ),
      Text(
        t(
          'Only what you tick is copied into the case, each as its own document.',
          '선택한 항목만 각각 별도의 서류로 사건에 복사됩니다.',
        ),
        style: TextStyle(fontSize: 12, color: b.muted),
      ),
      const SizedBox(height: 6),
      option(
        key: const ValueKey('gmail-include-email'),
        checked: includeEmail,
        enabled: true,
        onChanged: (v) => setState(() => includeEmail = v),
        icon: Icons.description_outlined,
        title: t('The email, as a PDF', '이메일 (PDF)'),
        detail: t(
          'From, To, Cc, Bcc, date, subject and the full text',
          '보낸 사람, 받는 사람, 참조, 숨은 참조, 날짜, 제목, 본문 전체',
        ),
      ),
      for (final a in files)
        option(
          key: ValueKey('gmail-part-${a['partId']}'),
          checked: canAdd(a) && parts.contains(a['partId']),
          enabled: canAdd(a),
          onChanged: (on) => setState(
            () => on
                ? parts.add(a['partId'] as String)
                : parts.remove(a['partId']),
          ),
          icon: Icons.attach_file,
          title: a['filename'] as String? ?? '',
          detail: [
            if (a['size'] is int) formatBytes(a['size'] as int),
            if (!canAdd(a))
              t(
                'This file type can’t be added to a case',
                '이 형식의 파일은 사건에 추가할 수 없습니다',
              ),
          ].join(' · '),
        ),
      const SizedBox(height: 12),
      FilledButton(
        key: const ValueKey('gmail-add'),
        onPressed: busy || count == 0 ? null : stage,
        child: Text(
          !widget.import
              ? t('Add to proof drafts', '증거 초안에 추가')
              : busy
              ? t('Adding…', '추가 중…')
              : count == 0
              ? t('Add to case', '사건에 추가')
              : t('Add $count to case', '$count개를 사건에 추가'),
        ),
      ),
    ];
  }

  List<Widget> addedView(List<Map<String, dynamic>> docs) {
    final b = Brand.of(context);
    return [
      Row(
        children: [
          Icon(Icons.check_circle_outline, color: b.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              t(
                docs.length == 1
                    ? 'Added 1 document to this case'
                    : 'Added ${docs.length} documents to this case',
                '이 사건에 서류 ${docs.length}개를 추가했습니다',
              ),
              style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
            ),
          ),
        ],
      ),
      for (final d in docs)
        Padding(
          padding: const EdgeInsets.only(left: 32, top: 4),
          child: Text(
            d['name'] as String? ?? '',
            style: TextStyle(fontSize: 13, color: b.muted),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(left: 32, top: 8),
        child: Text(
          t(
            'They’re in Documents now, and the AI can use them once they’ve been read.',
            '이제 서류 탭에 있으며, 읽기가 끝나면 AI가 사용할 수 있습니다.',
          ),
          style: TextStyle(fontSize: 12, color: b.muted),
        ),
      ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('gmail-done'),
        onPressed: () => Navigator.pop(context, true),
        child: Text(t('Done', '완료')),
      ),
    ];
  }

  /// The design's "Find emails about your case" step: what connecting Gmail does and doesn't
  /// do, then the button that connects it.
  List<Widget> promises() {
    final b = Brand.of(context);
    Widget promise(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.check, size: 18, color: b.success),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 14.5, height: 1.45, color: b.text),
            ),
          ),
        ],
      ),
    );
    return [
      promise(
        t(
          'Read-only. We never send, delete or change your email.',
          '읽기 전용이에요. 이메일을 보내거나 지우거나 바꾸지 않아요.',
        ),
      ),
      promise(t('We search only when you ask.', '요청하실 때만 검색해요.')),
      promise(
        t('Only the emails you pick go into your case.', '고르신 이메일만 사건에 들어가요.'),
      ),
      promise(
        t(
          'You can disconnect Gmail at any time in Settings.',
          '설정에서 언제든지 Gmail 연결을 해제할 수 있어요.',
        ),
      ),
    ];
  }

  Widget title(String text, Key key) => Text(
    text,
    key: key,
    style: display(22).copyWith(color: Brand.of(context).text),
  );

  /// Shown once, before the first search: the four promises, then Continue.
  List<Widget> consentView() => [
    title(
      t('Find emails about your case', '사건과 관련된 이메일 찾기'),
      const ValueKey('gmail-consent-title'),
    ),
    const SizedBox(height: 14),
    ...promises(),
    const SizedBox(height: 8),
    FilledButton(
      key: const ValueKey('gmail-consent-continue'),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
      onPressed: agree,
      child: Text(t('Continue', '계속')),
    ),
  ];

  List<Widget> connectView() {
    return [
      title(
        t('Find emails about your case', '사건과 관련된 이메일 찾기'),
        const ValueKey('gmail-connect-title'),
      ),
      const SizedBox(height: 14),
      // Just agreed to these a moment ago: don't repeat them.
      if (!justConsented) ...promises(),
      const SizedBox(height: 8),
      FilledButton(
        key: const ValueKey('gmail-connect'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        onPressed: busy
            ? null
            : () async {
                await context.push('/settings?section=connected-accounts');
                if (mounted) await search();
              },
        child: Text(t('Connect Gmail', 'Gmail 연결')),
      ),
    ];
  }

  Widget? pickedFooter() {
    final count = ticked.length;
    if (count == 0 || added != null || view == _View.message) return null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          key: const ValueKey('gmail-add-picked'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: busy ? null : addTicked,
          child: Text(
            busy
                ? t('Adding…', '추가 중…')
                : widget.import
                ? (count == 1
                      ? t('Add 1 email to case', '이메일 1개를 사건에 추가')
                      : t('Add $count emails to case', '이메일 $count개를 사건에 추가'))
                : (count == 1
                      ? t('Add 1 email', '이메일 1개 추가')
                      : t('Add $count emails', '이메일 $count개 추가')),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = message;
    final done = added;
    return PopScope(
      canPop: done == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && done != null) Navigator.pop(context, true);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.import
                ? t('Find emails in Gmail', 'Gmail에서 이메일 찾기')
                : t('Add email', '이메일 추가'),
          ),
        ),
        bottomNavigationBar: pickedFooter(),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (busy && view != _View.suggestions)
                const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    error!,
                    key: const ValueKey('gmail-error'),
                    style: TextStyle(color: Brand.of(context).danger),
                  ),
                ),
              if (consented == false)
                ...consentView()
              else if (consented == null)
                const SizedBox.shrink()
              else ...[
                if (needsConnection) ...connectView(),
                if (done != null)
                  ...addedView(done)
                else if (view == _View.message && selected != null)
                  ...messageView(selected)
                else if (view == _View.suggestions)
                  ...suggestionsView()
                else if (!needsConnection) ...[
                  if (gmailSuggestionsOffered(widget.tenant)) suggestCard(),
                  TextField(
                    key: const ValueKey('gmail-search'),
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
                  filters(),
                  if (!busy && error == null && rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(t('No matching messages', '일치하는 이메일이 없습니다')),
                    ),
                  ...listView(),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
