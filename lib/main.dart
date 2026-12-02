import 'package:flutter/material.dart';

import 'core/theme/app_typography.dart';
import 'services/firebase/firebase_service.dart';
import 'services/progression/progression_store.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppTypography.registerBundledLicenses();

  // Initialize Firebase (safely handles missing configuration/secrets in dev)
  await FirebaseService.instance.initialize();

  // Progression history (non-sensitive) is restored before the first frame so
  // achievements and completed quests are never briefly missing.
  final progressionStore = await loadProgressionStore();

  runApp(App(progressionStore: progressionStore));
}
