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
      note = json['note'] as String?,
      status = json['status'] as String? ?? '',
      added = DateTime.tryParse(
        (json['uploadedAt'] ?? json['createdAt']) as String? ?? '',
      );
  final DateTime? added;
  final String id, name, status;
  final String? folder, note;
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

class PendingEvidence {
  PendingEvidence(this.file, this.folder);
  final XFile file;
  final String? folder;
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

  Future<void> upload(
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
    await _upload(
      path,
      item,
      control,
      progress: progress,
      confirming: confirming,
      stageDraft: stageDraft,
      suggestionId: suggestionId,
      confirmPath: path,
    );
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

  Future<dynamic> _upload(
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
      return;
    }
    // A lost confirmation response must not create a second grant for the same file.
    return request(
      'POST',
      confirmPath,
      body: {
        'key': item._uploadedKey,
        'name': file.name,
        'contentType': item.contentType,
        'fileSize': size,
        if (item.folder != null) 'category': item.folder,
      },
    );
  }
}
