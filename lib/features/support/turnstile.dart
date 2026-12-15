import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../app/client_site.dart';

// Cloudflare Turnstile, the check that a signed-out visitor writing to the team is a person, as the
// client web app's turnstile.tsx. The widget runs in a small web view whose page claims the
// client site's address, so it passes the same hostname check as the web form. The API verifies
// the token (ilovelawyer-api src/utils/turnstile.ts).

/// The client web app's public site key, from --dart-define MOBILE_TURNSTILE_SITE_KEY.
const turnstileSiteKey = String.fromEnvironment('MOBILE_TURNSTILE_SITE_KEY');

/// Without a key there is no check, and the API (with no secret in development) lets the form
/// through; in production it refuses, and the form says so.
bool get turnstileEnabled => turnstileSiteKey.isNotEmpty;

String _page(String key) =>
    '''<!DOCTYPE html><html><head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>html,body{margin:0;padding:0;background:transparent;display:flex;justify-content:center}</style>
<script>
function ready(){
  turnstile.render('#check',{
    sitekey:${jsonEncode(key)},
    size: window.innerWidth < 364 ? 'compact' : 'normal',
    theme:'auto',
    callback:function(t){Token.postMessage(t)},
    'expired-callback':function(){Token.postMessage('')},
    'error-callback':function(){Token.postMessage('')}
  });
}
function again(){ if(window.turnstile){ turnstile.reset('#check'); } }
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=ready&render=explicit" async defer></script>
</head><body><div id="check"></div></body></html>''';

/// The check. [onToken] gets the token when the visitor passes, and "" when it expires or fails.
/// Change [resetKey] to ask for a fresh check, as after the API refused the last token.
class TurnstileCheck extends StatefulWidget {
  const TurnstileCheck({
    super.key,
    required this.tenant,
    required this.onToken,
    this.resetKey = 0,
  });
  final String tenant;
  final ValueChanged<String> onToken;
  final int resetKey;
  @override
  State<TurnstileCheck> createState() => _TurnstileState();
}

class _TurnstileState extends State<TurnstileCheck> {
  late final WebViewController controller;

  @override
  void initState() {
    super.initState();
    final site = clientSite(widget.tenant);
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'Token',
        onMessageReceived: (m) => widget.onToken(m.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          // Only the check itself loads; any other link it might show stays out of the app.
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            final allowed =
                uri != null &&
                (uri.host == 'challenges.cloudflare.com' ||
                    uri.host == site.host ||
                    request.url == 'about:blank');
            return allowed
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
        ),
      )
      ..loadHtmlString(_page(turnstileSiteKey), baseUrl: site.toString());
  }

  @override
  void didUpdateWidget(TurnstileCheck old) {
    super.didUpdateWidget(old);
    if (widget.resetKey != old.resetKey) {
      widget.onToken('');
      controller.runJavaScript('again()');
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Security check',
    child: SizedBox(height: 72, child: WebViewWidget(controller: controller)),
  );
}
