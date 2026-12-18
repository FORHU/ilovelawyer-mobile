import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'case_edit.dart';
import 'case_repository.dart';
import 'client_shell.dart';

/// The case's own answers as a collapsible card with Edit, as the web's overview/case-details.tsx:
/// out of the way under an overview the AI wrote, open where there's none (PH).
class CaseDetailsCard extends StatefulWidget {
  const CaseDetailsCard({
    super.key,
    required this.item,
    required this.tenant,
    required this.onEdit,
    this.initiallyOpen = false,
  });
  final ClientCase item;
  final String tenant;
  final VoidCallback onEdit;
  final bool initiallyOpen;
  @override
  State<CaseDetailsCard> createState() => _CaseDetailsCardState();
}

class _CaseDetailsCardState extends State<CaseDetailsCard> {
  late bool open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    String t(String en, String ko) => label(context, en, ko);
    final c = widget.item;
    final notes = parseNotes(c.notes);
    String role(String value) => switch (value) {
      'Opposing party' => t('Opposing party', '상대방'),
      'Witness' => t('Witness', '증인'),
      _ => t('Other', '기타'),
    };
    final rows = <(String, String, bool)>[
      (t('Case title', '사건 제목'), c.title, false),
      (
        t('Type of issue', '문제 유형'),
        c.areas.isEmpty ? t('Not set', '미정') : c.areas.join(', '),
        false,
      ),
      if (widget.tenant == 'UK')
        (
          'Part of the UK',
          c.outsideUk
              ? 'Outside the UK'
              : (c.ukJurisdiction?.trim().isNotEmpty ?? false)
              ? c.ukJurisdiction!.trim()
              : 'Not set',
          false,
        ),
      (
        t('Town or city', '시/군/구'),
        c.location.trim().isEmpty ? t('Not set', '미정') : c.location.trim(),
        false,
      ),
      (
        t('Your side', '나의 입장'),
        switch (c.side) {
          'CLAIMANT' => t('Bringing the complaint', '문제를 제기하는 쪽'),
          'RESPONDENT' => t('Responding to one', '문제 제기에 대응하는 쪽'),
          _ => t('Not set yet', '아직 정하지 않음'),
        },
        false,
      ),
      (
        t('Others involved', '관련자'),
        c.others.isEmpty
            ? t('None added', '추가 안 함')
            : c.others.map((o) => '${o.name} (${role(o.role)})').join(', '),
        false,
      ),
      (
        t('What happened', '있었던 일'),
        notes.happened.isEmpty ? t('Not added', '추가 안 함') : notes.happened,
        true,
      ),
      (
        t('What you want', '원하는 결과'),
        notes.wants.isEmpty ? t('Not added', '추가 안 함') : notes.wants,
        true,
      ),
      if (c.documentCount case final n?)
        (t('Documents', '서류'), t('$n attached', '$n개 첨부'), false),
    ];

    return Container(
      key: const ValueKey('case-details-card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: b.panel,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: b.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 10, 4),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    expanded: open,
                    button: true,
                    child: InkWell(
                      key: const ValueKey('case-details-toggle'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => open = !open),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              AnimatedRotation(
                                turns: open ? .25 : 0,
                                duration: const Duration(milliseconds: 150),
                                child: Icon(
                                  Icons.chevron_right,
                                  size: 20,
                                  color: b.muted,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  t('Case details', '사건 정보'),
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: b.text,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('overview-edit-details'),
                  onPressed: widget.onEdit,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    side: BorderSide(color: b.line),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(t('Edit', '수정')),
                ),
              ],
            ),
          ),
          if (open)
            for (final (name, value, long) in rows)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: b.line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(fontSize: 12, color: b.muted),
                      ),
                      const SizedBox(height: 2),
                      long
                          ? _LongText(value)
                          : Text(
                              value,
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: b.text,
                              ),
                            ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Long answers stay short on a phone until asked for: six lines, then Show more.
class _LongText extends StatefulWidget {
  const _LongText(this.text);
  final String text;
  @override
  State<_LongText> createState() => _LongTextState();
}

class _LongTextState extends State<_LongText> {
  static const lines = 6;
  bool all = false;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final style = TextStyle(fontSize: 14, height: 1.45, color: b.text);
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: lines,
        )..layout(maxWidth: box.maxWidth);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: all || !long ? null : lines,
              overflow: all || !long ? null : TextOverflow.ellipsis,
            ),
            if (long)
              TextButton(
                onPressed: () => setState(() => all = !all),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(48, 40),
                  foregroundColor: b.accent,
                ),
                child: Text(
                  all
                      ? label(context, 'Show less', '접기')
                      : label(context, 'Show more', '더 보기'),
                ),
              ),
          ],
        );
      },
    );
  }
}
