import 'package:file_selector/file_selector.dart';

/// What a piece of proof is, from its name (and, for an email, where it came from).
enum ProofKind { photo, video, audio, email, document }

ProofKind proofKindOf(String name, {String? source}) {
  if (source == 'GMAIL') return ProofKind.email;
  final extension = name.contains('.')
      ? name.split('.').last.toLowerCase()
      : '';
  return switch (extension) {
    'jpg' ||
    'jpeg' ||
    'png' ||
    'webp' ||
    'heic' ||
    'heif' ||
    'gif' => ProofKind.photo,
    'mp4' || 'mov' || 'm4v' || '3gp' || 'webm' || 'mkv' => ProofKind.video,
    'mp3' ||
    'm4a' ||
    'wav' ||
    'aac' ||
    'ogg' ||
    'opus' ||
    'amr' ||
    'flac' => ProofKind.audio,
    'eml' || 'msg' => ProofKind.email,
    _ => ProofKind.document,
  };
}

/// A screenshot might be of an email: those cards offer "Find the original email".
bool looksLikeScreenshot(String name) =>
    proofKindOf(name) == ProofKind.photo &&
    RegExp(r'\.(png|jpe?g|heic|webp)$', caseSensitive: false).hasMatch(name);

/// A file staged from this phone, remembered by its draft id for this run of the app: its local
/// copy (the card's thumbnail and the viewer read it, since the API doesn't serve drafts back
/// outside KR) and the folder it came from, which the case gets once the draft is confirmed.
class StagedFile {
  const StagedFile(this.file, {this.folder});
  final XFile file;
  final String? folder;
}

class StagedProof {
  StagedProof._();
  static final instance = StagedProof._();

  final _files = <String, StagedFile>{};

  void remember(String draftId, XFile file, {String? folder}) =>
      _files[draftId] = StagedFile(file, folder: folder);

  StagedFile? of(String draftId) => _files[draftId];

  void forget(String draftId) => _files.remove(draftId);

  /// For tests.
  void clear() => _files.clear();
}
