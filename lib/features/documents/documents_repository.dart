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
      status = json['status'] as String? ?? '',
      failureReason = json['failureReason'] as String?,
      size = (json['size'] as num?)?.toInt(),
      added = DateTime.tryParse(
        (json['uploadedAt'] ?? json['createdAt']) as String? ?? '',
      );
  final DateTime? added;
  final String id, name, status;

  /// [folder] is the old flat category; [folderId] the nested folder it's in (null = top level).
  final String? folder, folderId, folderName, note, failureReason;
  final int? size;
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
  String get contentType =>
      file.mimeType ?? lookupMimeType(file.name) ?? 'application/octet-stream';
  bool get needsConfirmation => _uploadedKey != null;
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

class DocumentsRepository {
  DocumentsRepository({
    required this.request,
    required this.apiOrigin,
    required this.clientWebOrigin,
    this.currentUserId,
    http.Client Function()? storageClient,
    Future<bool> Function(Uri)? launchOriginal,
  }) : _storageClient = storageClient ?? http.Client.new,
       _launchOriginal = launchOriginal;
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
      final signedUrl = Uri.parse(grant['uploadUrl'] as String);
      final localStorage =
          kDebugMode &&
          apiOrigin.scheme == 'http' &&
          signedUrl.scheme == 'http' &&
          apiOrigin.host == signedUrl.host &&
          const {
            '127.0.0.1',
            'localhost',
            '::1',
            '10.0.2.2',
          }.contains(apiOrigin.host);
      if ((signedUrl.scheme != 'https' && !localStorage) ||
          signedUrl.host.isEmpty ||
          signedUrl.userInfo.isNotEmpty) {
        throw const DocumentActionException(DocumentProblem.secureAddress);
      }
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
