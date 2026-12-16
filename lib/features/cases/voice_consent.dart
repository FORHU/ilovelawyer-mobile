import 'package:flutter/material.dart';
import '../../design_system/theme.dart';
import '../session/session_controller.dart';

/// What a UK or PH client agrees to for SENSITIVE_INFO, in full: shown with the choice here and
/// under "Read the full text" in the new-client flow's step 2.
const sensitiveInfoFullText =
    "Sensitive information means things like your health, a criminal record, your sex life, your beliefs, union or political membership, or your racial or ethnic origin.\n\nIt is used only to run your case: the AI reads your messages and documents to ask questions and prepare your overview, and a lawyer you choose to engage can see what is in your case.\n\nIt goes to our AI service providers and is stored on servers outside your country. Who they are, and where, is in our Privacy Policy.\n\nIf you don’t agree, you can still create cases, upload documents and ask a lawyer to help. The AI won’t read your messages or documents, so the chat isn’t available.\n\nYou can change your mind at any time in Settings under AI use. Withdrawing stops the AI reading your case from then on.";

Future<void> reviewVoiceConsent(
  BuildContext context,
  SessionController session, {
  String source = 'case_step',
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ConsentSheet(session: session, source: source),
  );
}

Future<bool> confirmStoryConsent(
  BuildContext context,
  SessionController session, {
  bool recording = false,
  bool conversation = false,
}) async {
  return await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ConsentSheet(
          session: session,
          source: 'case_step',
          sendingStory: true,
          recording: recording,
          conversation: conversation,
        ),
      ) ??
      false;
}

/// The same choices on a page of their own: the new-client flow's KR step 2 (source
/// "first_login"). Continue goes on whatever was chosen, as on the web.
class AiConsentChoices extends StatelessWidget {
  const AiConsentChoices({
    super.key,
    required this.session,
    required this.source,
    required this.onContinue,
  });
  final SessionController session;
  final String source;
  final VoidCallback onContinue;
  @override
  Widget build(BuildContext context) =>
      _ConsentSheet(session: session, source: source, onContinue: onContinue);
}

bool _canSend(Map<String, Map> answers, {required bool kr, Map? notice}) =>
    answers['SENSITIVE_INFO']?['status'] == 'granted' &&
    answers['SENSITIVE_INFO']?['outdated'] != true &&
    answers['AI_PROCESSING']?['status'] != 'withdrawn' &&
    answers['AI_PROCESSING']?['outdated'] != true &&
    (!kr ||
        (notice?['version'] is String &&
            answers['OVERSEAS_TRANSFER_AI']?['status'] == 'granted' &&
            answers['OVERSEAS_TRANSFER_AI']?['outdated'] != true &&
            answers['OVERSEAS_TRANSFER_AI']?['version'] == notice?['version']));

Future<bool> ensureConversationConsent(
  BuildContext context,
  SessionController session,
) async {
  final kr = session.tenantCode == 'KR';
  final rows = await session.request('GET', '/consents') as List;
  final notice = kr
      ? await session.request('GET', '/client/kr-ai-transfer-notice') as Map?
      : null;
  if (!context.mounted) return false;
  final answers = {
    for (final row in rows.whereType<Map>())
      if (row['purpose'] is String) row['purpose'] as String: row,
  };
  if (_canSend(answers, kr: kr, notice: notice)) return true;
  return confirmStoryConsent(context, session, conversation: true);
}

class _ConsentSheet extends StatefulWidget {
  const _ConsentSheet({
    required this.session,
    required this.source,
    this.sendingStory = false,
    this.recording = false,
    this.onContinue,
    this.conversation = false,
  });
  final bool sendingStory, recording, conversation;
  final String source;
  final SessionController session;

  /// Set when the choices are shown on a page (AiConsentChoices) rather than in a sheet.
  final VoidCallback? onContinue;
  @override
  State<_ConsentSheet> createState() => _ConsentSheetState();
}

class _ConsentSheetState extends State<_ConsentSheet> {
  final answers = <String, Map>{};
  Map? notice;
  bool loading = true, saving = false;
  String? error;
  bool get kr => widget.session.tenantCode == 'KR';
  bool get ko => kr && Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String korean) => ko ? korean : en;
  @override
  void initState() {
    super.initState();
    load();
  }

  void readAnswers(dynamic rows) {
    final parsed = {
      for (final item in rows as List)
        if (item is Map && item['purpose'] is String)
          item['purpose'] as String: item,
    };
    answers
      ..clear()
      ..addAll(parsed);
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
      notice = null;
    });
    try {
      final rows = await widget.session.request('GET', '/consents');
      final current = kr
          ? await widget.session.request('GET', '/client/kr-ai-transfer-notice')
          : null;
      if (!mounted) return;
      readAnswers(rows);
      notice = current is Map ? current : null;
    } catch (_) {
      if (mounted) {
        error = t('Could not load your choices.', '동의 설정을 불러오지 못했습니다.');
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> choose(String purpose, bool granted) async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final rows = await widget.session.request(
        'PUT',
        '/consents/$purpose',
        body: {
          'granted': granted,
          'source': widget.source,
          if (purpose == 'OVERSEAS_TRANSFER_AI' && granted)
            'noticeVersion': notice!['version'],
        },
      );
      if (mounted) readAnswers(rows);
    } catch (_) {
      if (mounted) {
        error = t(
          'Could not save your choice. Reload and try again.',
          '동의 설정을 저장하지 못했습니다. 새로고침한 후 다시 시도해 주세요.',
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ko ? 'ko' : 'en';
    final disclosure = notice?[lang];
    final transferAvailable =
        notice?['version'] is String &&
        disclosure is String &&
        disclosure.trim().isNotEmpty;
    final b = Brand.of(context);
    Widget choice(
      String purpose,
      String title,
      String text, {
      bool available = true,
      String? noticeText,
    }) {
      final row = answers[purpose];
      final previous = row?['status'] == 'granted';
      final checked =
          previous &&
          row?['outdated'] != true &&
          (purpose != 'OVERSEAS_TRANSFER_AI' ||
              (transferAvailable && row?['version'] == notice?['version']));
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: BrandPanel(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: TextStyle(fontSize: 14, height: 1.55, color: b.muted),
              ),
              if (noticeText != null) ...[
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 240),
                  decoration: BoxDecoration(
                    color: b.canvas,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: b.line),
                  ),
                  child: Scrollbar(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(14),
                      child: SelectableText(
                        noticeText,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.6,
                          color: b.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ] else if (!available) ...[
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.schedule, size: 16, color: b.faint),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t(
                          'Available once the notice is published.',
                          '안내가 게시되면 이용할 수 있습니다.',
                        ),
                        style: TextStyle(fontSize: 12.5, color: b.faint),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 4),
              // Its own Material: the panel's colour would otherwise hide the tile's ink.
              Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: available ? b.text : b.faint,
                    ),
                  ),
                  value: checked,
                  onChanged: saving || !available || row == null
                      ? null
                      : (v) => choose(purpose, v!),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
              if (previous && !checked)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: TextButton(
                    onPressed: saving ? null : () => choose(purpose, false),
                    child: Text(t('Withdraw previous agreement', '이전 동의 철회')),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final embedded = widget.onContinue != null;
    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Eyebrow(t('Your choices', '나의 선택')),
                    const SizedBox(height: 8),
                    Semantics(
                      header: true,
                      child: Text(
                        t('Consent for AI features', 'AI 기능 이용 동의'),
                        style: display(28).copyWith(color: b.text),
                      ),
                    ),
                  ],
                ),
              ),
              if (!embedded)
                CloseButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Text(
            t(
              'Each choice is separate. Agree only to what you’re comfortable with.',
              '각 항목은 따로 동의합니다. 원하는 항목에만 동의하세요.',
            ),
            style: TextStyle(fontSize: 14, height: 1.5, color: b.muted),
          ),
        ),
        Expanded(
          child: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                    if (error != null) ...[
                      Text(error!, style: TextStyle(color: b.danger)),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton(
                          onPressed: saving ? null : load,
                          child: Text(t('Reload', '새로고침')),
                        ),
                      ),
                    ],
                    if (answers.isNotEmpty) ...[
                      if (answers['AI_PROCESSING']?['status'] == 'withdrawn' ||
                          answers['AI_PROCESSING']?['outdated'] == true)
                        choice(
                          'AI_PROCESSING',
                          t('Allow AI processing', 'AI 처리 허용'),
                          t(
                            'AI reads your case questions and documents. Enabling processing can start analysis of previously uploaded documents. You can withdraw in Settings.',
                            'AI가 사건의 질문과 문서를 읽습니다. 동의하면 기존에 올린 문서도 분석될 수 있습니다. 설정에서 동의를 철회할 수 있습니다.',
                          ),
                        ),
                      choice(
                        'SENSITIVE_INFO',
                        t(
                          'I agree to sensitive information processing',
                          '민감정보 처리에 동의합니다',
                        ),
                        kr
                            ? t(
                                "Sensitive information may include beliefs, joining or leaving trade unions or political parties, political views, health, sex life, genetic information, criminal records, identifying biometric information, race or ethnicity. It is used to analyse questions and documents for your case. Do not enter or upload a resident registration number. You can still create cases, upload documents and request a lawyer if you decline or withdraw.",
                                "사상·신념, 노동조합·정당 가입·탈퇴, 정치적 견해, 건강, 성생활, 유전정보, 범죄경력, 개인을 식별하기 위한 생체정보, 인종·민족에 관한 정보가 포함될 수 있습니다. 사건에 관한 질문과 서류를 분석하는 데 사용합니다. 주민등록번호를 입력하거나 올리지 마세요. 거부하거나 철회해도 사건 생성, 서류 업로드 및 변호사 요청은 이용할 수 있습니다.",
                              )
                            : sensitiveInfoFullText,
                      ),
                      if (kr)
                        choice(
                          'OVERSEAS_TRANSFER_AI',
                          t(
                            'I agree to overseas processing for AI',
                            'AI 처리를 위한 개인정보 국외 이전에 동의합니다',
                          ),
                          transferAvailable
                              ? t(
                                  "If you agree, we’ll send your story, questions and relevant case details to the providers listed below so AI can summarize what happened and help you understand your case. Agreeing can also start analysis of documents you previously uploaded that are waiting for processing.",
                                  "동의하시면 입력하신 사건 설명과 질문, 관련 사건 정보가 아래 업체에 국외로 전송됩니다. AI는 이 정보를 사용해 사건 내용을 요약하고 질문에 답합니다. 이전에 올린 문서 중 분석을 기다리는 문서도 동의 후 처리가 시작될 수 있습니다.",
                                )
                              : t(
                                  'The current transfer notice is unavailable. You can still type your story.',
                                  '현재 국외 이전 안내를 불러올 수 없습니다. 직접 입력은 계속 이용할 수 있습니다.',
                                ),
                          available: transferAvailable,
                          noticeText: transferAvailable
                              ? disclosure.trim()
                              : null,
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1),
                            child: Icon(
                              Icons.info_outline,
                              size: 16,
                              color: b.faint,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              t(
                                'You can continue using the manual form and change your choices in Settings.',
                                '동의하지 않아도 직접 입력할 수 있으며 설정에서 동의를 변경할 수 있습니다.',
                              ),
                              style: TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                                color: b.faint,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
        ),
        if (widget.sendingStory)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed:
                    !loading &&
                        !saving &&
                        error == null &&
                        (!kr || transferAvailable) &&
                        _canSend(answers, kr: kr, notice: notice)
                    ? () => Navigator.pop(context, true)
                    : null,
                child: Text(
                  widget.recording
                      ? t('Continue to microphone', '마이크로 계속')
                      : widget.conversation
                      ? t('Send message', '메시지 보내기')
                      : t('Send my story', '이야기 보내기'),
                ),
              ),
            ),
          ),
        if (embedded)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                key: const ValueKey('consent-continue'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: loading || saving ? null : widget.onContinue,
                child: Text(t('Continue', '계속')),
              ),
            ),
          ),
      ],
    );
    return embedded
        ? content
        : FractionallySizedBox(heightFactor: .9, child: content);
  }
}
