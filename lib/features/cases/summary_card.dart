import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'client_shell.dart';

// The Overview's summary (B2): the AI's, or the client's own once they've edited it. Edit opens it
// in place; Save sends it with PUT /client/cases/{id}/intake/summary. With their own, a line says
// when the AI has read the case again since, with its newer summary a tap away and a way back to it.

/// The longest summary the API takes.
const summaryMaxLength = 2000;

class SummaryCard extends StatefulWidget {
  const SummaryCard({
    super.key,
    required this.summary,
    required this.byClient,
    required this.onSave,
    this.aiSummary,
    this.aiNewer = false,
  });

  /// What the Overview shows: the client's own when [byClient], otherwise the AI's.
  final String summary;
  final bool byClient;

  /// The AI's summary, kept beside the client's own.
  final String? aiSummary;

  /// The AI read the case again after the client's edit: its summary may have something theirs
  /// doesn't.
  final bool aiNewer;

  /// Saves the client's text, or null to go back to the AI's. Throws when the API refuses.
  final Future<void> Function(String? text) onSave;

  @override
  State<SummaryCard> createState() => _SummaryCardState();
}

class _SummaryCardState extends State<SummaryCard> {
  final _text = TextEditingController();
  bool _editing = false, _saving = false, _showAi = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  String t(String en, String ko) => label(context, en, ko);

  void _edit() => setState(() {
    _text.text = widget.summary;
    _editing = true;
    _error = null;
  });

  Future<void> _save(String? text) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(text);
      if (mounted) {
        setState(() {
          _editing = false;
          _showAi = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = t(
            'Couldn’t save your summary. Try again.',
            '요약을 저장하지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final small = TextStyle(fontSize: 12.5, color: b.muted);
    final ai = widget.aiSummary?.trim();
    final hasAi = ai != null && ai.isNotEmpty;
    return BrandPanel(
      key: const ValueKey('summary-card'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Eyebrow(t('Summary', '요약'))),
              if (!_editing)
                TextButton(
                  key: const ValueKey('summary-edit'),
                  onPressed: _edit,
                  child: Text(t('Edit', '수정')),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Chip(
                key: ValueKey(
                  widget.byClient ? 'summary-own-chip' : 'summary-ai-chip',
                ),
                text: widget.byClient
                    ? t('✎ Written by you', '✎ 직접 작성')
                    : t('✦ AI-written', '✦ AI 작성'),
                color: widget.byClient ? b.text : b.accent,
              ),
              Text(
                widget.byClient
                    ? t(
                        'Your lawyer sees yours and the AI’s',
                        '변호사는 직접 쓴 요약과 AI 요약을 모두 봅니다',
                      )
                    : t('Check it against what you said', '말씀하신 내용과 비교해 확인하세요'),
                style: small,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_editing) ...[
            TextField(
              key: const ValueKey('summary-field'),
              controller: _text,
              enabled: !_saving,
              autofocus: true,
              minLines: 4,
              maxLines: 12,
              maxLength: summaryMaxLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: t(
                  'Say what happened in your own words',
                  '무슨 일이 있었는지 직접 적어 주세요',
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_error!, style: TextStyle(color: b.danger)),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.end,
              children: [
                if (widget.byClient && hasAi)
                  TextButton(
                    key: const ValueKey('summary-use-ai'),
                    onPressed: _saving ? null : () => _save(null),
                    child: Text(t('Use the AI’s instead', 'AI 요약 사용')),
                  ),
                TextButton(
                  key: const ValueKey('summary-cancel'),
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          _editing = false;
                          _error = null;
                        }),
                  child: Text(t('Cancel', '취소')),
                ),
                ListenableBuilder(
                  listenable: _text,
                  builder: (context, _) {
                    final text = _text.text.trim();
                    return FilledButton(
                      key: const ValueKey('summary-save'),
                      onPressed:
                          _saving ||
                              text.isEmpty ||
                              text == widget.summary.trim()
                          ? null
                          : () => _save(text),
                      child: Text(
                        _saving ? t('Saving…', '저장 중…') : t('Save', '저장'),
                      ),
                    );
                  },
                ),
              ],
            ),
          ] else ...[
            SelectableText(
              widget.summary,
              style: display(19).copyWith(color: b.text, height: 1.5),
            ),
            if (widget.byClient && widget.aiNewer && hasAi) ...[
              const SizedBox(height: 12),
              Container(
                key: const ValueKey('summary-ai-newer'),
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                decoration: BoxDecoration(
                  color: b.accent.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      t(
                        'The AI has read your case again since you edited this. Its summary may have something new.',
                        '수정하신 뒤 AI가 사건을 다시 읽었습니다. AI 요약에 새 내용이 있을 수 있습니다.',
                      ),
                      style: TextStyle(fontSize: 13, color: b.text),
                    ),
                    if (_showAi) ...[
                      const SizedBox(height: 8),
                      SelectableText(
                        ai,
                        key: const ValueKey('summary-ai-text'),
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: b.muted,
                        ),
                      ),
                    ],
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(_error!, style: TextStyle(color: b.danger)),
                      ),
                    Wrap(
                      spacing: 4,
                      alignment: WrapAlignment.end,
                      children: [
                        TextButton(
                          key: const ValueKey('summary-show-ai'),
                          onPressed: () => setState(() => _showAi = !_showAi),
                          child: Text(
                            _showAi
                                ? t('Hide the AI’s', 'AI 요약 숨기기')
                                : t('See the AI’s', 'AI 요약 보기'),
                          ),
                        ),
                        TextButton(
                          key: const ValueKey('summary-take-ai'),
                          onPressed: _saving ? null : () => _save(null),
                          child: Text(t('Use the AI’s', 'AI 요약 사용')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({super.key, required this.text, required this.color});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    ),
  );
}
