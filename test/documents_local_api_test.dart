import 'package:flutter_test/flutter_test.dart';
import 'support/local_documents_journey.dart';

// No service is contacted in a regular flutter test run.
void main() {
  for (final tenant in ['KR', 'UK', 'PH']) {
    test(
      'local native HTTP end-to-end: $tenant case, folder, bytes, original and unfiling',
      () => verifyLocalDocumentsJourney(tenant),
      skip: !const bool.fromEnvironment('MOBILE_LOCAL_DOCUMENTS_E2E'),
    );
  }
}
