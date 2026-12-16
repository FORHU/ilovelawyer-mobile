import '../../design_system/theme.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../session/session_controller.dart';

class NativePolicyPage extends StatefulWidget {
  const NativePolicyPage({
    super.key,
    required this.tenant,
    required this.path,
    this.session,
    this.agree = false,
  });
  final String tenant, path;
  final SessionController? session;

  /// The Terms at sign-up: "I've read and agree" appears once the client has scrolled to the
  /// end, and pops the page with true, as the web's Terms dialog does.
  final bool agree;
  @override
  State<NativePolicyPage> createState() => _PolicyState();
}

class _PolicyState extends State<NativePolicyPage> {
  static final policies = rootBundle
      .load('assets/client-policies.json')
      .then(
        (data) =>
            jsonDecode(
                  utf8.decode(
                    data.buffer.asUint8List(
                      data.offsetInBytes,
                      data.lengthInBytes,
                    ),
                  ),
                )
                as Map,
      );
  late Future<Map> page;

  /// Scrolled to the end of the document (agree mode only).
  bool read = false;

  /// A few pixels of slack: a fractional scroll extent can stop just short of the end.
  bool atEnd(ScrollMetrics m) => m.extentAfter <= 4;

  bool get ko =>
      widget.tenant == 'KR' &&
      Localizations.localeOf(context).languageCode == 'ko';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    page = load();
  }

  @override
  void didUpdateWidget(NativePolicyPage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.tenant != widget.tenant) page = load();
  }

  Future<Map> load() async {
    final lang =
        widget.tenant == 'KR' &&
            Localizations.localeOf(context).languageCode == 'ko'
        ? 'ko'
        : 'en';
    final key = widget.path.split('/').last;
    final copy = (await policies)['${widget.tenant}-$lang'][key] as Map;
    if (widget.tenant != 'KR' || key != 'privacy' || widget.session == null) {
      return copy;
    }
    // Match the client site: its interim policy is still readable without a published notice.
    dynamic notice;
    try {
      notice = await widget.session!.accountRequest(
        'KR',
        'GET',
        '/client/kr-ai-transfer-notice',
      );
    } catch (_) {
      return copy;
    }
    final disclosure = notice is Map ? notice[lang] : null;
    if (disclosure is! String || disclosure.trim().isEmpty) return copy;
    return {
      ...copy,
      'sections': [
        for (final section in copy['sections'])
          if (section['title'] ==
              (lang == 'ko'
                  ? '서비스 제공업체와 국외 이전'
                  : 'Service providers and overseas transfers'))
            {
              ...section,
              'blocks': [disclosure, ...section['blocks']],
            }
          else
            section,
      ],
    };
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    bottomNavigationBar: widget.agree ? agreeBar(context) : null,
    body: FutureBuilder<Map>(
      future: page,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: () {
                final next = load();
                setState(() {
                  page = next;
                });
              },
              child: const Text('Retry'),
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final doc = snap.requireData;
        if (widget.agree && !read) {
          // A document short enough to need no scrolling counts as read once laid out.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final position = scroll.hasClients ? scroll.position : null;
            if (mounted && !read && position != null && atEnd(position)) {
              setState(() => read = true);
            }
          });
        }
        final list = SelectionArea(
          child: ListView(
            controller: scroll,
            padding: const EdgeInsets.all(20),
            children: [
              FolderCover(doc['title'], detail: doc['updated']),
              for (final section in doc['sections']) ...[
                const SizedBox(height: 22),
                Text(
                  section['title'],
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final block in section['blocks'])
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      block is List
                          ? block.map((e) => '• $e').join('\n')
                          : block,
                    ),
                  ),
                if (section['table'] != null)
                  Table(
                    border: TableBorder.all(
                      color: Theme.of(context).dividerColor,
                    ),
                    children: [
                      for (final row in [
                        section['table']['headings'],
                        ...section['table']['rows'],
                      ])
                        TableRow(
                          children: [
                            for (final cell in row)
                              Padding(
                                padding: const EdgeInsets.all(6),
                                child: Text(cell),
                              ),
                          ],
                        ),
                    ],
                  ),
              ],
            ],
          ),
        );
        if (!widget.agree) return list;
        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (!read && atEnd(n.metrics)) setState(() => read = true);
            return false;
          },
          child: list,
        );
      },
    ),
  );

  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Widget agreeBar(BuildContext context) {
    final b = Brand.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: b.canvas,
        border: Border(top: BorderSide(color: b.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: read
              ? FilledButton(
                  key: const ValueKey('terms-agree'),
                  onPressed: () => Navigator.pop(context, true),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(ko ? '읽었으며 동의합니다' : 'I’ve read and agree'),
                )
              : SizedBox(
                  height: 52,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.keyboard_arrow_down, size: 18, color: b.muted),
                      const SizedBox(width: 6),
                      Text(
                        ko
                            ? '계속하려면 끝까지 스크롤하세요'
                            : 'Scroll to the bottom to continue',
                        style: TextStyle(fontSize: 13, color: b.muted),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
