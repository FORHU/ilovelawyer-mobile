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
  });
  final String tenant, path;
  final SessionController? session;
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
        return SelectionArea(
          child: ListView(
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
      },
    ),
  );
}
