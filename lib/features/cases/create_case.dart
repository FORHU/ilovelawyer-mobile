import '../../design_system/readable_width.dart';
import 'dart:async';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../design_system/orb.dart';
import 'voice_intake.dart';
import '../../core/network/api_client.dart';
import '../../design_system/auth_frame.dart';
import '../../design_system/theme.dart';
import '../landing/intake_draft.dart';
import 'case_drafts.dart';
import '../lawyers/chosen_lawyer.dart';
import 'case_pages.dart';
import 'case_repository.dart';
import 'story_flow.dart';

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
    this.onStoryChanged,
    this.drafts,
    this.saved,
    this.onSavedAsDraft,
  });

  /// Where New case is kept as a draft when the client leaves it unfinished; none, not kept.
  final CaseDrafts? drafts;

  /// The draft being continued, if any.
  final SavedCaseDraft? saved;

  /// What was here is now in Drafts, so the in-memory story can go.
  final VoidCallback? onSavedAsDraft;
  final Future<bool> Function(BuildContext)? confirmConsent, confirmRecording;

  /// The case a story made: its id, the files to upload with it, and the story as sent.
  final void Function(String, List<XFile>, String)? onStoryCreated;

  /// The story as it changes, before it's sent, to keep as a draft.
  final void Function(String)? onStoryChanged;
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

class _CreateCaseState extends State<CreateCase> with WidgetsBindingObserver {
  final title = TextEditingController(),
      where = TextEditingController(),
      notes = TextEditingController(),
      outcome = TextEditingController(),
      amount = TextEditingController();
  final scroll = ScrollController();
  final areas = <String>{}, people = <_Party>[];
  late final files = [...widget.initialDraft.files];
  late bool story = !widget.preferForm;
  // Typing was chosen (or there's already something to read over): the editor shows. Some of the
  // story was spoken, so it asks for a read-over. Start over is asking to confirm.
  late bool typing = widget.initialDraft.story.trim().isNotEmpty;
  bool heard = false, clearing = false, allStarters = false;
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
  late final draftId = widget.saved?.id ?? newDraftId();

  /// The case was made: nothing to keep as a draft.
  bool made = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.saved;
    if (saved != null) {
      restore(saved);
    } else {
      notes.text = widget.initialDraft.story.trim();
      title.text = String.fromCharCodes(
        notes.text.split('\n').first.runes.take(75),
      );
    }
    notes.addListener(storyChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  /// Picks a draft up where it was left.
  void restore(SavedCaseDraft saved) {
    story = saved.mode == 'story';
    title.text = saved.title;
    notes.text = saved.notes;
    lastStory = saved.notes;
    where.text = saved.where;
    outcome.text = saved.outcome;
    amount.text = saved.amount;
    areas.addAll(saved.areas);
    for (final (name, role) in saved.people) {
      people.add(
        _Party()
          ..name = name
          ..role = role,
      );
    }
    region = saved.region;
    side = saved.side;
    fee = saved.fee;
    budget = saved.budget ?? budget;
    files.addAll(saved.pickedFiles);
    typing = saved.notes.trim().isNotEmpty;
  }

  SavedCaseDraft snapshot() => SavedCaseDraft(
    id: draftId,
    updatedAt: DateTime.now(),
    mode: story ? 'story' : 'form',
    title: title.text,
    notes: notes.text,
    where: where.text,
    outcome: outcome.text,
    amount: amount.text,
    areas: areas.toList(),
    people: [for (final p in people) (p.name, p.role)],
    region: region,
    side: side,
    fee: fee,
    budget: budget,
  );

  /// Keeps what's here as a draft (or updates the one being continued). Nothing written or
  /// picked keeps nothing, and a draft emptied out is deleted.
  void keepDraft() {
    final drafts = widget.drafts;
    if (made || drafts == null) return;
    final draft = snapshot();
    if (!draft.hasContent && files.isEmpty && widget.saved == null) return;
    unawaited(drafts.save(draft, List.of(files)));
    if (draft.hasContent || files.isNotEmpty) widget.onSavedAsDraft?.call();
  }

  /// The case is made from this New case: its draft leaves the list.
  void caseMade() {
    made = true;
    unawaited(widget.drafts?.made(draftId));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Android can close the app in the background; keep what's here first.
    if (state == AppLifecycleState.paused) keepDraft();
  }

  String lastStory = '';
  void storyChanged() {
    if (!story || notes.text == lastStory) return;
    lastStory = notes.text;
    widget.onStoryChanged?.call(notes.text);
    if (mounted) setState(() => error = null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    keepDraft();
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
      if (mounted) {
        caseMade();
        widget.onCreated(c.id, List.unmodifiable(files));
      }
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
    if (story && transcript.trim() != notes.text.trim()) {
      typing = true;
      heard = true;
    }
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
    if (text.length < storyMinLength) {
      setState(
        () => error = t(
          'Tell us a little more: a sentence or two is enough.',
          '조금 더 알려 주세요. 한두 문장이면 충분합니다.',
        ),
      );
      return;
    }
    // A long recording can say more than fits; the box's own limit only stops typing.
    if (text.length > storyMaxLength) {
      setState(
        () => error = t(
          'Your story is too long to send in one go. Shorten it a little, and you can add the rest when we ask.',
          '이야기가 길어서 한 번에 보낼 수 없어요. 조금 줄여 주세요. 나머지는 저희가 여쭤볼 때 더해 주시면 됩니다.',
        ),
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      // The AI reads it, so the step for sensitive information comes first. Declined, nothing is
      // made and the story stays as it is.
      if (await widget.confirmConsent?.call(context) != true) {
        if (mounted) {
          setState(
            () => error = kr
                ? t(
                    'Your story was not sent. AI needs both consent choices. You can also use the manual form.',
                    '이야기를 보내지 않았습니다. AI를 사용하려면 두 항목에 모두 동의해야 합니다. 대신 양식으로 직접 작성할 수 있습니다.',
                  )
                : 'We can’t read your story until you agree to how sensitive information is handled. You can fill in the form instead.',
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() => sendingStory = true);
      final result = await widget.repo.request(
        'POST',
        '/client/cases/story',
        body: {'text': text},
      );
      final id = result['case']['id'] as String;
      if (mounted) {
        caseMade();
        final created = widget.onStoryCreated;
        if (created != null) {
          created(id, List.unmodifiable(files), text);
        } else {
          widget.onCreated(id, List.unmodifiable(files));
        }
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiException && e.message.isNotEmpty
              ? e.message
              : t(
                  'We couldn’t save your story. Try again.',
                  '이야기를 저장하지 못했습니다. 다시 시도해 주세요.',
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
    ChosenLawyerBanner(
      tenant: widget.tenant,
      padding: const EdgeInsets.only(bottom: 16),
    ),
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

  /// The starters a site shows, as the web's storySuggestions: the same on every site with the
  /// story, plus Korea's jeonse deposit.
  List<(String, List<(String, String)>)> get starters => [
    (
      t('Employment', '노동'),
      [
        ('I was let go without notice', '예고 없이 해고당했어요'),
        ('My employer owes me pay', '회사가 임금을 주지 않아요'),
      ],
    ),
    (
      t('Housing', '주거'),
      [
        ('My landlord kept my deposit', '집주인이 보증금을 돌려주지 않아요'),
        ('I got an eviction notice', '퇴거 통보를 받았어요'),
        if (kr) ('I want my jeonse deposit back', '전세보증금을 돌려받고 싶어요'),
      ],
    ),
    (
      t('Family', '가족'),
      [('I need help with child support', '양육비 문제로 도움이 필요해요')],
    ),
    (
      t('Money', '금전'),
      [
        ('Someone owes me money', '받을 돈이 있어요'),
        ('A shop won’t refund me', '가게에서 환불을 안 해줘요'),
      ],
    ),
  ];

  /// While the box is empty, or holds a starter as it was tapped (so another can be tapped
  /// instead). Once the client writes their own, they go.
  bool get offersStarters {
    final typed = notes.text.trim();
    return typed.isEmpty ||
        starters.any((g) => g.$2.any((p) => t(p.$1, p.$2) == typed));
  }

  bool get canSend =>
      notes.text.trim().length >= storyMinLength && !busy && !picking;

  void typeInstead() => setState(() {
    typing = true;
    error = null;
  });

  void useForm() => setState(() {
    if (title.text.trim().isEmpty) {
      title.text = String.fromCharCodes(
        notes.text.trim().split('\n').first.runes.take(75),
      );
    }
    story = false;
    error = null;
  });

  Widget starterList({VoidCallback? onOther}) {
    final b = Brand.of(context);
    final prompts = [for (final g in starters) ...g.$2];
    final shown = allStarters ? prompts : prompts.take(4).toList();
    Widget plain(String label, VoidCallback onTap) => Material(
      color: Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(color: b.line, style: BorderStyle.solid),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: busy ? null : onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: b.muted,
            ),
          ),
        ),
      ),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (en, ko) in shown)
          Material(
            color: b.panel,
            shape: StadiumBorder(side: BorderSide(color: b.line)),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: busy
                  ? null
                  : () => setState(() {
                      notes.text = t(en, ko);
                      notes.selection = TextSelection.collapsed(
                        offset: notes.text.length,
                      );
                      typing = true;
                      error = null;
                    }),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 15, color: b.accent),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        t(en, ko),
                        style: TextStyle(fontSize: 14.5, color: b.text),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (shown.length < prompts.length)
          plain(t('More…', '더 보기…'), () => setState(() => allStarters = true)),
        if (onOther != null) plain(t('Something else', '다른 문제예요'), onOther),
      ],
    );
  }

  Widget formLink() => Center(
    child: TextButton(
      onPressed: busy ? null : useForm,
      child: Text(
        t('Prefer a form? Fill it in instead', '양식이 편하신가요? 양식으로 작성하기'),
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: Brand.of(context).muted,
          decoration: TextDecoration.underline,
          decorationColor: Brand.of(context).muted,
        ),
      ),
    ),
  );

  Widget disclaimer() => Text(
    t('AI guidance, not legal advice.', 'AI 안내이며 법률 자문이 아닙니다.'),
    textAlign: TextAlign.center,
    style: TextStyle(fontSize: 12.5, color: Brand.of(context).muted),
  );

  List<Widget> chooseScreen() {
    final b = Brand.of(context);
    return [
      StoryHeading(
        eyebrow: t('Your story', '나의 이야기'),
        title: t('What happened? Just tell us.', '무슨 일이 있었나요? 편하게 말씀해 주세요.'),
        subtitle: t(
          'Talk the way you’d tell a friend. Don’t worry about missing something. We’ll ask about anything we need.',
          '친구에게 이야기하듯 말씀해 주세요. 빠뜨려도 괜찮아요. 필요한 건 저희가 여쭤볼게요.',
        ),
      ),
      // The orb is the mic: tap it and start talking.
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            Semantics(
              button: true,
              label: t('Tap to start talking', '눌러서 말하기 시작'),
              child: Material(
                type: MaterialType.transparency,
                shape: const CircleBorder(),
                child: InkWell(
                  key: const Key('voice-start'),
                  customBorder: const CircleBorder(),
                  onTap: busy ? null : recordStory,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      const ExcludeSemantics(child: Orb(size: 150)),
                      Icon(
                        Icons.mic,
                        size: 30,
                        color: Colors.white.withValues(alpha: .9),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            ExcludeSemantics(
              child: Text(
                t('Tap to start talking', '눌러서 말하기 시작'),
                style: TextStyle(fontSize: 13.5, color: b.muted),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('story-type-instead'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: busy ? null : typeInstead,
              icon: const Icon(Icons.keyboard_outlined, size: 18),
              label: Text(t('Type it instead', '대신 글로 쓰기')),
            ),
            const SizedBox(height: 12),
            disclaimer(),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Text(
        t('Or start from one of these', '또는 이 중에서 시작하기'),
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: b.muted,
        ),
      ),
      const SizedBox(height: 10),
      starterList(onOther: typeInstead),
      const SizedBox(height: 12),
      formLink(),
      const SizedBox(height: 8),
      ...filePicker(),
    ];
  }

  List<Widget> editScreen() {
    final b = Brand.of(context);
    final text = notes.text;
    final short = text.trim().length < storyMinLength;
    final nearLimit = text.length > storyMaxLength * .85;
    final status = nearLimit
        ? t(
            '${text.length} of $storyMaxLength characters',
            '$storyMaxLength자 중 ${text.length}자',
          )
        : short
        ? t('A sentence or two is enough', '한두 문장이면 충분해요')
        : null;
    return [
      StoryHeading(
        eyebrow: t('Your story', '나의 이야기'),
        title: t('What happened? Type it out.', '무슨 일이 있었나요? 글로 써 주세요.'),
        subtitle: t(
          'Start from the beginning. Plain words are fine, and so is a rough draft.',
          '처음부터 써 주세요. 쉬운 말로, 대충 써도 괜찮아요.',
        ),
      ),
      const SizedBox(height: 20),
      if (handedOver)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Container(
            key: const Key('story-from-website'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: b.accentSoft,
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.language, size: 14, color: b.accent),
                const SizedBox(width: 5),
                Text(
                  t('From ilovelawyer.com', 'ilovelawyer.com에서 가져옴'),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: b.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: b.paper,
          border: Border.all(color: b.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (heard)
              Container(
                color: b.accent.withValues(alpha: .1),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check, size: 16, color: b.accent),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t(
                          'We wrote down what we heard. Read it over and fix any words we got wrong.',
                          '들은 내용을 받아 적었어요. 읽어 보시고 잘못 적힌 말이 있으면 고쳐 주세요.',
                        ),
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: b.text,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              key: const Key('story-text'),
              controller: notes,
              enabled: !busy,
              autofocus: text.isEmpty,
              minLines: 6,
              maxLines: 14,
              maxLength: storyMaxLength,
              style: const TextStyle(fontSize: 16, height: 1.6),
              decoration: InputDecoration(
                hintText: t(
                  'For example: My manager let me go last week without any notice…',
                  '예: 지난주에 상사가 아무 통보 없이 저를 해고했어요…',
                ),
                semanticCounterText: t('Your story', '나의 이야기'),
                counterText: '',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
            ),
            if (clearing)
              Container(
                color: b.danger.withValues(alpha: .07),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.error_outline, size: 18, color: b.danger),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t('Clear your story?', '이야기를 지울까요?'),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                t(
                                  'Everything you’ve written or said here will be deleted. You can’t undo this.',
                                  '여기에 쓰거나 말씀하신 내용이 모두 지워져요. 되돌릴 수 없어요.',
                                ),
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: b.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          autofocus: true,
                          onPressed: () => setState(() => clearing = false),
                          child: Text(t('Keep my story', '이야기 유지하기')),
                        ),
                        OutlinedButton(
                          key: const Key('story-clear'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: b.danger,
                            side: BorderSide(color: b.danger),
                          ),
                          onPressed: () => setState(() {
                            clearing = false;
                            notes.clear();
                            typing = false;
                            heard = false;
                            error = null;
                          }),
                          child: Text(t('Clear story', '이야기 지우기')),
                        ),
                      ],
                    ),
                  ],
                ),
              )
            else if (text.trim().isNotEmpty || status != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: b.line)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      if (text.trim().isNotEmpty)
                        TextButton.icon(
                          key: const Key('story-start-over'),
                          onPressed: busy
                              ? null
                              : () => setState(() => clearing = true),
                          icon: const Icon(Icons.restart_alt, size: 16),
                          label: Text(t('Start over', '처음부터 다시')),
                        ),
                      const Spacer(),
                      if (status != null)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 12,
                            ),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                status,
                                textAlign: TextAlign.end,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: b.faint,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      if (kr)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, size: 15, color: b.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '주민등록번호는 적지 마세요. 필요하면 변호사가 따로 여쭤볼 거예요.',
                  key: const Key('story-resident-number'),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.45,
                    color: b.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      ...filePicker(),
      if (offersStarters) ...[
        const SizedBox(height: 16),
        Text(
          t('Not sure where to start?', '어디서부터 시작할지 모르겠나요?'),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          t(
            'Pick one, then change it however you like.',
            '하나를 고른 뒤 원하는 대로 고쳐 쓰세요.',
          ),
          style: TextStyle(fontSize: 13.5, color: b.muted),
        ),
        const SizedBox(height: 12),
        starterList(),
      ],
      // A phone's way to the form is on the first screen; Korea keeps one here too.
      if (kr) ...[const SizedBox(height: 12), formLink(), disclaimer()],
    ];
  }

  /// A story the website handed over (typed on ilovelawyer.com before signing in).
  bool get handedOver =>
      widget.saved == null &&
      widget.initialDraft.story.trim().isNotEmpty &&
      notes.text.trim().isNotEmpty;

  Widget storyPage() {
    final b = Brand.of(context);
    final choosing = !typing && notes.text.isEmpty;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        bottomNavigationBar: choosing
            ? null
            : SafeArea(
                top: false,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: b.line)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      10,
                      16,
                      12 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Semantics(
                              liveRegion: true,
                              child: Text(
                                error!,
                                style: TextStyle(fontSize: 14, color: b.danger),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            Material(
                              color: b.accent.withValues(alpha: .14),
                              shape: const StadiumBorder(),
                              child: InkWell(
                                key: const Key('voice-start'),
                                customBorder: const StadiumBorder(),
                                onTap: busy ? null : recordStory,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    8,
                                    6,
                                    16,
                                    6,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      CircleAvatar(
                                        radius: 14,
                                        backgroundColor: b.accent,
                                        child: Icon(
                                          Icons.mic,
                                          size: 15,
                                          color: b.onAccent,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        notes.text.trim().isEmpty
                                            ? t('Talk instead', '대신 말로 하기')
                                            : t('Keep talking', '이어서 말하기'),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          color: b.text,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.icon(
                                key: const Key('story-send'),
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size.fromHeight(48),
                                ),
                                onPressed: canSend ? sendStory : null,
                                icon: sendingStory
                                    ? SizedBox.square(
                                        dimension: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: b.muted,
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                                label: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    sendingStory
                                        ? t(
                                            'Saving your story…',
                                            '이야기를 저장하는 중…',
                                          )
                                        : t('Continue', '계속'),
                                  ),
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
        body: ReadableWidth(
          child: SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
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
                      Text(
                        t('New case', '새 사건'),
                        style: TextStyle(fontSize: 12.5, color: b.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ChosenLawyerBanner(
                    tenant: widget.tenant,
                    padding: const EdgeInsets.only(bottom: 16),
                  ),
                  ...(choosing ? chooseScreen() : editScreen()),
                  if (error != null && choosing) ...[
                    const SizedBox(height: 12),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error!,
                        style: TextStyle(fontSize: 14, color: b.danger),
                      ),
                    ),
                  ],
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
