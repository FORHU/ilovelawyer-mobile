import 'package:flutter/material.dart';
import 'app/client_app.dart';
import 'core/monitoring/error_reporting.dart';
export 'app/client_app.dart';
export 'features/landing/landing.dart' show Market;
export 'design_system/theme.dart' show fileName;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runWithErrorReporting(() => const ClientApp());
}
