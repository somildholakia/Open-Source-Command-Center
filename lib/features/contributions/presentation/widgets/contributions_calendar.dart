import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../domain/domain.dart';

enum ContributionDayStatus { observed, missing, future, outsidePeriod }

/// One definition drives both observed cells and the visible key.
enum _ContributionBand {
  none(0, 0),
  low(1, 2),
  medium(3, 5),
  high(6, 9),
  peak(10, null);

  const _ContributionBand(this.minimum, this.maximum);

  final int minimum;
  final int? maximum;

  static _ContributionBand forCount(int count) =>
      values.lastWhere((band) => count >= band.minimum, orElse: () => none);

  String get range => switch (maximum) {
    null => '$minimum+',
    final end when end == minimum => '$minimum',
    final end => '$minimum–$end',
  };

  String get description => switch (maximum) {
    null => '$minimum or more contributions',
    final end when end == minimum => '$minimum contributions',
    final end => '$minimum to $end contributions',
  };
}

/// One day of contribution data for the heatmap.
class ContributionDayData {
  /// Calendar date (local, midnight-normalized by callers).
  final DateTime date;

  /// Contributions recorded on [date].
  final int count;

  final ContributionDayStatus status;

  const ContributionDayData({
    required this.date,
    required this.count,
    this.status = ContributionDayStatus.observed,
  });

  /// Heatmap intensity level (0–4), using the same bands as the visible key.
  int get level => _ContributionBand.forCount(count).index;

  /// Builds Monday-first week rows (oldest first) ending with the week that
  /// contains [now]. Days after today in the final week are zero-filled so the
  /// grid always aligns with the Mon-Sun labels.
  static List<List<ContributionDayData>> weeksFromSummary(
    ContributionSummary summary, {
    DateTime? now,
    int weekCount = 4,
  }) {
    final today = now ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final firstDay =
        today.day - (today.weekday - DateTime.monday) - 7 * (weekCount - 1);
    return List.generate(weekCount, (weekIndex) {
      return List.generate(7, (dayIndex) {
        final date = DateTime(
          today.year,
          today.month,
          firstDay + 7 * weekIndex + dayIndex,
        );
        final count = summary.dailyCounts[contributionDateKey(date)];
        final status = date.isAfter(todayDate)
            ? ContributionDayStatus.future
            : count == null || count < 0
            ? ContributionDayStatus.missing
            : ContributionDayStatus.observed;
        return ContributionDayData(
          date: date,
          count: status == ContributionDayStatus.observed ? count! : 0,
          status: status,
        );
      });
    }, growable: false);
  }

  /// Calendar rows for a selected date range. Adjacent days in partially
  /// visible weeks are aligned but never presented as observed zeros.
  static List<List<ContributionDayData>> weeksForWindow(
    ContributionSummary summary,
    ContributionWindow window,
    Iterable<DateTime> mondays,
  ) => [
    for (final monday in mondays)
      [
        for (var offset = 0; offset < 7; offset++)
          _windowDay(
            summary,
            window,
            ContributionWindow.shiftDay(monday, offset),
          ),
      ],
  ];

  static ContributionDayData _windowDay(
    ContributionSummary summary,
    ContributionWindow window,
    DateTime date,
  ) {
    final count = summary.dailyCounts[contributionDateKey(date)];
    final status = date.isBefore(window.start) || date.isAfter(window.end)
        ? ContributionDayStatus.outsidePeriod
        : count == null || count < 0
        ? ContributionDayStatus.missing
        : ContributionDayStatus.observed;
    return ContributionDayData(
      date: date,
      count: status == ContributionDayStatus.observed ? count! : 0,
      status: status,
    );
  }
}

/// Contribution heatmap/calendar.
///
/// Renders four week rows (Mon-Sun columns):
/// - [weeks] provided: real contribution data (LIVE or SAVED, dated week labels)
/// - [weeks] null: Phase 1 sample grid, clearly marked SAMPLE
class ContributionsCalendar extends StatelessWidget {
  /// Real contribution weeks, oldest first. Null renders the sample grid.
  final List<List<ContributionDayData>>? weeks;

  /// Saved real data should never use the LIVE badge.
  final bool isSaved;

  final DateTime? peakDay;
  final Key? peakCellKey;
  final DateTime? inspectedDay;
  final Key? inspectedCellKey;

  const ContributionsCalendar({
    super.key,
    this.weeks,
    this.isSaved = false,
    this.peakDay,
    this.peakCellKey,
    this.inspectedDay,
    this.inspectedCellKey,
  });

  /// Sample intensity levels for the preview grid (0-4).
  static const List<List<int>> _mockWeekData = [
    [0, 1, 2, 1, 0, 3, 1],
    [2, 0, 1, 3, 2, 1, 0],
    [1, 2, 0, 1, 4, 2, 1],
    [0, 1, 3, 0, 2, 1, 0],
  ];

  /// Color mapping for contribution levels (0-4).
  ///
  /// Resolved per theme in [levelColors]: the dark palette uses navy
  /// foundations with vibrant accents; the light palette uses soft tints
  /// with deepened accents so cells read on white cards.
  static const List<Color> _levelColorsDark = [
    Color(0xFF1A1E3A), // 0 - no contribution (dark surface)
    Color(0xFF0A2A2F), // 1 - low (subtle cyan tint)
    Color(0xFF00E5FF), // 2 - medium (vibrant cyan)
    Color(0xFFB388FF), // 3 - high (vibrant purple)
    Color(0xFFFF4081), // 4 - peak (vibrant pink)
  ];

  static const List<Color> _levelColorsLight = [
    Color(0xFFE7EBF2), // 0 - no contribution (subtle grey)
    Color(0xFFCFF2F5), // 1 - low (soft cyan tint)
    Color(0xFF33C4D6), // 2 - medium (cyan)
    Color(0xFF9B7BF7), // 3 - high (purple)
    Color(0xFFF0568F), // 4 - peak (pink)
  ];

  /// Heatmap palette for the active theme.
  static List<Color> levelColors(BuildContext context) {
    return Theme.of(context).brightness == Brightness.light
        ? _levelColorsLight
        : _levelColorsDark;
  }

  static const List<String> _dayLabels = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  bool get _isLive => weeks != null && !isSaved;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final levelColors = ContributionsCalendar.levelColors(context);
    final rows = _cells();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section header
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                'Contribution Heatmap',
                style: AppTypography.headingSmall.copyWith(
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            _buildBadge(context),
          ],
        ),
        if (weeks != null)
          TextButton.icon(
            key: const ValueKey('view-daily-counts'),
            onPressed: () => _showDailyCounts(context),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            icon: const Icon(Icons.list_alt_rounded),
            label: const Text('View daily counts'),
          ),
        AppSpacing.vSpaceSm,

        // Day labels
        Row(
          children: [
            const SizedBox(
              width: AppSpacing.xl,
              child: Text('', style: TextStyle()),
            ),
            ..._dayLabels.map(
              (label) => Expanded(
                child: Text(
                  label,
                  style: AppTypography.captionSmall.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
        AppSpacing.vSpaceXxs,

        // Heatmap grid
        for (var weekIndex = 0; weekIndex < rows.length; weekIndex++)
          Row(
            children: [
              // Week label
              SizedBox(
                width: AppSpacing.xl,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Text(
                    _weekLabel(weekIndex),
                    style: AppTypography.captionSmall.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              // Day cells
              for (
                var dayIndex = 0;
                dayIndex < rows[weekIndex].length;
                dayIndex++
              )
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: AppSpacing.xs,
                      left: dayIndex > 0 ? AppSpacing.xxs : 0,
                    ),
                    child: _buildDayCell(
                      rows[weekIndex][dayIndex],
                      levelColors,
                    ),
                  ),
                ),
            ],
          ),
        AppSpacing.vSpaceMd,

        _buildLegend(context, levelColors),
      ],
    );
  }

  Widget _buildDayCell(_Cell cell, List<Color> colors) => Semantics(
    key: cell.isInspected && !cell.isPeak
        ? inspectedCellKey
        : cell.isPeak
        ? peakCellKey
        : null,
    container: true,
    excludeSemantics: true,
    label: [
      if (cell.isInspected) 'Inspected day.',
      if (cell.isPeak) 'Peak reported day.',
      cell.tooltip,
    ].join(' '),
    child: Tooltip(
      key: cell.isInspected && cell.isPeak ? inspectedCellKey : null,
      message: cell.tooltip,
      excludeFromSemantics: true,
      child: _HeatmapSwatch(
        band: cell.band,
        background: colors[cell.band.index],
        symbol: cell.symbol,
        outlineWidth: cell.isInspected
            ? 3
            : cell.isPeak
            ? 2
            : 1,
      ),
    ),
  );

  Widget _buildLegend(BuildContext context, List<Color> colors) {
    final caption = AppTypography.captionSmall.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Contributions per day', style: caption),
        AppSpacing.vSpaceXxs,
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            for (final band in _ContributionBand.values)
              Semantics(
                key: ValueKey('heatmap-key-level-${band.index}'),
                container: true,
                excludeSemantics: true,
                label: band.description,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 22,
                      child: _HeatmapSwatch(
                        band: band,
                        background: colors[band.index],
                      ),
                    ),
                    AppSpacing.hSpaceXxs,
                    Text(band.range, style: caption),
                  ],
                ),
              ),
          ],
        ),
        if (weeks != null) ...[
          AppSpacing.vSpaceXs,
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xxs,
            children: [
              Text('? Missing data', style: caption),
              Text('– Outside range or future', style: caption),
            ],
          ),
        ],
      ],
    );
  }

  void _showDailyCounts(BuildContext context) {
    final visibleWeeks = weeks;
    if (visibleWeeks == null) return;
    // Keep the page and source shown at open time. The sheet is read-only;
    // it never loads other weeks or borrows values from another period.
    final days = List<ContributionDayData>.unmodifiable(
      visibleWeeks.expand((week) => week),
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      builder: (context) => _DailyCountsSheet(days: days, isSaved: isSaved),
    );
  }

  /// Distinguishes sample, saved, and freshly synced calendars.
  Widget _buildBadge(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final background = _isLive
        ? colors.primaryContainer
        : weeks != null
        ? colors.secondaryContainer
        : colors.tertiaryContainer;
    final accent = _heatmapInk(background);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppSpacing.borderRadiusFull,
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _isLive ? Icons.public_rounded : Icons.schedule_rounded,
            size: 10,
            color: accent,
          ),
          AppSpacing.hSpaceXxs,
          Text(
            _isLive
                ? 'LIVE'
                : weeks != null
                ? 'SAVED'
                : 'SAMPLE',
            style: AppTypography.captionSmall.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  /// Week row label: dated for real data (week start), W1-W4 for sample data.
  String _weekLabel(int weekIndex) {
    final live = weeks;
    if (live == null || weekIndex >= live.length || live[weekIndex].isEmpty) {
      return 'W${weekIndex + 1}';
    }
    final start = live[weekIndex].first.date;
    final month = start.month.toString().padLeft(2, '0');
    final day = start.day.toString().padLeft(2, '0');
    return '$month/$day';
  }

  /// Normalizes real and sample data into renderable cells.
  List<List<_Cell>> _cells() {
    final live = weeks;
    if (live == null) {
      return _mockWeekData
          .map(
            (week) => week
                .map(
                  (level) => _Cell(
                    band: _ContributionBand.values[level],
                    tooltip:
                        '${_ContributionBand.values[level].description} (sample band)',
                  ),
                )
                .toList(growable: false),
          )
          .toList(growable: false);
    }

    return live
        .map(
          (week) => week
              .map((day) {
                final date =
                    '${day.date.year}-${day.date.month.toString().padLeft(2, '0')}'
                    '-${day.date.day.toString().padLeft(2, '0')}';
                final count = day.count;
                return _Cell(
                  isInspected:
                      day.date == inspectedDay &&
                      (day.status == ContributionDayStatus.observed ||
                          day.status == ContributionDayStatus.missing),
                  isPeak:
                      day.status == ContributionDayStatus.observed &&
                      day.count > 0 &&
                      day.date == peakDay,
                  band: day.status == ContributionDayStatus.observed
                      ? _ContributionBand.forCount(count)
                      : _ContributionBand.none,
                  symbol: switch (day.status) {
                    ContributionDayStatus.missing => '?',
                    ContributionDayStatus.future ||
                    ContributionDayStatus.outsidePeriod => '–',
                    ContributionDayStatus.observed => '',
                  },
                  tooltip: switch (day.status) {
                    ContributionDayStatus.missing =>
                      'No contribution data for $date',
                    ContributionDayStatus.future => '$date (future date)',
                    ContributionDayStatus.outsidePeriod =>
                      '$date (outside selected period)',
                    ContributionDayStatus.observed =>
                      count > 0
                          ? '$count contribution${count == 1 ? '' : 's'} on $date'
                          : 'No contributions on $date',
                  },
                );
              })
              .toList(growable: false),
        )
        .toList(growable: false);
  }
}

/// Internal cell view model.
class _Cell {
  final _ContributionBand band;
  final String tooltip;
  final String symbol;
  final bool isPeak;
  final bool isInspected;

  const _Cell({
    required this.band,
    required this.tooltip,
    this.symbol = '',
    this.isPeak = false,
    this.isInspected = false,
  });
}

Color _heatmapInk(Color background) {
  final luminance = background.computeLuminance() + 0.05;
  return luminance / 0.05 >= 1.05 / luminance ? Colors.black : Colors.white;
}

/// Shared shape key: empty for zero, one to three dots, and a diamond for peak.
/// Mark ink is the higher-contrast of black or white against the actual fill.
class _HeatmapSwatch extends StatelessWidget {
  const _HeatmapSwatch({
    required this.band,
    required this.background,
    this.symbol = '',
    this.outlineWidth = 1,
  });

  final _ContributionBand band;
  final Color background;
  final String symbol;
  final double outlineWidth;

  @override
  Widget build(BuildContext context) {
    final ink = _heatmapInk(background);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: AppSpacing.borderRadiusXs,
        border: Border.all(
          color: outlineWidth > 1 ? ink : ink.withValues(alpha: 0.3),
          width: outlineWidth,
        ),
      ),
      child: SizedBox(
        height: 24,
        child: Center(
          child: symbol.isNotEmpty
              ? Text(
                  symbol,
                  style: TextStyle(
                    color: ink,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                )
              : switch (band) {
                  _ContributionBand.none => const SizedBox.shrink(),
                  _ContributionBand.peak => Icon(
                    Icons.diamond_rounded,
                    size: 12,
                    color: ink,
                  ),
                  _ => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < band.index; i++)
                        Icon(Icons.circle, color: ink, size: 5),
                    ],
                  ),
                },
        ),
      ),
    );
  }
}

/// Exact values behind the current heatmap page, accessible without long press.
class _DailyCountsSheet extends StatelessWidget {
  const _DailyCountsSheet({required this.days, required this.isSaved});

  final List<ContributionDayData> days;
  final bool isSaved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    return FractionallySizedBox(
      key: const ValueKey('daily-contribution-counts-sheet'),
      heightFactor: 0.9,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Daily contribution counts',
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close daily counts',
                    style: IconButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.separated(
                padding: AppSpacing.cardPaddingInsets,
                itemCount: days.length + 1,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isSaved ? 'Saved calendar' : 'Synced calendar',
                            style: theme.textTheme.titleSmall,
                          ),
                          AppSpacing.vSpaceXxs,
                          Text(
                            days.isEmpty
                                ? 'No calendar days are shown.'
                                : 'Dates from the heatmap page you opened.',
                          ),
                        ],
                      ),
                    );
                  }
                  final day = days[index - 1];
                  final value = switch (day.status) {
                    ContributionDayStatus.missing => 'No data for this day',
                    ContributionDayStatus.future => 'Future date',
                    ContributionDayStatus.outsidePeriod =>
                      'Outside selected period',
                    ContributionDayStatus.observed =>
                      day.count < 0
                          ? 'No data for this day'
                          : '${localizations.formatDecimal(day.count)} '
                                '${day.count == 1 ? 'contribution' : 'contributions'}',
                  };
                  return MergeSemantics(
                    key: ValueKey(
                      'daily-contributions-${contributionDateKey(day.date)}',
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.xs,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            localizations.formatFullDate(day.date),
                            style: theme.textTheme.bodyMedium,
                          ),
                          AppSpacing.vSpaceXxs,
                          Text(
                            value,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
