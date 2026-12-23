import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../design_system/brand_sheet.dart';
import '../../design_system/status_tag.dart';
import '../../design_system/theme.dart';
import '../documents/documents_repository.dart';
import '../lawyers/consultation_request.dart';
import '../tour/client_tour.dart';
import 'case_repository.dart';
import 'client_shell.dart' show korean, label;
import 'intake_overview.dart' show initialsOf;

/// Where a request is, as the four stages the Lawyer tab draws: 0 requested, 1 reviewing,
/// 2 replied, 3 working. -1 when it ended without a lawyer (expired, withdrawn, closed unhired).
int lawyerStage(Map request) => switch (request['status']) {
  'REQUESTED' || 'ROUTED' => 0,
  'CLAIMED' => 1,
  'QUOTED' || 'CONFIRMED' => 2,
  'ENGAGED' => 3,
  'CLOSED' when request['engagedAt'] != null => 3,
  _ => -1,
};

/// The statuses a client can still take a request back from (the API's WITHDRAWABLE).
const withdrawable = {'REQUESTED', 'ROUTED', 'CLAIMED', 'QUOTED'};

/// The case's Lawyer tab: each request with its stage, the quotes on it, a way into the request's
/// thread and, until a lawyer is confirmed, a way to cancel it.
class LawyerTab extends StatefulWidget {
  const LawyerTab({
    super.key,
    required this.requests,
    required this.repo,
    required this.tenant,
    required this.caseId,
    required this.documents,
  });
  final List<Map> requests;
  final CaseRepository repo;
  final String tenant, caseId;
  final DocumentsRepository documents;

  @override
  State<LawyerTab> createState() => _LawyerTabState();
}

class _LawyerTabState extends State<LawyerTab> {
  late List<Map> rows = [...widget.requests];
  final busy = <String>{};

  String t(String en, String ko) => label(context, en, ko);

  bool toured = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (toured || rows.isEmpty) return;
    toured = true;
    final host = CaseTourHost.maybeOf(context);
    final ko = korean(context);
    host?.firstVisitOf(
      lawyerTourTrack,
      steps: () => lawyerTourSteps(ko: ko),
      ko: ko,
    );
  }

  Future<void> reload(String id) async {
    try {
      final fresh = await widget.repo.request(
        'GET',
        '/client/lawyer-requests/$id',
      );
      if (!mounted || fresh is! Map) return;
      setState(() {
        final i = rows.indexWhere((r) => r['id'] == id);
        if (i >= 0) rows[i] = fresh;
      });
    } catch (_) {
      // The row keeps what it showed; the next visit reads it again.
    }
  }

  Future<void> open(Map r) async {
    final id = r['id'] as String;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ConsultationRequestPage(
          request: widget.repo.request,
          tenant: widget.tenant,
          requestId: id,
          documents: widget.documents,
        ),
      ),
    );
    if (mounted) await reload(id);
  }

  Future<void> cancel(Map r) async {
    final id = r['id'] as String;
    final sure = await showBrandSheet<bool>(
      context,
      page: SheetPage(
        title: t('Cancel your request', '요청 취소'),
        body: (sheet) {
          final b = Brand.of(sheet);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  label(
                    sheet,
                    'The lawyers looking at it stop, and anything you shared with them is taken back. Your case and its documents stay as they are, and you can ask again later.',
                    '검토 중인 변호사는 더 이상 보지 않고, 공유한 내용도 회수됩니다. 사건과 문서는 그대로 남고, 나중에 다시 요청할 수 있습니다.',
                  ),
                  style: TextStyle(height: 1.5, color: b.text),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  key: const ValueKey('lawyer-cancel-confirm'),
                  style: FilledButton.styleFrom(backgroundColor: b.danger),
                  onPressed: () => Navigator.pop(sheet, true),
                  child: Text(label(sheet, 'Cancel the request', '요청 취소하기')),
                ),
                const SizedBox(height: 6),
                TextButton(
                  key: const ValueKey('lawyer-cancel-keep'),
                  onPressed: () => Navigator.pop(sheet, false),
                  child: Text(label(sheet, 'Keep it', '유지하기')),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => busy.add(id));
    try {
      final fresh = await widget.repo.request(
        'POST',
        '/client/lawyer-requests/$id/withdraw',
      );
      if (!mounted) return;
      setState(() {
        final i = rows.indexWhere((x) => x['id'] == id);
        if (i >= 0) {
          rows[i] = fresh is Map ? fresh : {...rows[i], 'status': 'WITHDRAWN'};
        }
      });
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(t('Request cancelled.', '요청을 취소했습니다.'))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            t(
              'The request couldn’t be cancelled. It may have moved on; open it to see.',
              '요청을 취소하지 못했습니다. 이미 진행되었을 수 있으니 열어서 확인하세요.',
            ),
          ),
        ),
      );
      await reload(id);
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListView(
      key: const ValueKey('lawyer-tab'),
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 32),
      children: [
        Text(t('YOUR LAWYER', '담당 변호사'), style: eyebrowStyle(context)),
        const SizedBox(height: 6),
        Text(
          t('Consultation request', '상담 요청'),
          style: display(30).copyWith(color: b.text),
        ),
        const SizedBox(height: 16),
        if (rows.isEmpty)
          GetLawyerCard(
            tenant: widget.tenant,
            onFind: () => context.push(
              '/lawyers?caseId=${Uri.encodeQueryComponent(widget.caseId)}',
            ),
          ),
        for (final (i, r) in rows.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _RequestCard(
              request: r,
              first: i == 0,
              busy: busy.contains(r['id']),
              onOpen: () => open(r),
              onCancel: () => cancel(r),
            ),
          ),
      ],
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.first,
    required this.busy,
    required this.onOpen,
    required this.onCancel,
  });
  final Map request;

  /// The first card carries the tour's targets.
  final bool first;
  final bool busy;
  final VoidCallback onOpen, onCancel;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final id = request['id'] as String;
    final status = request['status'] as String? ?? '';
    final stage = lawyerStage(request);
    final lawyer = request['lawyer'] is Map ? request['lawyer'] as Map : null;
    final name = lawyer?['name'] is String && (lawyer!['name'] as String).isNotEmpty
        ? lawyer['name'] as String
        : null;
    final host = CaseTourHost.maybeOf(context);
    Widget target(String name, Widget child) => first && host != null
        ? KeyedSubtree(key: host.keyFor(name), child: child)
        : child;

    // Every lawyer's quote on the request; older answers carry only the one `quote`.
    final quotes = <(String?, Map)>[
      if (request['lawyers'] is List)
        for (final l in (request['lawyers'] as List).whereType<Map>())
          if (l['quote'] is Map)
            (
              l['lawyer'] is Map ? l['lawyer']['name'] as String? : null,
              l['quote'] as Map,
            ),
    ];
    if (quotes.isEmpty && request['quote'] is Map) {
      quotes.add((name, request['quote'] as Map));
    }

    final (tag, tone) = switch (status) {
      'REQUESTED' || 'ROUTED' => (t('Requested', '요청됨'), TagTone.neutral),
      'CLAIMED' => (t('Reviewing', '검토 중'), TagTone.warn),
      'QUOTED' => (t('Replied', '답변 도착'), TagTone.warn),
      'CONFIRMED' => (t('Confirmed', '확정'), TagTone.ok),
      'ENGAGED' => (t('Working on it', '진행 중'), TagTone.ok),
      'CLOSED' => (t('Closed', '종료'), TagTone.neutral),
      'EXPIRED' => (t('Expired', '만료'), TagTone.neutral),
      'WITHDRAWN' => (t('Cancelled', '취소됨'), TagTone.neutral),
      _ => (status.replaceAll('_', ' '), TagTone.neutral),
    };

    final what = switch (stage) {
      0 => t(
        'We’re sending your case to lawyers who handle cases like it.',
        '비슷한 사건을 다루는 변호사에게 사건을 보내고 있습니다.',
      ),
      1 => t(
        'A lawyer is reading your case. They’ll reply here.',
        '변호사가 사건을 읽고 있습니다. 여기에서 답변합니다.',
      ),
      2 => t(
        'You have a reply. Read it and choose whether to go ahead.',
        '답변이 도착했습니다. 읽고 진행할지 정하세요.',
      ),
      3 => t(
        'Your lawyer is working on your case.',
        '변호사가 사건을 진행하고 있습니다.',
      ),
      _ => t(
        'This request has ended. You can ask for a lawyer again.',
        '이 요청은 끝났습니다. 다시 변호사를 요청할 수 있습니다.',
      ),
    };

    return Container(
      key: ValueKey('lawyer-request-$id'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: stage == 2 ? b.accent : b.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: b.inverse,
                child: name == null
                    ? Icon(Icons.gavel_outlined, size: 18, color: b.onInverse)
                    : Text(
                        initialsOf(name),
                        style: TextStyle(
                          color: b.onInverse,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name ?? t('Finding your lawyer', '변호사를 찾는 중'),
                      style: display(18).copyWith(color: b.text),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (lawyer?['firmName'] is String)
                      Text(
                        lawyer!['firmName'] as String,
                        style: TextStyle(fontSize: 12.5, color: b.muted),
                      ),
                  ],
                ),
              ),
              StatusTag(tag, tone: tone),
            ],
          ),
          const SizedBox(height: 16),
          target(
            'lawyer-stages',
            LawyerStages(key: ValueKey('lawyer-stages-$id'), stage: stage),
          ),
          const SizedBox(height: 12),
          Text(
            what,
            key: ValueKey('lawyer-stage-text-$id'),
            style: TextStyle(fontSize: 13.5, height: 1.45, color: b.text),
          ),
          for (final (who, quote) in quotes) ...[
            const SizedBox(height: 12),
            QuoteCard(key: ValueKey('lawyer-quote-$id-${quotes.indexOf((who, quote))}'), lawyer: who, quote: quote),
          ],
          const SizedBox(height: 14),
          target(
            'lawyer-open',
            FilledButton(
              key: ValueKey('lawyer-open-$id'),
              onPressed: onOpen,
              child: Text(
                stage == 2
                    ? t('Read the reply', '답변 보기')
                    : t('Open the request', '요청 열기'),
              ),
            ),
          ),
          if (withdrawable.contains(status))
            target(
              'lawyer-cancel',
              TextButton(
                key: ValueKey('lawyer-cancel-$id'),
                onPressed: busy ? null : onCancel,
                child: Text(t('Cancel your request', '요청 취소')),
              ),
            ),
        ],
      ),
    );
  }
}

/// Four dots on a line: requested, reviewing, replied, working. Past stages fill gold, the
/// current one is a gold ring, and an ended request draws them all grey.
class LawyerStages extends StatelessWidget {
  const LawyerStages({super.key, required this.stage});
  final int stage;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final names = [
      t('Requested', '요청'),
      t('Reviewing', '검토'),
      t('Replied', '답변'),
      t('Working', '진행'),
    ];
    Widget dot(int i) {
      final done = stage >= 0 && i < stage;
      final now = stage >= 0 && i == stage;
      return Container(
        key: ValueKey('stage-$i-${done ? 'done' : now ? 'now' : 'next'}'),
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? b.accent : b.panel,
          border: Border.all(
            color: done || now ? b.accent : b.line,
            width: now ? 3 : 1.5,
          ),
        ),
      );
    }

    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              dot(i),
              if (i < 3)
                Expanded(
                  child: Container(
                    height: 2,
                    color: stage > i ? b.accent : b.line,
                  ),
                ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var i = 0; i < 4; i++)
              Expanded(
                child: Text(
                  names[i],
                  textAlign: switch (i) {
                    0 => TextAlign.start,
                    3 => TextAlign.end,
                    _ => TextAlign.center,
                  },
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: i == stage ? FontWeight.w700 : FontWeight.w500,
                    color: i == stage ? b.text : b.muted,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A lawyer's quote: what kind it is, the amount and their message.
class QuoteCard extends StatelessWidget {
  const QuoteCard({super.key, required this.quote, this.lawyer});
  final Map quote;
  final String? lawyer;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final kind = switch (quote['type']) {
      'FIRST_CONSULTATION' => t('First consultation', '첫 상담'),
      _ => t('Fixed fee', '고정 수임료'),
    };
    final message = quote['message'] as String?;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: b.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: b.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              t('QUOTE', '견적'),
              ?lawyer,
            ].join(' · ').toUpperCase(),
            style: eyebrowStyle(context),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                moneyText(context, quote['amount']),
                style: display(24).copyWith(color: b.text),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  kind,
                  style: TextStyle(fontSize: 12.5, color: b.muted),
                ),
              ),
            ],
          ),
          if (message != null && message.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              message,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.45, color: b.text),
            ),
          ],
        ],
      ),
    );
  }
}

/// `{amountMinor, currency}` as money: KRW has no minor unit; the rest are in hundredths.
String moneyText(BuildContext context, Object? money) {
  if (money is! Map || money['amountMinor'] is! num) return '—';
  final amount = money['amountMinor'] as num;
  final currency = money['currency'] as String? ?? 'GBP';
  return NumberFormat.simpleCurrency(
    name: currency,
    locale: korean(context) ? 'ko_KR' : 'en_GB',
    decimalDigits: currency == 'KRW' || amount % 100 == 0 ? 0 : 2,
  ).format(currency == 'KRW' ? amount : amount / 100);
}

/// The dark "Get a lawyer" card; on PH, where lawyers aren't open yet, "coming soon".
class GetLawyerCard extends StatelessWidget {
  const GetLawyerCard({super.key, required this.tenant, required this.onFind});
  final String tenant;
  final VoidCallback onFind;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final ph = tenant == 'PH';
    String t(String en, String ko) => label(context, en, ko);
    return Container(
      key: const ValueKey('overview-get-lawyer'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: b.inverse,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ph
                ? t('Lawyers are coming soon', '변호사 연결 준비 중')
                : t('Get a lawyer', '변호사 찾기'),
            style: display(22).copyWith(color: b.onInverse),
          ),
          const SizedBox(height: 6),
          Text(
            ph
                ? t(
                    'Soon you’ll be able to send this case to a lawyer from here. Keep adding to it meanwhile.',
                    '곧 여기에서 이 사건을 변호사에게 보낼 수 있습니다. 그동안 계속 내용을 추가하세요.',
                  )
                : t(
                    'Send what you’ve gathered to a lawyer who handles cases like yours. You choose what they see.',
                    '모은 내용을 비슷한 사건을 다루는 변호사에게 보내세요. 무엇을 보여 줄지 직접 고릅니다.',
                  ),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: b.onInverse.withValues(alpha: .8),
            ),
          ),
          if (!ph) ...[
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('overview-find-lawyer'),
              onPressed: onFind,
              child: Text(t('Find a lawyer', '변호사 찾기')),
            ),
          ],
        ],
      ),
    );
  }
}
