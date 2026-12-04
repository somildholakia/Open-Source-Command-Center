import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/cartoon_welcome_banner.dart';
import '../../../../core/widgets/sample_data_banner.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/widgets/cached_data_notice.dart';
import '../../../integrations/presentation/widgets/github_sync_action.dart';
import '../widgets/repository_workload_section.dart';
import '../widgets/dashboard_header.dart';
import '../widgets/dashboard_activity_summary.dart';
import '../widgets/dashboard_today_summary.dart';
import '../widgets/dashboard_repositories_section.dart';
import '../widgets/github_connect_hero_card.dart';
import '../widgets/stats_overview_grid.dart';
import '../widgets/streak_and_quest_cards.dart';

/// Home/Dashboard screen — Developer Command Center.
///
/// Phase 1: Presentation-first dashboard establishing the core visual identity,
/// dark navy foundation, gamified command center accents, and responsive layout.
///
/// Phase 2: connection hero, telemetry snapshot, and repositories consume
/// normalized GitHub data through [IntegrationBloc] (real data when connected;
/// clearly-labeled placeholders otherwise). Streak/quest cards remain
/// presentation-only until the gamification phase.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Home', style: AppTypography.titleLarge),
        elevation: 0,
        actions: const [GitHubSyncAction()],
      ),
      body: SafeArea(
        child: ResponsiveContainer(
          child: CustomScrollView(
            key: const ValueKey('dashboard-viewport'),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CartoonWelcomeBanner(),
                    BlocBuilder<AuthBloc, AuthState>(
                      builder: (context, state) {
                        if (state is AuthAuthenticated &&
                            state.user.uid == 'local-demo') {
                          return const SampleDataBanner(
                            message: 'Local preview only. No real GitHub or Firebase account is used.',
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                    AppSpacing.vSpaceLg,
                    const CachedDataNotice(),

                    // Developer Greeting & Command Center Status Header
                    const DashboardHeader(),
                    AppSpacing.vSpaceLg,

                    // GitHub Connect Hero CTA Card
                    const GithubConnectHeroCard(),
                    AppSpacing.vSpaceLg,

                    // Streak and Daily Quest Spotlight Cards
                    const StreakAndQuestCards(),
                    AppSpacing.vSpaceLg,

                    // Telemetry & Contribution Overview Metrics
                    const StatsOverviewGrid(),
                    AppSpacing.vSpaceLg,

                    const DashboardTodaySummary(),

                    // Recent provider activity, kept compact for the dashboard.
                    const DashboardActivitySummary(),
                    AppSpacing.vSpaceLg,
                  ],
                ),
              ),

              // Repository rows share the Home viewport rather than building
              // an eager column inside a nested (or shrink-wrapped) scroll.
              const DashboardRepositoriesSection(),

              // Loaded-repository issue and pull-request counts.
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppSpacing.vSpaceLg,
                    const RepositoryWorkloadSection(),
                    AppSpacing.vSpaceXl,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
