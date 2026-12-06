import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import '../test/support/local_documents_journey.dart';

// The Android test transport routes the four dedicated loopback ports through the host alias.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final tenant in ['KR', 'UK', 'PH']) {
    testWidgets('$tenant: sign in, upload, read original bytes and unfile', (
      tester,
    ) async {
      await verifyLocalDocumentsJourney(tenant, androidEmulator: true);
    });
  }
}
