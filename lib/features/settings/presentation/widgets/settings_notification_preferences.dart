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
    final failed = preferences?.failed ?? false;
    final status = saving
        ? 'Saving preference…'
        : failed
        ? 'Could not confirm this preference. Change the switch to retry.'
        : !ready
        ? 'Checking this device’s preference…'
        : preferences!.enabled
        ? 'Achievement notices enabled on this device.'
        : 'Achievement notices disabled on this device.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile.adaptive(
          key: const ValueKey('in-app-achievement-notices'),
          title: const Text('Achievement unlocked'),
          subtitle: const Text('Show new badges while this app is open.'),
          contentPadding: EdgeInsets.zero,
          value: preferences?.enabled ?? false,
          // Do not disable the focused control mid-save. The preference
          // rejects repeated changes until the outstanding write finishes.
          onChanged: ready ? preferences!.setEnabled : null,
        ),
        if (preferences != null)
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              status,
              style: failed
                  ? TextStyle(color: Theme.of(context).colorScheme.error)
                  : null,
            ),
          ),
        AppSpacing.vSpaceSm,
        const Text('GitHub alerts and push notifications aren’t available.'),
      ],
    );
  }
}
