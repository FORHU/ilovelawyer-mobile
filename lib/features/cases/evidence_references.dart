import '../../design_system/theme.dart';
import 'dart:math';
import 'package:flutter/material.dart';
import 'client_shell.dart';
import 'case_repository.dart';
import '../../core/network/api_client.dart';

class EvidenceReferences extends StatefulWidget {
  const EvidenceReferences({
    super.key,
    required this.request,
    required this.caseId,
    required this.documents,
  });
  final CaseRequest request;
  final String caseId;
  final List<Json> documents;
  @override
  State<EvidenceReferences> createState() => _ReferencesState();
}

class _ReferencesState extends State<EvidenceReferences> {
  List<Json> rows = [];
  bool loading = true;
  String? error;
  String get path =>
      '/client/cases/${Uri.encodeComponent(widget.caseId)}/evidence/references';
  String t(String en, String ko) => label(context, en, ko);
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final res = await widget.request('GET', path);
      if (mounted) setState(() => rows = (res as List).cast<Json>());
    } catch (_) {
      if (mounted) {
        setState(
          () => error = t('Could not load references.', '증거 목록을 불러오지 못했습니다.'),
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String uuid() {
    final rand = Random.secure();
    final bytes = List.generate(16, (_) => rand.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> edit([Json? row]) async {
    var title = row?['label'] as String? ?? '',
        holder = row?['heldBy'] as String? ?? '',
        note = row?['note'] as String? ?? '';
    String? document = row?['documentId'];
    final id = row?['id'] ?? uuid();
    bool saving = false;
    String? issue;
    final updated = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(t('Evidence held elsewhere', '별도로 보관 중인 증거')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: title,
                  maxLength: 160,
                  onChanged: (v) => title = v,
                  decoration: InputDecoration(
                    labelText: t('Description', '자료 이름'),
                  ),
                ),
                TextFormField(
                  initialValue: holder,
                  maxLength: 160,
                  onChanged: (v) => holder = v,
                  decoration: InputDecoration(labelText: t('Held by', '보관자')),
                ),
                TextFormField(
                  initialValue: note,
                  maxLength: 500,
                  maxLines: 3,
                  onChanged: (v) => note = v,
                  decoration: InputDecoration(labelText: t('Note', '메모')),
                ),
                if (row != null)
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue:
                        widget.documents.any((d) => d['id'] == document)
                        ? document
                        : '',
                    decoration: InputDecoration(
                      labelText: t('Linked document', '연결할 문서'),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(t('No document', '문서 없음')),
                      ),
                      for (final d in widget.documents)
                        DropdownMenuItem(
                          value: d['id'] as String,
                          child: Text(
                            d['name'],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => document = v == '' ? null : v,
                  ),
                if (issue != null) Text(issue!),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: Text(t('Close', '닫기')),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (title.trim().isEmpty) {
                        update(
                          () => issue = t(
                            'Enter a description.',
                            '자료 이름을 입력하세요.',
                          ),
                        );
                        return;
                      }
                      update(() {
                        saving = true;
                        issue = null;
                      });
                      try {
                        await widget.request(
                          row == null ? 'POST' : 'PATCH',
                          row == null
                              ? path
                              : '$path/${Uri.encodeComponent(id)}',
                          body: {
                            if (row == null) 'id': id,
                            if (row != null) 'revision': row['revision'],
                            'label': title.trim(),
                            'heldBy': holder.trim().isEmpty
                                ? null
                                : holder.trim(),
                            'note': note.trim().isEmpty ? null : note.trim(),
                            if (row != null && row['documentId'] != document)
                              'documentId': document,
                          },
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        if (ctx.mounted) {
                          update(() {
                            issue = e is ApiException
                                ? e.message
                                : t('Could not save.', '저장하지 못했습니다.');
                            saving = false;
                          });
                        }
                      }
                    },
              child: Text(t('Save', '저장')),
            ),
          ],
        ),
      ),
    );
    if (mounted && (updated == true || row != null)) await load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        FolderCover(t('Evidence held elsewhere', '별도로 보관 중인 증거')),
        const SizedBox(height: 16),
        if (loading) const LinearProgressIndicator(),
        if (error != null)
          TextButton(
            onPressed: load,
            child: Text('$error ${t('Retry', '다시 시도')}'),
          ),
        for (final r in rows)
          ListTile(
            title: Text(r['label']),
            subtitle: Text(
              [r['heldBy'], r['note']].whereType<String>().join('\n'),
            ),
            onTap: () => edit(r),
          ),
        FilledButton.icon(
          onPressed: loading ? null : () => edit(),
          icon: const Icon(Icons.add),
          label: Text(t('Add evidence reference', '증거 기록 추가')),
        ),
      ],
    ),
  );
}
