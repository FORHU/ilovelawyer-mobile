import '../../design_system/theme.dart';
import 'package:flutter/material.dart';
import '../cases/case_repository.dart';
import '../../core/network/api_client.dart';
import '../cases/client_shell.dart';

class ConsultationRequestPage extends StatefulWidget {
  const ConsultationRequestPage({
    super.key,
    required this.request,
    required this.tenant,
    this.lawyer,
    this.caseId,
    this.requestId,
  });
  final CaseRequest request;
  final String tenant;
  final Json? lawyer;
  final String? caseId, requestId;
  @override
  State<ConsultationRequestPage> createState() => _ConsultationRequestState();
}

class _ConsultationRequestState extends State<ConsultationRequestPage> {
  final note = TextEditingController(),
      names = TextEditingController(),
      message = TextEditingController();
  List<Json> cases = [], messages = [];
  Json? consent, eligibility, detail, profile;
  String? selected, error;
  String? id;
  bool busy = false, ready = false;
  final chosen = <String>{};
  bool get kr => widget.tenant == 'KR';
  String t(String en, String ko) => label(context, en, ko);
  String get base => '/client/lawyer-requests';
  String get item => '$base/${Uri.encodeComponent(id!)}';
  @override
  void initState() {
    super.initState();
    id = widget.requestId;
    selected = widget.caseId;
    load();
  }

  @override
  void dispose() {
    note.dispose();
    names.dispose();
    message.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiException
              ? e.message
              : t(
                  'Could not update this request. Try again.',
                  '요청을 처리하지 못했습니다. 다시 시도해 주세요.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() => run(fetch);
  Future<void> fetch() async {
    chosen.clear();
    ready = false;
    eligibility = null;
    consent = null;
    profile = null;
    if (id != null) {
      detail = await widget.request('GET', item) as Json;
      if (detail!['workflow'] == 'KR_DIRECT' &&
          detail!['status'] == 'CLAIMED' &&
          detail!['approvalConsented'] != true) {
        consent =
            await widget.request('GET', '$base/consent?direct=true') as Json;
        final lawyer = detail!['requestedLawyer']?['id'];
        if (lawyer != null) {
          profile =
              await widget.request(
                    'GET',
                    '/client/lawyers/${Uri.encodeComponent(lawyer)}',
                  )
                  as Json;
        }
      }
      if (detail!['status'] == 'ENGAGED' ||
          (detail!['status'] == 'CLOSED' && detail!['engagedAt'] != null)) {
        final page = await widget.request('GET', '$item/messages?limit=100');
        messages = (page['data'] as List).cast<Json>();
        if ((page['unread'] as num? ?? 0) > 0) {
          await widget.request('POST', '$item/messages/read', body: {});
        }
      }
    } else {
      cases = (await widget.request('GET', '/client/cases') as List)
          .cast<Json>();
      if (!cases.any((c) => c['id'] == selected)) {
        selected = cases.firstOrNull?['id'];
      }
      if (selected != null) {
        eligibility =
            await widget.request(
                  'GET',
                  '$base/eligibility?caseId=${Uri.encodeQueryComponent(selected!)}',
                )
                as Json;
        if (eligibility!['eligible'] == true) {
          consent =
              await widget.request('GET', '$base/consent?direct=true') as Json;
          if (kr) {
            profile =
                await widget.request(
                      'GET',
                      '/client/lawyers/${Uri.encodeComponent(widget.lawyer!['id'])}',
                    )
                    as Json;
          }
        }
      }
    }
    if (mounted) setState(() => ready = true);
  }

  List<Json> get permissions =>
      (consent?[id == null ? 'permissions' : 'approvalPermissions'] as List? ??
              [])
          .cast<Json>();
  bool get agreed {
    if (consent?['version'] is! String) return false;
    if (!kr) return chosen.contains('consent');
    return consent!['workflow'] == 'KR_DIRECT' &&
        consent!['sharingVersion'] is String &&
        (profile?['registrationNumber'] as String? ?? '').isNotEmpty &&
        permissions.isNotEmpty &&
        permissions.every((p) => chosen.contains(p['purpose']));
  }

  Future<void> save() => run(() async {
    if (!agreed) return;
    try {
      if (id == null) {
        final created = await widget.request(
          'POST',
          base,
          body: {
            'lawyerId': widget.lawyer!['id'],
            'caseId': selected,
            'consentVersion': consent!['version'],
            'consentAccepted': true,
            'note': kr ? '' : note.text.trim(),
            if (kr)
              'sharing': {
                'version': consent!['sharingVersion'],
                'purposes': permissions.map((p) => p['purpose']).toList(),
                'names': names.text
                    .split('\n')
                    .map((n) => n.trim())
                    .where((n) => n.isNotEmpty)
                    .toList(),
              },
          },
        );
        id = created['id'];
      } else {
        await widget.request(
          'POST',
          '$item/approval-consents',
          body: {
            'lawyerId': profile!['id'],
            'version': consent!['sharingVersion'],
            'purposes': permissions.map((p) => p['purpose']).toList(),
          },
        );
      }
    } on ApiException catch (e) {
      if (e.code == 'CONSENT_VERSION_STALE') await fetch();
      rethrow;
    }
    await fetch();
  });
  Future<void> change(
    String action,
    String title, {
    bool reason = false,
  }) async {
    String input = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: reason
            ? TextField(
                maxLength: 1000,
                onChanged: (v) => input = v,
                decoration: InputDecoration(labelText: t('Reason', '사유')),
              )
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t('Cancel', '취소')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t('Confirm', '확인')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (reason && input.trim().isEmpty) {
      setState(() => error = t('Enter a reason.', '사유를 입력하세요.'));
      return;
    }
    await run(() async {
      await widget.request(
        'POST',
        '$item/$action',
        body: {if (reason) 'reason': input.trim()},
      );
      await fetch();
    });
  }

  Widget checkbox(String key, String title) => CheckboxListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    value: chosen.contains(key),
    onChanged: busy
        ? null
        : (v) => setState(() {
            if (v == true) {
              chosen.add(key);
            } else {
              chosen.remove(key);
            }
          }),
  );
  List<Widget> choices() => [
    if (consent?['consentText'] != null) Text(consent!['consentText']),
    if ((consent?['referralDisclosure'] ?? '') != '')
      Text(consent!['referralDisclosure']),
    if (kr) ...[
      Text(
        '${profile?['name'] ?? ''} · ${profile?['firmName'] ?? '개인 사무소'} · ${profile?['registrationNumber'] ?? ''}',
      ),
      if (id == null)
        TextField(
          controller: names,
          maxLines: 3,
          maxLength: 2400,
          decoration: const InputDecoration(
            labelText: '이해충돌 확인용 이름 (선택 사항, 한 줄에 한 명)',
          ),
        ),
      for (final p in permissions)
        checkbox(p['purpose'], '${profile?['name'] ?? ''} 변호사에게 ${p['text']}'),
    ] else
      checkbox('consent', t('I agree to share my case this way.', '동의합니다.')),
    FilledButton(
      onPressed: agreed && !busy ? save : null,
      child: Text(
        id == null
            ? t('Send request', '상담 요청 보내기')
            : t('Save consent', '동의 저장'),
      ),
    ),
  ];
  @override
  Widget build(BuildContext context) {
    final status = detail?['status'];
    return Scaffold(
      appBar: AppBar(),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          FolderCover(t('Consultation request', '상담 요청')),
          const SizedBox(height: 16),
          if (error != null) ...[
            Text(error!),
            TextButton(
              onPressed: busy ? null : load,
              child: Text(t('Retry', '다시 시도')),
            ),
          ],
          if (busy) const LinearProgressIndicator(),
          if (ready && id == null) ...[
            Text(
              '${widget.lawyer?['name'] ?? ''}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (cases.isEmpty)
              Text(t('Create a case first.', '먼저 사건을 생성하세요.'))
            else
              DropdownButtonFormField<String>(
                initialValue: selected,
                isExpanded: true,
                items: [
                  for (final c in cases)
                    DropdownMenuItem(
                      value: c['id'] as String,
                      child: Text(
                        c['title'] ?? '',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        selected = v;
                        load();
                      },
                decoration: InputDecoration(labelText: t('Case', '사건')),
              ),
            if (eligibility?['eligible'] == true) ...[
              if (!kr)
                TextField(
                  controller: note,
                  maxLength: 1000,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: t('Note for your lawyer (optional)', '메모 (선택)'),
                  ),
                ),
              ...choices(),
            ] else if (eligibility != null) ...[
              Text(
                t(
                  'This case is currently ineligible for a new request.',
                  '이 사건은 현재 새로운 상담 요청을 보낼 수 없습니다.',
                ),
              ),
              if (eligibility?['openRequestId'] != null)
                TextButton(
                  onPressed: () {
                    id = eligibility!['openRequestId'];
                    load();
                  },
                  child: Text(t('Open existing request', '기존 요청 열기')),
                ),
            ],
          ],
          if (ready && id != null) ...[
            Text(
              '${detail?['requestedLawyer']?['name'] ?? detail?['lawyer']?['name'] ?? ''}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text('${status ?? ''}'),
            if (consent != null) ...choices(),
            if (['REQUESTED', 'ROUTED', 'CLAIMED'].contains(status))
              TextButton(
                onPressed: busy
                    ? null
                    : () => change(
                        'withdraw',
                        t('Withdraw this request?', '요청을 철회할까요?'),
                      ),
                child: Text(t('Withdraw request', '요청 철회')),
              ),
            if (status == 'ENGAGED' ||
                (status == 'CLOSED' && detail?['engagedAt'] != null)) ...[
              for (final m in messages)
                ListTile(
                  title: Text(m['body'] ?? m['document']?['name'] ?? ''),
                  subtitle: Text(m['createdAt'] ?? ''),
                ),
              if (status == 'ENGAGED') ...[
                TextField(
                  controller: message,
                  maxLength: 4000,
                  decoration: InputDecoration(
                    labelText: t('Message your lawyer', '변호사에게 메시지'),
                  ),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () => run(() async {
                          final value = message.text.trim();
                          if (value.isEmpty) return;
                          await widget.request(
                            'POST',
                            '$item/messages',
                            body: {'body': value},
                          );
                          message.clear();
                          await fetch();
                        }),
                  child: Text(t('Send message', '메시지 보내기')),
                ),
                if (detail?['completion']?['requestedAt'] != null &&
                    detail?['completion']?['declinedAt'] == null) ...[
                  Text('${detail?['completion']?['note'] ?? ''}'),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => change(
                            'completion/confirm',
                            t('Confirm completion?', '완료를 확인할까요?'),
                          ),
                    child: Text(t('Confirm completion', '완료 확인')),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => change(
                            'completion/decline',
                            t('Request further work', '추가 작업 요청'),
                            reason: true,
                          ),
                    child: Text(t('Request further work', '추가 작업 요청')),
                  ),
                ],
                TextButton(
                  onPressed: busy
                      ? null
                      : () => change(
                          'end',
                          t('End this engagement?', '상담을 종료할까요?'),
                        ),
                  child: Text(t('End engagement', '상담 종료')),
                ),
              ],
            ],
            TextButton(
              onPressed: busy ? null : load,
              child: Text(t('Refresh', '새로고침')),
            ),
          ],
        ],
      ),
    );
  }
}
