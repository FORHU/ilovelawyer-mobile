import 'package:integration_test/integration_test_driver.dart';

// Runs an integration test through flutter drive and saves what it reports, such as the graph's
// frame times, to build/integration_response_data.json.
Future<void> main() => integrationDriver();
