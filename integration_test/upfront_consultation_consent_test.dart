import 'package:integration_test/integration_test.dart';

import '../test/upfront_consultation_consent_test.dart' as scoped;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  scoped.main();
}
