import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../design_system/theme.dart';

enum Market {
  kr('KR', 'South Korea'),
  uk('UK', 'United Kingdom'),
  ph('PH', 'Philippines');

  const Market(this.code, this.label);
  final String code, label;
  Uri destination(bool signIn) => Uri(
    path: signIn ? '/signin' : '/signup',
    queryParameters: {'market': code},
  );
}

class ClientHandoff extends StatefulWidget {
  const ClientHandoff({
    super.key,
    required this.signIn,
    required this.selected,
    required this.onMarket,
    required this.openClient,
  });
  final bool signIn;
  final Market? selected;
  final ValueChanged<Market> onMarket;
  final Future<bool> Function(Uri) openClient;
  @override
  State<ClientHandoff> createState() => _ClientHandoffState();
}

class _ClientHandoffState extends State<ClientHandoff> {
  late Market? selected = widget.selected;
  bool busy = false;
  bool error = false;
  Future<void> open() async {
    final market = selected;
    if (market == null || busy) return;
    setState(() {
      busy = true;
      error = false;
    });
    bool success;
    try {
      success = await widget.openClient(market.destination(widget.signIn));
    } catch (_) {
      success = false;
    }
    if (!mounted) return;
    if (success) {
      Navigator.pop(context);
    } else {
      setState(() {
        busy = false;
        error = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            header: true,
            child: Text(
              widget.signIn
                  ? AppLocalizations.of(context)!.signIn
                  : AppLocalizations.of(context)!.startCase,
              style: display(34),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            AppLocalizations.of(context)!.chooseSite,
            style: bodyStyle.copyWith(color: Brand.of(context).muted),
          ),
          const SizedBox(height: 14),
          RadioGroup<Market>(
            groupValue: selected,
            onChanged: (market) {
              if (market != null && !busy) {
                widget.onMarket(market);
                setState(() {
                  selected = market;
                  error = false;
                });
              }
            },
            child: Column(
              children: [
                for (final m in Market.values)
                  RadioListTile<Market>(
                    value: m,
                    contentPadding: EdgeInsets.zero,
                    title: Text(m.label),
                  ),
              ],
            ),
          ),
          if (error)
            Semantics(
              liveRegion: true,
              child: Text(AppLocalizations.of(context)!.webHandoffFail),
            ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: selected == null || busy ? null : open,
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: Text(AppLocalizations.of(context)!.continueSite),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
        ],
      ),
    ),
  );
}
