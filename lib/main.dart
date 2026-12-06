import 'package:flutter/material.dart';
import 'app/client_app.dart';
export 'app/client_app.dart';
export 'features/landing/landing.dart' show Market;
export 'design_system/theme.dart' show fileName;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ClientApp());
}
