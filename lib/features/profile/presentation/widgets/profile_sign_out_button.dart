import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/widgets/session_sign_out_button.dart';

/// Uses the Profile palette with the shared session sign-out control.
class ProfileSignOutButton extends StatelessWidget {
  const ProfileSignOutButton({super.key});

  @override
  Widget build(BuildContext context) {
    return const SessionSignOutButton(errorColor: AppColors.error);
  }
}
