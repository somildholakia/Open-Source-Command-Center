import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/domain.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../bloc/intelligence_bloc.dart';
import 'progress_quest_card.dart';

/// Renders the app's existing weekly quest results with the observations that
/// support them. Opening this panel does not load data or change progression.
class ProgressWeeklyQuestEvidence extends StatefulWidget {
  const ProgressWeeklyQuestEvidence({
    super.key,
    required this.progress,
    required this.quests,
  });

  final IntelligenceState progress;
  final List<QuestProgress> quests;

  @override
  State<ProgressWeeklyQuestEvidence> createState() =>
      _ProgressWeeklyQuestEvidenceState();
}

class _ProgressWeeklyQuestEvidenceState
    extends State<ProgressWeeklyQuestEvidence> {
  bool _openingFeed = false;

  static String? _sessionOf(AuthState auth) =>
      auth is AuthSessionState &&
          auth is! AuthSigningOut &&
          auth.user.uid != 'local-demo'
      ? auth.user.uid
      : null;

  Future<void> _openFeed(
    String session,
    ConnectedAccountActionScope expectedScope,
  ) async {
    if (!mounted ||
        _openingFeed ||
        _sessionOf(context.read<AuthBloc>().state) != session) {
      return;
    }
    final integration = context.read<IntegrationBloc>();
    if (integration.connectedActionScope != expectedScope ||
        !integration.state.hasActivitySnapshot) {
      return;
    }
    _openingFeed = true;
    try {
      // Account-wide loaded feed; leave user's saved Activity filters intact.
      await context.push<void>(AppRouter.activity);
    } finally {
      _openingFeed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final session = context.select((AuthBloc bloc) => _sessionOf(bloc.state));
    final source = context.select((IntegrationBloc bloc) {
      final state = bloc.state;
      final account = state.connection?.account;
      if (!state.isConnected ||
          state.isDisconnecting ||
          state.needsDisconnectRetry ||
          account == null ||
          account.username.isEmpty) {
        return null;
      }

      return (
        account: '${account.providerId}:${account.username}',
        scope: bloc.connectedActionScope,
        calendar: state.contributions != null,
        calendarSaved: state.isContributionSaved,
        feed: state.hasActivitySnapshot,
        feedSaved: state.isActivitySaved,
        feedEmpty: state.activities.isEmpty,
        busy: state.isBusy,
      );
    });
    if (session == null ||
        source == null ||
        progress.accountId != source.account) {
      return const SizedBox.shrink();
    }

    final evidence = progress.intelligence.weeklyQuestEvidence;
    final hasCalendarDates = evidence.reportedCalendarDays > 0;
    final hasFeedEvidence =
        source.feed && (source.feedEmpty || evidence.datedActivityEvents > 0);
    final date = MaterialLocalizations.of(context).formatCompactDate;
    final calendarStatus = switch ((source.calendar, source.calendarSaved)) {
      (true, true) => 'Saved contribution calendar',
      (true, false) => 'Loaded contribution calendar',
      (false, _) when source.busy => 'Checking for a contribution calendar…',
      _ => 'Contribution calendar unavailable',
    };
    final feedStatus = switch ((source.feed, source.feedSaved)) {
      (true, true) => 'Saved public activity',
      (true, false) => 'Loaded public activity',
      (false, _) when source.busy => 'Checking for public activity…',
      _ => 'Public activity unavailable',
    };

    String? noticeFor(QuestProgress quest) => switch (quest.id) {
      'weekly_contributions' when evidence.usesCalendarForContributions =>
        hasCalendarDates ? null : 'No calendar dates reported',
      'weekly_contributions' ||
      'weekly_pull_requests' ||
      'weekly_issues' => hasFeedEvidence ? null : 'No dated activity to count',
      'weekly_consistency' =>
        hasCalendarDates || hasFeedEvidence
            ? null
            : 'No observed days to count',
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            key: ValueKey(source.account),
            title: const Text('Weekly quest evidence'),
            subtitle: Text(
              'Local week: ${date(evidence.start)} – ${date(evidence.end)}',
            ),
            tilePadding: AppSpacing.cardPaddingInsets,
            childrenPadding: AppSpacing.cardPaddingInsets,
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              Text('Counts through ${date(evidence.through)}.'),
              AppSpacing.vSpaceSm,
              _EvidenceSourceStatus(
                title: calendarStatus,
                detail:
                    '${evidence.reportedCalendarDays} of ${evidence.elapsedDays} calendar days reported. '
                    'Missing dates are not zero contributions.',
              ),
              AppSpacing.vSpaceSm,
              _EvidenceSourceStatus(
                title: feedStatus,
                detail: !source.feed
                    ? null
                    : source.feedEmpty
                    ? 'This public activity snapshot is empty.'
                    : evidence.datedActivityEvents == 0
                    ? 'No dated events were found in this week’s loaded feed.'
                    : 'Dated events in this week’s loaded feed: ${evidence.datedActivityEvents}.',
              ),
              const Text('This feed does not include all GitHub activity.'),
              if (source.feed && source.scope != null)
                TextButton.icon(
                  onPressed: () => _openFeed(session, source.scope!),
                  icon: const Icon(Icons.history_rounded),
                  label: const Text('View loaded public activity'),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                ),
              AppSpacing.vSpaceSm,
              Text(
                evidence.usesCalendarForContributions
                    ? hasCalendarDates
                          ? 'Week Contributions uses the calendar, not the feed.'
                          : 'The calendar has entries, but no dates are reported for this week. '
                                'Week Contributions does not use the feed instead.'
                    : 'Week Contributions uses dated non-star activity when the calendar has no entries.',
              ),
              const Text(
                'Weekly Consistency counts distinct active dates from either source. '
                'Pull requests and closed issues use the public activity feed.',
              ),
              AppSpacing.vSpaceSm,
              const Text('Previously earned rewards stay completed.'),
            ],
          ),
        ),
        AppSpacing.vSpaceSm,
        for (final quest in widget.quests) ...[
          ProgressQuestCard(
            quest: quest,
            waitingForEvidence: noticeFor(quest),
            now: progress.computedAt,
          ),
          AppSpacing.vSpaceSm,
        ],
      ],
    );
  }
}

class _EvidenceSourceStatus extends StatelessWidget {
  const _EvidenceSourceStatus({required this.title, this.detail});

  final String title;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme;
    final detail = this.detail;
    return Semantics(
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: detail == null ? title : '$title. $detail',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: accent.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (detail != null) Text(detail),
        ],
      ),
    );
  }
}
