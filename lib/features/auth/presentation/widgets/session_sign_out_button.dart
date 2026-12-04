import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/auth.dart';

/// A single sign-out action shared by Profile and Settings.
class SessionSignOutButton extends StatelessWidget {
  const SessionSignOutButton({super.key, this.errorColor});

  final Color? errorColor;

  @override
  Widget build(BuildContext context) {
    final signingOut = context.select(
      (AuthBloc bloc) => bloc.state is AuthSigningOut,
    );
    final colors = Theme.of(context).colorScheme;
    final error = errorColor ?? colors.error;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: signingOut
            ? null
            : () => context.read<AuthBloc>().add(const AuthSignOutRequested()),
        icon: const Icon(Icons.logout_rounded),
        label: Semantics(
          liveRegion: signingOut,
          child: Text(signingOut ? 'Signing out…' : 'Sign Out'),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: error,
          disabledForegroundColor: colors.onSurfaceVariant,
          side: BorderSide(color: signingOut ? colors.outline : error),
        ),
      ),
    );
  }
}
