import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/navigation/app_router.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/domain.dart';
import '../../../activity/presentation/repository_activity_scope.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../domain/repository_workload.dart';
import 'repository_workload_coverage.dart';

/// Snapshot-only open-work summary for the repositories already loaded by
/// the dashboard. No new scopes or background requests are needed.
class RepositoryWorkloadSection extends StatefulWidget {
  const RepositoryWorkloadSection({super.key, this.openRepository});

  final Future<bool> Function(Uri)? openRepository;

  @override
  State<RepositoryWorkloadSection> createState() =>
      _RepositoryWorkloadSectionState();
}

class _RepositoryWorkloadSectionState extends State<RepositoryWorkloadSection> {
  static const _batchSize = 3;
  int _limit = _batchSize;
  bool _activityOpen = false;
  final _moreFocus = FocusNode(debugLabel: 'Show more workload repositories');
  final _newActivityFocus = FocusNode(
    debugLabel: 'New workload repository activity',
  );
  (String, String)? _focusedNewRepository;

  @override
  void dispose() {
    _moreFocus.dispose();
    _newActivityFocus.dispose();
    super.dispose();
  }

  void _showMore(List<Repository> rows) {
    final target = _moreFocus.hasPrimaryFocus
        ? rows
              .skip(_limit)
              .take(_batchSize)
              .where(
                (repo) => repo.id.isNotEmpty && repo.fullName.trim().isNotEmpty,
              )
              .firstOrNull
        : null;
    final identity = target == null ? null : (target.id, target.fullName);
    setState(() {
      _limit += _batchSize;
      _focusedNewRepository = identity;
    });
    if (identity == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _focusedNewRepository != identity) return;
      final targetContext = _newActivityFocus.context;
      if (targetContext == null ||
          !targetContext.mounted ||
          ModalRoute.of(targetContext)?.isCurrent != true) {
        return;
      }
      _newActivityFocus.requestFocus();
      unawaited(Scrollable.ensureVisible(targetContext));
    });
  }

  Repository? _currentRepository(
    BuildContext context,
    ConnectedAccount expectedAccount,
    Repository requested,
  ) {
    if (!context.mounted) return null;
    final current = context.read<IntegrationBloc>().state;
    final account = current.connection?.account;
    if (!current.isConnected ||
        current.isDisconnecting ||
        current.needsDisconnectRetry ||
        current.connection?.providerId != 'github' ||
        account == null ||
        expectedAccount.username.isEmpty ||
        expectedAccount.providerId != account.providerId ||
        expectedAccount.username.toLowerCase() !=
            account.username.toLowerCase() ||
        requested.id.isEmpty ||
        requested.fullName.trim().isEmpty) {
      return null;
    }
    for (final loaded in current.repositories) {
      if (loaded.id == requested.id && loaded.fullName == requested.fullName) {
        return loaded;
      }
    }
    return null;
  }

  Future<void> _openActivity(
    BuildContext context,
    ConnectedAccount account,
    Repository requested,
  ) async {
    if (_activityOpen) return;
    final current = _currentRepository(context, account, requested);
    if (current == null) return;
    _activityOpen = true;
    try {
      // Local scope only; push preserves the workload grouping and scroll
      // when the user goes Back. It never opens GitHub or requests data.
      await context.push<void>(
        AppRouter.activity,
        extra: RepositoryActivityScope(
          repository: current.fullName,
          providerId: account.providerId,
          username: account.username,
        ),
      );
    } finally {
      _activityOpen = false;
    }
  }

  Future<void> _openGitHub(
    BuildContext context,
    ConnectedAccount account,
    Repository requested,
  ) async {
    final current = _currentRepository(context, account, requested);
    if (current == null) return;
    final uri = RepositoryWorkload.githubRepositoryUrl(current);
    if (uri == null) return;
    var opened = false;
    try {
      opened =
          await (widget.openRepository?.call(uri) ??
              launchUrl(uri, mode: LaunchMode.externalApplication));
    } catch (_) {
      // The browser may be unavailable; don't lose the current dashboard.
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open GitHub on this device.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<IntegrationBloc, IntegrationState>(
      listenWhen: (previous, current) =>
          previous.connection?.account?.username !=
              current.connection?.account?.username ||
          previous.connection?.providerId != current.connection?.providerId ||
          (!current.isConnected || current.isDisconnecting) &&
              (previous.isConnected && !previous.isDisconnecting),
      listener: (_, _) => setState(() {
        _limit = _batchSize;
        _focusedNewRepository = null;
      }),
      child: BlocBuilder<IntegrationBloc, IntegrationState>(
        buildWhen: (previous, current) =>
            previous.phase != current.phase ||
            previous.connection?.account != current.connection?.account ||
            previous.repositories != current.repositories ||
            previous.isBusy != current.isBusy ||
            previous.isDisconnecting != current.isDisconnecting ||
            previous.needsDisconnectRetry != current.needsDisconnectRetry ||
            previous.isRepositorySaved != current.isRepositorySaved,
        builder: (context, state) {
          final account = state.connection?.account;
          if (!state.isConnected ||
              state.isDisconnecting ||
              state.needsDisconnectRetry ||
              state.connection?.providerId != 'github') {
            return const SizedBox.shrink();
          }
          final workload = RepositoryWorkload(state.repositories);
          final theme = Theme.of(context);
          final show = workload.active.take(_limit);
          final hidden = workload.active.length - show.length;

          return Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: AppSpacing.cardPaddingLargeInsets,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Repository workload',
                        style: theme.textTheme.titleMedium,
                      ),
                      if (state.isRepositorySaved)
                        Chip(
                          avatar: const Icon(Icons.cloud_off_rounded, size: 16),
                          label: const Text('Saved repository data'),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                  AppSpacing.vSpaceXs,
                  if (workload.reportedCount == 0)
                    Text(
                      state.isBusy ? 'Loading repository totals…' : 'No open-work counts are available for the loaded repositories.',
                    )
                  else ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        workload.total == 1
                            ? '1 open issue or pull request'
                            : '${workload.total} open issues and pull requests',
                        style: theme.textTheme.titleSmall,
                        key: const ValueKey('repository-workload-total'),
                      ),
                    ),
                    Text(
                      '${workload.reportedCount} of ${workload.loadedCount} loaded repositories reported counts.',
                    ),
                    if (workload.active.isEmpty)
                      const Text(
                        'No open items were reported by those repositories.',
                      ),
                    for (final repo in show) ...[
                      const Divider(),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            repo.fullName,
                            style: theme.textTheme.bodyMedium,
                          ),
                          Text('${repo.openIssues} open'),
                          if (account != null)
                            Wrap(
                              spacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (repo.id.isNotEmpty &&
                                    repo.fullName.trim().isNotEmpty)
                                  Tooltip(
                                    message:
                                        'View activity for ${repo.fullName}',
                                    excludeFromSemantics: true,
                                    child: TextButton.icon(
                                      focusNode:
                                          (repo.id, repo.fullName) ==
                                              _focusedNewRepository
                                          ? _newActivityFocus
                                          : null,
                                      onPressed: () =>
                                          _openActivity(context, account, repo),
                                      icon: const Icon(Icons.history_rounded),
                                      label: Text(
                                        'View activity',
                                        semanticsLabel:
                                            'View activity for ${repo.fullName}',
                                      ),
                                      style: TextButton.styleFrom(
                                        minimumSize: const Size(48, 48),
                                        tapTargetSize:
                                            MaterialTapTargetSize.padded,
                                      ),
                                    ),
                                  ),
                                if (RepositoryWorkload.githubRepositoryUrl(
                                      repo,
                                    ) !=
                                    null)
                                  IconButton(
                                    tooltip: 'Open ${repo.fullName} on GitHub',
                                    onPressed: () =>
                                        _openGitHub(context, account, repo),
                                    icon: const Icon(Icons.open_in_new_rounded),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ],
                    if (hidden > 0)
                      TextButton(
                        focusNode: _moreFocus,
                        onPressed: () => _showMore(workload.active),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          tapTargetSize: MaterialTapTargetSize.padded,
                        ),
                        child: const Text('Show more repositories'),
                      ),
                  ],
                  if (account != null &&
                      account.username.isNotEmpty &&
                      workload.loadedCount > 0)
                    RepositoryWorkloadCoverage(
                      key: ValueKey((account.providerId, account.username)),
                      workload: workload,
                      onViewActivity: (repo) =>
                          _openActivity(context, account, repo),
                    ),
                  AppSpacing.vSpaceSm,
                  Text(
                    'Assigned work, GitHub notifications, review requests and CI checks are not synced.',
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
    );
  }
}
