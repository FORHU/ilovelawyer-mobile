import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'voice_intake.dart';
import '../../design_system/auth_frame.dart';
import '../../design_system/theme.dart';
import '../landing/intake_draft.dart';
import 'case_pages.dart';
import 'case_repository.dart';

const _budgetRanges = <String, (int?, int?)>{
  'Under £500': (0, 50000),
  '£500–£1,500': (50000, 150000),
  '£1,500–£5,000': (150000, 500000),
  'Over £5,000': (500000, null),
};

class CreateCase extends StatefulWidget {
  const CreateCase({
    super.key,
    required this.repo,
    required this.initialDraft,
    required this.onCreated,
    required this.openClient,
    required this.tenant,
    this.preferForm = false,
    this.pickFiles = openFiles,
    this.createVoiceRecorder = createMicrophoneRecorder,
    this.onReviewConsent,
    this.confirmConsent,
    this.confirmRecording,
    this.onStoryCreated,
  });
  final Future<bool> Function(BuildContext)? confirmConsent, confirmRecording;
  final void Function(String, List<XFile>)? onStoryCreated;
  final VoiceRecorder Function() createVoiceRecorder;
  final Future<void> Function(BuildContext)? onReviewConsent;
  final CaseRepository repo;
  final IntakeDraft initialDraft;
  final void Function(String, List<XFile>) onCreated;
  final Future<bool> Function(Uri) openClient;
  final String tenant;
  final bool preferForm;
  final Future<List<XFile>> Function() pickFiles;
  @override
  State<CreateCase> createState() => _CreateCaseState();
}

class _Party {
  String name = '', role = 'Opposing party';
}

class _CreateCaseState extends State<CreateCase> {
  final title = TextEditingController(),
      where = TextEditingController(),
      notes = TextEditingController(),
      outcome = TextEditingController(),
      amount = TextEditingController();
  final scroll = ScrollController();
  final areas = <String>{}, people = <_Party>[];
  late final files = [...widget.initialDraft.files];
  late bool story = widget.tenant != 'PH' && !widget.preferForm;
  String? region, side, fee, error;
  String budget = 'Not sure';
  int step = 0;
  bool busy = false, picking = false;
  bool sendingStory = false;
  bool get kr => widget.tenant == 'KR';
  bool get ko => kr && Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String korean) => ko ? korean : en;
  List<String> get steps => [
    t('Case details', '사건 정보'),
    t('People involved', '관련된 사람'),
    if (!kr) 'Budget',
    t('Documents', '문서'),
  ];
  @override
  void initState() {
    super.initState();
    notes.text = widget.initialDraft.story.trim();
    title.text = String.fromCharCodes(
      notes.text.split('\n').first.runes.take(75),
    );
  }

  @override
  void dispose() {
    for (final c in [title, where, notes, outcome, amount]) {
      c.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  void changeStep(int next) {
    FocusScope.of(context).unfocus();
    setState(() {
      step = next;
      error = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void back() {
    if (busy || picking) return;
    if (step > 0) {
      changeStep(step - 1);
      return;
    }
    Navigator.maybePop(context);
  }

  int? get ownAmount {
    final raw = amount.text
        .trim()
        .replaceFirst(RegExp(r'^£'), '')
        .replaceAll(',', '');
    if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(raw)) return null;
    final n = double.tryParse(raw);
    if (n == null || !n.isFinite || n <= 0 || n * 100 > 100000000) return null;
    return (n * 100).round();
  }

  Future<void> next() async {
    if (busy || picking) return;
    String? problem;
    if (step == 0) {
      if (title.text.trim().isEmpty) {
        problem = t('Please give your case a title.', '사건 제목을 입력해 주세요.');
      } else if (areas.isEmpty) {
        problem = t(
          'Please choose at least one type of issue.',
          '문제 유형을 하나 이상 선택해 주세요.',
        );
      } else if (widget.tenant == 'UK' && region == null) {
        problem = 'Choose which part of the UK applies.';
      }
    } else if (step == 2 &&
        widget.tenant == 'UK' &&
        budget == 'Set my own amount' &&
        ownAmount == null) {
      problem = 'Enter a valid amount in pounds.';
    }
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    if (step < steps.length - 1) {
      changeStep(step + 1);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final range = budget == 'Set my own amount'
          ? (ownAmount, ownAmount)
          : _budgetRanges[budget];
      final merged = [
        if (notes.text.trim().isNotEmpty) 'What happened: ${notes.text.trim()}',
        if (outcome.text.trim().isNotEmpty)
          'What I want: ${outcome.text.trim()}',
      ].join('\n\n');
      final c = await widget.repo.create(
        title: title.text,
        areas: areas.toList(),
        jurisdiction: region == 'Outside the UK' ? null : region,
        outsideUk: region == 'Outside the UK',
        where: where.text,
        notes: merged,
        side: side,
        others: [
          for (final p in people)
            if (p.name.trim().isNotEmpty)
              {'name': p.name.trim(), 'role': p.role},
        ],
        budget: widget.tenant == 'UK' && (range != null || fee != null)
            ? {
                'minMinor': range?.$1,
                'maxMinor': range?.$2,
                'feePreference': fee,
              }
            : null,
      );
      if (mounted) widget.onCreated(c.id, List.unmodifiable(files));
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Could not create the case. Try again.',
            '사건을 만들 수 없습니다. 다시 시도해 주세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseAreas(List<CaseArea> options) async {
    String search = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (ctx, change) => FractionallySizedBox(
          heightFactor: .85,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(t('Type of issue', '문제 유형'), style: display(26)),
                const SizedBox(height: 12),
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: t('Search types of issue', '문제 유형 검색'),
                  ),
                  onChanged: (v) =>
                      change(() => search = v.trim().toLowerCase()),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final a in options.where(
                        (a) => a.name.toLowerCase().contains(search),
                      ))
                        CheckboxListTile(
                          value: areas.contains(a.code),
                          title: Text(a.name),
                          onChanged: (value) {
                            setState(() {
                              if (value == true) {
                                areas.add(a.code);
                              } else {
                                areas.remove(a.code);
                              }
                            });
                            change(() {});
                          },
                        ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(sheet),
                  child: Text(t('Done', '완료')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pick() async {
    if (picking) return;
    setState(() => picking = true);
    try {
      final chosen = await widget.pickFiles();
      if (mounted) setState(() => files.addAll(chosen));
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Could not open the file picker. Try again.',
            '파일 선택기를 열 수 없습니다. 다시 시도해 주세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> recordStory() async {
    if (widget.confirmRecording != null &&
        (await widget.confirmRecording!(context) != true || !mounted)) {
      return;
    }
    final transcript = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => VoiceIntake(
        korean: ko,
        initialText: notes.text,

        maxLength: story
            ? 8000
            : kr
            ? 11000
            : 900,
        request: widget.repo.request,
        createRecorder: widget.createVoiceRecorder,
        onReviewConsent: widget.onReviewConsent,
      ),
    );
    if (!mounted || transcript == null) return;
    notes.text = transcript;
    if (title.text.trim().isEmpty) {
      title.text = String.fromCharCodes(
        transcript.split('\n').first.runes.take(75),
      );
    }
    setState(() {});
  }

  Future<void> sendStory() async {
    if (busy) return;
    final text = notes.text.trim();
    if (text.length < 20 || text.length > 8000) {
      setState(
        () => error = t(
          'Write between 20 and 8,000 characters.',
          '20자 이상 8,000자 이하로 입력해 주세요.',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (await widget.confirmConsent?.call(context) != true || !mounted) {
        return;
      }
      setState(() => sendingStory = true);
      final result = await widget.repo.request(
        'POST',
        '/client/cases/story',
        body: {'text': text},
      );
      final id = result['case']['id'] as String;
      if (mounted) {
        (widget.onStoryCreated ?? widget.onCreated)(
          id,
          List.unmodifiable(files),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Could not confirm submission. Check My cases before sending again.',
            '전송을 확인하지 못했습니다. 다시 보내기 전에 내 사건을 확인하세요.',
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          sendingStory = false;
        });
      }
    }
  }

  Widget heading(String name, String subtitle) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            name,
            style: display(32).copyWith(color: Brand.of(context).text),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(
            height: 1.5,
            fontSize: 14.5,
            color: Brand.of(context).muted,
          ),
        ),
      ],
    ),
  );
  Widget label(String value) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 8),
    child: Text(value, style: eyebrowStyle(context)),
  );
  InputDecoration input(String hint) => InputDecoration(hintText: hint);
  Widget choice(
    String text,
    bool selected,
    VoidCallback action, {
    String? description,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: selected
          ? Brand.of(context).accent.withValues(alpha: .08)
          : Brand.of(context).panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? Brand.of(context).accent : Brand.of(context).line,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: action,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected
                    ? Brand.of(context).accent
                    : Brand.of(context).muted,
                size: 19,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (description != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          description,
                          style: TextStyle(
                            fontSize: 13,
                            color: Brand.of(context).muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  List<Widget> details(List<CaseArea> options) => [
    heading(
      t("What's your case about?", '어떤 사건인가요?'),
      t(
        'Give it a short name so you can find it later.',
        '나중에 찾기 쉽도록 짧은 이름을 붙이세요.',
      ),
    ),
    label(t('Case title *', '사건 제목 *')),
    TextField(
      key: const Key('case-title'),
      controller: title,
      maxLength: 150,
      decoration: input(
        t('e.g. Fired without notice from my job', '예: 예고 없이 해고됨'),
      ),
    ),
    label(t('Type of issue *', '문제 유형 *')),
    if (areas.isNotEmpty)
      Wrap(
        spacing: 6,
        children: [
          for (final a in options.where((a) => areas.contains(a.code)))
            InputChip(
              label: Text(a.name),
              onDeleted: () => setState(() => areas.remove(a.code)),
            ),
        ],
      ),
    OutlinedButton(
      onPressed: () => chooseAreas(options),
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            areas.isEmpty
                ? t('Choose type of issue', '문제 유형 선택')
                : t('Add another type', '유형 추가'),
          ),
          const Icon(Icons.add),
        ],
      ),
    ),
    Text(
      t(
        "Pick every one that fits. We'll use them to find the right lawyer.",
        '해당하는 유형을 모두 선택하세요. 알맞은 변호사를 찾는 데 사용합니다.',
      ),
      style: TextStyle(fontSize: 13, color: Brand.of(context).muted),
    ),
    if (widget.tenant == 'UK') ...[
      label('Which part of the UK *'),
      Wrap(
        spacing: 7,
        children: [
          for (final r in [
            'England and Wales',
            'Scotland',
            'Northern Ireland',
            'Outside the UK',
          ])
            ChoiceChip(
              label: Text(r),
              selected: region == r,
              onSelected: (_) => setState(() => region = r),
            ),
        ],
      ),
    ],
    label(t('Town or city', '시/군/구')),
    TextField(
      controller: where,
      maxLength: 120,
      decoration: input(
        t(switch (widget.tenant) {
          'UK' => 'e.g. Leeds',
          'KR' => 'e.g. Gangnam-gu, Seoul',
          _ => 'e.g. Manila',
        }, '예: 서울특별시 강남구'),
      ).copyWith(counterText: ''),
    ),
    const Divider(height: 32),
    label(t('What happened, and when?', '무슨 일이 언제쯤 있었나요?')),
    TextField(
      key: const Key('case-notes'),
      controller: notes,
      minLines: 3,
      maxLines: 7,
      maxLength: story
          ? 8000
          : kr
          ? 11000
          : 900,
      decoration: input(t('Tell us what happened.', '자세히 알려 주세요.')),
    ),
    if (widget.tenant != 'PH')
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('voice-start'),
          onPressed: busy ? null : recordStory,
          icon: const Icon(Icons.mic_none),
          label: Text(t('Add by voice', '음성으로 추가하기')),
        ),
      ),
    label(t('What outcome would you like? (optional)', '어떤 결과를 원하시나요? (선택)')),
    TextField(
      controller: outcome,
      minLines: 2,
      maxLines: 5,
      maxLength: 900,
      decoration: input(''),
    ),
  ];
  List<Widget> peopleStep() => [
    heading(
      t('Who is involved?', '누가 관련되어 있나요?'),
      t(
        'Tell us your side, and who else is part of this.',
        '이용자의 입장과 관련된 다른 사람을 알려 주세요.',
      ),
    ),
    label(t('Which side are you on?', '어느 쪽이신가요?')),
    for (final (code, name, desc) in <(String?, String, String)>[
      (
        'CLAIMANT',
        t("I'm bringing the complaint", '제가 문제를 제기합니다'),
        t("I'm raising an issue or making a claim.", '문제를 제기하거나 청구를 하려고 합니다.'),
      ),
      (
        'RESPONDENT',
        t("I'm responding to one", '제기된 문제에 대응합니다'),
        t(
          'Someone raised an issue or claim against me.',
          '누군가 저에게 문제를 제기하거나 청구를 했습니다.',
        ),
      ),
      (
        null,
        t('Not sure yet', '아직 모르겠음'),
        t('You can set this later.', '나중에 정할 수 있습니다.'),
      ),
    ])
      choice(
        name,
        side == code,
        () => setState(() => side = code),
        description: desc,
      ),
    const Divider(height: 32),
    label(t('Other people or companies', '다른 사람 또는 회사')),
    for (final p in people)
      Padding(
        key: ObjectKey(p),
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          children: [
            TextFormField(
              initialValue: p.name,
              maxLength: 150,
              decoration: input(t('Name', '이름')),
              onChanged: (n) => p.name = n,
            ),
            Row(
              children: [
                Expanded(
                  child: DropdownButton<String>(
                    value: p.role,
                    isExpanded: true,
                    items: [
                      for (final (v, krLabel) in [
                        ('Opposing party', '상대방'),
                        ('Witness', '증인'),
                        ('Other', '기타'),
                      ])
                        DropdownMenuItem(value: v, child: Text(t(v, krLabel))),
                    ],
                    onChanged: (v) => setState(() => p.role = v!),
                  ),
                ),
                IconButton(
                  tooltip: t('Remove', '삭제'),
                  onPressed: () => setState(() => people.remove(p)),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ],
        ),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        icon: const Icon(Icons.add),
        label: Text(t('Add person or company', '사람 또는 회사 추가')),
        onPressed: () => setState(() => people.add(_Party())),
      ),
    ),
  ];
  List<Widget> budgetStep() => [
    heading(
      'Your budget',
      'Optional. Share what you can spend with your chosen lawyer.',
    ),
    if (widget.tenant == 'PH')
      const Text(
        "Lawyers aren't available on this site yet. You can add a budget when they are.",
        style: TextStyle(),
      )
    else ...[
      label('What can you spend on a lawyer?'),
      for (final b in [..._budgetRanges.keys, 'Set my own amount', 'Not sure'])
        choice(b, budget == b, () => setState(() => budget = b)),
      if (budget == 'Set my own amount')
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: input('Your budget in pounds'),
        ),
      label('Which kind of fee would you prefer?'),
      for (final (code, name) in <(String?, String)>[
        ('FIXED_FEE', 'Fixed fee'),
        ('FIRST_CONSULTATION', 'First consultation'),
        (null, 'Either'),
      ])
        choice(name, fee == code, () => setState(() => fee = code)),
    ],
  ];
  List<Widget> filePicker() => [
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: OutlinedButton.icon(
        onPressed: busy || picking ? null : pick,
        style: OutlinedButton.styleFrom(
          minimumSize: story ? const Size(0, 36) : const Size.fromHeight(52),
          padding: story
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
              : null,
          textStyle: story
              ? const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)
              : null,
        ),
        icon: Icon(
          Icons.upload_file_outlined,
          size: story ? 16 : null,
          color: Brand.of(context).accent,
        ),
        label: Text(
          story
              ? t('Attach files (optional)', '파일 첨부 (선택)')
              : t('Choose files', '파일 선택'),
        ),
      ),
    ),
    Text(
      story
          ? t(
              'Review these in your evidence space before adding them to your case.',
              '사건에 추가하기 전에 증거 공간에서 확인하세요.',
            )
          : t('They upload once your case is created.', '사건이 생성되면 업로드됩니다.'),
      style: story
          ? TextStyle(fontSize: 12, height: 1.4, color: Brand.of(context).muted)
          : Theme.of(context).textTheme.bodySmall,
    ),
    for (final (i, file) in files.indexed)
      ListTile(
        contentPadding: const EdgeInsets.only(left: 4),
        leading: const Icon(Icons.description_outlined),
        title: Text(file.name),
        trailing: IconButton(
          tooltip: t('Remove', '삭제'),
          icon: const Icon(Icons.close),
          onPressed: busy ? null : () => setState(() => files.removeAt(i)),
        ),
      ),
  ];

  List<Widget> filesStep() => [
    heading(
      t('Add your documents', '문서 추가'),
      t(
        kr
            ? 'You can attach supporting documents or leave this step empty.'
            : 'Contracts, messages, notices, receipts. The AI reads them to answer your questions. Optional.',
        '증빙 서류를 첨부하거나 이 단계를 비워 둘 수 있습니다.',
      ),
    ),
    ...filePicker(),
    const Divider(height: 30),
    label(t('Case summary', '사건 요약')),
    FolderCover(
      title.text,
      compact: true,
      contextLabel: where.text.trim().isEmpty ? null : where.text.trim(),
    ),
  ];
  Widget storyPage() {
    final b = Brand.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      RoundBack(
                        onPressed: () {
                          if (!busy) Navigator.maybePop(context);
                        },
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              t('New case', '새 사건'),
                              style: TextStyle(fontSize: 12, color: b.muted),
                            ),
                            const SizedBox(height: 7),
                            StepBar(step: 1, total: steps.length + 1),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: b.panel,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: b.line),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 20),
                        Eyebrow(t('Your story', '나의 이야기')),
                        const SizedBox(height: 6),
                        Semantics(
                          header: true,
                          child: Text(
                            t(
                              'What happened?\nJust tell us.',
                              '무슨 일이 있었나요?\n그냥 말씀해 주세요.',
                            ),
                            style: display(32).copyWith(color: b.text),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          t(
                            "Talk the way you’d tell a friend. We’ll ask about anything we need.",
                            '친구에게 이야기하듯 말씀해 주세요. 필요한 건 저희가 여쭤볼게요.',
                          ),
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.45,
                            color: b.muted,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('story-text'),
                          controller: notes,
                          enabled: !busy,
                          minLines: 3,
                          maxLines: 7,
                          maxLength: 8000,
                          decoration: InputDecoration(
                            labelText: t('Tell your story', '이야기 입력'),
                            filled: true,
                            fillColor: b.canvas,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 14,
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        ...filePicker(),
                        const SizedBox(height: 18),
                        Text(
                          t('Or start from one of these', '또는 이 중에서 시작하기'),
                          style: TextStyle(
                            fontSize: 13,
                            color: b.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 0,
                          children: [
                            for (final (en, k) in [
                              ('I was let go without notice', '예고 없이 해고당했어요'),
                              ('My employer owes me pay', '회사가 임금을 주지 않았어요'),
                              (
                                'My landlord kept my deposit',
                                '집주인이 보증금을 돌려주지 않았어요',
                              ),
                              ('I got an eviction notice', '퇴거 통보를 받았어요'),
                            ])
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                labelPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                ),
                                backgroundColor: b.panel,
                                shape: StadiumBorder(
                                  side: BorderSide(color: b.line),
                                ),
                                side: BorderSide(color: b.line),
                                labelStyle: TextStyle(
                                  fontSize: 12.5,
                                  color: b.text,
                                ),
                                label: Text(t(en, k)),
                                onPressed: busy
                                    ? null
                                    : () {
                                        setState(() => notes.text = t(en, k));
                                      },
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Text(
                              error!,
                              style: TextStyle(color: b.danger),
                            ),
                          ),
                        FilledButton(
                          key: const Key('story-send'),
                          onPressed: busy || picking ? null : sendStory,
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              sendingStory
                                  ? t('Sending your story…', '이야기를 보내는 중…')
                                  : t('Review and send', '확인 후 보내기'),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.mic_none),
                          key: const Key('voice-start'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: busy ? null : recordStory,
                          label: Text(
                            t('Tell your story by voice', '음성으로 이야기하기'),
                          ),
                        ),
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() {
                                    if (title.text.trim().isEmpty) {
                                      title.text = String.fromCharCodes(
                                        notes.text
                                            .trim()
                                            .split("\n")
                                            .first
                                            .runes
                                            .take(75),
                                      );
                                    }
                                    story = false;
                                    error = null;
                                  }),
                            child: Text(
                              t(
                                'Prefer a form? Fill it in instead',
                                '양식이 편하신가요? 양식으로 작성하기',
                              ),
                              style: TextStyle(
                                color: b.muted,
                                decoration: TextDecoration.underline,
                                decorationColor: b.muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    t(
                      'AI guidance, not legal advice. Check dates before you rely on them.',
                      'AI 안내이며 법률 자문이 아닙니다. 날짜는 직접 확인해 주세요.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11.5, color: b.faint),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (story) return storyPage();
    final last = step == steps.length - 1;
    return PopScope(
      canPop: step == 0 && !busy && !picking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && step > 0 && !busy && !picking) changeStep(step - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 68,
          leadingWidth: 64,
          leading: Center(
            child: RoundBack(onPressed: busy || picking ? null : back),
          ),
          titleSpacing: 4,
          title: Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        steps[step],
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Brand.of(context).muted,
                        ),
                      ),
                    ),
                    Text(
                      t(
                        'Step ${step + 1} of ${steps.length}',
                        '${steps.length}단계 중 ${step + 1}단계',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Brand.of(context).muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                StepBar(step: step + 1, total: steps.length),
              ],
            ),
          ),
        ),
        body: CaseLoad<List<CaseArea>>(
          load: widget.repo.areas,
          render: (options) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
            children: step == 0
                ? details(options)
                : step == 1
                ? peopleStep()
                : last
                ? filesStep()
                : budgetStep(),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        error!,
                        style: TextStyle(color: Brand.of(context).danger),
                      ),
                    ),
                  ),
                Row(
                  children: [
                    if (step > 0) ...[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy || picking ? null : back,
                          child: Text(t('Back', '뒤로')),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        key: Key(last ? 'case-save' : 'case-continue'),
                        onPressed: busy || picking ? null : next,
                        child: Text(
                          last
                              ? (busy
                                    ? t('Creating…', '생성 중…')
                                    : t('Create case', '사건 만들기'))
                              : t('Continue', '계속'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
