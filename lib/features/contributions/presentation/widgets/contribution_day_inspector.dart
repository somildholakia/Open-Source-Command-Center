import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';

/// An alternative to reading or navigating the small heatmap cells directly.
/// Only reports what the current account’s selected calendar period contains.
class ContributionDayInspector extends StatefulWidget {
  const ContributionDayInspector({
    super.key,
    required this.date,
    required this.count,
    required this.isSaved,
    required this.onPick,
    required this.onReveal,
    required this.onClear,
    this.onPreviousDay,
    this.onNextDay,
  });

  final DateTime? date;
  final int? count;
  final bool isSaved;
  final VoidCallback onPick;
  final VoidCallback? onReveal;
  final VoidCallback? onClear;
  final VoidCallback? onPreviousDay;
  final VoidCallback? onNextDay;

  @override
  State<ContributionDayInspector> createState() =>
      _ContributionDayInspectorState();
}

class _ContributionDayInspectorState extends State<ContributionDayInspector> {
  final _previousFocus = FocusNode(debugLabel: 'Previous contribution date');
  final _nextFocus = FocusNode(debugLabel: 'Next contribution date');
  final _pickFocus = FocusNode(debugLabel: 'Choose contribution date');
  final _clearFocus = FocusNode(debugLabel: 'Clear contribution date');

  @override
  void didUpdateWidget(covariant ContributionDayInspector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final date = widget.date;
    if (date == null) {
      if (oldWidget.date != null && _clearFocus.hasPrimaryFocus) {
        // The old clear button is going away; keep the user in the inspector.
        _pickFocus.requestFocus();
      }
      return;
    }
    if (date == oldWidget.date) return;
    final moveToPrevious =
        _nextFocus.hasPrimaryFocus &&
        widget.onNextDay == null &&
        widget.onPreviousDay != null;
    final moveToNext =
        _previousFocus.hasPrimaryFocus &&
        widget.onPreviousDay == null &&
        widget.onNextDay != null;
    if (!moveToPrevious && !moveToNext) return;

    // Wait until the enabled/disabled button states reflect the new date.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.date != date) return;
      final target = moveToPrevious ? _previousFocus : _nextFocus;
      final action = moveToPrevious ? widget.onPreviousDay : widget.onNextDay;
      if (action != null) target.requestFocus();
    });
  }

  @override
  void dispose() {
    _previousFocus.dispose();
    _nextFocus.dispose();
    _pickFocus.dispose();
    _clearFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final calendarDate = widget.date;
    final observed = widget.count;
    final l10n = MaterialLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final fullDate = calendarDate == null
        ? null
        : l10n.formatFullDate(calendarDate);
    final result = switch (observed) {
      null => 'No contribution data reported for this date.',
      0 => '0 contributions reported.',
      1 => '1 contribution reported.',
      _ => '${l10n.formatDecimal(observed)} contributions reported.',
    };
    return Card(
      key: const ValueKey('contribution-day-inspector'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: AppSpacing.cardPaddingInsets,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Inspect a date', style: text.titleMedium),
            ),
            Semantics(
              container: true,
              liveRegion: true,
              excludeSemantics: true,
              label: fullDate == null
                  ? 'No date selected. Choose any date in this period.'
                  : '$fullDate. $result',
              child: fullDate == null
                  ? const Text('Choose any date in this period.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(fullDate, style: text.titleSmall),
                        Text(result),
                      ],
                    ),
            ),
            if (fullDate != null)
              Text(
                widget.isSaved
                    ? 'Based on saved calendar'
                    : 'Based on loaded calendar',
                style: text.bodySmall,
              ),
            AppSpacing.vSpaceXs,
            Wrap(
              spacing: AppSpacing.xs,
              children: [
                TextButton.icon(
                  onPressed: widget.onPick,
                  focusNode: _pickFocus,
                  style: _minimum,
                  icon: const Icon(Icons.calendar_today_rounded),
                  label: Text(
                    calendarDate == null ? 'Choose date' : 'Change date',
                  ),
                ),
                if (calendarDate != null) ...[
                  TextButton(
                    onPressed: widget.onPreviousDay,
                    focusNode: _previousFocus,
                    style: _minimum,
                    child: const Text('Previous day'),
                  ),
                  TextButton(
                    onPressed: widget.onNextDay,
                    focusNode: _nextFocus,
                    style: _minimum,
                    child: const Text('Next day'),
                  ),
                ],
                if (widget.onReveal != null)
                  TextButton.icon(
                    onPressed: widget.onReveal,
                    style: _minimum,
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('Show date in heatmap'),
                  ),
                if (widget.onClear != null)
                  TextButton(
                    onPressed: widget.onClear,
                    focusNode: _clearFocus,
                    style: _minimum,
                    child: const Text('Clear date'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static final _minimum = TextButton.styleFrom(
    minimumSize: const Size(48, 48),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
}
