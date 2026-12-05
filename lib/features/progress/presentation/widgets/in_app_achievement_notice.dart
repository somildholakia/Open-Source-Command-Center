import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// Non-modal, foreground-only achievement feedback. There is no system
/// notification permission, delivery queue, or background work.
class InAppAchievementNotice extends StatelessWidget {
  const InAppAchievementNotice({
    super.key,
    required this.titles,
    required this.onDismiss,
    required this.onOpenProgress,
  });

  final List<String> titles;
  final VoidCallback onDismiss;
  final VoidCallback onOpenProgress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Material(
              key: const ValueKey('in-app-achievement-notice'),
              color: colors.surface,
              elevation: 6,
              borderRadius: AppSpacing.borderRadiusMd,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      child: Icon(
                        Icons.emoji_events_outlined,
                        color: colors.primary,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Semantics(
                            liveRegion: true,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.xs,
                              ),
                              child: Text(
                                titles.length == 1
                                    ? 'Achievement unlocked: ${titles.single}'
                                    : '${titles.length} achievements unlocked.',
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                          ),
                          TextButton(
                            key: const ValueKey('open-achievement-progress'),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.xs,
                              ),
                            ),
                            onPressed: onOpenProgress,
                            child: const Text('Open Progress'),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('dismiss-achievement-notice'),
                      onPressed: onDismiss,
                      icon: const Icon(
                        Icons.close_rounded,
                        semanticLabel: 'Dismiss achievement notice',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
