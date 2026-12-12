import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/config/app_build_identity.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';

/// Allows the operator to record the exact stamped source from an offline APK.
class BuildIdentitySection extends StatefulWidget {
  const BuildIdentitySection({super.key, this.identity});

  final AppBuildIdentity? identity;

  @override
  State<BuildIdentitySection> createState() => _BuildIdentitySectionState();
}

class _BuildIdentitySectionState extends State<BuildIdentitySection> {
  String? _message;
  bool _copying = false;

  Future<void> _copy(String fingerprint) async {
    if (!mounted || _copying) return;
    setState(() {
      _copying = true;
      _message = 'Copying build fingerprint…';
    });
    var message = 'Build fingerprint copied.';
    try {
      await Clipboard.setData(ClipboardData(text: fingerprint));
    } on PlatformException {
      message = 'Could not copy. Select the source revision to copy it.';
    } on MissingPluginException {
      message = 'Could not copy. Select the source revision to copy it.';
    }
    if (!mounted) return;
    setState(() {
      _copying = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final build = widget.identity ?? AppBuildIdentity.current;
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
          // Keep keyboard focus while the pending write is announced.
          // _copy rejects repeated activation until the platform responds.
          onPressed: () => _copy(fingerprint),
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copy build fingerprint'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
        if (_message case final message?) ...[
          AppSpacing.vSpaceXxs,
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: AppTypography.bodySmall.copyWith(
                color: colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
