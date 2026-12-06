import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

Future<bool> viewOriginal(http.Client client, Uri uri, String name) async {
  final response = await client.send(http.Request('GET', uri));
  if (response.statusCode != 200) {
    await response.stream.drain<void>();
    return false;
  }
  final dir = await (await getTemporaryDirectory()).createTemp(
    'case-original-',
  );
  final safeName = name
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[\x00-\x1f<>:"|?*]'), '_');
  final file = File(
    '${dir.path}/${safeName.isEmpty || safeName == '.' || safeName == '..' ? 'document' : safeName}',
  );
  final sink = file.openWrite();
  try {
    await sink.addStream(response.stream);
  } finally {
    await sink.close();
  }
  // Never dispatch an external URL. Only hand the downloaded original to its local viewer.
  return (await OpenFilex.open(file.path)).type == ResultType.done;
}
