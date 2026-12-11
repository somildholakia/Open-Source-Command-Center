import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/core/theme/theme_preference.dart';
import 'package:opensource_command_center/features/settings/presentation/pages/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SystemThemeStep {
  light('initial-light', Brightness.light),
  dark('switch-dark', Brightness.dark),
  lightAfterRelaunch('return-light', Brightness.light);

  const SystemThemeStep(this.marker, this.brightness);
  final String marker;
  final Brightness brightness;
}

/// Real routed appearance journey, independent of how the test controls
/// the platform setting. Recreates App, not the entire Android process.
Future<void> exerciseSystemTheme(
  WidgetTester tester, {
  required Future<void> Function() launch,
  VoidCallback? rejectNextSave,
  required Future<void> Function(SystemThemeStep) setPlatformTheme,
}) async {
  final settingsPage = find.byType(SettingsPage);
  final picker = find.byType(PopupMenuButton<ThemeMode>);

  Future<void> tapVisible(Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  void expectPickerAccessibility() {
    final mode = tester
        .widget<PopupMenuButton<ThemeMode>>(picker)
        .initialValue!;
    final label = switch (mode) {
      ThemeMode.dark => 'Dark',
      ThemeMode.light => 'Light',
      ThemeMode.system => 'System',
    };
    final semantics = tester.ensureSemantics();
    try {
      final control = find.bySemanticsLabel('Change theme, current: $label');
      expect(control, findsOneWidget);
      final node = tester.getSemantics(control);
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.focus), isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(tester.getSize(picker).height, greaterThanOrEqualTo(48.0));
    } finally {
      semantics.dispose();
    }
  }

  Future<void> startFromLogin() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await launch();
    await tester.pumpAndSettle();
    await tapVisible(find.text('Preview app (local demo)'));
    await tapVisible(find.byKey(const ValueKey('navigation-/profile')));
    await tapVisible(find.text('Settings'));
    expect(settingsPage, findsOneWidget);
    expect(picker, findsOneWidget);
    expectPickerAccessibility();
  }

  Future<void> chooseTheme(ThemeMode mode, String label) async {
    await tapVisible(picker);
    await tapVisible(find.widgetWithText(PopupMenuItem<ThemeMode>, label));
    expect(
      tester.widget<PopupMenuButton<ThemeMode>>(picker).initialValue,
      mode,
    );
    expect(ThemePreference.notifier.value, mode);
    expectPickerAccessibility();
  }

  void expectAppearance(Brightness platform, Brightness app) {
    final context = tester.element(settingsPage);
    expect(MediaQuery.platformBrightnessOf(context), platform);
    expect(Theme.of(context).brightness, app);
  }

  Future<void> expectSavedMode(ThemeMode mode) async {
    // Reload preferences through the storage plugin, not just its in-memory
    // cache or the app's notifier.
    await (await SharedPreferences.getInstance()).reload();
    expect(await ThemePreference.getThemeMode(), mode);
  }

  await startFromLogin();
  await chooseTheme(ThemeMode.dark, 'Dark');
  await setPlatformTheme(SystemThemeStep.light);
  expectAppearance(Brightness.light, Brightness.dark);

  if (rejectNextSave != null) {
    rejectNextSave();
    await tapVisible(picker);
    await tapVisible(find.widgetWithText(PopupMenuItem<ThemeMode>, 'Light'));
    expect(ThemePreference.notifier.value, ThemeMode.dark);
    expect(await ThemePreference.getThemeMode(), ThemeMode.dark);
    expectAppearance(Brightness.light, Brightness.dark);
    final failure = find.text(
      'Could not save the theme. Choose a theme to retry.',
    );
    await tester.ensureVisible(failure);
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      expect(tester.getSemantics(failure).flagsCollection.isLiveRegion, isTrue);
    } finally {
      semantics.dispose();
    }
    await chooseTheme(ThemeMode.light, 'Light');
    expect(failure, findsNothing);
    expectAppearance(Brightness.light, Brightness.light);
    await expectSavedMode(ThemeMode.light);
  }

  await chooseTheme(ThemeMode.system, 'System');
  expectAppearance(Brightness.light, Brightness.light);
  await expectSavedMode(ThemeMode.system);
  await setPlatformTheme(SystemThemeStep.dark);
  expectAppearance(Brightness.dark, Brightness.dark);
  expect(
    tester.widget<PopupMenuButton<ThemeMode>>(picker).initialValue,
    ThemeMode.system,
  );

  // Throw away the old App and intentionally overwrite the memory-only
  // notifier. A fresh launch has to reload the saved System preference.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  ThemePreference.notifier.value = ThemeMode.light;
  await startFromLogin();
  expect(ThemePreference.notifier.value, ThemeMode.system);
  expect(
    tester.widget<PopupMenuButton<ThemeMode>>(picker).initialValue,
    ThemeMode.system,
  );
  await expectSavedMode(ThemeMode.system);
  expectAppearance(Brightness.dark, Brightness.dark);

  await setPlatformTheme(SystemThemeStep.lightAfterRelaunch);
  expectAppearance(Brightness.light, Brightness.light);
  await expectSavedMode(ThemeMode.system);

  // Restore the explicit Dark app preference used by the subsequent
  // stored-account smoke. The disposable emulator is left in OS Light.
  await chooseTheme(ThemeMode.dark, 'Dark');
  expectAppearance(Brightness.light, Brightness.dark);
  await expectSavedMode(ThemeMode.dark);
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}
