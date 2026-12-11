import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../../domain/domain.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../integrations/presentation/widgets/github_connect_callout.dart';
import '../../../integrations/presentation/widgets/github_sync_action.dart';
import '../bloc/intelligence_bloc.dart';
import '../utils/daily_quest_evidence.dart';
import '../utils/progress_share_text.dart';
import '../widgets/progress_achievement_card.dart';
import '../widgets/progress_consistency_card.dart';
import '../widgets/progress_level_card.dart';
import '../widgets/progress_milestones_card.dart';
import '../widgets/progress_quest_card.dart';
import '../widgets/progress_stat_row.dart';
import '../widgets/progress_weekly_quest_evidence.dart';
import '../widgets/progress_xp_breakdown_card.dart';

/// Progress screen — level, XP, streaks, achievements and quests.
///
/// XP, streaks and quests are derived from [IntelligenceState]. The weekly
/// consistency indicator independently uses observed calendar days. While nothing is
/// connected (or data failed before any arrived) it shows an explicit
/// connection/loading/error state instead of placeholder progression, so real
/// XP is never faked.
class ProgressPage extends StatelessWidget {
  const ProgressPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Progress', style: AppTypography.titleLarge),
        elevation: 0,
        actions: const [GitHubSyncAction(), _ProgressShareAction()],
      ),
      body: SafeArea(
        child: BlocBuilder<IntelligenceBloc, IntelligenceState>(
          builder: (context, state) {
            return ResponsiveContainer(
              child: SingleChildScrollView(
                padding: AppSpacing.screenPaddingHorizontal,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CartoonPageBanner(
                      eyebrow: 'Level up',
                      title: 'Progress is an adventure',
                      subtitle:
                          'Celebrate your streaks, quests and milestones.',
                      icon: Icons.emoji_events_rounded,
                      accent: Color(0xFFCC5A27),
                    ),
                    AppSpacing.vSpaceLg,
                    const ProgressConsistencyCard(),
                    ..._buildBody(context, state),
                    AppSpacing.vSpaceXl,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _buildBody(BuildContext context, IntelligenceState state) {
    if (!state.hasData) {
      return _buildUnavailable(state);
    }

    final intelligence = state.intelligence;
    final dailyQuests = intelligence.quests
        .where((quest) => quest.definition.period == QuestPeriod.daily)
        .toList(growable: false);
    final weeklyQuests = intelligence.quests
        .where((quest) => quest.definition.period == QuestPeriod.weekly)
        .toList(growable: false);
    final unlocked = intelligence.unlockedAchievementCount;
    final dailyEvidence = context.select((IntegrationBloc bloc) {
      final source = bloc.state;
      final account = source.connection?.account;
      if (!source.isConnected ||
          source.isDisconnecting ||
          source.needsDisconnectRetry ||
          account == null ||
          state.accountId != '${account.providerId}:${account.username}') {
        return (contribution: false, activity: false);
      }

      final calendar = source.contributions;
      final hasActivity = source.hasActivitySnapshot;
      return (
        contribution:
            dailyQuestCalendarReportsToday(calendar, state.computedAt) ||
            ((calendar?.dailyCounts.isEmpty ?? true) && hasActivity),
        activity: hasActivity,
      );
    });

    String? waitingFor(QuestProgress quest) {
      if (quest.id == 'daily_contribution') {
        return dailyEvidence.contribution
            ? null
            : 'Waiting for today’s contribution data.';
      }
      return dailyEvidence.activity
          ? null
          : 'Waiting for a public activity snapshot.';
    }

    return [
      AppSpacing.vSpaceMd,
      _ProgressSyncNotice(progress: state),
      ProgressLevelCard(level: intelligence.level),
      AppSpacing.vSpaceXl,

      Text('Your Progress', style: AppTypography.headingSmall),
      AppSpacing.vSpaceMd,
      ProgressStatRow(
        currentStreak: intelligence.hasStreakEvidence
            ? intelligence.streak.currentStreak
            : null,
        totalXp: intelligence.xp.totalXp,
        unlockedAchievements: unlocked,
        totalAchievements: intelligence.achievements.length,
      ),
      AppSpacing.vSpaceMd,
      ProgressXpBreakdownCard(xp: intelligence.xp),
      const ProgressMilestonesCard(),
      AppSpacing.vSpaceXl,

      _SectionHeader(
        title: 'Achievements',
        badge: '$unlocked / ${intelligence.achievements.length} UNLOCKED',
        badgeColor: AppColors.achievementAccent,
      ),
      AppSpacing.vSpaceMd,
      for (final status in intelligence.achievements) ...[
        ProgressAchievementCard(status: status),
        AppSpacing.vSpaceSm,
      ],
      AppSpacing.vSpaceMd,

      _SectionHeader(
        title: 'Daily Quests',
        badge: 'RESETS AT MIDNIGHT',
        badgeColor: AppColors.primaryAccent,
      ),
      AppSpacing.vSpaceMd,
      for (final quest in dailyQuests) ...[
        ProgressQuestCard(quest: quest, waitingForEvidence: waitingFor(quest)),
        AppSpacing.vSpaceSm,
      ],
      AppSpacing.vSpaceMd,

      _SectionHeader(
        title: 'Weekly Quests',
        badge: 'RESETS MONDAY',
        badgeColor: AppColors.secondaryAccent,
      ),
      AppSpacing.vSpaceMd,
      ProgressWeeklyQuestEvidence(progress: state, quests: weeklyQuests),
    ];
  }

  /// States where no real progression can be shown yet.
  List<Widget> _buildUnavailable(IntelligenceState state) {
    if (state.needsConnection) {
      return [
        AppSpacing.vSpaceMd,
        const GithubConnectCallout(
          title: 'CONNECT GITHUB',
          message:
              'XP, levels, streaks, achievements and quests are all derived '
              'from your real contribution data. Connect to start tracking.',
          icon: Icons.emoji_events_rounded,
        ),
        AppSpacing.vSpaceMd,
      ];
    }

    return [
      AppSpacing.vSpaceMd,
      _ProgressSyncNotice(progress: state, showInitialLoading: true),
    ];
  }
}

/// Announces provider status without hiding the existing progress cards.
class _ProgressSyncNotice extends StatelessWidget {
  const _ProgressSyncNotice({
    required this.progress,
    this.showInitialLoading = false,
  });

  final IntelligenceState progress;
  final bool showInitialLoading;

  void _retry(
    BuildContext context,
    ConnectedAccountActionScope? expectedScope,
    ProviderFailure? expectedFailure,
  ) {
    if (!context.mounted || expectedScope == null || expectedFailure == null) {
      return;
    }
    final integration = context.read<IntegrationBloc>();
    final current = integration.state;
    final intelligence = context.read<IntelligenceBloc>().state;
    if (integration.connectedActionScope != expectedScope ||
        current.isBusy ||
        intelligence.busy ||
        !identical(intelligence, progress) ||
        (current.failure ?? intelligence.failure) != expectedFailure) {
      return;
    }
    integration.add(const IntegrationDataRefreshRequested());
  }

  @override
  Widget build(BuildContext context) {
    final source = context.select(
      (IntegrationBloc integration) => (
        busy: integration.state.isBusy,
        saved: integration.state.isStale,
        failure: integration.state.failure,
        scope: integration.connectedActionScope,
      ),
    );
    final busy = source.busy || progress.busy;
    final saved = progress.hasData && (source.saved || progress.isStale);
    final failure = source.failure ?? progress.failure;
    if (!busy && !saved && failure == null && !showInitialLoading) {
      return const SizedBox.shrink();
    }

    final message = switch ((busy, saved, failure, progress.hasData)) {
      (true, true, _, true) =>
        'Checking GitHub for updates. Showing saved progress.',
      (true, false, _, true) =>
        'Checking GitHub for updates. Your progress stays visible.',
      (true, _, _, false) => 'Checking GitHub for updates…',
      (false, true, final error?, _) =>
        '${failureMessage(error)} Showing saved progress.',
      (false, _, final error?, _) => failureMessage(error),
      (false, true, null, _) =>
        'Showing saved progress from your last available GitHub data.',
      _ => 'No XP-earning work appears in the available data yet.',
    };
    final canRetry = !busy && failure != null && source.scope != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Semantics(
        liveRegion: true,
        child: StatusMessageCard(
          icon: busy
              ? Icons.hourglass_top_rounded
              : saved
              ? Icons.cloud_off_rounded
              : failure != null
              ? Icons.error_outline_rounded
              : Icons.insights_outlined,
          message: message,
          isError: !busy && failure != null,
          actionLabel: canRetry ? 'Retry' : null,
          onAction: canRetry
              ? () => _retry(context, source.scope, failure)
              : null,
        ),
      ),
    );
  }
}

/// Copy is local and uses the state at tap time, not the state that last
/// enabled the toolbar. Share only if the displayed snapshot still belongs
/// to the account whose connection is active.
class _ProgressShareAction extends StatefulWidget {
  const _ProgressShareAction();

  @override
  State<_ProgressShareAction> createState() => _ProgressShareActionState();
}

class _ProgressShareActionState extends State<_ProgressShareAction> {
  bool _copyInFlight = false;

  static String? _activeAccount(IntegrationState state) {
    if (!state.isConnected ||
        state.isDisconnecting ||
        state.needsDisconnectRetry) {
      return null;
    }
    final account = state.connection?.account;
    if (account == null || account.username.isEmpty) return null;
    return '${account.providerId}:${account.username}';
  }

  static bool _canUseClipboard(AuthState state) =>
      state is AuthAuthenticated && state.user.uid != 'local-demo';

  @override
  Widget build(BuildContext context) {
    final authenticated = context.select(
      (AuthBloc auth) => _canUseClipboard(auth.state),
    );
    final account = context.select(
      (IntegrationBloc integration) => _activeAccount(integration.state),
    );
    final canCopy = context.select(
      (IntelligenceBloc progress) =>
          account != null &&
          progress.state.accountId == account &&
          progress.state.hasData,
    );
    final pending = authenticated && canCopy && _copyInFlight;
    return MergeSemantics(
      child: Semantics(
        liveRegion: pending,
        value: pending ? 'Copying progress summary…' : null,
        child: IconButton(
          tooltip: 'Copy progress summary',
          icon: const Icon(Icons.ios_share_rounded),
          onPressed: authenticated && canCopy
              ? () => _copyCurrentSummary(context)
              : null,
        ),
      ),
    );
  }

  Future<void> _copyCurrentSummary(BuildContext context) async {
    if (!context.mounted || _copyInFlight) return;
    final user = context.read<AuthBloc>().state;
    if (!_canUseClipboard(user)) return;
    final bloc = context.read<IntegrationBloc>();
    final scope = bloc.connectedActionScope;
    final integration = bloc.state;
    final progress = context.read<IntelligenceBloc>().state;
    final account = _activeAccount(integration);
    if (account == null || progress.accountId != account || !progress.hasData) {
      return;
    }

    final text = buildProgressShareText(
      progress.intelligence,
      refreshIncomplete:
          integration.isStale ||
          integration.isBusy ||
          progress.isStale ||
          progress.busy,
      lastCompleteSync: progress.lastSyncedAt,
    );
    var copied = false;
    // Keep the toolbar control focused while one platform write is pending;
    // repeated keyboard or touch activations cannot launch another write.
    setState(() => _copyInFlight = true);
    try {
      await Clipboard.setData(ClipboardData(text: text));
      copied = true;
    } on PlatformException {
      // An unavailable clipboard can be retried without rebuilding Progress.
    } on MissingPluginException {
      // The platform may not provide a clipboard.
    } finally {
      if (mounted) setState(() => _copyInFlight = false);
    }
    if (!context.mounted ||
        context.read<AuthBloc>().state != user ||
        bloc.connectedActionScope != scope) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          copied
              ? 'Progress summary copied to clipboard.'
              : 'Could not copy the progress summary. Try again.',
        ),
      ),
    );
  }
}

/// Section title with a compact status badge.
class _SectionHeader extends StatelessWidget {
  final String title;
  final String badge;
  final Color badgeColor;

  const _SectionHeader({
    required this.title,
    required this.badge,
    required this.badgeColor,
  });

  @override
  Widget build(BuildContext context) {
    return ResponsiveSummaryLine(
      children: [
        Semantics(
          header: true,
          child: Text(title, style: AppTypography.headingSmall),
        ),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xxs,
          ),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.12),
            borderRadius: AppSpacing.borderRadiusFull,
            border: Border.all(color: badgeColor.withValues(alpha: 0.3)),
          ),
          child: Text(
            badge,
            style: AppTypography.captionSmall.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
              fontWeight: FontWeight.w700,
              fontSize: 9,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ],
    );
  }
}
