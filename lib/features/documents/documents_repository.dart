import 'dart:typed_data' show BytesBuilder;
import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mime/mime.dart';
import 'original_web.dart' if (dart.library.io) 'original_native.dart';

typedef DocumentsRequest =
    Future<dynamic> Function(String method, String path, {Object? body});

class EvidenceFile {
  EvidenceFile.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      folder = json['category'] as String?,
      folderId = json['folderId'] as String?,
      folderName = json['folderName'] as String?,
      note = json['note'] as String?,
      noteBy = json['noteBy'] as String?,
      evidenceSource = json['evidenceSource'] as String?,
      status = json['status'] as String? ?? '',
      failureReason = json['failureReason'] as String?,
      size = (json['size'] as num?)?.toInt(),
      added = DateTime.tryParse(
        (json['uploadedAt'] ?? json['createdAt']) as String? ?? '',
      ),
      question = _questionText(json['question']),
      answer = _questionAnswer(json['question']);
  final DateTime? added;

  /// The assistant's question about this file when it was added (B4), and the client's tap answer
  /// (null until they answer).
  final String? question, answer;
  final String id, name, status;

  /// [folder] is the old flat category; [folderId] the nested folder it's in (null = top level).
  final String? folder, folderId, folderName, note, failureReason;

  /// Who wrote [note]: "AI" (a draft) or "CLIENT"; and where the file came from (GMAIL, FILE…).
  final String? noteBy, evidenceSource;
  final int? size;
}

String? _questionText(Object? q) =>
    q is Map && q['text'] is String && (q['text'] as String).isNotEmpty
    ? q['text'] as String
    : null;
String? _questionAnswer(Object? q) =>
    q is Map && q['answer'] is String && (q['answer'] as String).isNotEmpty
    ? q['answer'] as String
    : null;

/// A lawyer's comment on one of the case's documents, or the client's answer to one (B6): from
/// GET /client/cases/{id}/document-comments, or live as a document:comment event.
class DocumentComment {
  DocumentComment.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      documentId = json['documentId'] as String,
      byLawyer = json['side'] != 'CLIENT',
      author = json['author'] as String? ?? '',
      body = json['body'] as String? ?? '',
      replyTo = json['replyTo'] as String?,
      canReply = json['canReply'] == true,
      createdAt = DateTime.tryParse(json['createdAt'] as String? ?? '');
  final String id, documentId, author, body;
  final bool byLawyer;

  /// On the client's answer: the lawyer comment it answers.
  final String? replyTo;

  /// On a lawyer's comment: the client can still answer it (that lawyer is still on the case).
  final bool canReply;
  final DateTime? createdAt;
}

/// The case's document comments by document, oldest first, each list kept in order.
Map<String, List<DocumentComment>> commentsByDocument(
  Iterable<DocumentComment> comments,
) {
  final out = <String, List<DocumentComment>>{};
  for (final c in comments) {
    (out[c.documentId] ??= []).add(c);
  }
  return out;
}

/// A folder of the case's documents (the API's Folder, shared with the lawyer app): nested, and
/// archived with everything in it. [origin] "AI" marks one the AI files a category into.
class CaseFolder {
  CaseFolder.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String? ?? '',
      origin = json['origin'] as String? ?? 'USER',
      parentId = json['parentId'] as String?,
      status = json['status'] as String? ?? 'ACTIVE',
      documentCount = (json['documentCount'] as num?)?.toInt() ?? 0,
      totalBytes = (json['totalBytes'] as num?)?.toInt() ?? 0;
  final String id, name, origin, status;
  final String? parentId;

  /// Documents in it and in every folder under it.
  final int documentCount, totalBytes;
}

/// One step of a folder's breadcrumb.
typedef FolderCrumb = ({String id, String name, String? parentId});

/// "900 B", "48 KB", "2.5 MB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

class CaseLibrary {
  CaseLibrary(this.files, this.folders, {this.title});
  final String? title;
  final List<EvidenceFile> files;
  final List<String> folders;
}

enum DocumentProblem {
  cancelled,
  originalUnavailable,
  openFailed,
  secureAddress,
  storageFailed,
}

class DocumentActionException implements Exception {
  const DocumentActionException(this.problem);
  final DocumentProblem problem;
}

class UploadControl {
  final _cancel = Completer<void>();
  bool get cancelled => _cancel.isCompleted;
  Future<void> get onCancel => _cancel.future;
  void cancel() {
    if (!cancelled) _cancel.complete();
  }

  void ensureActive() {
    if (cancelled) {
      throw const DocumentActionException(DocumentProblem.cancelled);
    }
  }
}

/// One open evidence gap on a case ("need the bank statement"), from GET
/// /client/cases/:id/missing-evidence.
class EvidenceGap {
  const EvidenceGap({
    required this.id,
    required this.label,
    this.detail,
    this.filledByDocumentId,
  });
  factory EvidenceGap.fromJson(Map<String, dynamic> json) => EvidenceGap(
    id: json['id'] as String,
    label: json['label'] as String? ?? '',
    detail: json['detail'] as String?,
    filledByDocumentId: json['filledByDocumentId'] as String?,
  );
  final String id, label;
  final String? detail;

  /// The document the client added for it, if any.
  final String? filledByDocumentId;
}

/// The case's open gaps, and the AI's pick of the one most worth adding next with its ask.
class MissingEvidence {
  const MissingEvidence(this.gaps, {this.nextId, this.message});
  final List<EvidenceGap> gaps;
  final String? nextId, message;

  /// The suggested gap, if the AI picked one that's in the list.
  EvidenceGap? get next => gaps.where((g) => g.id == nextId).firstOrNull;

  /// The gap this document was added for, if any.
  EvidenceGap? filledBy(String documentId) =>
      gaps.where((g) => g.filledByDocumentId == documentId).firstOrNull;
}

class PendingEvidence {
  PendingEvidence(
    this.file,
    this.folder, {
    this.folderId,
    this.missingEvidenceId,
  });
  final XFile file;
  final String? folder;

  /// The evidence gap this file answers: the API links them when it's added to the case.
  final String? missingEvidenceId;

  /// The nested folder it goes into once it's on the case (null = the top level).
  final String? folderId;
  bool _placed = false;
  Object? _created;
  String? _uploadedKey;
  int? _length;

  /// Set once a file over [DocumentsRepository.largeFileBytes] is in storage through the
  /// uploads routes, so its confirmation goes to the same routes on a retry.
  bool _inParts = false;
  String get contentType =>
      file.mimeType ?? lookupMimeType(file.name) ?? 'application/octet-stream';
  bool get needsConfirmation => _uploadedKey != null;

  /// The evidence draft it became, once staged (its id is the key it went up under).
  String? get stagedId => _uploadedKey;
}

// Streaming via BaseRequest avoids an intermediate buffer on native platforms.
class _StoragePut extends http.BaseRequest implements http.Abortable {
  _StoragePut(
    Uri url,
    this.file,
    int length,
    String contentType,
    this.control,
    this.progress,
  ) : super('PUT', url) {
    contentLength = length;
    headers['Content-Type'] = contentType;
    followRedirects = false;
  }
  final XFile file;
  final UploadControl control;
  final void Function(int, int) progress;
  @override
  Future<void> get abortTrigger => control.onCancel;
  @override
  http.ByteStream finalize() {
    super.finalize();
    var sent = 0;
    return http.ByteStream(
      file.openRead().map((bytes) {
        control.ensureActive();
        sent += bytes.length;
        progress(sent, contentLength!);
        return bytes;
      }),
    );
  }
}

/// One part of a file sent in parts: the bytes from [start] to [end] of the file, PUT to the
/// part's own address. The storage answers with an ETag that the API needs to put the parts
/// together.
class _PartPut extends http.BaseRequest implements http.Abortable {
  _PartPut(
    Uri url,
    this.file,
    this.start,
    this.end,
    this.control,
    this.progress,
  ) : super('PUT', url) {
    contentLength = end - start;
    followRedirects = false;
  }
  final XFile file;
  final int start, end;
  final UploadControl control;
  final void Function(int) progress;
  @override
  Future<void> get abortTrigger => control.onCancel;
  @override
  http.ByteStream finalize() {
    super.finalize();
    var sent = 0;
    return http.ByteStream(
      file.openRead(start, end).map((bytes) {
        control.ensureActive();
        sent += bytes.length;
        progress(sent);
        return bytes;
      }),
    );
  }
}

/// Files over this size go to the API's uploads routes, which hand out a part address for
/// each 100 MB (S3 multipart) and keep the grant for up to a day, so a long upload on a slow
/// line doesn't run out of time. The API has no size limit, and neither does the app.
const largeFileBytes = 100 * 1024 * 1024;

class DocumentsRepository {
  DocumentsRepository({
    required this.request,
    required this.apiOrigin,
    required this.clientWebOrigin,
    this.currentUserId,
    http.Client Function()? storageClient,
    Future<bool> Function(Uri)? launchOriginal,
    this.largeFiles = largeFileBytes,
    this.partRetryDelay = const Duration(seconds: 2),
  }) : _storageClient = storageClient ?? http.Client.new,
       _launchOriginal = launchOriginal;

  /// Files larger than this go up in parts ([largeFileBytes] outside tests).
  final int largeFiles;

  /// The wait before a failed part is sent again, longer after each try.
  final Duration partRetryDelay;
  final DocumentsRequest request;
  final Uri apiOrigin;
  final Uri Function() clientWebOrigin;
  final String? Function()? currentUserId;
  final http.Client Function() _storageClient;
  final Future<bool> Function(Uri)? _launchOriginal;
  String _case(String id) => '/client/cases/${Uri.encodeComponent(id)}';
  Future<CaseLibrary> load(String caseId) async {
    final path = _case(caseId);
    final results = await Future.wait([
      request('GET', path),
      request('GET', '$path/documents/folders'),
    ]);
    final files =
        ((results[0]['documents'] as List).cast<Map<String, dynamic>>())
            .map(EvidenceFile.fromJson)
            .toList();
    final folderNames = {
      ...(results[1]['folders'] as List).cast<String>(),
      ...files.map((d) => d.folder).nonNulls,
    }.toList()..sort();
    return CaseLibrary(
      files,
      folderNames,
      title: results[0]['title'] as String?,
    );
  }

  Future<String> createFolder(String caseId, String name) async {
    final result = await request(
      'POST',
      '${_case(caseId)}/documents/folders',
      body: {'name': name.trim()},
    );
    return result['name'] as String;
  }

  Future<void> move(String caseId, String documentId, String? folder) async {
    await request(
      'PATCH',
      '${_case(caseId)}/documents/category',
      body: {
        'documentIds': [documentId],
        'category': folder,
      },
    );
  }

  Future<Uri> _originalUri(String caseId, String documentId) async {
    final result = await request(
      'GET',
      '${_case(caseId)}/documents/${Uri.encodeComponent(documentId)}/url',
    );
    final href = result['url'] as String;
    final base = clientWebOrigin();
    final link = Uri.tryParse(href);
    final local =
        kDebugMode &&
        base.scheme == 'http' &&
        const {'127.0.0.1', 'localhost', '::1', '10.0.2.2'}.contains(base.host);
    if (link == null ||
        !RegExp(r'^/files/[A-Za-z0-9._-]+$').hasMatch(href) ||
        base.host.isEmpty ||
        base.userInfo.isNotEmpty ||
        (base.scheme != 'https' && !local)) {
      throw const DocumentActionException(DocumentProblem.originalUnavailable);
    }
    return base.resolve(href);
  }

  Future<Uint8List> previewOriginal(String caseId, String documentId) async {
    final uri = await _originalUri(caseId, documentId);
    final client = _storageClient();
    try {
      final response = await client.send(http.Request('GET', uri));
      const limit = 24 * 1024 * 1024;
      if (response.statusCode != 200 || (response.contentLength ?? 0) > limit) {
        throw const DocumentActionException(
          DocumentProblem.originalUnavailable,
        );
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (bytes.length + chunk.length > limit) {
          throw const DocumentActionException(
            DocumentProblem.originalUnavailable,
          );
        }
        bytes.add(chunk);
      }
      return bytes.takeBytes();
    } finally {
      client.close();
    }
  }

  Future<void> openOriginal(
    String caseId,
    String documentId, {
    String filename = 'document',
  }) async {
    final uri = await _originalUri(caseId, documentId);
    final client = _storageClient();
    try {
      final opened = _launchOriginal != null
          ? await _launchOriginal(uri)
          : await viewOriginal(client, uri, filename);
      if (opened) return;
    } finally {
      client.close();
    }
    throw const DocumentActionException(DocumentProblem.openFailed);
  }

  Future<void> stageStoryFile(
    String caseId,
    PendingEvidence item,
    UploadControl control,
  ) async {
    await upload(
      caseId,
      item,
      control,
      evidenceDraft: true,
      progress: (_, _) {},
      confirming: () {},
    );
  }

  /// Uploads [item] and adds it to the case. Returns the case document it became (its id and
  /// reading status), or null for an evidence draft, which isn't a case document yet.
  Future<Map<String, dynamic>?> upload(
    String caseId,
    PendingEvidence item,
    UploadControl control, {
    required void Function(int, int) progress,
    required void Function() confirming,
    String? suggestionId,
    bool evidenceDraft = false,
  }) async {
    final stageDraft = evidenceDraft || suggestionId != null;
    // A gap answer goes up in one piece, since only that route links it to the gap.
    if (!stageDraft &&
        item.missingEvidenceId == null &&
        (item._inParts ||
            (!item.needsConfirmation &&
                (item._length ??= await item.file.length()) > largeFiles))) {
      return _uploadLarge(
        caseId,
        item,
        control,
        progress: progress,
        confirming: confirming,
      );
    }
    final path = stageDraft
        ? '${_case(caseId)}/evidence/drafts'
        : '${_case(caseId)}/documents';
    final document = await _upload(
      path,
      item,
      control,
      progress: progress,
      confirming: confirming,
      stageDraft: stageDraft,
      suggestionId: suggestionId,
      confirmPath: path,
    );
    // A single upload can't name a folder, so it's moved into the open one once it's on the case.
    final id = document?['id'];
    if (item.folderId != null && !item._placed && id is String) {
      await moveToFolder(caseId, [id], item.folderId);
      item._placed = true;
    }
    return document;
  }

  Future<Map<String, dynamic>> uploadConversationFile(
    String conversationId,
    PendingEvidence item,
    UploadControl control,
  ) async {
    final path =
        '/client/conversations/${Uri.encodeComponent(conversationId)}/uploads';
    return await _upload(
          path,
          item,
          control,
          progress: (_, _) {},
          confirming: () {},
          confirmPath: '$path/confirm',
        )
        as Map<String, dynamic>;
  }

  /// Returns the document the confirmation created, or null for an evidence draft.
  Future<Map<String, dynamic>?> _upload(
    String path,
    PendingEvidence item,
    UploadControl control, {
    required String confirmPath,
    required void Function(int, int) progress,
    required void Function() confirming,
    bool stageDraft = false,
    String? suggestionId,
  }) async {
    final file = item.file;
    final size = item._length ??= await file.length();
    control.ensureActive();
    if (!item.needsConfirmation) {
      final grant = await request(
        'POST',
        stageDraft ? path : '$path/presign',
        body: {
          'filename': file.name,
          'suggestionId': ?suggestionId,
          'contentType': item.contentType,
          'fileSize': size,
        },
      );
      final key = grant[stageDraft ? 'id' : 'key'] as String;
      final signedUrl = _storageAddress(grant['uploadUrl'] as String);
      control.ensureActive();
      final client = _storageClient();
      try {
        final response = await client.send(
          _StoragePut(
            signedUrl,
            file,
            size,
            item.contentType,
            control,
            progress,
          ),
        );
        await response.stream.drain<void>();
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw const DocumentActionException(DocumentProblem.storageFailed);
        }
      } finally {
        client.close();
      }
      item._uploadedKey = key;
    }
    control.ensureActive();
    confirming();
    if (stageDraft) {
      await request(
        'POST',
        '$path/${Uri.encodeComponent(item._uploadedKey!)}/uploaded',
      );
      return null;
    }
    // A lost confirmation response must not create a second grant for the same file.
    final created = item._created ??= await request(
      'POST',
      confirmPath,
      body: {
        'key': item._uploadedKey,
        'name': file.name,
        'contentType': item.contentType,
        'fileSize': size,
        if (item.folder != null) 'category': item.folder,
        'missingEvidenceId': ?item.missingEvidenceId,
      },
    );
    return created is Map ? created.cast<String, dynamic>() : null;
  }

  /// The case's open evidence gaps. Null where the API won't say (the AI is off for this
  /// site, or the client hasn't agreed to it): the screen then shows no suggestion.
  /// Every lawyer comment on the case's documents and the client's answers (B6), oldest first.
  Future<List<DocumentComment>> documentComments(String caseId) async {
    final result = await request('GET', '${_case(caseId)}/document-comments');
    return [
      for (final c in (result as List? ?? const []).whereType<Map>())
        DocumentComment.fromJson(c.cast<String, dynamic>()),
    ];
  }

  /// The client's answer to the lawyer's comment [replyTo] on [documentId]. A 409
  /// DOCUMENT_COMMENTS_CLOSED: that lawyer is no longer on the case.
  Future<DocumentComment> replyToComment(
    String caseId,
    String documentId,
    String replyTo,
    String body,
  ) async {
    final result = await request(
      'POST',
      '${_case(caseId)}/documents/${Uri.encodeComponent(documentId)}/comments',
      body: {'replyTo': replyTo, 'body': body},
    );
    return DocumentComment.fromJson((result as Map).cast<String, dynamic>());
  }

  Future<MissingEvidence?> missingEvidence(String caseId) async {
    try {
      final result = await request('GET', '${_case(caseId)}/missing-evidence');
      if (result is! Map) return null;
      final suggestion = result['suggestion'];
      return MissingEvidence(
        [
          for (final g
              in (result['gaps'] as List? ?? const []).whereType<Map>())
            EvidenceGap.fromJson(g.cast<String, dynamic>()),
        ],
        nextId: suggestion is Map ? suggestion['gapId'] as String? : null,
        message: suggestion is Map ? suggestion['message'] as String? : null,
      );
    } catch (_) {
      return null;
    }
  }

  Uri _storageAddress(String address) {
    final url = Uri.parse(address);
    final localStorage =
        kDebugMode &&
        apiOrigin.scheme == 'http' &&
        url.scheme == 'http' &&
        apiOrigin.host == url.host &&
        const {
          '127.0.0.1',
          'localhost',
          '::1',
          '10.0.2.2',
        }.contains(apiOrigin.host);
    if ((url.scheme != 'https' && !localStorage) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const DocumentActionException(DocumentProblem.secureAddress);
    }
    return url;
  }

  /// A file over [largeFiles], through the same uploads routes as the web app: the API hands
  /// out a part address for each part, the phone sends three parts at a time (each tried up
  /// to three times), then asks the API to put them together and adds the file to the case.
  /// A cancel or failure before that tells the API to drop the parts already sent.
  Future<Map<String, dynamic>?> _uploadLarge(
    String caseId,
    PendingEvidence item,
    UploadControl control, {
    required void Function(int, int) progress,
    required void Function() confirming,
  }) async {
    final path = '${_case(caseId)}/uploads';
    final file = item.file;
    final size = item._length ??= await file.length();
    control.ensureActive();
    if (!item.needsConfirmation) {
      final grant = await request(
        'POST',
        '$path/presign',
        body: {
          'files': [
            {
              'filename': file.name,
              'contentType': item.contentType,
              'fileSize': size,
              'folderId': ?item.folderId,
            },
          ],
        },
      );
      final granted = ((grant as Map)['items'] as List).first as Map;
      final key = granted['key'] as String;
      final multipart = granted['multipart'] as Map?;
      String? uploadId;
      try {
        if (multipart == null) {
          // The API sends a file this size in one piece only if its own threshold is higher.
          final url = _storageAddress(granted['uploadUrl'] as String);
          control.ensureActive();
          final client = _storageClient();
          try {
            final response = await client.send(
              _StoragePut(url, file, size, item.contentType, control, progress),
            );
            await response.stream.drain<void>();
            if (response.statusCode < 200 || response.statusCode >= 300) {
              throw const DocumentActionException(
                DocumentProblem.storageFailed,
              );
            }
          } finally {
            client.close();
          }
        } else {
          uploadId = multipart['uploadId'] as String;
          final partSize = multipart['partSize'] as int;
          final parts = [
            for (final p in (multipart['parts'] as List).cast<Map>())
              (
                number: p['partNumber'] as int,
                url: _storageAddress(p['url'] as String),
              ),
          ]..sort((a, b) => a.number.compareTo(b.number));
          final sent = List.filled(parts.length, 0);
          final tags = <int, String>{};
          var next = 0;
          var failed = false;
          Future<void> worker() async {
            while (!failed && next < parts.length) {
              final index = next++;
              final part = parts[index];
              final start = (part.number - 1) * partSize;
              final end = start + partSize > size ? size : start + partSize;
              try {
                tags[part.number] = await _sendPart(
                  part.url,
                  file,
                  start,
                  end,
                  control,
                  (bytes) {
                    sent[index] = bytes;
                    progress(sent.fold(0, (a, b) => a + b), size);
                  },
                );
              } catch (_) {
                failed = true;
                rethrow;
              }
            }
          }

          await Future.wait([
            for (var i = 0; i < 3; i++) worker(),
          ], eagerError: true);
          control.ensureActive();
          await request(
            'POST',
            '$path/multipart/complete',
            body: {
              'key': key,
              'uploadId': uploadId,
              'parts': [
                for (final p in parts)
                  {'partNumber': p.number, 'etag': tags[p.number]},
              ],
            },
          );
        }
      } catch (_) {
        // Nothing is on the case yet, so the parts sent so far go too. Best effort: the
        // bucket's rule for unfinished uploads clears anything this misses.
        unawaited(
          Future.sync(
            () => request(
              'POST',
              '$path/cancel',
              body: {
                'items': [
                  {'key': key, 'uploadId': ?uploadId},
                ],
              },
            ),
          ).catchError((_) => null),
        );
        rethrow;
      }
      item
        .._uploadedKey = key
        .._inParts = true;
    }
    control.ensureActive();
    confirming();
    // A lost confirmation response must not create a second grant for the same file.
    final created = item._created ??= await request(
      'POST',
      '$path/confirm',
      body: {
        'items': [
          {
            'key': item._uploadedKey,
            'name': file.name,
            'contentType': item.contentType,
            'fileSize': size,
            'folderId': ?item.folderId,
            if (item.folder != null) 'category': item.folder,
          },
        ],
      },
    );
    // The confirmation names the folder, so the file needs no move afterwards.
    item._placed = true;
    final first = created is List && created.isNotEmpty ? created.first : null;
    return first is Map ? first.cast<String, dynamic>() : null;
  }

  /// Sends one part, up to three tries, and returns the ETag the storage gave it.
  Future<String> _sendPart(
    Uri url,
    XFile file,
    int start,
    int end,
    UploadControl control,
    void Function(int) progress,
  ) async {
    for (var attempt = 1; ; attempt++) {
      control.ensureActive();
      final client = _storageClient();
      try {
        final response = await client.send(
          _PartPut(url, file, start, end, control, progress),
        );
        await response.stream.drain<void>();
        final tag = response.headers['etag'];
        if (response.statusCode >= 200 &&
            response.statusCode < 300 &&
            tag != null &&
            tag.isNotEmpty) {
          return tag;
        }
        if (attempt >= 3) {
          throw const DocumentActionException(DocumentProblem.storageFailed);
        }
      } on DocumentActionException {
        rethrow;
      } catch (_) {
        control.ensureActive();
        if (attempt >= 3) {
          throw const DocumentActionException(DocumentProblem.storageFailed);
        }
      } finally {
        client.close();
      }
      progress(0);
      await Future<void>.delayed(partRetryDelay * attempt);
    }
  }

  String _folders(String caseId) => '${_case(caseId)}/folders';
  String _folder(String caseId, String id) =>
      '${_folders(caseId)}/${Uri.encodeComponent(id)}';
  List<CaseFolder> _folderList(Object? json) => [
    for (final f in (json as List? ?? const []).whereType<Map>())
      CaseFolder.fromJson(f.cast<String, dynamic>()),
  ];

  /// One level of folders (null = the top level), each with its subtree's file count and size.
  Future<List<CaseFolder>> folders(
    String caseId,
    String? parentId,
  ) async => _folderList(
    await request(
      'GET',
      '${_folders(caseId)}?parentId=${Uri.encodeQueryComponent(parentId ?? 'root')}',
    ),
  );

  /// Archived folders whose parent isn't archived.
  Future<List<CaseFolder>> archivedFolders(String caseId) async =>
      _folderList(await request('GET', '${_folders(caseId)}/archived'));

  /// The folder and its ancestors, top level first.
  Future<List<FolderCrumb>> folderPath(String caseId, String folderId) async {
    final rows = await request('GET', '${_folder(caseId, folderId)}/path');
    return [
      for (final r in (rows as List? ?? const []).whereType<Map>())
        (
          id: r['id'] as String,
          name: r['name'] as String? ?? '',
          parentId: r['parentId'] as String?,
        ),
    ];
  }

  Future<CaseFolder> createFolderIn(
    String caseId,
    String name,
    String? parentId,
  ) async => CaseFolder.fromJson(
    (await request(
              'POST',
              _folders(caseId),
              body: {'name': name.trim(), 'parentId': parentId},
            )
            as Map)
        .cast<String, dynamic>(),
  );

  Future<void> renameFolder(String caseId, String folderId, String name) =>
      request('PATCH', _folder(caseId, folderId), body: {'name': name.trim()});

  /// Moves a folder under another (null = the top level). The API refuses one of its own subfolders.
  Future<void> moveFolder(String caseId, String folderId, String? parentId) =>
      request('PATCH', _folder(caseId, folderId), body: {'parentId': parentId});

  /// Archives the folder, its subfolders and the files in them.
  Future<void> archiveFolder(String caseId, String folderId) =>
      request('POST', '${_folder(caseId, folderId)}/archive', body: {});

  Future<void> unarchiveFolder(String caseId, String folderId) =>
      request('POST', '${_folder(caseId, folderId)}/unarchive', body: {});

  /// Only an archived folder can be deleted, with everything in it, for good.
  Future<void> deleteFolder(String caseId, String folderId) =>
      request('DELETE', _folder(caseId, folderId));

  /// Moves documents into a folder (null = the top level), 50 a request.
  Future<void> moveToFolder(
    String caseId,
    List<String> ids,
    String? folderId,
  ) async {
    for (var i = 0; i < ids.length; i += 50) {
      final result = await request(
        'POST',
        '${_case(caseId)}/documents/move',
        body: {
          'ids': ids.sublist(i, i + 50 > ids.length ? ids.length : i + 50),
          'folderId': folderId,
        },
      );
      final failed = result is Map ? result['failed'] : null;
      if (failed is List && failed.isNotEmpty) {
        throw StateError('${(failed.first as Map)['error']}');
      }
    }
  }

  /// Removes the document from the case for good.
  Future<void> deleteDocument(String caseId, String documentId) => request(
    'DELETE',
    '${_case(caseId)}/documents/${Uri.encodeComponent(documentId)}',
  );

  /// Reads a FAILED document again (409 NOT_FAILED for anything else).
  Future<void> retryDocument(String caseId, String documentId) => request(
    'POST',
    '${_case(caseId)}/documents/${Uri.encodeComponent(documentId)}/retry',
    body: {},
  );
}
