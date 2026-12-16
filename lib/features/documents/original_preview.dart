import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import 'documents_repository.dart';
import 'office_preview.dart';

/// Word and Excel are read on a background isolate; tests read them in place.
@visibleForTesting
bool parseOfficeInBackground = !kIsWeb;

Future<Object> _readOffice(OfficeKind kind, Uint8List bytes) {
  Object read(Uint8List b) =>
      kind == OfficeKind.word ? parseDocx(b) : parseXlsx(b);
  if (!parseOfficeInBackground) return Future.sync(() => read(bytes));
  return kind == OfficeKind.word
      ? compute(parseDocx, bytes)
      : compute(parseXlsx, bytes);
}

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
  final office = officeKindOf(name);
  if (!photo && extension != 'txt' && office == null) {
    await repo.openOriginal(caseId, id, filename: name);
    return;
  }
  final future = repo.previewOriginal(caseId, id);
  final read = office == null
      ? null
      : future.then((bytes) => _readOffice(office, bytes));
  // The page listens once it's built; until then a failure isn't an uncaught error.
  future.ignore();
  read?.ignore();
  Future<void> openOriginal(BuildContext context) async {
    try {
      await repo.openOriginal(caseId, id, filename: name);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.docOpenFail)),
        );
      }
    }
  }

  await Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (ctx) => Scaffold(
        appBar: AppBar(
          title: Text(name),
          actions: [
            if (office != null)
              Builder(
                builder: (context) => IconButton(
                  key: const ValueKey('preview-open-original'),
                  tooltip: AppLocalizations.of(context)!.openOriginal,
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => openOriginal(context),
                ),
              ),
          ],
        ),
        backgroundColor: office == null
            ? Theme.of(ctx).colorScheme.surfaceContainerLow
            : null,
        body: SafeArea(
          child: read != null
              ? FutureBuilder<Object>(
                  future: read,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return _Fallback(onOpen: () => openOriginal(context));
                    }
                    return switch (snapshot.data) {
                      WordDocument d => WordView(d),
                      Workbook w => WorkbookView(w),
                      _ => const Center(child: CircularProgressIndicator()),
                    };
                  },
                )
              : FutureBuilder<Uint8List>(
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
                                  await repo.openOriginal(
                                    caseId,
                                    id,
                                    filename: name,
                                  );
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(strings.docOpenFail),
                                      ),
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
                      child: SelectableText(
                        utf8.decode(bytes, allowMalformed: true),
                      ),
                    );
                  },
                ),
        ),
      ),
    ),
  );
}

/// Shown when a file couldn't be shown here: open it in another app instead.
class _Fallback extends StatelessWidget {
  const _Fallback({required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(strings.docOpenFail),
            TextButton(onPressed: onOpen, child: Text(strings.openOriginal)),
          ],
        ),
      ),
    );
  }
}
