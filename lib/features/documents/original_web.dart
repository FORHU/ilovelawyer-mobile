import 'package:file_selector/file_selector.dart';
import 'package:http/http.dart' as http;

Future<bool> viewOriginal(http.Client client, Uri uri, String name) async {
  final response = await client.get(uri);
  if (response.statusCode != 200) return false;
  await XFile.fromData(
    response.bodyBytes,
    name: name,
    mimeType: response.headers['content-type'] ?? 'application/octet-stream',
  ).saveTo(name);
  return true;
}
