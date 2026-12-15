import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../design_system/auth_frame.dart';
import '../../design_system/theme.dart';
import '../../l10n/app_localizations.dart';
import 'client_handoff.dart';
import 'intake_copy.dart';
import 'intake_draft.dart';
import 'intake_widgets.dart';
import 'web_landing.dart';
import '../../app/client_site.dart';
export 'client_handoff.dart' show Market;
export 'intake_draft.dart';

enum _Step { welcome, story, proof, review }

class Landing extends StatefulWidget {
  const Landing({
    super.key,
    required this.openClient,
    this.onAccount,
    this.onNativeSignIn,
    this.onNativeStart,
    this.initialMarket,
    this.onSaveDraft,
    this.onDraftChanged,
    this.initialDraft,
    this.resumeDraft = false,
    this.startIntake = false,
    this.pickFiles = openFiles,
  });
  final Future<bool> Function(Uri) openClient;
  final ValueChanged<bool>? onAccount;
  final Market? initialMarket;
  final ValueChanged<Market>? onNativeSignIn;
  final ValueChanged<Market>? onNativeStart;
  final ValueChanged<IntakeDraft>? onSaveDraft, onDraftChanged;
  final IntakeDraft? initialDraft;
  final bool resumeDraft, startIntake;
  final Future<List<XFile>> Function() pickFiles;
  @override
  State<Landing> createState() => _LandingState();
}

class _LandingState extends State<Landing> {
  Market? market;
  late IntakeDraft draft = widget.initialDraft ?? const IntakeDraft();
  late _Step step = widget.resumeDraft && draft.story.trim().isNotEmpty
      ? _Step.review
      : widget.startIntake
      ? _Step.story
      : _Step.welcome;
  late final story = TextEditingController(text: draft.story);
  final scroll = ScrollController(), storyFocus = FocusNode();
  bool showValidation = false,
      picking = false,
      pickerError = false,
      saving = false;
  @override
  void dispose() {
    scroll.dispose();
    storyFocus.dispose();
    story.dispose();
    super.dispose();
  }

  void update(IntakeDraft next) {
    draft = next;
    widget.onDraftChanged?.call(next);
  }

  void go(_Step next) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      step = next;
      showValidation = false;
      pickerError = false;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  void back() {
    switch (step) {
      case _Step.welcome:
        break;
      case _Step.story:
        if (widget.startIntake) {
          Navigator.maybePop(context);
        } else {
          go(_Step.welcome);
        }
      case _Step.proof:
        go(_Step.story);
      case _Step.review:
        go(_Step.proof);
    }
  }

  Future<void> chooseFiles() async {
    if (picking) return;
    setState(() {
      picking = true;
      pickerError = false;
    });
    try {
      final chosen = await widget.pickFiles();
      if (!mounted || chosen.isEmpty) return;
      setState(
        () => update(draft.copyWith(files: [...draft.files, ...chosen])),
      );
    } catch (_) {
      if (mounted) setState(() => pickerError = true);
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  void signIn(Market value) {
    if (widget.onNativeSignIn != null) {
      widget.onNativeSignIn!(value);
      return;
    }
    if (widget.onAccount != null) {
      widget.onAccount!(true);
      return;
    }
    openOnClient(context, widget.openClient, value.destination(true));
  }

  void next() {
    if (story.text.trim().isEmpty) {
      setState(() => showValidation = true);
      storyFocus.requestFocus();
      return;
    }
    go(_Step.proof);
  }

  void save() {
    if (saving || widget.onSaveDraft == null) return;
    setState(() => saving = true);
    try {
      widget.onSaveDraft!(draft.copyWith(story: story.text.trim()));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (step == _Step.welcome) {
      return WebLanding(
        initialMarket: market ?? widget.initialMarket,
        openClient: widget.openClient,
        onMarket: (next) => market = next,
        onSignIn: signIn,
        onStartSignIn: widget.onNativeStart ?? signIn,
        onSearch: (text) {
          update(draft.copyWith(story: text));
          story.text = text;
        },
      );
    }
    final c = IntakeCopy(context);
    final loc = AppLocalizations.of(context)!;
    final width = MediaQuery.sizeOf(context).width;
    final gutter = (width * .05).clamp(20.0, 42.0);
    final wide = width >= 620;
    final content = switch (step) {
      _Step.welcome => <Widget>[],
      _Step.story => [
        IntakeTag(c.stepStory),
        IntakeHeading(c.t('What happened?', '어떤 일이 있었나요?')),
        Text(
          c.t(
            'Tell the story in your own words. Start wherever you remember.',
            '기억나는 일부터 편하게 적어 주세요.',
          ),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 24),
        TextField(
          key: const Key('intake-story'),
          controller: story,
          focusNode: storyFocus,
          minLines: 5,
          maxLines: 10,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 2000,
          onChanged: (v) {
            update(draft.copyWith(story: v));
            if (showValidation && v.trim().isNotEmpty) {
              setState(() => showValidation = false);
            }
          },
          decoration: InputDecoration(
            labelText: c.story,
            alignLabelWithHint: true,
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            errorText: showValidation
                ? c.t(
                    'Write a line before continuing.',
                    '다음으로 넘어가기 전에 이야기를 적어 주세요.',
                  )
                : null,
          ),
        ),
        const SizedBox(height: 16),
        IntakePrimary(
          key: const Key('intake-next'),
          label: c.t('Continue', '계속'),
          onPressed: next,
        ),
      ],
      _Step.proof => [
        IntakeTag(c.stepProof),
        IntakeHeading(c.proof),
        Text(
          c.t(
            'Choose screenshots, receipts or other files from your device. You can also continue without files.',
            '기기에서 스크린샷, 영수증 등 관련 파일을 선택하세요. 파일 없이 계속할 수도 있어요.',
          ),
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 22),
        OutlinedButton.icon(
          key: const Key('intake-add-files'),
          onPressed: picking ? null : chooseFiles,
          icon: const Icon(Icons.attach_file),
          label: Text(c.t('Choose files', '파일 선택')),
        ),
        const SizedBox(height: 14),
        ...fileRows(c, true),
        if (pickerError)
          Semantics(
            liveRegion: true,
            child: Text(
              c.t(
                'Could not open the file picker. Please try again.',
                '파일 선택기를 열지 못했습니다. 다시 시도하세요.',
              ),
            ),
          ),
        const SizedBox(height: 22),
        IntakePrimary(
          key: const Key('intake-review'),
          label: c.t('Review my draft', '초안 검토하기'),
          onPressed: picking ? null : () => go(_Step.review),
        ),
      ],
      _Step.review => [
        IntakeTag(c.stepReview),
        IntakeHeading(c.t('Your case draft', '내 사건 초안')),
        ReviewLabel(
          c.story,
          c.t('Edit story', '이야기 수정'),
          const Key('intake-edit-story'),
          () => go(_Step.story),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Brand.of(context).panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Brand.of(context).line),
          ),
          child: ClientNote(draft.story.trim()),
        ),
        const SizedBox(height: 18),
        ReviewLabel(
          c.files,
          c.t('Edit files', '파일 수정'),
          const Key('intake-edit-files'),
          () => go(_Step.proof),
        ),
        ...fileRows(c, false),
        const SizedBox(height: 22),
        if (widget.onSaveDraft != null)
          IntakePrimary(
            key: const Key('intake-save'),
            label: c.t('Save to my cases', '내 사건에 저장'),
            onPressed: saving ? null : save,
          )
        else
          Text(
            c.t(
              'This draft stays in this browser session. Use the mobile app to save a case to your account.',
              '이 초안은 현재 브라우저 세션에만 남습니다. 계정에 사건을 저장하려면 모바일 앱을 이용하세요.',
            ),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
      ],
    };
    return PopScope(
      canPop:
          step == _Step.welcome || (step == _Step.story && widget.startIntake),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && step != _Step.welcome) back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ColoredBox(
                color: Brand.of(context).canvas,
                child: CustomScrollView(
                  controller: scroll,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Container(
                        constraints: BoxConstraints(minHeight: wide ? 82 : 76),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(color: Brand.of(context).line),
                          ),
                        ),
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        child: Row(
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: const BrandLockup(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        wide ? 52 : 25,
                        gutter,
                        30,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (step != _Step.welcome)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  key: const Key('intake-back'),
                                  onPressed: picking ? null : back,
                                  icon: const Icon(Icons.arrow_back, size: 18),
                                  label: Text(loc.back),
                                ),
                              ),
                            ...content,
                          ],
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
    );
  }

  List<Widget> fileRows(IntakeCopy c, bool editable) {
    if (draft.files.isEmpty) {
      return [
        Text(
          c.noFiles,
          style: bodyStyle.copyWith(color: Brand.of(context).muted),
        ),
      ];
    }
    return [
      for (var i = 0; i < draft.files.length; i++)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            Icons.description_outlined,
            color: Brand.of(context).accent,
          ),
          title: Text(draft.files[i].name),
          trailing: editable
              ? IconButton(
                  tooltip: c.t(
                    'Remove ${draft.files[i].name}',
                    '${draft.files[i].name} 삭제',
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    final files = [...draft.files]..removeAt(i);
                    update(draft.copyWith(files: files));
                  }),
                )
              : null,
        ),
    ];
  }
}
