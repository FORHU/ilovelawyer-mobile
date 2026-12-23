import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../design_system/theme.dart';
import 'client_shell.dart';

// An AI reply's citations, as the client web app's lib/chat/citation-segments.ts and
// components/case/citation-text.tsx: every markdown-style `[label](url)` (an Act's section on
// legislation.gov.uk, a judgment on caselaw.nationalarchives.gov.uk, ...) becomes a pill that
// opens the source's own page in the browser.

final _link = RegExp(r'\[([^\]]+)\]\((https?://[^\s)]+)\)');

sealed class CitationSegment {
  const CitationSegment();
}

class TextSegment extends CitationSegment {
  const TextSegment(this.text);
  final String text;
  @override
  bool operator ==(Object other) => other is TextSegment && other.text == text;
  @override
  int get hashCode => text.hashCode;
  @override
  String toString() => 'TextSegment($text)';
}

class LinkSegment extends CitationSegment {
  const LinkSegment(this.label, this.href);
  final String label, href;
  @override
  bool operator ==(Object other) =>
      other is LinkSegment && other.label == label && other.href == href;
  @override
  int get hashCode => Object.hash(label, href);
  @override
  String toString() => 'LinkSegment($label, $href)';
}

/// Splits [text] into its plain runs and its `[label](url)` links.
List<CitationSegment> citationSegments(String text) {
  final segments = <CitationSegment>[];
  var last = 0;
  for (final m in _link.allMatches(text)) {
    if (m.start > last) {
      segments.add(TextSegment(text.substring(last, m.start)));
    }
    segments.add(LinkSegment(m.group(1)!, m.group(2)!));
    last = m.end;
  }
  if (last < text.length) segments.add(TextSegment(text.substring(last)));
  return segments;
}

bool hasCitations(String text) => _link.hasMatch(text);

const _browser = MethodChannel('ilovelawyer/browser');

/// Opens a web page in the phone's browser; false when it couldn't.
Future<bool> openInBrowser(Uri url) async {
  if (url.scheme != 'https' && url.scheme != 'http') return false;
  try {
    return await _browser.invokeMethod<bool>('open', {'url': url.toString()}) ??
        false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// [text] with its citations as tappable pills; the rest stays selectable.
class CitationText extends StatelessWidget {
  const CitationText(
    this.text, {
    super.key,
    required this.style,
    this.open = openInBrowser,
    this.chipsBelow = false,
  });
  final String text;
  final TextStyle style;
  final Future<bool> Function(Uri) open;

  /// The design's answer: the sources' names stay in the words, and the pills that open them
  /// sit in a row under the answer.
  final bool chipsBelow;

  Future<void> _open(BuildContext context, String href) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = label(context, 'Couldn’t open the link.', '링크를 열지 못했습니다.');
    final uri = Uri.tryParse(href);
    if (uri != null && await open(uri)) return;
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }

  Widget pill(BuildContext context, String label, String href) {
    final b = Brand.of(context);
    return Semantics(
      link: true,
      child: Material(
        color: b.line.withValues(alpha: .6),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => _open(context, href),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: style.color,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.north_east, size: 11, color: style.color),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!hasCitations(text)) return SelectableText(text, style: style);
    final b = Brand.of(context);
    if (chipsBelow) {
      final segments = citationSegments(text);
      final links = {
        for (final s in segments.whereType<LinkSegment>()) s.href: s.label,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SelectableText(
            [
              for (final s in segments)
                switch (s) {
                  TextSegment(:final text) => text,
                  LinkSegment(:final label) => label,
                },
            ].join(),
            style: style,
          ),
          const SizedBox(height: 8),
          Wrap(
            key: const ValueKey('citation-chips'),
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final MapEntry(key: href, value: name) in links.entries)
                pill(context, name, href),
            ],
          ),
        ],
      );
    }
    return SelectionArea(
      child: Text.rich(
        TextSpan(
          style: style,
          children: [
            for (final s in citationSegments(text))
              switch (s) {
                TextSegment(:final text) => TextSpan(text: text),
                LinkSegment(:final label, :final href) => WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Semantics(
                      link: true,
                      child: Material(
                        color: b.line.withValues(alpha: .6),
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => _open(context, href),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    label,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: style.color,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Icon(
                                  Icons.north_east,
                                  size: 11,
                                  color: style.color,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              },
          ],
        ),
      ),
    );
  }
}
