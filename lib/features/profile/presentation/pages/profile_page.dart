import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/widgets/github_connection_card.dart';
import '../widgets/profile_repositories_card.dart';
import '../widgets/profile_achievements_card.dart';
import '../widgets/profile_contribution_summary_card.dart';
import '../widgets/profile_empty_state.dart';
import '../widgets/profile_github_sources.dart';
import '../widgets/profile_header.dart';
import '../widgets/profile_loading_state.dart';
import '../widgets/profile_public_link_action.dart';
import '../widgets/profile_section_card.dart';
import '../widgets/profile_sign_out_button.dart';
import '../widgets/profile_stats_row.dart';

/// Profile screen for the current app session, GitHub connection and
/// locally derived developer progression.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Profile', style: AppTypography.titleLarge),
        elevation: 0,
      ),
      body: SafeArea(
        child: BlocBuilder<AuthBloc, AuthState>(
          builder: (context, state) {
            if (state is AuthLoading) {
              return const ProfileLoadingState();
            }

            if (state is AuthSessionState) {
              final user = state.user;
              return ResponsiveContainer(
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      AppSpacing.vSpaceMd,
                      const CartoonPageBanner(
                        eyebrow: 'Your developer story',
                        title: 'This is your space',
                        subtitle:
                            'Your identity, connections and achievements.',
                        icon: Icons.face_retouching_natural_rounded,
                        accent: Color(0xFF008F86),
                      ),
                      AppSpacing.vSpaceMd,
                      ProfileHeader(
                        photoUrl: user.photoUrl,
                        displayName: user.displayNameOrDefault,
                        email: user.email ?? 'No email',
                        createdAt: user.createdAt,
                      ),
                      AppSpacing.vSpaceMd,
                      const ProfileStatsRow(),
                      AppSpacing.vSpaceXl,
                      // Phase 2: real GitHub connection state (connect /
                      // connecting / connected / expired / error).
                      const GithubConnectionCard(),
                      const ProfileGithubSources(),
                      const ProfilePublicLinkAction(),
                      AppSpacing.vSpaceMd,
                      const ProfileContributionSummaryCard(),
                      const ProfileRepositoriesCard(),
                      const ProfileAchievementsCard(),
                      AppSpacing.vSpaceMd,
                      ProfileSectionCard(
                        icon: Icons.settings_rounded,
                        title: 'Settings',
                        subtitle: 'Preferences and configuration',
                        onTap: () => context.push('/settings'),
                      ),
                      AppSpacing.vSpaceMd,
                      const ProfileSectionCard(
                        icon: Icons.info_outline_rounded,
                        title: 'About',
                        subtitle: 'Version 1.0.0',
                      ),
                      AppSpacing.vSpaceXl,
                      const ProfileSignOutButton(),
                      AppSpacing.vSpaceMd,
                    ],
                  ),
                ),
              );
            }

            // AuthUnauthenticated or any other state.
            return const ProfileEmptyState();
          },
        ),
      ),
    );
  }
}
