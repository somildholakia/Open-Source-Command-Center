import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/app_build_identity.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';

/// Allows the operator to record the exact stamped source from an offline APK.
class BuildIdentitySection extends StatelessWidget {
  const BuildIdentitySection({super.key, this.identity});

  final AppBuildIdentity? identity;

  Future<void> _copy(BuildContext context, String fingerprint) async {
    var message = 'Build fingerprint copied.';
    try {
      await Clipboard.setData(ClipboardData(text: fingerprint));
    } on PlatformException {
      message = 'Could not copy. Select the source revision to copy it.';
    } on MissingPluginException {
      message = 'Could not copy. Select the source revision to copy it.';
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final build = identity ?? AppBuildIdentity.current;
    final fingerprint = build.fingerprint;
    if (fingerprint == null) {
      return Text(
        'This build has no source stamp. Use a stamped APK to record QA evidence.',
        style: AppTypography.bodySmall.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Version · ${build.version}', style: AppTypography.labelMedium),
        AppSpacing.vSpaceXs,
        Text('Source revision', style: AppTypography.labelMedium),
        AppSpacing.vSpaceXxs,
        SelectableText(
          build.sourceRevision,
          style: AppTypography.monoSmall.copyWith(color: colorScheme.onSurface),
        ),
        AppSpacing.vSpaceXs,
        OutlinedButton.icon(
          onPressed: () => _copy(context, fingerprint),
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copy build fingerprint'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
      ],
    );
  }
}
