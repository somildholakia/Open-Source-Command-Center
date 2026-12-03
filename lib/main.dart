import 'package:flutter/material.dart';

import 'core/theme/app_typography.dart';
import 'services/firebase/firebase_service.dart';
import 'services/progression/progression_store.dart';
import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AppTypography.registerBundledLicenses();

  // Local preferences and Firebase initialization are independent. Start
  // both without waiting on one before beginning the other, but keep the app
  // gated until persisted auth and progression can be read safely.
  final progressionStoreFuture = loadProgressionStore();
  await FirebaseService.instance.initialize();
  final progressionStore = await progressionStoreFuture;

  runApp(App(progressionStore: progressionStore));
}
