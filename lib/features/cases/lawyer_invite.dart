import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design_system/theme.dart';
import 'case_repository.dart';
import 'client_shell.dart';

// "Invite your own lawyer", as the client web app's invite-own-lawyer-card.tsx and
// lib/cases/lawyer-invites/api.ts: a client brings a lawyer they already have onto the case, by
// an emailed invite or a link they share themselves, one pending invite at a time
// (/client/lawyer-invites). The link opens the site's lawyer app at /invite/{token}, a read-only
// preview of the case before the lawyer creates an account.

/// The case's current invite, however it stands (GET /client/lawyer-invites?caseId=). The token
/// is never repeated: it's only handed back once, when the invite is created.
class LawyerInvite {
  LawyerInvite.from(Json json)
    : status = json['status'] as String? ?? '',
      email = json['email'] as String?,
      expiresAt = DateTime.tryParse(json['expiresAt'] as String? ?? '');

  /// PENDING, ACCEPTED, REVOKED or EXPIRED.
  final String status;
  final String? email;
  final DateTime? expiresAt;

  /// The API marks an invite EXPIRED only when the lawyer app looks it up, so one nobody opened
  /// keeps saying PENDING: its expiry decides.
  bool pending(DateTime now) =>
      status == 'PENDING' && expiresAt != null && expiresAt!.isAfter(now);
}

enum InviteState { offer, pending, accepted }

/// What the card shows: an expired or revoked invite folds back into a new offer.
InviteState inviteState(LawyerInvite? invite, DateTime now) {
  if (invite != null && invite.pending(now)) return InviteState.pending;
  if (invite?.status == 'ACCEPTED') return InviteState.accepted;
  return InviteState.offer;
}

/// The lawyer app for [tenant]: uk.ilovelawyer.com, or uk-dev.ilovelawyer.com off production.
Uri lawyerSite(String tenant) {
  const tier = String.fromEnvironment('CLIENT_WEB_TIER', defaultValue: 'dev');
  final suffix = tier == 'production' ? '' : '-dev';
  return Uri.https('${tenant.toLowerCase()}$suffix.ilovelawyer.com');
}

/// Where an invite link takes the lawyer: the case preview, then sign-up.
String inviteUrl(Uri lawyerApp, String token) =>
    lawyerApp.replace(path: '/invite/${Uri.encodeComponent(token)}').toString();

const _shareChannel = MethodChannel('ilovelawyer/share');

/// Opens the system share sheet with [text]; false when there isn't one.
Future<bool> shareText(String text) async {
  try {
    return await _shareChannel.invokeMethod<bool>('text', {'text': text}) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

class InviteOwnLawyerCard extends StatefulWidget {
  const InviteOwnLawyerCard({
    super.key,
    required this.request,
    required this.caseId,
    required this.tenant,
    this.share = shareText,
    this.copy,
    this.now,
    this.pollEvery = const Duration(seconds: 30),
  });
  final CaseRequest request;
  final String caseId, tenant;
  final Future<bool> Function(String text) share;

  /// Puts text on the clipboard; the system clipboard unless a test gives its own.
  final Future<void> Function(String text)? copy;
  final DateTime Function()? now;

  /// While an invite is pending, how often to look for the lawyer accepting it.
  final Duration pollEvery;
  @override
  State<InviteOwnLawyerCard> createState() => _InviteOwnLawyerCardState();
}

class _InviteOwnLawyerCardState extends State<InviteOwnLawyerCard> {
  final email = TextEditingController();
  bool loaded = false, busy = false, copied = false, emailErr = false;
  LawyerInvite? invite;

  /// The link just created: the only time it can be seen, so it stays on the card while that
  /// invite is the pending one.
  String? link;
  String? error;
  Timer? poll;

  DateTime get now => widget.now?.call() ?? DateTime.now();
  String t(String en, String ko) => label(context, en, ko);

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    poll?.cancel();
    email.dispose();
    super.dispose();
  }

  Future<void> load() async {
    LawyerInvite? current;
    try {
      final data = await widget.request(
        'GET',
        '/client/lawyer-invites?caseId=${Uri.encodeQueryComponent(widget.caseId)}',
      );
      current = data is Map
          ? LawyerInvite.from(data.cast<String, dynamic>())
          : null;
    } catch (_) {
      // Nothing to show is an offer to invite, as on the web.
    }
    if (!mounted) return;
    setState(() {
      invite = current;
      loaded = true;
    });
    poll?.cancel();
    if (inviteState(current, now) == InviteState.pending) {
      poll = Timer(widget.pollEvery, load);
    }
  }

  Future<void> copy(String text) =>
      widget.copy?.call(text) ?? Clipboard.setData(ClipboardData(text: text));

  /// Creates a link invite, then shares or copies it.
  Future<void> createLink({required bool share}) async {
    setState(() {
      busy = true;
      copied = false;
      error = null;
    });
    try {
      final created = await widget.request(
        'POST',
        '/client/lawyer-invites/link',
        body: {'caseId': widget.caseId},
      );
      final token = created is Map ? created['token'] : null;
      if (token is! String) throw StateError('No invite token');
      final url = inviteUrl(lawyerSite(widget.tenant), token);
      if (!mounted) return;
      setState(() => link = url);
      await deliver(url, share: share);
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Couldn’t create the invite link. Try again.',
            '초대 링크를 만들지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await load();
    }
  }

  /// Shares the link, or copies it when asked to (or when there's no share sheet).
  Future<void> deliver(String url, {required bool share}) async {
    if (share && await widget.share(url)) return;
    await copy(url);
    if (mounted) setState(() => copied = true);
  }

  Future<void> sendEmail() async {
    final address = email.text.trim();
    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(address);
    setState(() {
      emailErr = !valid;
      error = null;
    });
    if (!valid) return;
    setState(() => busy = true);
    try {
      await widget.request(
        'POST',
        '/client/lawyer-invites/email',
        body: {'caseId': widget.caseId, 'email': address},
      );
      email.clear();
      link = null;
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Couldn’t send the invite. Try again.',
            '초대를 보내지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await load();
    }
  }

  Future<void> revoke() async {
    setState(() {
      busy = true;
      error = null;
      link = null;
      copied = false;
    });
    try {
      await widget.request(
        'POST',
        '/client/lawyer-invites/revoke',
        body: {'caseId': widget.caseId},
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'Couldn’t revoke the invite. Try again.',
            '초대를 취소하지 못했습니다. 다시 시도하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const SizedBox.shrink();
    final b = Brand.of(context);
    final state = inviteState(invite, now);
    final note = TextStyle(fontSize: 13, height: 1.45, color: b.muted);
    // The link stays while its invite is the pending one; an emailed or accepted one replaces it.
    final showLink =
        link != null &&
        state != InviteState.accepted &&
        !(state == InviteState.pending && invite?.email != null);

    return BrandPanel(
      key: const ValueKey('invite-lawyer'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('Invite your own lawyer', '직접 변호사 초대하기'),
            style: display(19).copyWith(color: b.text),
          ),
          const SizedBox(height: 8),
          if (state == InviteState.offer) ...[
            Text(
              t(
                'Already have a lawyer? Invite them to this case.',
                '이미 변호사가 있나요? 이 사건에 초대하세요.',
              ),
              style: note,
            ),
            const SizedBox(height: 4),
            Text(
              t(
                'They’ll see a read-only preview of the case first, before they create an account.',
                '초대받은 변호사는 계정을 만들기 전에 먼저 사건을 읽기 전용으로 미리 볼 수 있습니다.',
              ),
              style: note,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const ValueKey('invite-share-link'),
                  onPressed: busy ? null : () => createLink(share: true),
                  icon: const Icon(Icons.ios_share, size: 18),
                  label: Text(t('Share invite link', '초대 링크 공유')),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('invite-copy-link'),
                  onPressed: busy ? null : () => createLink(share: false),
                  icon: const Icon(Icons.link, size: 18),
                  label: Text(
                    copied
                        ? t('Copied!', '복사됨!')
                        : t('Copy invite link', '초대 링크 복사'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('invite-email'),
              controller: email,
              enabled: !busy,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => sendEmail(),
              onChanged: (_) {
                if (emailErr) setState(() => emailErr = false);
              },
              decoration: InputDecoration(
                labelText: t('Lawyer’s email', '변호사 이메일'),
                errorText: emailErr
                    ? t(
                        'Enter the lawyer’s email address.',
                        '변호사의 이메일 주소를 입력하세요.',
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const ValueKey('invite-send'),
                onPressed: busy ? null : sendEmail,
                child: Text(t('Send invite', '초대 보내기')),
              ),
            ),
          ],
          if (state == InviteState.pending) ...[
            Text(
              invite?.email != null
                  ? t('Invited ${invite!.email}', '${invite!.email} 초대함')
                  : t(
                      'Anyone with the link can join as your lawyer.',
                      '링크가 있는 누구나 변호사로 참여할 수 있습니다.',
                    ),
              style: note.copyWith(color: b.text),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                key: const ValueKey('invite-revoke'),
                onPressed: busy ? null : revoke,
                child: Text(t('Revoke', '초대 취소')),
              ),
            ),
          ],
          if (state == InviteState.accepted)
            Text(
              t('Your lawyer has joined this case.', '변호사가 이 사건에 참여했습니다.'),
              style: note.copyWith(color: b.text),
            ),
          if (showLink) ...[
            const SizedBox(height: 14),
            Container(
              key: const ValueKey('invite-link'),
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: b.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t('Invite link', '초대 링크'), style: eyebrowStyle(context)),
                  const SizedBox(height: 4),
                  SelectableText(
                    link!,
                    style: TextStyle(fontSize: 13, color: b.text),
                  ),
                  Wrap(
                    spacing: 4,
                    children: [
                      TextButton.icon(
                        key: const ValueKey('invite-link-copy'),
                        onPressed: () => deliver(link!, share: false),
                        icon: const Icon(Icons.copy, size: 16),
                        label: Text(
                          copied ? t('Copied!', '복사됨!') : t('Copy', '복사'),
                        ),
                      ),
                      TextButton.icon(
                        key: const ValueKey('invite-link-share'),
                        onPressed: () => deliver(link!, share: true),
                        icon: const Icon(Icons.ios_share, size: 16),
                        label: Text(t('Share', '공유')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                error!,
                key: const ValueKey('invite-error'),
                style: TextStyle(fontSize: 13, color: b.danger),
              ),
            ),
        ],
      ),
    );
  }
}
