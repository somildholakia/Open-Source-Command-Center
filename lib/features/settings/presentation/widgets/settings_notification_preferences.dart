import 'package:flutter/material.dart';

import '../../../../core/preferences/achievement_notice_preference.dart';
import '../../../../core/theme/app_spacing.dart';

/// Local in-app feedback. GitHub alerts and push remain unimplemented.
class SettingsNotificationPreferences extends StatelessWidget {
  const SettingsNotificationPreferences({super.key});

  @override
  Widget build(BuildContext context) {
    final preferences = AchievementNoticePreferenceScope.maybeOf(context);
    final ready = preferences?.ready ?? false;
    final saving = preferences?.saving ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('in-app-achievement-notices'),
          title: const Text('Achievement unlocked'),
          subtitle: const Text('Show new badges while this app is open.'),
          contentPadding: EdgeInsets.zero,
          value: preferences?.enabled ?? false,
          onChanged: ready && !saving ? preferences!.setEnabled : null,
        ),
        if (saving) const Text('Saving preference…'),
        if (preferences?.failed == true)
          Semantics(
            liveRegion: true,
            child: Text(
              'Could not confirm this preference. Change the switch to retry.',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        AppSpacing.vSpaceSm,
        const Text('GitHub alerts and push notifications aren’t available.'),
      ],
    );
  }
}
