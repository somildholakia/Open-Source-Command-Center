import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/developer_activity.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/sample_data_banner.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../integrations/presentation/widgets/github_authorization_prompt_card.dart';
import '../../../integrations/presentation/widgets/github_connect_callout.dart';
import '../../../integrations/presentation/widgets/github_sync_action.dart';
import '../../domain/activity_date_filter.dart';
import '../activity_type_preference.dart';
import '../repository_activity_scope.dart';
import '../widgets/activity_date_filter_button.dart';
import '../widgets/activity_details_sheet.dart';
import '../widgets/activity_header.dart';
import '../widgets/activity_item.dart';
import '../widgets/activity_milestones_card.dart';
import '../widgets/activity_timeline.dart';
import '../widgets/activity_timeline_placeholder.dart';
import '../widgets/activity_type_badge.dart';

/// Activity feed screen — chronological timeline of developer contributions.
///
/// Phase 2: the timeline consumes normalized provider activity through
/// [IntegrationBloc]:
/// - connected: real activity mapped to presentation items, newest first
/// - connecting: device-flow authorization prompt
/// - disconnected / expired / error: connect callout + clearly-labeled
///   sample timeline (Phase 1 preview never disappears, never masquerades)
/// - connected with no matching data: explicit empty state
///
/// Repository, search, type and date filters use only loaded events.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, this.repositoryScope});

  final RepositoryActivityScope? repositoryScope;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  ActivityFilter _mainFilter = ActivityFilter.all;
  ActivityFilter _scopedFilter = ActivityFilter.all;
  bool _mainChoiceMadeHere = false;
  ActivityDateFilter _dateFilter = ActivityDateFilter.all;
  late final AppLifecycleListener _dateLifecycle;
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Activity search');
  final _clearSearchFocus = FocusNode(debugLabel: 'Clear activity search');
  final _resetFiltersFocus = FocusNode(debugLabel: 'Reset activity filters');
  String _query = '';
  bool _scopeDismissed = false;
  bool _detailsOpen = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreMainFilter());
    _dateLifecycle = AppLifecycleListener(
      onResume: () {
        // The device may have crossed a local date or time-zone boundary.
        // Refilter the loaded rows without starting a provider request.
        if (_dateFilter.followsLocalDay) setState(() {});
      },
    );
  }

  Future<void> _restoreMainFilter() async {
    final value = await ActivityTypePreference.load();
    if (!mounted || _mainChoiceMadeHere || value == _mainFilter) return;
    setState(() => _mainFilter = value);
  }

  @override
  void didUpdateWidget(covariant ActivityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositoryScope != widget.repositoryScope) {
      _scopeDismissed = false;
      _clearTransientFilters();
    }
  }

  @override
  void dispose() {
    _dateLifecycle.dispose();
    _searchFocus.dispose();
    _clearSearchFocus.dispose();
    _resetFiltersFocus.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    _query = '';
  }

  void _clearTransientFilters() {
    _clearSearch();
    _dateFilter = ActivityDateFilter.all;
    _scopedFilter = ActivityFilter.all;
  }

  void _applyDateFilter(
    BuildContext context,
    ActivityDateFilter filter, {
    required RepositoryActivityScope? scope,
    required String? owner,
  }) {
    if (!mounted) return;
    final current = context.read<IntegrationBloc>().state;
    if (!_detailsAllowed(current) ||
        _activityAccount(current) != owner ||
        _scopeFor(current) != scope ||
        _dateFilter == filter) {
      return;
    }
    setState(() => _dateFilter = filter);
  }

  void _applyFilter(
    BuildContext context,
    ActivityFilter filter, {
    required RepositoryActivityScope? scope,
    required String? owner,
    bool resetFilters = false,
  }) {
    final current = context.read<IntegrationBloc>().state;
    if (!_detailsAllowed(current) ||
        _activityAccount(current) != owner ||
        _scopeFor(current) != scope) {
      return;
    }

    final restoreSearchFocus =
        resetFilters && _resetFiltersFocus.hasPrimaryFocus;
    setState(() {
      if (resetFilters) {
        _clearSearch();
        _dateFilter = ActivityDateFilter.all;
      }
      if (scope == null) {
        _mainChoiceMadeHere = true;
        _mainFilter = filter;
      } else {
        _scopedFilter = filter;
      }
    });
    if (restoreSearchFocus) _searchFocus.requestFocus();
    if (scope == null) unawaited(ActivityTypePreference.save(filter));
  }

  void _clearRepository(RepositoryActivityScope scope) {
    if (!mounted || _scopeFor(context.read<IntegrationBloc>().state) != scope) {
      return;
    }
    setState(() {
      _scopeDismissed = true;
      _clearTransientFilters();
    });
  }

  RepositoryActivityScope? _scopeFor(IntegrationState state) {
    final scope = widget.repositoryScope;
    if (_scopeDismissed ||
        !state.isConnected ||
        scope == null ||
        !scope.belongsTo(state.connection?.account)) {
      return null;
    }
    return scope;
  }

  ActivityFeedSource _source(IntegrationState state) {
    if (state.isConnecting) return ActivityFeedSource.waiting;
    if (!state.isConnected) return ActivityFeedSource.preview;
    if (state.isActivitySaved) return ActivityFeedSource.saved;
    if (state.hasActivitySnapshot) return ActivityFeedSource.synced;
    if (state.activityFailure != null) return ActivityFeedSource.unavailable;
    return ActivityFeedSource.waiting;
  }

  static String? _activityAccount(IntegrationState state) {
    if (!state.isConnected) return null;
    final account = state.connection?.account;
    return account == null
        ? null
        : '${account.providerId}:${account.username.toLowerCase()}';
  }

  static bool _detailsAllowed(IntegrationState state) =>
      _activityAccount(state) != null &&
      !state.isDisconnecting &&
      !state.needsDisconnectRetry;

  static DeveloperActivity? _matchActivity(
    IntegrationState state,
    String owner,
    ActivityItemData requested,
  ) {
    if (!_detailsAllowed(state) || _activityAccount(state) != owner) {
      return null;
    }
    for (final event in state.activities) {
      if (event.id == requested.eventId &&
          event.repository == requested.repository) {
        return event;
      }
    }
    return null;
  }

  static String? _copyableReference(DeveloperActivity event) {
    final numbered = switch (event.type) {
      DeveloperActivityType.issueOpened ||
      DeveloperActivityType.issueClosed ||
      DeveloperActivityType.issueCommented ||
      DeveloperActivityType.pullRequestOpened ||
      DeveloperActivityType.pullRequestClosed ||
      DeveloperActivityType.pullRequestMerged ||
      DeveloperActivityType.pullRequestReviewed => true,
      _ => false,
    };
    final reference = event.identifier?.trim();
    final repository = event.repository.trim();
    if (!numbered ||
        reference == null ||
        !RegExp(r'^#[1-9][0-9]*$').hasMatch(reference) ||
        !RegExp(r'^[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+$').hasMatch(repository)) {
      return null;
    }
    return '$repository$reference';
  }

  Future<void> _showDetails(
    BuildContext context,
    String owner,
    ActivityItemData requested,
  ) async {
    if (_detailsOpen || !context.mounted) return;
    final auth = context.read<AuthBloc>();
    final bloc = context.read<IntegrationBloc>();
    final reviewedAuth = auth.state;
    final reviewedConnection = bloc.connectedActionScope;
    if (reviewedAuth is! AuthAuthenticated ||
        reviewedAuth.user.uid.isEmpty ||
        reviewedConnection == null ||
        _matchActivity(bloc.state, owner, requested) == null) {
      return;
    }

    // A refresh can replace the event within this feed. Sign-out or
    // disconnect ends this review, even if the same handles reconnect.
    bool canShowDetails() =>
        !auth.isClosed &&
        identical(auth.state, reviewedAuth) &&
        bloc.connectedActionScope == reviewedConnection;

    _detailsOpen = true;
    // Dismiss an editing keyboard without clearing the details opener.
    // The modal can then restore the same focused result on dismissal.
    if (_searchFocus.hasFocus) _searchFocus.unfocus();
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        useRootNavigator: true,
        builder: (_) => BlocBuilder<AuthBloc, AuthState>(
          bloc: auth,
          builder: (_, _) => BlocBuilder<IntegrationBloc, IntegrationState>(
            bloc: bloc,
            builder: (sheetContext, state) {
              final event = canShowDetails()
                  ? _matchActivity(state, owner, requested)
                  : null;
              final reference = event == null
                  ? null
                  : _copyableReference(event);
              return ActivityDetailsSheet(
                activity: event,
                isSaved: state.isActivitySaved,
                onCopyReference: reference == null
                    ? null
                    : () async {
                        if (!sheetContext.mounted ||
                            ModalRoute.of(sheetContext)?.isCurrent != true ||
                            bloc.isClosed ||
                            !canShowDetails()) {
                          return false;
                        }
                        final live = _matchActivity(
                          bloc.state,
                          owner,
                          requested,
                        );
                        if (live == null ||
                            _copyableReference(live) != reference) {
                          return false;
                        }
                        try {
                          await Clipboard.setData(
                            ClipboardData(text: reference),
                          );
                          return true;
                        } catch (_) {
                          return false;
                        }
                      },
              );
            },
          ),
        ),
      );
    } finally {
      _detailsOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Activity', style: AppTypography.titleLarge),
        elevation: 0,
        actions: const [GitHubSyncAction()],
      ),
      body: SafeArea(
        child: BlocConsumer<IntegrationBloc, IntegrationState>(
          listenWhen: (previous, current) =>
              _activityAccount(previous) != _activityAccount(current),
          listener: (_, state) => setState(() {
            final account = state.isConnected
                ? state.connection?.account
                : null;
            if (widget.repositoryScope?.belongsTo(account) == false) {
              _scopeDismissed = true;
            }
            _clearTransientFilters();
          }),
          builder: (context, state) {
            final scope = _scopeFor(state);
            final loaded = scope == null
                ? state.activities
                : state.activities
                      .where(scope.includes)
                      .toList(growable: false);
            final filter = scope == null ? _mainFilter : _scopedFilter;
            final body = _buildBody(
              context,
              state,
              loaded,
              scope: scope,
              filter: filter,
            );
            return ResponsiveContainer(
              child: CustomScrollView(
                key: const ValueKey('activity-feed-viewport'),
                semanticChildCount: body.eventCount,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (scope == null)
                          const CartoonPageBanner(
                            eyebrow: 'Your journey',
                            title: 'Every commit tells a story',
                            subtitle: 'Pick up where your open-source adventure left off.',
                            icon: Icons.rocket_launch_rounded,
                            accent: Color(0xFF008F86),
                          )
                        else
                          StatusMessageCard(
                            icon: Icons.folder_open_rounded,
                            message:
                                'Showing loaded activity for ${scope.repository}.',
                            actionLabel: 'Clear repository filter',
                            onAction: () => _clearRepository(scope),
                          ),
                        AppSpacing.vSpaceLg,
                        ActivityHeader(
                          source: _source(state),
                          selected: filter,
                          onChanged: loaded.isNotEmpty && _detailsAllowed(state)
                              ? (value) => _applyFilter(
                                  context,
                                  value,
                                  scope: scope,
                                  owner: _activityAccount(state),
                                )
                              : null,
                        ),
                        if (_detailsAllowed(state) && loaded.isNotEmpty) ...[
                          AppSpacing.vSpaceSm,
                          ActivityDateFilterButton(
                            selected: _dateFilter,
                            onOpened: () {
                              if (_searchFocus.hasFocus) _searchFocus.unfocus();
                            },
                            onSelected: (value) => _applyDateFilter(
                              context,
                              value,
                              owner: _activityAccount(state),
                              scope: scope,
                            ),
                          ),
                          AppSpacing.vSpaceSm,
                          if (_dateFilter != ActivityDateFilter.all) ...[
                            Text(
                              _dateFilter == ActivityDateFilter.unreported
                                  ? 'Only events without a reported date.'
                                  : 'Uses local calendar dates. Undated events are excluded.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            AppSpacing.vSpaceXs,
                          ],
                          TextField(
                            controller: _searchController,
                            focusNode: _searchFocus,
                            // A pasted GitHub repository path and reference
                            // can exceed 100 characters before its fragment.
                            maxLength: 512,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              labelText: 'Search loaded activities',
                              hintText: 'Title, repository, or number',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear activity search',
                                      focusNode: _clearSearchFocus,
                                      onPressed: () {
                                        final hadClearFocus =
                                            _clearSearchFocus.hasPrimaryFocus;
                                        setState(_clearSearch);
                                        // Restore keyboard focus, but don't
                                        // reopen a dismissed touch keyboard.
                                        if (hadClearFocus) {
                                          _searchFocus.requestFocus();
                                        }
                                      },
                                      icon: const Icon(Icons.clear_rounded),
                                    ),
                              counterText: '',
                            ),
                            onChanged: (query) =>
                                setState(() => _query = query),
                          ),
                        ],
                        AppSpacing.vSpaceLg,
                        if (state.isConnected && state.isActivitySaved) ...[
                          _savedActivityNotice(context, state),
                          AppSpacing.vSpaceMd,
                        ],
                        ...body.details,
                      ],
                    ),
                  ),
                  ?body.timeline,
                  SliverToBoxAdapter(child: AppSpacing.vSpaceXl),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _savedActivityNotice(BuildContext context, IntegrationState state) {
    final busy = state.isBusy;
    final expected = context.read<IntegrationBloc>().connectedActionScope;
    // The last failure remains useful after the request finishes, not while
    // the app is actively checking again.
    final failure = busy ? null : state.activityFailure;
    final message = switch ((busy, failure)) {
      (true, _) => 'Checking GitHub for updates. Showing saved activity.',
      (false, final previous?) =>
        '${failureMessage(previous)} Showing saved activity.',
      _ => 'Showing saved activity. Refresh to check for updates.',
    };
    return Semantics(
      liveRegion: true,
      child: StatusMessageCard(
        icon: busy ? Icons.hourglass_top_rounded : Icons.cloud_off_rounded,
        message: message,
        isError: failure != null,
        actionLabel: busy || expected == null
            ? null
            : failure == null
            ? 'Refresh'
            : 'Retry',
        onAction: busy || expected == null
            ? null
            : () => _refresh(context, expected),
      ),
    );
  }

  void _refresh(BuildContext context, ConnectedAccountActionScope? expected) {
    final integration = context.read<IntegrationBloc>();
    if (expected == null ||
        integration.connectedActionScope != expected ||
        integration.state.isBusy) {
      return;
    }
    integration.add(const IntegrationDataRefreshRequested());
  }

  _ActivityContent _buildBody(
    BuildContext context,
    IntegrationState state,
    List<DeveloperActivity> loaded, {
    required RepositoryActivityScope? scope,
    required ActivityFilter filter,
  }) {
    if (!state.isConnected) {
      return _buildDisconnected(context, state);
    }

    // The first sync has no rows to fall back to. Announce its result
    // separately from a provider-confirmed empty feed.
    if (!state.hasActivitySnapshot) {
      final failure = state.isBusy ? null : state.activityFailure;
      final expected = context.read<IntegrationBloc>().connectedActionScope;
      final canRetry = failure != null && expected != null;
      return _ActivityContent(
        details: [
          Semantics(
            liveRegion: true,
            child: StatusMessageCard(
              icon: failure == null
                  ? Icons.stream_rounded
                  : Icons.error_outline_rounded,
              message: failure == null
                  ? 'Loading recent GitHub activity…'
                  : failureMessage(failure),
              isError: failure != null,
              actionLabel: canRetry ? 'Retry' : null,
              onAction: canRetry ? () => _refresh(context, expected) : null,
            ),
          ),
        ],
      );
    }

    if (loaded.isEmpty) {
      if (scope != null) {
        return const _ActivityContent(
          details: [
            StatusMessageCard(
              icon: Icons.inbox_rounded,
              message:
                  'No loaded public activity for this repository. '
                  'Only events from your recent activity sync are shown.',
            ),
          ],
        );
      }
      return _ActivityContent(
        details: [
          StatusMessageCard(
            icon: Icons.inbox_rounded,
            message: state.isActivitySaved
                ? 'No public activity was present at the last successful sync.'
                : 'No recent public activity found. GitHub may still be '
                      'processing your latest events.',
          ),
        ],
      );
    }

    final terms = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .toList(growable: false);
    final referencePattern = RegExp(
      r'^(?:([a-z0-9_.-]+/[a-z0-9_.-]+))?(#[0-9]+)$',
    );
    final linkPattern = RegExp(
      r'^https://github\.com/([a-z0-9_.-]+/[a-z0-9_.-]+)/(issues|pull)/'
      r'([1-9][0-9]*)(/(?:files|commits|checks))?/?(?:[?#]\S*)?$',
    );
    final references = <RegExpMatch>[];
    final words = <String>[];
    for (final term in terms) {
      var reference = referencePattern.firstMatch(term);
      if (reference == null) {
        final link = linkPattern.firstMatch(term);
        // A tab is part of a pull-request URL only, never an issue URL.
        if (link != null &&
            (link.group(4) == null || link.group(2) == 'pull')) {
          reference = link;
        }
      }
      if (reference == null) {
        words.add(term);
      } else {
        references.add(reference);
      }
    }
    final now = DateTime.now();
    final items = loaded
        .where((activity) {
          if (!filter.matches(activityTypeFromDomain(activity.type)) ||
              !_dateFilter.matches(activity, now: now)) {
            return false;
          }
          if (terms.isEmpty) return true;
          final title = activity.title.toLowerCase();
          final repository = activity.repository.toLowerCase();
          final number = activity.identifier?.trim().toLowerCase() ?? '';
          // Match a GitHub reference, not a substring or a title mention.
          // An attached owner/repo qualifier must match the whole repository.
          if (!references.every((reference) {
            final qualifier = reference.group(1);
            if (qualifier != null && repository != qualifier) return false;
            if (reference.groupCount == 2) return number == reference.group(2);
            if (number != '#${reference.group(3)}') return false;
            return switch (activity.type) {
              DeveloperActivityType.issueOpened ||
              DeveloperActivityType.issueClosed ||
              DeveloperActivityType.issueCommented =>
                reference.group(2) == 'issues',
              DeveloperActivityType.pullRequestOpened ||
              DeveloperActivityType.pullRequestClosed ||
              DeveloperActivityType.pullRequestMerged ||
              DeveloperActivityType.pullRequestReviewed =>
                reference.group(2) == 'pull',
              _ => false,
            };
          })) {
            return false;
          }
          return words.every(
            (term) =>
                title.contains(term) ||
                repository.contains(term) ||
                number.contains(term),
          );
        })
        .map(ActivityItemData.fromDomain)
        .toList(growable: false);

    final owner = _activityAccount(state);
    void resetActivityFilters() => _applyFilter(
      context,
      ActivityFilter.all,
      scope: scope,
      owner: owner,
      resetFilters: true,
    );

    if (items.isEmpty) {
      return _ActivityContent(
        details: [
          StatusMessageCard(
            icon: Icons.filter_alt_off_rounded,
            announceMessage: true,
            message: switch ((terms.isNotEmpty, _dateFilter, filter)) {
              (true, _, _) =>
                'No loaded activities match your search and filters.',
              (false, ActivityDateFilter.all, _) =>
                'No ${filter.label} activity in your recent events. Try another filter.',
              (false, _, ActivityFilter.all) =>
                'No loaded activities match the selected date filter.',
              _ => 'No loaded activities match the selected type and date filters.',
            },
            actionLabel: scope != null && _dateFilter == ActivityDateFilter.all
                ? 'Reset search and type'
                : 'Reset activity filters',
            actionFocusNode: _resetFiltersFocus,
            onAction: resetActivityFilters,
          ),
        ],
      );
    }

    final hasFilters =
        terms.isNotEmpty ||
        filter != ActivityFilter.all ||
        _dateFilter != ActivityDateFilter.all;
    final appSessionActive = context.select<AuthBloc, bool>(
      (bloc) => bloc.state is AuthAuthenticated,
    );
    return _ActivityContent(
      details: [
        Semantics(
          liveRegion: true,
          child: Text(
            '${items.length} of ${loaded.length} loaded '
            '${loaded.length == 1 ? 'activity' : 'activities'}',
            style: AppTypography.bodySmall,
          ),
        ),
        if (hasFilters && _detailsAllowed(state))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              focusNode: _resetFiltersFocus,
              onPressed: resetActivityFilters,
              child: const Text('Reset activity filters'),
            ),
          ),
        AppSpacing.vSpaceMd,
        if (scope == null) ...[
          const ActivityMilestonesCard(),
          AppSpacing.vSpaceLg,
        ],
      ],
      timeline: ActivityTimeline(
        items: items,
        onDetails: !appSessionActive || owner == null || !_detailsAllowed(state)
            ? null
            : (item) => _showDetails(context, owner, item),
      ),
      eventCount: items.length,
    );
  }

  _ActivityContent _buildDisconnected(
    BuildContext context,
    IntegrationState state,
  ) {
    if (state.phase == IntegrationPhase.connecting) {
      return const _ActivityContent(details: [GitHubAuthorizationPromptCard()]);
    }

    return _ActivityContent(
      details: [
        const GithubConnectCallout(
          title: 'CONNECT GITHUB',
          message:
              'Link your account to turn this preview into your real '
              'contribution timeline.',
          icon: Icons.timeline_rounded,
        ),
        AppSpacing.vSpaceMd,
        const SampleDataBanner(),
        AppSpacing.vSpaceMd,
      ],
      timeline: const ActivityTimelinePlaceholder(),
      eventCount: ActivityTimelinePlaceholder.sampleActivities.length,
    );
  }
}

/// Static controls keep their normal box layout while the event rows live in
/// the same scroll viewport as a separately lazy sliver.
class _ActivityContent {
  const _ActivityContent({
    required this.details,
    this.timeline,
    this.eventCount = 0,
  });

  final List<Widget> details;
  final Widget? timeline;
  final int eventCount;
}
