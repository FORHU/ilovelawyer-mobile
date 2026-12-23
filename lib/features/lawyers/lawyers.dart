import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'consultation_request.dart';
import '../../core/network/api_client.dart';
import '../../design_system/brand_sheet.dart';
import '../../design_system/theme.dart';
import '../cases/case_repository.dart';
import '../cases/client_shell.dart';
import '../documents/documents_repository.dart';

class LawyersPage extends StatefulWidget {
  const LawyersPage({
    super.key,
    required this.repo,
    required this.tenant,
    required this.openClient,
    required this.documents,
    this.lawyerId,
    this.caseId,
  });
  final CaseRepository repo;
  final DocumentsRepository documents;
  final String tenant;
  final Future<bool> Function(Uri) openClient;
  final String? lawyerId, caseId;
  @override
  State<LawyersPage> createState() => _LawyersPageState();
}

class _LawyersPageState extends State<LawyersPage> {
  final search = TextEditingController();
  Timer? debounce;
  List<Json> rows = [];
  Json? profile;
  List<CaseArea> areas = [];
  String? area, jurisdiction, caseArea, caseTitle, activeCaseId;
  final languages = <String>{};
  String sort = 'match';
  int fee = 150, total = 0, page = 0, generation = 0;
  bool loading = true, failed = false, missing = false;
  bool get kr => widget.tenant == 'KR';
  bool get ph => widget.tenant == 'PH';
  String t(String en, String ko) => label(context, en, ko);
  List<String> texts(Object? v) =>
      v is List ? v.whereType<String>().toList() : const [];
  @override
  void initState() {
    super.initState();
    initialise();
  }

  @override
  void didUpdateWidget(LawyersPage old) {
    super.didUpdateWidget(old);
    if (old.tenant != widget.tenant ||
        old.lawyerId != widget.lawyerId ||
        old.caseId != widget.caseId ||
        old.repo != widget.repo) {
      initialise();
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> initialise() async {
    final version = ++generation;
    debounce?.cancel();
    search.clear();
    area = null;
    jurisdiction = null;
    caseArea = null;
    caseTitle = null;
    activeCaseId = null;
    languages.clear();
    fee = 150;
    sort = 'match';
    profile = null;
    rows = [];
    page = total = 0;
    failed = missing = false;
    loading = !ph;
    if (ph) return;
    if (widget.lawyerId != null) {
      await loadProfile();
      return;
    }
    try {
      final defaults = await Future.wait<dynamic>([
        widget.repo.areas(),
        widget.repo.request('GET', '/client/cases'),
      ]);
      if (!mounted || version != generation) return;
      areas = defaults.first as List<CaseArea>;
      final cases = (defaults.last as List).whereType<Json>();
      final current = widget.caseId == null
          ? cases.firstOrNull
          : cases.where((c) => c['id'] == widget.caseId).firstOrNull;
      if (widget.caseId != null && current == null) {
        throw StateError('Selected case unavailable');
      }
      final code = (current?['areas'] as List?)
          ?.whereType<Map>()
          .firstOrNull?['code'];
      caseTitle = current?['title'] as String?;
      activeCaseId = current?['id'] as String?;
      caseArea = areas.where((a) => a.code == code).firstOrNull?.code;
      area = caseArea;
      jurisdiction = kr ? null : current?['ukJurisdiction'] as String?;
    } catch (_) {
      if (!mounted || version != generation) return;
      setState(() {
        failed = true;
        loading = false;
      });
      return;
    }
    await loadList();
  }

  Future<void> loadList({bool more = false}) async {
    final version = ++generation;
    final next = more ? page + 1 : 1;
    setState(() {
      loading = true;
      failed = false;
      if (!more) {
        page = 0;
        rows = [];
      }
    });
    final query = <String, dynamic>{
      'sort': sort,
      'page': '$next',
      'limit': '20',
      if (caseArea != null) 'caseArea': caseArea,
      if (area != null) 'area': area,
      if (jurisdiction != null) 'jurisdiction': jurisdiction,
      if (!kr && fee < 150) 'maxConsultationMinor': '${fee * 100}',
      if (languages.isNotEmpty) 'languages': languages.toList(),
      if (search.text.trim().isNotEmpty) 'q': search.text.trim(),
    };
    try {
      final res =
          await widget.repo.request(
                'GET',
                Uri(path: '/client/lawyers', queryParameters: query).toString(),
              )
              as Json;
      final data = (res['data'] as List).cast<Json>();
      if (!mounted || version != generation) return;
      setState(() {
        rows = more ? [...rows, ...data] : data;
        total = res['total'] as int;
        page = next;
        loading = false;
      });
    } catch (_) {
      if (mounted && version == generation) {
        setState(() {
          loading = false;
          failed = true;
        });
      }
    }
  }

  Future<void> loadProfile() async {
    final version = ++generation;
    setState(() {
      loading = true;
      failed = missing = false;
    });
    try {
      final result =
          await widget.repo.request(
                'GET',
                '/client/lawyers/${Uri.encodeComponent(widget.lawyerId!)}',
              )
              as Json;
      if (mounted && version == generation) {
        setState(() {
          profile = result;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && version == generation) {
        setState(() {
          loading = false;
          missing = e is ApiException && e.statusCode == 404;
          failed = !missing;
        });
      }
    }
  }

  String feeFor(Json l) {
    final money = l['firstConsultationFee'] as Map?;
    if (money == null) return t('Not offered', '제공하지 않음');
    final amount = money['amountMinor'] as num;
    if (amount == 0) return t('Free', '무료');
    final currency = money['currency'] as String;
    return NumberFormat.simpleCurrency(
      name: currency,
      locale: kr ? 'ko_KR' : 'en_GB',
      decimalDigits: currency == 'KRW' || amount % 100 == 0 ? 0 : 2,
    ).format(currency == 'KRW' ? amount : amount / 100);
  }

  String rating(Json l) => l['rating'] == null || l['reviewCount'] == 0
      ? t('No reviews yet', '아직 후기가 없습니다')
      : '${(l['rating'] as num).toStringAsFixed(1)} (${l['reviewCount']})';
  Widget ratingLine(Json l) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      if (l['rating'] != null && l['reviewCount'] != 0)
        Icon(Icons.star, size: 14, color: Brand.of(context).accent),
      small(rating(l)),
    ],
  );
  String get registrationNote => t(
    'A registration check does not recommend the lawyer or guarantee an outcome.',
    '등록 확인은 변호사 추천이나 사건 결과에 대한 보증을 의미하지 않습니다.',
  );
  void openRequest(Json lawyer) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConsultationRequestPage(
          request: widget.repo.request,
          tenant: widget.tenant,
          lawyer: lawyer,
          caseId: widget.caseId ?? activeCaseId,
          documents: widget.documents,
        ),
      ),
    );
  }

  void showProfile(Json l) {
    final uri = Uri(
      pathSegments: ['', 'lawyers', l['id'] as String],
      queryParameters: activeCaseId == null ? null : {'caseId': activeCaseId},
    );
    context.push(uri.toString());
  }

  void clear() {
    area = jurisdiction = null;
    fee = 150;
    languages.clear();
    search.clear();
    loadList();
  }

  int get filterCount =>
      (area == null ? 0 : 1) +
      (jurisdiction == null ? 0 : 1) +
      (fee < 150 ? 1 : 0) +
      languages.length;
  Widget title(String text) => FolderCover(text, compact: true);
  Widget small(String text) =>
      Text(text, style: const TextStyle(fontSize: 13, height: 1.45));
  Future<void> filters() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void change(VoidCallback fn) {
            update(fn);
            loadList();
          }

          Widget choices(
            String name,
            Iterable<(String, bool, VoidCallback)> values,
          ) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 18),
              Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
              Wrap(
                spacing: 6,
                children: [
                  for (final v in values)
                    FilterChip(
                      label: Text(v.$1),
                      selected: v.$2,
                      onSelected: (_) => change(v.$3),
                    ),
                ],
              ),
            ],
          );
          return FractionallySizedBox(
            heightFactor: .82,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  title(t('Filters', '필터')),
                  Expanded(
                    child: ListView(
                      children: [
                        choices(t('Area of law', '법률 분야'), [
                          (
                            t('All areas', '전체 분야'),
                            area == null,
                            () => area = null,
                          ),
                          for (final a in areas)
                            (a.name, area == a.code, () => area = a.code),
                        ]),
                        if (!kr) ...[
                          choices('Where your case is', [
                            (
                              'Anywhere in the UK',
                              jurisdiction == null,
                              () => jurisdiction = null,
                            ),
                            for (final j in [
                              'England and Wales',
                              'Scotland',
                              'Northern Ireland',
                            ])
                              (j, jurisdiction == j, () => jurisdiction = j),
                          ]),
                          const SizedBox(height: 16),
                          Text(
                            'First consultation up to · ${fee == 150 ? 'Any fee' : '£$fee'}',
                          ),
                          Slider(
                            value: fee.toDouble(),
                            min: 0,
                            max: 150,
                            divisions: 15,
                            onChanged: (v) => update(() => fee = v.round()),
                            onChangeEnd: (_) => loadList(),
                          ),
                          choices('Speaks', [
                            for (final l in ['English', 'Welsh', 'Other'])
                              (
                                l == 'Other' ? 'Other languages' : l,
                                languages.contains(l),
                                () {
                                  if (!languages.remove(l)) languages.add(l);
                                },
                              ),
                          ]),
                        ],
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => update(clear),
                        child: Text(t('Clear all', '모두 지우기')),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(t('Show lawyers', '변호사 보기')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget identity(Json l, {bool detailed = false}) {
    final name = l['name'] as String;
    final avatar = l['avatarUrl'] as String?;
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty);
    final place = [
      l['firmName'] ?? t('Independent lawyer', '개인 변호사'),
      l['town'],
    ].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: detailed ? 32 : 22,
          backgroundColor: Brand.of(context).raised,
          foregroundColor: Brand.of(context).onRaisedLabel,
          foregroundImage: avatar != null && avatar.isNotEmpty
              ? NetworkImage(avatar)
              : null,
          child: Text(parts.take(2).map((s) => s.characters.first).join()),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                style: detailed
                    ? display(26).copyWith(color: Brand.of(context).text)
                    : const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
              ),
              small(place),
              if (!kr) ratingLine(l),
              if (l['verifiedAt'] != null &&
                  l['regulator'] != null &&
                  (!kr || l['regulator'] == 'Korean Bar Association'))
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_outlined,
                        size: 14,
                        color: Brand.of(context).success,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          kr
                              ? t(
                                  'Korean Bar Association verified',
                                  '대한변호사협회 등록 확인',
                                )
                              : '${l['regulator']} verified',
                          style: TextStyle(
                            fontSize: 12,
                            color: Brand.of(context).success,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget areaChip(String name) => Chip(
    label: Text(
      name,
      style: TextStyle(fontSize: 12, color: Brand.of(context).accent),
    ),
    backgroundColor: Brand.of(context).accent.withValues(alpha: .12),
    side: BorderSide.none,
    shape: const StadiumBorder(),
    visualDensity: VisualDensity.compact,
  );
  Widget requestBar(Json l) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    runSpacing: 8,
    children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 215),
        child: small(
          kr ? registrationNote : 'First consultation\n${feeFor(l)}',
        ),
      ),
      requestButton(l),
    ],
  );

  Widget requestButton(Json l, {bool wide = false}) => FilledButton(
    key: ValueKey('lawyer-request-${l['id']}'),
    onPressed: l['available'] == false ? null : () => openRequest(l),
    style: FilledButton.styleFrom(
      shape: const StadiumBorder(),
      minimumSize: Size(wide ? double.infinity : 96, 46),
    ),
    child: Text(t('Request a lawyer', '상담 요청')),
  );

  /// What they practise, as one line: "Family · Housing · Employment".
  String practiceLine(Json l) => texts(l['practiceAreas']).join(' · ');

  /// The small tags under a card: where they're qualified and what they speak.
  List<String> tagsOf(Json l) => [
    ...texts(l['qualifiedJurisdictions']),
    ...texts(l['languages']),
  ].take(3).toList();

  Widget tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: Brand.of(context).accent.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: Brand.of(context).accent,
      ),
    ),
  );

  /// The lawyer's profile in a sheet over the list: about, fees and credentials, with the request
  /// button at the bottom and a way to the full profile page.
  Future<void> profileSheet(Json l) => showBrandSheet<void>(
    context,
    page: SheetPage(
      title: t('Lawyer profile', '변호사 프로필'),
      body: (sheet) {
        final b = Brand.of(sheet);
        final bio = (l['bio'] as String?)?.trim() ?? '';
        return Padding(
          key: ValueKey('lawyer-sheet-${l['id']}'),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identity(l),
              if (practiceLine(l).isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  practiceLine(l),
                  style: TextStyle(fontSize: 13, color: b.muted),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                bio.isNotEmpty
                    ? bio
                    : t(
                        'This lawyer hasn’t written about their practice yet.',
                        '아직 소개가 없습니다.',
                      ),
                maxLines: 8,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14, height: 1.5, color: b.text),
              ),
              const SizedBox(height: 14),
              Text(
                kr ? registrationNote : 'First consultation · ${feeFor(l)}',
                style: TextStyle(fontSize: 13, color: b.text),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: ValueKey('lawyer-full-${l['id']}'),
                  onPressed: () {
                    Navigator.pop(sheet);
                    showProfile(l);
                  },
                  child: Text(t('See the full profile', '전체 프로필 보기')),
                ),
              ),
            ],
          ),
        );
      },
      footer: (sheet) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: FilledButton(
          key: ValueKey('lawyer-sheet-request-${l['id']}'),
          onPressed: l['available'] == false
              ? null
              : () {
                  Navigator.pop(sheet);
                  openRequest(l);
                },
          child: Text(t('Request a lawyer', '상담 요청')),
        ),
      ),
    ),
  );

  Widget card(Json l) {
    final b = Brand.of(context);
    final tags = tagsOf(l);
    final practice = practiceLine(l);
    return Card(
      key: ValueKey('lawyer-card-${l['id']}'),
      elevation: 0,
      color: b.panel,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: b.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => profileSheet(l),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              identity(l),
              if (practice.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  practice,
                  key: ValueKey('lawyer-practice-${l['id']}'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: b.muted),
                ),
              ],
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final x in tags) tag(x)],
                ),
              ],
              const SizedBox(height: 12),
              if (!kr)
                Text(
                  'First consultation · ${feeFor(l)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: b.text,
                  ),
                )
              else
                small(registrationNote),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: ValueKey('lawyer-view-${l['id']}'),
                      onPressed: () => profileSheet(l),
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 46),
                      ),
                      child: Text(t('View profile', '프로필 보기')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: requestButton(l, wide: true)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget retry(VoidCallback onRetry) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(t('Couldn’t load lawyers.', '변호사 정보를 불러오지 못했습니다.')),
      TextButton(onPressed: onRetry, child: Text(t('Try again', '다시 시도'))),
    ],
  );
  Widget directory() => RefreshIndicator(
    onRefresh: loadList,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (caseTitle != null)
          Text(
            '${t('FOR', '사건')} · $caseTitle'.toUpperCase(),
            key: const ValueKey('lawyers-case'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: eyebrowStyle(context),
          ),
        Text(
          t('Find a lawyer', '변호사 찾기'),
          style: display(36).copyWith(color: Brand.of(context).text),
        ),
        const SizedBox(height: 6),
        small(
          kr
              ? t(
                  'Browse verified lawyers and choose who receives your request.',
                  '변호사 프로필을 확인하고 상담을 요청할 변호사를 직접 선택하세요.',
                )
              : 'Verified solicitors. Every fee is set by the lawyer and shown before you ask.',
        ),
        const SizedBox(height: 14),
        TextField(
          controller: search,
          onChanged: (_) {
            debounce?.cancel();
            debounce = Timer(const Duration(milliseconds: 300), loadList);
          },
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: t('Name, firm or town', '이름, 사무소 또는 지역'),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(32),
              borderSide: BorderSide(color: Brand.of(context).line),
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(32)),
            isDense: true,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            OutlinedButton.icon(
              onPressed: filters,
              icon: const Icon(Icons.tune, size: 16),
              label: Text(
                '${t('Filters', '필터')}${filterCount > 0 ? ' ($filterCount)' : ''}',
              ),
            ),
            if (!kr) ...[
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: sort,
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(32),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(32),
                      borderSide: BorderSide(color: Brand.of(context).line),
                    ),
                  ),
                  items: [
                    for (final entry in {
                      'match': 'Best match for your case',
                      'rating': 'Highest rated',
                      'price': 'Lowest consultation fee',
                    }.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          entry.value,
                          style: const TextStyle(fontSize: 14),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      sort = v;
                      loadList();
                    }
                  },
                ),
              ),
            ],
          ],
        ),
        if (filterCount > 0)
          Wrap(
            spacing: 6,
            children: [
              if (area != null)
                InputChip(
                  label: Text(
                    areas.where((a) => a.code == area).firstOrNull?.name ??
                        area!,
                  ),
                  onDeleted: () {
                    area = null;
                    loadList();
                  },
                ),
              if (jurisdiction != null)
                InputChip(
                  label: Text(jurisdiction!),
                  onDeleted: () {
                    jurisdiction = null;
                    loadList();
                  },
                ),
              if (fee < 150)
                InputChip(
                  label: Text('Up to £$fee'),
                  onDeleted: () {
                    fee = 150;
                    loadList();
                  },
                ),
              for (final l in languages)
                InputChip(
                  label: Text(l),
                  onDeleted: () {
                    languages.remove(l);
                    loadList();
                  },
                ),
              TextButton(
                onPressed: clear,
                child: Text(t('Clear all', '모두 지우기')),
              ),
            ],
          ),
        const Divider(height: 24),
        if (loading && rows.isEmpty) const LinearProgressIndicator(),
        if (!loading && !failed)
          small(
            '${t('$total ${total == 1 ? 'lawyer' : 'lawyers'}', '변호사 $total명')}${caseTitle != null && caseArea != null && caseArea == area ? ' · $caseTitle' : ''}',
          ),
        const SizedBox(height: 10),
        for (final l in rows) card(l),
        if (!loading && !failed && rows.isEmpty) ...[
          Text(t('No lawyers match these filters.', '조건에 맞는 변호사가 없습니다.')),
          TextButton(
            onPressed: clear,
            child: Text(t('Clear filters', '필터 지우기')),
          ),
        ],
        if (failed)
          retry(page > 0 ? () => loadList(more: true) : () => initialise()),
        if (!failed && rows.length < total && page > 0)
          OutlinedButton(
            onPressed: loading ? null : () => loadList(more: true),
            child: Text(t('Show more', '더 보기')),
          ),
        if (!kr)
          small(
            'Agree legal fees directly with your lawyer. Ratings come from clients whose engagement has ended.',
          ),
      ],
    ),
  );
  Widget profileBody(Json l) {
    final practice = texts(l['practiceAreas']);
    final reviews = (l['reviews'] as List? ?? []).whereType<Map>();
    final breakdown = (l['ratingBreakdown'] as List? ?? [])
        .whereType<num>()
        .toList();
    final credentials = [
      (t('Regulator', '등록 기관'), l['regulator']),
      (t('Registration no.', '등록 번호'), l['registrationNumber']),
      (
        t('Verified by ilovelawyer', '등록 확인일'),
        (l['verifiedAt'] as String?)?.split('T').first,
      ),
    ];
    Widget heading(String s) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(s, style: display(21)),
    );
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: loadProfile,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      if (context.canPop()) {
                        context.pop();
                      } else {
                        context.go('/lawyers');
                      }
                    },
                    icon: const Icon(Icons.arrow_back),
                    label: Text(t('All lawyers', '전체 변호사')),
                  ),
                ),
                identity(l, detailed: true),
                small(
                  [
                    ...texts(l['qualifiedJurisdictions']),
                    ...texts(l['languages']),
                  ].join(' · '),
                ),
                if (l['available'] == false)
                  small(
                    t('Not taking new requests right now', '현재 새 요청을 받지 않습니다.'),
                  ),
                heading(t('About', '소개')),
                Text(
                  (l['bio'] as String?)?.trim().isNotEmpty == true
                      ? l['bio'] as String
                      : t(
                          'This lawyer hasn’t written about their practice yet.',
                          '아직 소개가 없습니다.',
                        ),
                ),
                Wrap(
                  spacing: 6,
                  children: [for (final p in practice) areaChip(p)],
                ),
                if (!kr) ...[
                  heading('Fees'),
                  Text('First consultation · ${feeFor(l)}'),
                  small(
                    'Agree any further fees directly with your lawyer before instructing them.',
                  ),
                  heading('Reviews'),
                  small('From clients whose engagement has ended'),
                  ratingLine(l),
                  if (l['rating'] != null)
                    for (final (i, count) in breakdown.indexed)
                      small('${5 - i} stars · $count'),
                  for (final r in reviews)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${r['rating']} stars · Verified client'),
                      subtitle: Text('${r['comment'] ?? ''}'),
                    ),
                ],
                heading(t('Credentials', '자격 정보')),
                for (final c in credentials)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: small(c.$1),
                    subtitle: Text('${c.$2 ?? '—'}'),
                  ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: requestBar(l),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.lawyerId != null;
    Widget body;
    if (ph) {
      body = ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Find a lawyer',
            style: display(36).copyWith(color: Brand.of(context).text),
          ),
          const SizedBox(height: 16),
          Container(
            key: const ValueKey('lawyers-coming-soon'),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
            decoration: BoxDecoration(
              color: Brand.of(context).inverse,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.schedule, color: Brand.of(context).onInverse),
                const SizedBox(height: 10),
                Text(
                  'Lawyers are coming soon',
                  style: display(24).copyWith(
                    color: Brand.of(context).onInverse,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  "You'll be able to find and hire a verified lawyer in the Philippines here. Keep your case's details and documents up to date, and they'll be ready to share.",
                  style: TextStyle(
                    height: 1.5,
                    color: Brand.of(context).onInverse.withValues(alpha: .8),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    } else if (!detail) {
      body = directory();
    } else if (loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (missing) {
      body = Center(child: Text(t('Lawyer not found', '변호사를 찾을 수 없습니다.')));
    } else if (failed || profile == null) {
      body = Center(child: retry(loadProfile));
    } else {
      body = profileBody(profile!);
    }
    return Scaffold(
      appBar: const ClientHeader(),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: body,
        ),
      ),
      bottomNavigationBar: ClientTabs(
        tenant: widget.tenant,
        current: ClientTab.lawyers,
        openClient: widget.openClient,
      ),
    );
  }
}
