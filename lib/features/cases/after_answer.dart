import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'client_shell.dart';

/// The three parts of the UK, as Chat Wonder offers them for its fixed jurisdiction question.
const ukParts = ['England and Wales', 'Scotland', 'Northern Ireland'];

/// Korea's 17 provinces and metropolitan cities (시/도), as Chat Wonder offers them for the Korean
/// persona's fixed place question (chat-wonder-v2-api's _KR_PROVINCE_SUGGESTIONS).
const krProvinces = [
  '서울특별시',
  '부산광역시',
  '대구광역시',
  '인천광역시',
  '광주광역시',
  '대전광역시',
  '울산광역시',
  '세종특별자치시',
  '경기도',
  '강원특별자치도',
  '충청북도',
  '충청남도',
  '전북특별자치도',
  '전라남도',
  '경상북도',
  '경상남도',
  '제주특별자치도',
];

/// The places to pick from when the AI's latest answer is the site's own "where is this?"
/// question, recognised by its suggestions being exactly that site's list; else null.
List<String>? placeQuestion(String tenant, List<String> suggestions) {
  final options = switch (tenant) {
    'UK' => ukParts,
    'KR' => krProvinces,
    _ => null,
  };
  if (options == null || suggestions.length != options.length) return null;
  for (var i = 0; i < options.length; i++) {
    if (suggestions[i] != options[i]) return null;
  }
  return options;
}

/// What saving a picked place sends (PATCH /client/cases/:id): the part of the UK, or the town or
/// province a Korean case is in.
Json placeFields(String tenant, String place) => tenant == 'UK'
    ? {'ukJurisdiction': place, 'outsideUk': false}
    : {'where': place};

/// Under the AI's "where is this?" question while the case has no place yet: one tap saves it on
/// the case, then sends it as the answer so the AI hears it (as the web's RegionPrompt).
class PlacePicker extends StatefulWidget {
  const PlacePicker({
    super.key,
    required this.tenant,
    required this.options,
    required this.onPick,
  });
  final String tenant;
  final List<String> options;

  /// Saves and sends the pick; false when the save failed.
  final Future<bool> Function(String) onPick;
  @override
  State<PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<PlacePicker> {
  String? saving;
  bool failed = false;

  Future<void> pick(String place) async {
    setState(() {
      saving = place;
      failed = false;
    });
    final ok = await widget.onPick(place);
    if (!mounted) return;
    setState(() {
      saving = null;
      failed = !ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final uk = widget.tenant == 'UK';
    final title = uk
        ? label(context, 'Which part of the UK is this in?', '영국의 어느 지역인가요?')
        : label(
            context,
            'Which city or province is this in?',
            '어느 시/도에서 있었던 일인가요?',
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Semantics(
        container: true,
        label: title,
        child: BrandPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: b.text,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                uk
                    ? label(
                        context,
                        'The law is different in each, so we need it to find the right lawyer.',
                        '지역마다 법이 달라 맞는 변호사를 찾는 데 필요합니다.',
                      )
                    : label(
                        context,
                        'It’s saved on your case, so you won’t be asked again.',
                        '사건에 저장되어 다시 묻지 않아요.',
                      ),
                style: TextStyle(fontSize: 13, height: 1.45, color: b.muted),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final place in widget.options)
                    ChoiceChip(
                      label: Text(place),
                      selected: saving == place,
                      showCheckmark: false,
                      onSelected: saving != null ? null : (_) => pick(place),
                    ),
                ],
              ),
              if (failed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      label(
                        context,
                        'That didn’t save. Try again.',
                        '저장하지 못했습니다. 다시 시도해 주세요.',
                      ),
                      style: TextStyle(fontSize: 13, color: b.danger),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Under the AI's latest answer, on a site whose lawyers take requests: offers a lawyer once the
/// API's readiness check says the case has what one needs (or offers one anyway when the check is
/// off), as the web's LawyerSuggestion. Shows nothing while the case's follow-up questions are
/// under way, while it already has an open request, or when the check can't run. Key it by the
/// latest answer's id: a new answer means a fresh check.
class LawyerOffer extends StatefulWidget {
  const LawyerOffer({
    super.key,
    required this.caseId,
    required this.tenant,
    required this.request,
  });
  final String caseId, tenant;
  final CaseRequest request;
  @override
  State<LawyerOffer> createState() => _LawyerOfferState();
}

class _LawyerOfferState extends State<LawyerOffer> {
  Json? readiness;

  String get root => '/client/cases/${Uri.encodeComponent(widget.caseId)}';

  @override
  void initState() {
    super.initState();
    check();
  }

  Future<void> check() async {
    try {
      final questions = await widget.request('GET', '$root/questions');
      if (questions is Map && questions['status'] == 'OPEN') return;
      final page = await widget.request(
        'GET',
        '/client/lawyer-requests?caseId=${Uri.encodeQueryComponent(widget.caseId)}&limit=5',
      );
      final requests = page is Map
          ? (page['data'] as List? ?? const [])
          : const [];
      final open = requests.whereType<Map>().any(
        (r) => !['CLOSED', 'EXPIRED', 'WITHDRAWN'].contains(r['status']),
      );
      if (open) return;
      final r = await widget.request('GET', '$root/lawyer-readiness');
      if (mounted && r is Map) {
        setState(() => readiness = r.cast<String, dynamic>());
      }
    } catch (_) {
      // A refusal (e.g. AI consent withdrawn) just means no offer.
    }
  }

  /// "a lawyer for Employment and Housing in England and Wales", or plain "a lawyer".
  String lawyerKind(BuildContext context, Json r) {
    final names = ((r['caseAreas'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['code'] != 'OTHER')
        .map((a) => a['name'])
        .whereType<String>()
        .toList();
    final list = names.length > 1
        ? label(
            context,
            '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}',
            '${names.sublist(0, names.length - 1).join(', ')} 및 ${names.last}',
          )
        : names.firstOrNull;
    final who = list == null
        ? label(context, 'a lawyer', '변호사')
        : label(context, 'a lawyer for $list', '$list 담당 변호사');
    final part = r['ukJurisdiction'];
    return part is String && part.isNotEmpty ? '$who in $part' : who;
  }

  @override
  Widget build(BuildContext context) {
    final r = readiness;
    if (r == null || r['unavailable'] == true) return const SizedBox.shrink();
    final b = Brand.of(context);
    final blockedBy = r['blockedBy'];
    if (r['enabled'] == true && blockedBy != null) {
      return Padding(
        padding: const EdgeInsets.only(left: 38, bottom: 14),
        child: Text(
          blockedBy == 'OUTSIDE_UK'
              ? label(
                  context,
                  'Lawyers are only available for cases in the UK for now. You can keep asking the AI about it.',
                  '현재는 영국 사건에만 변호사를 연결할 수 있습니다. AI에게 계속 질문할 수 있습니다.',
                )
              : label(
                  context,
                  'We can’t connect personal injury cases with a lawyer yet. You can keep asking the AI about it.',
                  '인신상해 사건은 아직 변호사와 연결할 수 없습니다. AI에게 계속 질문할 수 있습니다.',
                ),
          style: TextStyle(fontSize: 13, height: 1.45, color: b.muted),
        ),
      );
    }
    final String title, body;
    if (r['enabled'] != true) {
      title = label(
        context,
        'Want a lawyer to look at this case?',
        '변호사에게 이 사건 검토를 맡길까요?',
      );
      body = label(
        context,
        'A verified lawyer reviews this case and your chat. Included with your case.',
        '검증된 변호사가 이 사건과 채팅 내용을 검토합니다. 사건에 포함된 서비스입니다.',
      );
    } else if (r['ready'] == true) {
      final who = lawyerKind(context, r);
      title = label(
        context,
        'Your case has what a lawyer needs',
        '변호사에게 필요한 내용이 모두 준비되었습니다',
      );
      body = label(
        context,
        'We’d look for $who. A verified lawyer reviews this case and your chat.',
        '$who를 찾아 드립니다. 검증된 변호사가 이 사건과 채팅 내용을 검토합니다.',
      );
    } else {
      // Still incomplete: the interview itself asks for what's missing.
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: BrandPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: b.text,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              body,
              style: TextStyle(fontSize: 13, height: 1.45, color: b.muted),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('chat-get-lawyer'),
              onPressed: () => context.push(
                '/lawyers?caseId=${Uri.encodeQueryComponent(widget.caseId)}',
              ),
              child: Text(label(context, 'Get a lawyer', '변호사 찾기')),
            ),
          ],
        ),
      ),
    );
  }
}
