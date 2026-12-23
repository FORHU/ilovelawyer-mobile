import 'dart:convert';
import 'dart:io' show File;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A photo, video or recording on the phone, for the in-app pickers.
class MediaItem {
  const MediaItem({
    required this.id,
    required this.name,
    this.video = false,
    this.duration = Duration.zero,
    this.date,
    this.thumbnail,
    required this.file,
  });
  final String id, name;
  final bool video;
  final Duration duration;
  final DateTime? date;
  final Future<Uint8List?> Function()? thumbnail;
  final Future<XFile?> Function() file;
}

/// The phone's photo and audio library, behind a seam so tests can stand in for it.
abstract class MediaLibrary {
  /// Whether the app may already read it (fully, or the photos the client chose).
  Future<bool> hasAccess({bool audio = false});

  /// Asks the phone; false when refused.
  Future<bool> requestAccess({bool audio = false});

  /// The most recent items, newest first.
  Future<List<MediaItem>> recent({bool audio = false, int count = 60});
}

/// Tests replace it.
MediaLibrary mediaLibrary = PhotoManagerLibrary();

class PhotoManagerLibrary implements MediaLibrary {
  static PermissionRequestOption _option(bool audio) => PermissionRequestOption(
    androidPermission: AndroidPermission(
      type: audio ? RequestType.audio : RequestType.common,
      mediaLocation: false,
    ),
  );

  @override
  Future<bool> hasAccess({bool audio = false}) async {
    try {
      return (await PhotoManager.getPermissionState(
        requestOption: _option(audio),
      )).hasAccess;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestAccess({bool audio = false}) async {
    try {
      return (await PhotoManager.requestPermissionExtend(
        requestOption: _option(audio),
      )).hasAccess;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<List<MediaItem>> recent({bool audio = false, int count = 60}) async {
    final assets = await PhotoManager.getAssetListPaged(
      page: 0,
      pageCount: count,
      type: audio ? RequestType.audio : RequestType.common,
    );
    return [
      for (final a in assets)
        MediaItem(
          id: a.id,
          name: a.title ?? (audio ? 'Recording' : 'Photo'),
          video: a.type == AssetType.video,
          duration: a.videoDuration,
          date: a.createDateTime,
          thumbnail: audio
              ? null
              : () => a.thumbnailDataWithSize(const ThumbnailSize.square(240)),
          file: () async {
            final file = await a.file;
            if (file == null) return null;
            final name = a.title ?? file.path.split('/').last;
            return XFile(file.path, name: name);
          },
        ),
    ];
  }
}

/// Files the client added recently from this phone, for the Files sheet's tick list. Kept as
/// paths to the copies the pickers made; one that's gone (the cache was cleared) is skipped.
class RecentFiles {
  static const _key = 'recentProofFiles';
  static const limit = 12;

  static Future<List<XFile>> load() async {
    final preferences = await SharedPreferences.getInstance();
    final rows = preferences.getStringList(_key) ?? const [];
    final files = <XFile>[];
    for (final row in rows) {
      try {
        final json = jsonDecode(row) as Map<String, dynamic>;
        final path = json['path'] as String;
        if (!kIsWeb && !File(path).existsSync()) continue;
        files.add(XFile(path, name: json['name'] as String?));
      } catch (_) {}
    }
    return files;
  }

  static Future<void> add(List<XFile> picked) async {
    if (kIsWeb || picked.isEmpty) return;
    final preferences = await SharedPreferences.getInstance();
    final rows = preferences.getStringList(_key) ?? const [];
    final paths = picked.map((f) => f.path).toSet();
    final kept = rows.where((row) {
      try {
        return !paths.contains((jsonDecode(row) as Map)['path']);
      } catch (_) {
        return false;
      }
    });
    await preferences.setStringList(
      _key,
      [
        for (final f in picked) jsonEncode({'path': f.path, 'name': f.name}),
        ...kept,
      ].take(limit).toList(),
    );
  }
}

/// A folder picked whole (Android's folder picker): its name and copies of its files.
class PickedFolder {
  const PickedFolder(this.name, this.files);
  final String name;
  final List<XFile> files;
}

const _folderChannel = MethodChannel('ilovelawyer/folder');

/// Opens the phone's folder picker and copies the folder's files (up to 200, subfolders
/// included) into the app's cache. Null when cancelled or where the phone can't (not Android).
/// Tests replace it.
Future<PickedFolder?> Function() pickFolder = () async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    final result = await _folderChannel.invokeMapMethod<String, Object?>(
      'pickFolder',
    );
    if (result == null) return null;
    final files = (result['files'] as List? ?? const [])
        .whereType<Map>()
        .map((f) => XFile(f['path'] as String, name: f['name'] as String?))
        .toList();
    return PickedFolder(result['name'] as String? ?? 'Folder', files);
  } on PlatformException {
    return null;
  }
};
