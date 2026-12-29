import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/client_site.dart';
import '../../core/network/api_client.dart';
import '../../design_system/theme.dart';
import '../cases/case_repository.dart' show Json;
import '../cases/client_shell.dart';

// Quotes and paying them, for a lawyer request made before the direct flow (workflow LEGACY, or
// an older API that names none), as the web client's lawyer-stages.tsx QuoteStage and PayStage.
// Up to three lawyers each send a quote; the client hires one (POST .../confirm with its claimId)
// or declines it, then pays the accepted quotation through Stripe, unless the site has them pay
// the lawyer directly (KR). Card details go to Stripe in its own Payment Element, never to the app
// or ilovelawyer.

typedef RequestCall =
    Future<dynamic> Function(String method, String path, {Object? body});

/// Whether a request shows quotes: everything but the direct (approval) workflows.
bool usesQuotes(Json? detail) =>
    detail != null &&
    !const {'KR_DIRECT', 'DIRECT'}.contains(detail['workflow']);

/// "£450" or "₩300,000": an API Money ({amountMinor, currency}).
String formatMoney(Object? money) {
  if (money is! Map ||
      money['amountMinor'] is! num ||
      money['currency'] is! String) {
    return '';
  }
  final currency = money['currency'] as String;
  final format = NumberFormat.simpleCurrency(name: currency);
  final digits = format.decimalDigits ?? 2;
  final amount = (money['amountMinor'] as num) / math.pow(10, digits);
  return NumberFormat.simpleCurrency(
    name: currency,
    decimalDigits: amount == amount.roundToDouble() ? 0 : digits,
  ).format(amount);
}

/// What the client pays for a quotation: the amount fixed when it was accepted, or its total.
Object? amountDue(Json quotation) =>
    quotation['acceptedAmount'] ?? quotation['total'];

bool quoteExpired(Json quotation, [DateTime? now]) {
  final at = DateTime.tryParse('${quotation['expiresAt']}');
  return at != null && !at.isAfter(now ?? DateTime.now());
}

String _day(BuildContext context, Object? iso) {
  final at = DateTime.tryParse('$iso');
  if (at == null) return '';
  return DateFormat.yMMMd(
    Localizations.localeOf(context).toLanguageTag(),
  ).format(at.toLocal());
}

String _first(Object? name, String tenant) {
  if (name is! String || name.trim().isEmpty) return '';
  if (tenant == 'KR') return name.trim();
  return name.trim().split(RegExp(r'\s+')).first;
}

/// The quote stage (QUOTED) or the payment stage (CONFIRMED) of a request that uses quotes.
class LegacyQuoteStage extends StatefulWidget {
  const LegacyQuoteStage({
    super.key,
    required this.detail,
    required this.item,
    required this.request,
    required this.tenant,
    required this.locked,
    required this.run,
    required this.onChanged,
    this.openPayment,
    this.paymentChecks = 10,
    this.paymentCheckEvery = const Duration(seconds: 2),
  });
  final Json detail;

  /// The request's path (/client/lawyer-requests/:id).
  final String item;
  final RequestCall request;
  final String tenant;
  final bool locked;

  /// The page's busy-and-error wrapper.
  final Future<void> Function(Future<void> Function()) run;

  /// Reads the request again.
  final Future<void> Function() onChanged;

  /// Opens Stripe's form for an intent; answers true once Stripe says it's paid. The web view by
  /// default; a fake in tests.
  final Future<bool> Function(BuildContext, Json intent, String payLabel)?
  openPayment;
  final int paymentChecks;
  final Duration paymentCheckEvery;

  @override
  State<LegacyQuoteStage> createState() => _LegacyQuoteStageState();
}

class _LegacyQuoteStageState extends State<LegacyQuoteStage> {
  String? acting, error;
  bool checking = false, paid = false;
  String t(String en, String ko) => label(context, en, ko);
  Json get detail => widget.detail;
  bool get direct => detail['paysLawyerDirectly'] == true;

  Future<void> act(String action, String claimId) => widget.run(() async {
    setState(() => acting = '$action:$claimId');
    try {
      await widget.request(
        'POST',
        '${widget.item}/$action',
        body: {
          if (action == 'confirm') 'disclosureAcknowledged': true,
          'claimId': claimId,
        },
      );
      await widget.onChanged();
    } finally {
      if (mounted) setState(() => acting = null);
    }
  });

  Future<void> pay(Json quotation, String payLabel) async {
    setState(() => error = null);
    Json? started;
    await widget.run(() async {
      try {
        final data = await widget.request(
          'POST',
          '${widget.item}/quotations/${Uri.encodeComponent('${quotation['id']}')}/payment',
          body: {},
        );
        started = data is Map ? data.cast<String, dynamic>() : null;
      } on ApiException catch (e) {
        if (e.code == 'QUOTATION_EXPIRED') {
          setState(() => error = expiredMessage(quotation));
          return;
        }
        rethrow;
      }
    });
    if (!mounted || started == null) return;
    final intent = started!['intent'];
    if (intent is Map) {
      final open =
          widget.openPayment ??
          (BuildContext c, Json i, String l) =>
              openStripePayment(c, i, l, tenant: widget.tenant);
      final ok = await open(context, intent.cast<String, dynamic>(), payLabel);
      if (!mounted) return;
      if (!ok) {
        setState(
          () => error = t(
            'Your payment didn’t go through. Try again.',
            '결제가 완료되지 않았습니다. 다시 시도하세요.',
          ),
        );
        return;
      }
    }
    await settle();
  }

  /// Stripe has the payment: the API settles it, so ask until it says how it ended.
  Future<void> settle() async {
    setState(() => checking = true);
    try {
      for (var i = 0; i < widget.paymentChecks; i++) {
        final data = await widget.request('GET', '${widget.item}/payment');
        final payment = data is Map ? data['payment'] : null;
        final status = payment is Map ? payment['status'] : null;
        if (status == 'SUCCEEDED') {
          if (mounted) setState(() => paid = true);
          return;
        }
        if (status == 'FAILED' || status == 'CANCELED') {
          if (mounted) {
            setState(
              () => error =
                  (payment as Map)['failureReason'] as String? ??
                  t(
                    'Your payment didn’t go through. Try again.',
                    '결제가 완료되지 않았습니다. 다시 시도하세요.',
                  ),
            );
          }
          return;
        }
        await Future<void>.delayed(widget.paymentCheckEvery);
        if (!mounted) return;
      }
      setState(
        () => error = t(
          'Your payment is still being processed. This page moves on by itself once it’s confirmed, so there’s no need to pay again.',
          '결제를 처리하는 중입니다. 확인되면 이 화면이 저절로 넘어가니 다시 결제하지 마세요.',
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t(
            'We couldn’t check your payment. Refresh to see whether it went through before paying again.',
            '결제 상태를 확인하지 못했습니다. 다시 결제하기 전에 새로고침해 결제 여부를 확인하세요.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => checking = false);
      unawaited(widget.onChanged());
    }
  }

  String expiredMessage(Json quotation) => t(
    'This quote expired on ${_day(context, quotation['expiresAt'])}, so it can’t be paid any more. You can ask for a lawyer again.',
    '이 견적은 ${_day(context, quotation['expiresAt'])}에 만료되어 더 이상 결제할 수 없습니다. 변호사를 다시 요청할 수 있습니다.',
  );

  Widget breakdown(Json quotation, String first) {
    final b = Brand.of(context);
    final total = formatMoney(amountDue(quotation));
    Widget row(String a, String v, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              a,
              style: TextStyle(
                fontWeight: strong ? FontWeight.w600 : null,
                color: strong ? b.text : b.muted,
              ),
            ),
          ),
          Text(
            v,
            style: TextStyle(fontWeight: strong ? FontWeight.w600 : null),
          ),
        ],
      ),
    );
    return BrandPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(t('$first’s quote', '$first 변호사 견적'), total),
          row(
            t('Added by ilovelawyer', 'ilovelawyer 추가 요금'),
            t('Nothing', '없음'),
          ),
          row(
            direct
                ? t('You pay $first directly', '$first 변호사에게 직접 결제')
                : t('You pay', '결제할 금액'),
            total,
            strong: true,
          ),
          if (direct)
            Text(
              t(
                'Arrange payment with $first once you hire them. ilovelawyer doesn’t take a payment or a fee.',
                '선임한 뒤 $first 변호사와 결제를 정하세요. ilovelawyer는 결제나 수수료를 받지 않습니다.',
              ),
              style: TextStyle(fontSize: 12.5, color: b.muted),
            ),
        ],
      ),
    );
  }

  Widget note(String? text) {
    if (text == null || text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.5,
          color: Brand.of(context).muted,
        ),
      ),
    );
  }

  Widget offer(Json o) {
    final b = Brand.of(context);
    final lawyer = (o['lawyer'] as Map?)?.cast<String, dynamic>() ?? const {};
    final name = '${lawyer['name'] ?? ''}';
    final first = _first(name, widget.tenant);
    final quote = (o['quote'] as Map?)?.cast<String, dynamic>();
    final quotation = (o['quotation'] as Map?)?.cast<String, dynamic>();
    final claimId = '${o['claimId'] ?? ''}';
    final expired = quotation != null && quoteExpired(quotation);
    final due = quotation == null ? (quote?['amount']) : amountDue(quotation);
    final dueMinor = due is Map ? due['amountMinor'] : null;
    final busy = widget.locked || acting != null;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: BrandPanel(
        key: ValueKey('quote-$claimId'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(name, style: display(18).copyWith(color: b.text)),
            if (lawyer['firmName'] is String)
              Text('${lawyer['firmName']}', style: TextStyle(color: b.muted)),
            if ((lawyer['bio'] as String?)?.isNotEmpty == true) ...[
              const SizedBox(height: 6),
              Text(
                '${lawyer['bio']}',
                style: TextStyle(fontSize: 13, color: b.muted),
              ),
            ],
            const SizedBox(height: 10),
            if (quote == null)
              Text(
                t(
                  'Reviewing your case. They’ll send a quote within 24 hours.',
                  '사건을 검토하고 있습니다. 24시간 안에 견적을 보냅니다.',
                ),
                style: TextStyle(color: b.muted),
              )
            else ...[
              Text(
                quote['type'] == 'FIXED_FEE'
                    ? t('Fixed fee quote', '정액 보수 견적')
                    : t('First consultation', '첫 상담'),
                style: TextStyle(fontSize: 12, color: b.muted),
              ),
              Text(
                formatMoney(due),
                style: display(28).copyWith(color: b.text),
              ),
              if ((quote['message'] as String?)?.isNotEmpty == true)
                Text('${quote['message']}'),
              if (quotation != null) ...[
                const SizedBox(height: 8),
                breakdown(quotation, first),
                const SizedBox(height: 6),
                Text(
                  expired
                      ? t(
                          'This quote expired on ${_day(context, quotation['expiresAt'])}, so it can’t be accepted any more.',
                          '이 견적은 ${_day(context, quotation['expiresAt'])}에 만료되어 더 이상 수락할 수 없습니다.',
                        )
                      : direct
                      ? t(
                          'This quote is valid until ${_day(context, quotation['expiresAt'])}. Accept it before then.',
                          '이 견적은 ${_day(context, quotation['expiresAt'])}까지 유효합니다. 그 전에 수락하세요.',
                        )
                      : t(
                          'This quote is valid until ${_day(context, quotation['expiresAt'])}. Accept and pay before then.',
                          '이 견적은 ${_day(context, quotation['expiresAt'])}까지 유효합니다. 그 전에 수락하고 결제하세요.',
                        ),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: expired ? b.danger : b.muted,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              FilledButton(
                key: ValueKey('quote-accept-$claimId'),
                onPressed: busy || expired
                    ? null
                    : () => act('confirm', claimId),
                child: Text(
                  acting == 'confirm:$claimId'
                      ? t('Accepting…', '수락하는 중…')
                      : dueMinor is num && dueMinor > 0 && !direct
                      ? t(
                          'Accept and pay ${formatMoney(due)}',
                          '수락하고 ${formatMoney(due)} 결제',
                        )
                      : t('Hire $name', '$name 변호사 선임'),
                ),
              ),
              TextButton(
                key: ValueKey('quote-decline-$claimId'),
                onPressed: busy ? null : () => act('decline', claimId),
                child: Text(
                  acting == 'decline:$claimId'
                      ? t('Declining…', '거절하는 중…')
                      : t('Decline this quote', '이 견적 거절'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget quotes() {
    final b = Brand.of(context);
    final offers = [
      for (final o in (detail['lawyers'] as List? ?? const []))
        if (o is Map) o.cast<String, dynamic>(),
    ];
    final quoted = offers.where((o) => o['quote'] != null).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          quoted > 1
              ? t('$quoted quotes received', '견적 $quoted개를 받았습니다')
              : t('Quote received', '견적을 받았습니다'),
          style: display(20).copyWith(color: b.text),
        ),
        if (detail['pickByAt'] != null)
          Text(
            t(
              'Choose a lawyer by ${_day(context, detail['pickByAt'])}. If you don’t, this request closes and you can ask again.',
              '${_day(context, detail['pickByAt'])}까지 변호사를 선택하세요. 선택하지 않으면 요청이 닫히고 다시 요청할 수 있습니다.',
            ),
            style: TextStyle(color: b.muted),
          ),
        // Read before any Accept, which acknowledges them.
        note(detail['referralDisclosure'] as String?),
        note(detail['sharingNotice'] as String?),
        for (final o in offers) offer(o),
      ],
    );
  }

  Widget payment() {
    final b = Brand.of(context);
    final lawyer = (detail['lawyer'] as Map?)?.cast<String, dynamic>();
    final first = _first(lawyer?['name'], widget.tenant).isEmpty
        ? t('your lawyer', '변호사')
        : _first(lawyer?['name'], widget.tenant);
    final quotation = (detail['quotation'] as Map?)?.cast<String, dynamic>();
    if (detail['awaitingPayment'] != true || quotation == null) {
      return Text(
        t(
          'You confirmed $first. They’re finishing setup on their side. You’ll be able to message them here in a few minutes. Nothing else for you to do.',
          '$first 변호사를 확정했습니다. 변호사가 준비를 마치는 중이며, 몇 분 뒤 이곳에서 메시지를 주고받을 수 있습니다. 더 하실 일은 없습니다.',
        ),
      );
    }
    final expired = quoteExpired(quotation);
    final payLabel = t(
      'Pay ${formatMoney(amountDue(quotation))}',
      '${formatMoney(amountDue(quotation))} 결제',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('Pay $first’s quote', '$first 변호사 견적 결제'),
          style: display(20).copyWith(color: b.text),
        ),
        const SizedBox(height: 6),
        Text(
          expired
              ? t(
                  'You accepted $first’s quote, but it expired on ${_day(context, quotation['expiresAt'])} before it was paid.',
                  '$first 변호사의 견적을 수락했지만 결제 전에 ${_day(context, quotation['expiresAt'])}에 만료되었습니다.',
                )
              : t(
                  'You accepted $first’s quote. Pay it here to get started: $first can see your case and message you once it’s paid. Pay by ${_day(context, quotation['expiresAt'])}, or the quote expires.',
                  '$first 변호사의 견적을 수락했습니다. 여기서 결제하면 시작됩니다. 결제 후 변호사가 사건을 보고 메시지를 보낼 수 있습니다. ${_day(context, quotation['expiresAt'])}까지 결제하지 않으면 견적이 만료됩니다.',
                ),
          style: TextStyle(color: b.muted),
        ),
        const SizedBox(height: 10),
        breakdown(quotation, first),
        // Paying is what gives the lawyer the case, so the notice is here too.
        if (!expired) note(detail['sharingNotice'] as String?),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(error!, style: TextStyle(color: b.danger)),
            ),
          ),
        const SizedBox(height: 12),
        if (checking)
          Text(
            t('Confirming your payment…', '결제 확인 중…'),
            textAlign: TextAlign.center,
          )
        else if (paid)
          Text(
            t(
              'Your payment went through. Setting up your engagement…',
              '결제가 완료되었습니다. 상담을 준비하는 중…',
            ),
            textAlign: TextAlign.center,
          )
        else if (expired)
          Text(expiredMessage(quotation), style: TextStyle(color: b.danger))
        else
          FilledButton(
            key: const ValueKey('quote-pay'),
            onPressed: widget.locked ? null : () => pay(quotation, payLabel),
            child: Text(payLabel),
          ),
        const SizedBox(height: 6),
        Text(
          t(
            'Pay securely with Stripe. Your card details go to Stripe, never to ilovelawyer.',
            'Stripe로 안전하게 결제하세요. 카드 정보는 ilovelawyer가 아닌 Stripe로만 전달됩니다.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: b.muted),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: switch (detail['status']) {
      'QUOTED' => quotes(),
      'CONFIRMED' => payment(),
      _ => const SizedBox.shrink(),
    },
  );
}

// ---------------------------------------------------------------------------------------------
// Stripe's Payment Element, in a web view

/// Where Stripe returns after a payment method that leaves the page (a bank, some 3D Secure):
/// the client site, which the web view stops at.
Uri _returnUrl(String tenant) => clientSite(tenant, '/payments/return');

String _stripePage(
  String publishableKey,
  String clientSecret,
  String payLabel,
  String returnUrl,
) =>
    '''<!DOCTYPE html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
body{font-family:-apple-system,Roboto,sans-serif;margin:16px}
button{width:100%;height:48px;margin-top:16px;border:0;border-radius:12px;background:#1f1d1a;color:#fff;font-size:15px;font-weight:600}
button:disabled{opacity:.5}
#msg{color:#b3261e;margin-top:10px;font-size:14px}
</style>
<script src="https://js.stripe.com/v3/" onerror="Pay.postMessage('failed')"></script>
</head><body>
<div id="pay"></div><button id="go" disabled>${const HtmlEscape().convert(payLabel)}</button><div id="msg"></div>
<script>
try {
  const stripe = Stripe(${jsonEncode(publishableKey)});
  const elements = stripe.elements({clientSecret: ${jsonEncode(clientSecret)}, appearance: {theme: 'stripe'}});
  const element = elements.create('payment');
  element.on('ready', function(){ document.getElementById('go').disabled = false; });
  element.on('loaderror', function(){ Pay.postMessage('failed'); });
  element.mount('#pay');
  document.getElementById('go').onclick = async function(){
    const go = document.getElementById('go');
    go.disabled = true;
    document.getElementById('msg').textContent = '';
    const result = await stripe.confirmPayment({elements: elements, confirmParams: {return_url: ${jsonEncode(returnUrl)}}, redirect: 'if_required'});
    if (result.error) {
      document.getElementById('msg').textContent = result.error.message || '';
      go.disabled = false;
      return;
    }
    Pay.postMessage('paid');
  };
} catch (e) { Pay.postMessage('failed'); }
</script></body></html>''';

/// Stripe's form for [intent] on a page of its own. True once Stripe says the payment went
/// through (or came back from the bank); false when it couldn't load or the client closed it.
Future<bool> openStripePayment(
  BuildContext context,
  Json intent,
  String payLabel, {
  required String tenant,
}) async {
  final secret = intent['clientSecret'], key = intent['publishableKey'];
  if (secret is! String || key is! String) return false;
  final result = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _StripePaymentPage(
        publishableKey: key,
        clientSecret: secret,
        payLabel: payLabel,
        tenant: tenant,
      ),
    ),
  );
  return result == true;
}

class _StripePaymentPage extends StatefulWidget {
  const _StripePaymentPage({
    required this.publishableKey,
    required this.clientSecret,
    required this.payLabel,
    required this.tenant,
  });
  final String publishableKey, clientSecret, payLabel, tenant;
  @override
  State<_StripePaymentPage> createState() => _StripePaymentPageState();
}

class _StripePaymentPageState extends State<_StripePaymentPage> {
  late final WebViewController controller;
  bool done = false;

  void finish(bool ok) {
    if (done || !mounted) return;
    done = true;
    Navigator.of(context).pop(ok);
  }

  @override
  void initState() {
    super.initState();
    final site = clientSite(widget.tenant);
    final back = _returnUrl(widget.tenant);
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'Pay',
        onMessageReceived: (m) => finish(m.message == 'paid'),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            // Back from the bank: the API settles it; the stage asks how it ended.
            if (uri.host == back.host && uri.path == back.path) {
              finish(uri.queryParameters['redirect_status'] != 'failed');
              return NavigationDecision.prevent;
            }
            // Stripe, the bank's own check, or the page itself; nothing that isn't https.
            return uri.scheme == 'https' || request.url == 'about:blank'
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
        ),
      )
      ..loadHtmlString(
        _stripePage(
          widget.publishableKey,
          widget.clientSecret,
          widget.payLabel,
          back.toString(),
        ),
        baseUrl: site.toString(),
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.payLabel),
      leading: IconButton(
        tooltip: label(context, 'Close', '닫기'),
        icon: const Icon(Icons.close),
        onPressed: () => finish(false),
      ),
    ),
    body: SafeArea(child: WebViewWidget(controller: controller)),
  );
}
