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

  void _reset() {
    _chosen = null;
    _limit = _pageSize;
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
    final format = MaterialLocalizations.of(context).formatDecimal;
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
        if (rows.isEmpty)
          const Text('No loaded repositories in this group.')
        else ...[
          for (final repo in rows.take(_limit))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(repo.fullName),
                  Text(switch (selected) {
                    _CoverageGroup.open => '${format(repo.openIssues!)} open',
                    _CoverageGroup.zero => '0 open',
                    _CoverageGroup.unavailable => 'Not reported',
                  }, style: Theme.of(context).textTheme.bodySmall),
                  if (repo.id.isNotEmpty && repo.fullName.trim().isNotEmpty)
                    TextButton.icon(
                      key: ValueKey('workload-coverage-activity-${repo.id}'),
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
              onPressed: () => setState(() => _limit += _pageSize),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: const Text('Show more count rows'),
            ),
        ],
      ],
    );
  }
}
