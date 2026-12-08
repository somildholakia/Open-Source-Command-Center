import 'package:flutter/material.dart';

import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';

/// Compact status card for loading, empty, and error states.
///
/// One consistent surface for every non-happy-path message so screens do not
/// reinvent banners: icon + message + optional action button. Callers pass
/// user-facing copy (already resolved from typed failures via
/// `failureMessage`), never raw exception text.
class StatusMessageCard extends StatelessWidget {
  final IconData icon;
  final String message;
  final bool isError;

  /// Whether changing status text should be announced without moving focus.
  final bool announceMessage;
  final String? actionLabel;
  final VoidCallback? onAction;
  final FocusNode? actionFocusNode;

  const StatusMessageCard({
    super.key,
    required this.icon,
    required this.message,
    this.isError = false,
    this.announceMessage = false,
    this.actionLabel,
    this.onAction,
    this.actionFocusNode,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = isError ? colorScheme.error : colorScheme.onSurfaceVariant;

    return Container(
      width: double.infinity,
      padding: AppSpacing.cardPaddingInsets,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: AppSpacing.borderRadiusMd,
        border: Border.all(
          color: isError
              ? colorScheme.error.withValues(alpha: 0.4)
              : colorScheme.outline.withValues(alpha: 0.4),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final action = actionLabel == null
              ? null
              : TextButton(
                  focusNode: actionFocusNode,
                  onPressed: onAction,
                  child: Text(actionLabel!),
                );
          final stackAction =
              action != null &&
              (constraints.maxWidth < 350 ||
                  MediaQuery.textScalerOf(context).scale(14) >= 21);
          final messageText = Text(
            message,
            style: AppTypography.bodySmall.copyWith(color: color),
          );
          final content = Row(
            children: [
              Icon(icon, size: AppSpacing.iconSizeSmall, color: color),
              AppSpacing.hSpaceXs,
              Expanded(
                child: announceMessage
                    ? Semantics(
                        container: true,
                        liveRegion: true,
                        child: messageText,
                      )
                    : messageText,
              ),
              if (action != null && !stackAction) ...[
                AppSpacing.hSpaceXs,
                action,
              ],
            ],
          );
          if (!stackAction) return content;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [content, AppSpacing.vSpaceXs, action],
          );
        },
      ),
    );
  }
}
