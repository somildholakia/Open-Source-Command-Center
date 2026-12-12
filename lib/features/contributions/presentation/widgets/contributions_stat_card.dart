import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';

/// Stat card for individual contribution metrics.
///
/// Displays a color-coded icon, mock numerical value, and label.
/// All values are presentation-only sample data for Phase 1.
/// Phase 2 will connect to real GitHub data.
class ContributionStatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color accentColor;
  final String subtext; // e.g. "vs last week"

  const ContributionStatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.accentColor,
    this.subtext = '',
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fill = accentColor.withValues(alpha: 0.1);
    final tintedSurface = Color.alphaBlend(fill, colorScheme.surface);
    Color inkOn(Color surface) =>
        AppColors.hasSufficientContrast(
          Color.alphaBlend(accentColor, surface),
          surface,
        )
        ? accentColor
        : colorScheme.onSurface;
    final valueInk = inkOn(colorScheme.surface);
    final tintedInk = inkOn(tintedSurface);
    final iconFill = accentColor.withValues(alpha: 0.15);
    final iconInk = inkOn(Color.alphaBlend(iconFill, colorScheme.surface));

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: subtext.isEmpty ? '$label: $value' : '$label: $value. $subtext',
      child: Container(
        padding: AppSpacing.cardPaddingCompactInsets,
        decoration: BoxDecoration(
          color: colorScheme.surface,
          borderRadius: AppSpacing.borderRadiusMd,
          border: Border.all(
            color: accentColor.withValues(alpha: 0.25),
            width: 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Container(
                  padding: EdgeInsets.all(AppSpacing.xxs),
                  decoration: BoxDecoration(
                    color: iconFill,
                    borderRadius: AppSpacing.borderRadiusXs,
                  ),
                  child: Icon(
                    icon,
                    color: iconInk,
                    size: AppSpacing.iconSizeSmall,
                  ),
                ),
                if (subtext.isNotEmpty) ...[
                  AppSpacing.hSpaceXs,
                  Flexible(
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppSpacing.xs,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: fill,
                        borderRadius: AppSpacing.borderRadiusXs,
                      ),
                      child: Text(
                        subtext,
                        style: AppTypography.captionSmall.copyWith(
                          color: tintedInk,
                          fontWeight: FontWeight.w600,
                          fontSize: 9,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            AppSpacing.vSpaceXxs,
            Text(
              value,
              style: AppTypography.monoLarge.copyWith(color: valueInk),
            ),
            AppSpacing.vSpaceXxs,
            Text(
              label,
              style: AppTypography.captionMedium.copyWith(
                color: colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
