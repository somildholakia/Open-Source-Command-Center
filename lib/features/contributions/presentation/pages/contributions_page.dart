import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../../core/widgets/sample_data_banner.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../../domain/domain.dart';
import '../../../../domain/intelligence/contribution_peak_day.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../integrations/presentation/widgets/github_authorization_prompt_card.dart';
import '../../../integrations/presentation/widgets/github_connect_callout.dart';
import '../../../progress/presentation/bloc/intelligence_bloc.dart';
import '../widgets/contribution_day_inspector.dart';
import '../widgets/contribution_trend_card.dart';
import '../widgets/contributions_calendar.dart';
import '../widgets/contributions_header.dart';
import '../widgets/contributions_overview.dart';
import '../widgets/contribution_peak_day_card.dart';

typedef _ContributionWeek = ({int value, int reported, int elapsed});

/// Contributions screen — overview of developer contribution analytics.
///
/// Phase 2: contribution data comes from the connected provider's
/// [ContributionSummary] through [IntegrationBloc]:
/// - connected: live stats + heatmap derived from real contribution days
/// - connecting: device-flow authorization prompt
/// - disconnected / expired / error: connect callout + clearly-labeled sample
///   preview (never presented as real data)
/// - connected with an empty calendar: explicit empty state
class ContributionsPage extends StatefulWidget {
  const ContributionsPage({super.key});

  @override
  State<ContributionsPage> createState() => _ContributionsPageState();
}

class _ContributionsPageState extends State<ContributionsPage> {
  // Only the display range is a device preference. The selected history
  // page and calendar snapshots still belong to the current route/account.
  static const _periodKey = 'contribution_display_period_v1';
  ContributionPeriod _period = ContributionPeriod.lastYear;
  bool _periodChosenHere = false;
  int _historyPage = 0;
  final _earlierWeeksFocus = FocusNode(debugLabel: 'Earlier weeks');
  final _laterWeeksFocus = FocusNode(debugLabel: 'Later weeks');
  final _oldestWeeksFocus = FocusNode(debugLabel: 'Oldest weeks');
  final _latestWeeksFocus = FocusNode(debugLabel: 'Latest weeks');
  final _peakCell = GlobalKey(debugLabel: 'contribution-peak-cell');
  final _inspectedCell = GlobalKey(debugLabel: 'contribution-inspected-cell');
  DateTime? _inspectedDay;
  bool _pickerOpen = false;
  (String?, String?)? _calendarOwner;
  ContributionSummary? _calendarSummary;
  final _periods = <ContributionPeriod, _PeriodCalendar>{};

  static (String?, String?) _owner(IntegrationState state) {
    final account = state.connection?.account;
    return (account?.providerId, account?.username);
  }

  static ProviderFailure? _visibleFailure(IntegrationState state) =>
      state.contributions == null || state.isContributionSaved
      ? state.contributionFailure
      : null;

  static bool _calendarInputsChanged(
    IntegrationState previous,
    IntegrationState current,
  ) =>
      previous.phase != current.phase ||
      _owner(previous) != _owner(current) ||
      !identical(previous.contributions, current.contributions) ||
      previous.isContributionSaved != current.isContributionSaved ||
      previous.isDisconnecting != current.isDisconnecting ||
      previous.needsDisconnectRetry != current.needsDisconnectRetry ||
      ((current.isContributionSaved || current.contributions == null) &&
          previous.isBusy != current.isBusy) ||
      _visibleFailure(previous) != _visibleFailure(current);

  void _updateCalendarSource(IntegrationState state) {
    final owner = _mayInspectCalendar(state) ? _owner(state) : null;
    final summary = owner == null ? null : state.contributions;
    if (_calendarOwner != owner) {
      _inspectedDay = null;
      _historyPage = 0;
    }
    if (_calendarOwner != owner || !identical(_calendarSummary, summary)) {
      _periods.clear();
      _calendarOwner = owner;
      _calendarSummary = summary;
    }
  }

  _PeriodCalendar _periodCalendar(ContributionSummary summary) {
    // Recheck the civil-date boundary: summaries without a past fetch time
    // can move into a new day even when the snapshot itself is unchanged.
    final window = ContributionWindow.forSummary(summary, _period);
    final cached = _periods[_period];
    if (cached != null &&
        cached.window.start == window.start &&
        cached.window.end == window.end) {
      return cached;
    }
    return _periods[_period] = _PeriodCalendar(
      window: window,
      summary: summary,
      isYear: _period == ContributionPeriod.lastYear,
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_restorePeriod());
  }

  @override
  void dispose() {
    _earlierWeeksFocus.dispose();
    _laterWeeksFocus.dispose();
    _oldestWeeksFocus.dispose();
    _latestWeeksFocus.dispose();
    super.dispose();
  }

  Future<void> _restorePeriod() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.get(_periodKey);
      final restored = ContributionPeriod.values.firstWhere(
        (period) => period.name == saved,
        orElse: () => ContributionPeriod.lastYear,
      );
      // A late preferences read must not override an on-screen choice.
      if (!mounted || _periodChosenHere || restored == _period) return;
      setState(() {
        _period = restored;
        _inspectedDay = null;
        _historyPage = 0;
      });
    } catch (_) {
      // The default view remains usable even if preferences are unavailable.
    }
  }

  Future<void> _savePeriod(ContributionPeriod period) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (_period != period) return;
      await preferences.setString(_periodKey, period.name);
    } catch (_) {
      // The view still changes immediately on this visit.
    }
  }

  void _changePeriod(ContributionPeriod period) {
    _periodChosenHere = true;
    setState(() {
      _period = period;
      _inspectedDay = null;
      _historyPage = 0;
    });
    unawaited(_savePeriod(period));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Contributions', style: AppTypography.titleLarge),
        elevation: 0,
      ),
      body: SafeArea(
        child: BlocBuilder<IntegrationBloc, IntegrationState>(
          buildWhen: _calendarInputsChanged,
          builder: (context, state) {
            _updateCalendarSource(state);
            final savedStatus = _savedCalendarStatus(context, state);
            return ResponsiveContainer(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CartoonPageBanner(
                      eyebrow: 'Your impact',
                      title: 'Look how far you have grown',
                      subtitle: 'A colorful map of the work you have shipped.',
                      icon: Icons.local_florist_rounded,
                      accent: Color(0xFF7C4DFF),
                    ),
                    AppSpacing.vSpaceLg,
                    ContributionsHeader(
                      isSample: !state.isConnected,
                      isSaved: state.isContributionSaved,
                      hasCalendar:
                          state.contributions?.dailyCounts.isNotEmpty ?? false,
                      period: _period,
                      onPeriodChanged: _changePeriod,
                    ),
                    AppSpacing.vSpaceLg,
                    if (savedStatus != null) ...[
                      savedStatus,
                      AppSpacing.vSpaceMd,
                    ],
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

  void _refreshCalendar(
    ConnectedAccountActionScope expected,
    ContributionSummary? expectedSummary,
  ) {
    if (!mounted) return;
    final bloc = context.read<IntegrationBloc>();
    final current = bloc.state;
    if (bloc.connectedActionScope != expected ||
        current.isBusy ||
        !identical(current.contributions, expectedSummary) ||
        (expectedSummary == null
            ? _visibleFailure(current) == null
            : !current.isContributionSaved)) {
      return;
    }
    bloc.add(const IntegrationDataRefreshRequested());
  }

  Widget? _savedCalendarStatus(BuildContext context, IntegrationState state) {
    if (!state.isConnected ||
        state.isDisconnecting ||
        !state.isContributionSaved ||
        state.contributions == null) {
      return null;
    }
    final busy = state.isBusy;
    final expected = context.read<IntegrationBloc>().connectedActionScope;
    final failure = _visibleFailure(state);
    final message = switch ((busy, failure)) {
      (true, _) => 'Checking GitHub for updates. Showing saved calendar.',
      (false, final error?) =>
        '${failureMessage(error)} Showing saved data where available.',
      _ => 'Showing saved data. Refresh to check for updates.',
    };
    return Semantics(
      liveRegion: true,
      child: StatusMessageCard(
        icon: busy ? Icons.hourglass_top_rounded : Icons.cloud_off_rounded,
        message: message,
        isError: !busy && failure != null,
        actionLabel: busy || expected == null
            ? null
            : failure == null
            ? 'Refresh calendar'
            : 'Retry calendar refresh',
        onAction: busy || expected == null
            ? null
            : () => _refreshCalendar(expected, state.contributions),
      ),
    );
  }

  bool _mayInspectCalendar(IntegrationState state) {
    final account = state.connection?.account;
    return state.isConnected &&
        !state.isDisconnecting &&
        !state.needsDisconnectRetry &&
        account != null &&
        account.username.isNotEmpty;
  }

  bool _calendarStillCurrent(
    ContributionSummary summary,
    ContributionPeriod period,
    (String?, String?) owner,
  ) {
    if (!mounted) return false;
    final state = context.read<IntegrationBloc>().state;
    return _mayInspectCalendar(state) &&
        _owner(state) == owner &&
        identical(state.contributions, summary) &&
        _period == period;
  }

  Future<void> _chooseInspectionDay({
    required ContributionSummary summary,
    required ContributionPeriod period,
    required _PeriodCalendar calendar,
    required (String?, String?) owner,
  }) async {
    if (_pickerOpen || !_calendarStillCurrent(summary, period, owner)) return;
    final window = calendar.window;
    final selected = _inspectedDay;
    _pickerOpen = true;
    try {
      final date = await showDatePicker(
        context: context,
        helpText: 'Choose a contribution date',
        firstDate: window.start,
        lastDate: window.end,
        initialDate: selected != null && calendar.pageForDay(selected) != null
            ? selected
            : window.end,
      );
      // The dialog contains dates but no provider counts. Never apply a
      // result opened against another account, snapshot, or period.
      if (date == null || !_calendarStillCurrent(summary, period, owner)) {
        return;
      }
      if (_periodCalendar(summary).pageForDay(date) == null) return;
      setState(() => _inspectedDay = date);
    } finally {
      _pickerOpen = false;
    }
  }

  void _stepInspectionDay({
    required ContributionSummary summary,
    required ContributionPeriod period,
    required (String?, String?) owner,
    required DateTime previous,
    required DateTime next,
  }) {
    if (!_calendarStillCurrent(summary, period, owner) ||
        _inspectedDay != previous ||
        _periodCalendar(summary).pageForDay(next) == null) {
      return;
    }
    setState(() => _inspectedDay = next);
  }

  void _clearInspectionDay({
    required ContributionSummary summary,
    required ContributionPeriod period,
    required (String?, String?) owner,
    required DateTime day,
  }) {
    if (!_calendarStillCurrent(summary, period, owner) ||
        _inspectedDay != day) {
      return;
    }
    setState(() => _inspectedDay = null);
  }

  void _revealHeatmapDay({
    required ContributionSummary summary,
    required ContributionPeriod period,
    required _PeriodCalendar calendar,
    required (String?, String?) owner,
    required DateTime day,
    required GlobalKey cell,
  }) {
    if (!_calendarStillCurrent(summary, period, owner)) return;
    final page = calendar.pageForDay(day);
    if (page == null) return;
    setState(() => _historyPage = page);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_calendarStillCurrent(summary, period, owner) ||
          _historyPage != page ||
          (cell == _inspectedCell && _inspectedDay != day)) {
        return;
      }
      final cellContext = cell.currentContext;
      if (cellContext == null) return;
      // Scroll without motion and only to the cell in the just-rendered page.
      unawaited(Scrollable.ensureVisible(cellContext, alignment: 0.35));
    });
  }

  List<Widget> _buildBody(BuildContext context, IntegrationState state) {
    if (!state.isConnected) {
      if (state.phase == IntegrationPhase.connecting) {
        return const [GitHubAuthorizationPromptCard()];
      }
      return [
        const GithubConnectCallout(
          title: 'CONNECT GITHUB',
          message:
              'Link your account to replace this preview with your real '
              'contribution history and heatmap.',
          icon: Icons.grid_view_rounded,
        ),
        AppSpacing.vSpaceMd,
        const SampleDataBanner(),
        AppSpacing.vSpaceLg,
        const ContributionsOverview(),
      ];
    }

    final summary = state.contributions;

    // This can be the calendar's first load even if another tab already has
    // data and the shared integration is performing a refresh.
    if (summary == null && state.isBusy) {
      return [
        Semantics(
          liveRegion: true,
          child: const StatusMessageCard(
            icon: Icons.calendar_month_rounded,
            message: 'Loading your contribution calendar…',
          ),
        ),
      ];
    }

    // Failure with nothing cached for this screen.
    final failure = _visibleFailure(state);
    if (summary == null && failure != null) {
      final expected = context.read<IntegrationBloc>().connectedActionScope;
      return [
        Semantics(
          liveRegion: true,
          child: StatusMessageCard(
            icon: Icons.error_outline_rounded,
            message: failureMessage(failure),
            isError: true,
            actionLabel: expected == null ? null : 'Retry calendar refresh',
            onAction: expected == null
                ? null
                : () => _refreshCalendar(expected, null),
          ),
        ),
      ];
    }

    if (summary == null) {
      return const [
        StatusMessageCard(
          icon: Icons.calendar_month_rounded,
          message: 'Contribution history hasn’t loaded yet.',
        ),
      ];
    }

    if (summary.dailyCounts.isEmpty) {
      return const [
        StatusMessageCard(
          icon: Icons.inbox_rounded,
          message:
              'No contributions recorded in the last year yet. Push a '
              'commit or open a pull request to start your heatmap.',
        ),
      ];
    }

    final calendar = _periodCalendar(summary);
    final window = calendar.window;
    final isYear = calendar.isYear;
    final pageCount = calendar.pageCount;
    final page = math.min(_historyPage, pageCount - 1);
    final end = calendar.endOf(page);
    final start = calendar.startOf(page);
    final weeks = calendar.weeks(page);
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatCompactDate;
    Widget historyPosition() {
      final firstCellDate = weeks.first.first.date;
      final lastCellDate = weeks.last.last.date;
      // Do not describe leading padding or days after the snapshot as visible
      // observations. Missing observations inside these bounds stay missing.
      final pageStart = firstCellDate.isBefore(window.start)
          ? window.start
          : firstCellDate;
      final pageEnd = lastCellDate.isAfter(window.end)
          ? window.end
          : lastCellDate;
      final pagePosition = 'Weeks ${start + 1}–$end of ${calendar.weekCount}';
      final pageDates = pageStart == pageEnd
          ? date(pageStart)
          : '${date(pageStart)} to ${date(pageEnd)}';
      final spokenDates = pageStart == pageEnd
          ? localizations.formatFullDate(pageStart)
          : '${localizations.formatFullDate(pageStart)} to '
                '${localizations.formatFullDate(pageEnd)}';
      return Semantics(
        key: const ValueKey('contribution-history-announcement'),
        liveRegion: true,
        excludeSemantics: true,
        label: '$pagePosition. Visible dates: $spokenDates',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pagePosition,
              key: const ValueKey('contribution-history-position'),
            ),
            Text(
              'Visible dates: $pageDates',
              key: const ValueKey('contribution-history-dates'),
            ),
          ],
        ),
      );
    }

    final period = _period;
    final canInspect = _mayInspectCalendar(state);
    final owner = _owner(state);
    final countsScope = DailyCountsAccountScope(
      context.read<IntegrationBloc>(),
      state.connection?.account,
    );
    final peakDate = canInspect ? calendar.peak.date : null;
    final chosen = _inspectedDay;
    final inspectedDate =
        canInspect && chosen != null && calendar.pageForDay(chosen) != null
        ? chosen
        : null;

    VoidCallback? stepInspectionDay(int offset) {
      if (inspectedDate == null) return null;
      final adjacent = DateTime(
        inspectedDate.year,
        inspectedDate.month,
        inspectedDate.day + offset,
      );
      if (calendar.pageForDay(adjacent) == null) return null;
      return () => _stepInspectionDay(
        summary: summary,
        period: period,
        owner: owner,
        previous: inspectedDate,
        next: adjacent,
      );
    }

    void showHistoryPage(int requested, FocusNode opener) {
      if (!_calendarStillCurrent(summary, period, owner) ||
          requested < 0 ||
          requested >= _periodCalendar(summary).pageCount) {
        return;
      }

      // An active control can become disabled at the boundary. Stay in the
      // pager by focusing the step that navigates back into the date range.
      final boundaryFocus = opener.hasPrimaryFocus
          ? switch (requested) {
              0 => _earlierWeeksFocus,
              _ when requested == pageCount - 1 => _laterWeeksFocus,
              _ => null,
            }
          : null;
      setState(() => _historyPage = requested);
      if (boundaryFocus == null || boundaryFocus == opener) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_calendarStillCurrent(summary, period, owner) &&
            _historyPage == requested &&
            boundaryFocus.context != null &&
            boundaryFocus.canRequestFocus) {
          boundaryFocus.requestFocus();
        }
      });
    }

    final pageButtonStyle = TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      tapTargetSize: MaterialTapTargetSize.padded,
    );

    Widget overview({int? streak, _ContributionWeek? week}) =>
        ContributionsOverview(
          isSample: false,
          isSaved: state.isContributionSaved,
          stats: [
            ...calendar.stats,
            if (streak != null)
              ContributionStatData(
                label: 'Current Streak',
                value: '$streak',
                icon: Icons.local_fire_department_rounded,
                accentColor: AppColors.streakAccent,
                subtext: streak == 1 ? 'day in a row' : 'days in a row',
              ),
            if (week != null)
              ContributionStatData(
                label: 'This Week',
                value: '${week.value}',
                icon: Icons.date_range_rounded,
                accentColor: AppColors.secondaryAccent,
                subtext:
                    '${week.reported} of ${week.elapsed} '
                    '${week.elapsed == 1 ? 'day' : 'days'} reported',
              ),
          ],
          weeks: weeks,
          periodLabel: period.label.toUpperCase(),
          peakDay: peakDate,
          peakCellKey: peakDate == null ? null : _peakCell,
          inspectedDay: inspectedDate,
          inspectedCellKey: inspectedDate == null ? null : _inspectedCell,
          dailyCountsScope: countsScope,
        );

    return [
      Semantics(
        liveRegion: true,
        child: Text(
          '${date(window.start)} to ${date(window.end)}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
      AppSpacing.vSpaceMd,
      if (canInspect) ...[
        ContributionPeakDayCard(
          peak: calendar.peak,
          isSaved: state.isContributionSaved,
          onShowInHeatmap: peakDate == null
              ? null
              : () => _revealHeatmapDay(
                  summary: summary,
                  period: period,
                  calendar: calendar,
                  owner: owner,
                  day: peakDate,
                  cell: _peakCell,
                ),
        ),
        AppSpacing.vSpaceMd,
      ],
      if (canInspect) ...[
        ContributionDayInspector(
          date: inspectedDate,
          count: inspectedDate == null
              ? null
              : calendar.filtered.dailyCounts[contributionDateKey(
                  inspectedDate,
                )],
          isSaved: state.isContributionSaved,
          onPick: () => _chooseInspectionDay(
            summary: summary,
            period: period,
            calendar: calendar,
            owner: owner,
          ),
          onPreviousDay: stepInspectionDay(-1),
          onNextDay: stepInspectionDay(1),
          onReveal: inspectedDate == null
              ? null
              : () => _revealHeatmapDay(
                  summary: summary,
                  period: period,
                  calendar: calendar,
                  owner: owner,
                  day: inspectedDate,
                  cell: _inspectedCell,
                ),
          onClear: inspectedDate == null
              ? null
              : () => _clearInspectionDay(
                  summary: summary,
                  period: period,
                  owner: owner,
                  day: inspectedDate,
                ),
        ),
        AppSpacing.vSpaceMd,
      ],
      if (calendar.filtered.dailyCounts.isEmpty) ...[
        const StatusMessageCard(
          icon: Icons.calendar_today_rounded,
          message: 'No calendar observations for this period.',
        ),
        AppSpacing.vSpaceMd,
        ContributionsCalendar(
          weeks: weeks,
          isSaved: state.isContributionSaved,
          inspectedDay: inspectedDate,
          inspectedCellKey: inspectedDate == null ? null : _inspectedCell,
          dailyCountsScope: countsScope,
        ),
      ] else if (!isYear)
        overview()
      else
        // Annual progression adds just these two values. Busy/source changes
        // unrelated to them must not rebuild the calendar.
        BlocSelector<
          IntelligenceBloc,
          IntelligenceState,
          ({int? streak, _ContributionWeek? week})
        >(
          selector: (state) {
            final intelligence = state.intelligence;
            final evidence = intelligence.weeklyQuestEvidence;
            return (
              streak: intelligence.hasStreakEvidence
                  ? intelligence.streak.currentStreak
                  : null,
              week: evidence.reportedCalendarDays > 0
                  ? (
                      value: intelligence.metrics.contributionsThisWeek,
                      reported: evidence.reportedCalendarDays,
                      elapsed: evidence.elapsedDays,
                    )
                  : null,
            );
          },
          builder: (context, progress) =>
              overview(streak: progress.streak, week: progress.week),
        ),
      if (pageCount > 1) ...[
        AppSpacing.vSpaceSm,
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xxs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: canInspect && page + 1 < pageCount
                  ? () => showHistoryPage(page + 1, _earlierWeeksFocus)
                  : null,
              focusNode: _earlierWeeksFocus,
              style: pageButtonStyle,
              icon: const Icon(Icons.chevron_left_rounded),
              label: const Text('Earlier weeks'),
            ),
            TextButton.icon(
              onPressed: canInspect && page > 0
                  ? () => showHistoryPage(page - 1, _laterWeeksFocus)
                  : null,
              focusNode: _laterWeeksFocus,
              style: pageButtonStyle,
              icon: const Icon(Icons.chevron_right_rounded),
              label: const Text('Later weeks'),
            ),
            TextButton.icon(
              onPressed: canInspect && page < pageCount - 1
                  ? () => showHistoryPage(pageCount - 1, _oldestWeeksFocus)
                  : null,
              focusNode: _oldestWeeksFocus,
              style: pageButtonStyle,
              icon: const Icon(Icons.skip_previous_rounded),
              label: const Text('Oldest weeks'),
            ),
            TextButton.icon(
              onPressed: canInspect && page > 0
                  ? () => showHistoryPage(0, _latestWeeksFocus)
                  : null,
              focusNode: _latestWeeksFocus,
              style: pageButtonStyle,
              icon: const Icon(Icons.skip_next_rounded),
              label: const Text('Latest weeks'),
            ),
          ],
        ),
        historyPosition(),
      ],
      if (isYear && !state.isDisconnecting && !state.needsDisconnectRetry) ...[
        AppSpacing.vSpaceLg,
        ContributionTrendCard(
          key: ValueKey(_owner(state)),
          summary: summary,
          isSaved: state.isContributionSaved,
        ),
      ],
    ];
  }
}

/// A page-local projection of one period in one provider snapshot. At most
/// three periods are retained; week rows are made only on the first visit to
/// a given page and never escape into persistent storage.
class _PeriodCalendar {
  _PeriodCalendar({
    required this.window,
    required ContributionSummary summary,
    required this.isYear,
  }) : filtered = window.filter(summary),
       _mondays = window.weekStarts();

  static const _weeksPerPage = 4;
  final ContributionWindow window;
  final ContributionSummary filtered;
  final bool isYear;
  final List<DateTime> _mondays;
  final _pages = <int, List<List<ContributionDayData>>>{};

  late final stats = ContributionsOverview.statsFromSummary(filtered);
  late final peak = ContributionPeakDay.inWindow(filtered, window);

  int? pageForDay(DateTime day) {
    if (day.isBefore(window.start) || day.isAfter(window.end)) return null;
    if (!isYear) return 0;
    final monday = ContributionWindow.mondayOf(day);
    final index = _mondays.indexOf(monday);
    return index < 0 ? null : (weekCount - 1 - index) ~/ _weeksPerPage;
  }

  int get weekCount => _mondays.length;
  int get pageCount =>
      isYear ? (weekCount + _weeksPerPage - 1) ~/ _weeksPerPage : 1;
  int endOf(int page) => isYear ? weekCount - page * _weeksPerPage : weekCount;
  int startOf(int page) =>
      isYear ? math.max(0, endOf(page) - _weeksPerPage) : 0;

  List<List<ContributionDayData>> weeks(int page) => _pages.putIfAbsent(
    page,
    () => List.unmodifiable(
      ContributionDayData.weeksForWindow(
        filtered,
        window,
        _mondays.getRange(startOf(page), endOf(page)),
      ).map(List<ContributionDayData>.unmodifiable),
    ),
  );
}
