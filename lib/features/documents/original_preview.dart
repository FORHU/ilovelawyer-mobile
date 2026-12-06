import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import 'documents_repository.dart';

Future<void> showCaseOriginal(
  BuildContext context,
  DocumentsRepository repo,
  String caseId,
  String id,
  String name,
) async {
  final extension = name.split('.').last.toLowerCase();
  final photo = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'heic',
    'heif',
  }.contains(extension);
  if (!photo && extension != 'txt') {
    await repo.openOriginal(caseId, id, filename: name);
    return;
  }
  final future = repo.previewOriginal(caseId, id);
  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (ctx) => Scaffold(
        appBar: AppBar(title: Text(name)),
        backgroundColor: Theme.of(ctx).colorScheme.surfaceContainerLow,
        body: SafeArea(
          child: FutureBuilder<Uint8List>(
            future: future,
            builder: (context, snapshot) {
              final strings = AppLocalizations.of(context)!;
              Widget fallback() => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(strings.docOpenFail),
                      TextButton(
                        onPressed: () async {
                          try {
                            await repo.openOriginal(caseId, id, filename: name);
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(strings.docOpenFail)),
                              );
                            }
                          }
                        },
                        child: Text(strings.openOriginal),
                      ),
                    ],
                  ),
                ),
              );
              if (snapshot.hasError) return fallback();
              final bytes = snapshot.data;
              if (bytes == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (photo) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: InteractiveViewer(
                      maxScale: 6,
                      child: Image.memory(
                        bytes,
                        cacheWidth: 2400,
                        errorBuilder: (_, _, _) => fallback(),
                      ),
                    ),
                  ),
                );
              }
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(utf8.decode(bytes, allowMalformed: true)),
              );
            },
          ),
        ),
      ),
    ),
  );
}
