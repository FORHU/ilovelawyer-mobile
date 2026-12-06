import 'package:file_selector/file_selector.dart';

/// Guest input stays in memory until the client explicitly saves it.
class IntakeDraft {
  const IntakeDraft({this.story = '', this.files = const []});
  final String story;
  final List<XFile> files;
  IntakeDraft copyWith({String? story, List<XFile>? files}) => IntakeDraft(
    story: story ?? this.story,
    files: files == null ? this.files : List.unmodifiable(files),
  );
}
