import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/repository.dart';
import '../../domain/repository_workload.dart';

/// Loaded count groups with a local activity drill-down for each repository.
class RepositoryWorkloadCoverage extends StatefulWidget {
  const RepositoryWorkloadCoverage({
    super.key,
    required this.workload,
    required this.onViewActivity,
  });

  final RepositoryWorkload workload;
  final Future<void> Function(Repository) onViewActivity;

  @override
  State<RepositoryWorkloadCoverage> createState() =>
      _RepositoryWorkloadCoverageState();
}

enum _CoverageGroup {
  open('Reported open'),
  zero('Reported zero'),
  unavailable('Count unavailable');

  const _CoverageGroup(this.label);

  final String label;
}

class _RepositoryWorkloadCoverageState
    extends State<RepositoryWorkloadCoverage> {
  static const _pageSize = 5;
  _CoverageGroup? _chosen;
  int _limit = _pageSize;
  final _moreFocus = FocusNode(debugLabel: 'Show more workload rows');
  final _newRowFocus = FocusNode(debugLabel: 'First new workload activity');
  String? _newRowId;

  @override
  void dispose() {
    _moreFocus.dispose();
    _newRowFocus.dispose();
    super.dispose();
  }

  static bool _hasActivityAction(Repository repo) =>
      repo.id.isNotEmpty && repo.fullName.trim().isNotEmpty;

  void _showMore(List<Repository> rows) {
    final target = _moreFocus.hasPrimaryFocus
        ? rows
              .skip(_limit)
              .take(_pageSize)
              .where(_hasActivityAction)
              .firstOrNull
        : null;
    setState(() {
      _limit += _pageSize;
      _newRowId = target?.id;
    });
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _newRowId != target.id) return;
      final targetContext = _newRowFocus.context;
      if (targetContext == null || !targetContext.mounted) return;
      _newRowFocus.requestFocus();
      unawaited(Scrollable.ensureVisible(targetContext));
    });
  }

  void _reset() {
    _chosen = null;
    _limit = _pageSize;
    _newRowId = null;
  }

  @override
  Widget build(BuildContext context) {
    final workload = widget.workload;
    if (workload.loadedCount == 0) return const SizedBox.shrink();
    final groups = {
      _CoverageGroup.open: workload.active,
      _CoverageGroup.zero: workload.reportedZero,
      _CoverageGroup.unavailable: workload.unreported,
    };
    final selected =
        _chosen ?? groups.keys.firstWhere((group) => groups[group]!.isNotEmpty);
    final rows = groups[selected]!;
    final shown = rows.take(_limit).toList(growable: false);
    final format = MaterialLocalizations.of(context).formatDecimal;
    Widget countFor(Repository repo) {
      final (visible, spoken) = switch (selected) {
        _CoverageGroup.open => (
          '${format(repo.openIssues!)} open',
          '${format(repo.openIssues!)} open ${repo.openIssues == 1 ? 'item' : 'items'}',
        ),
        _CoverageGroup.zero => ('0 open', '0 open items'),
        _CoverageGroup.unavailable => (
          'Not reported',
          'Open count not reported',
        ),
      };
      return Semantics(
        container: true,
        excludeSemantics: true,
        label: '${repo.fullName}: $spoken',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(repo.fullName),
            Text(visible, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    }

    return ExpansionTile(
      title: const Text('View count coverage'),
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      shape: const Border(),
      collapsedShape: const Border(),
      onExpansionChanged: (expanded) {
        if (!expanded) setState(_reset);
      },
      children: [
        const Text(
          'Counts cover only the loaded GitHub repository page. '
          'You can view loaded public activity even when an open count is zero or missing.',
        ),
        AppSpacing.vSpaceXs,
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          children: [
            for (final group in groups.keys)
              ChoiceChip(
                label: Text(
                  '${group.label} (${format(groups[group]!.length)})',
                ),
                selected: selected == group,
                onSelected: (selected) {
                  if (!selected) return;
                  setState(() {
                    _chosen = group;
                    _limit = _pageSize;
                    _newRowId = null;
                  });
                },
                visualDensity: VisualDensity.standard,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                labelPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xxs,
                ),
              ),
          ],
        ),
        AppSpacing.vSpaceXs,
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            rows.isEmpty
                ? 'No loaded repositories in this group.'
                : 'Showing ${format(shown.length)} of ${format(rows.length)} '
                      'loaded ${rows.length == 1 ? 'repository' : 'repositories'} '
                      'in this group.',
          ),
        ),
        if (rows.isNotEmpty) ...[
          AppSpacing.vSpaceXs,
          for (final repo in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  countFor(repo),
                  if (_hasActivityAction(repo))
                    TextButton.icon(
                      key: ValueKey('workload-coverage-activity-${repo.id}'),
                      focusNode: repo.id == _newRowId ? _newRowFocus : null,
                      onPressed: () => widget.onViewActivity(repo),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        tapTargetSize: MaterialTapTargetSize.padded,
                      ),
                      icon: const Icon(Icons.history_rounded),
                      label: Text(
                        'View activity',
                        semanticsLabel:
                            'View loaded activity for ${repo.fullName}',
                      ),
                    ),
                ],
              ),
            ),
          if (rows.length > _limit)
            TextButton(
              focusNode: _moreFocus,
              onPressed: () => _showMore(rows),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('Show more count rows'),
            ),
        ],
      ],
    );
  }
}
