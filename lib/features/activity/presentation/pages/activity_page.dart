import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/developer_activity.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/sample_data_banner.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../integrations/presentation/widgets/github_authorization_prompt_card.dart';
import '../../../integrations/presentation/widgets/github_connect_callout.dart';
import '../../../integrations/presentation/widgets/github_sync_action.dart';
import '../repository_activity_scope.dart';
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
/// Repository, search and type filters use only loaded events and never request more.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key, this.repositoryScope});

  final RepositoryActivityScope? repositoryScope;

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  ActivityFilter _filter = ActivityFilter.all;
  final _searchController = TextEditingController();
  String _query = '';
  bool _scopeDismissed = false;

  @override
  void didUpdateWidget(covariant ActivityPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repositoryScope != widget.repositoryScope) {
      _scopeDismissed = false;
      _clearSearchAndType();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearchAndType() {
    _searchController.clear();
    _query = '';
    _filter = ActivityFilter.all;
  }

  void _resetFilters() => setState(_clearSearchAndType);

  void _clearRepository() => setState(() => _scopeDismissed = true);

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

  @override
  void initState() {
    super.initState();

    // Reconcile the activity tab with the persisted GitHub session. This is
    // intentionally limited to terminal states: do not interrupt an active
    // device authorization or duplicate an already-running startup restore.
    final integration = context.read<IntegrationBloc>();
    if (integration.state.phase == IntegrationPhase.disconnected ||
        integration.state.phase == IntegrationPhase.error) {
      integration.add(const IntegrationStarted());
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
            _clearSearchAndType();
          }),
          builder: (context, state) {
            final scope = _scopeFor(state);
            final loaded = scope == null
                ? state.activities
                : state.activities
                      .where(scope.includes)
                      .toList(growable: false);
            final body = _buildBody(context, state, loaded, scope: scope);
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
                            onAction: _clearRepository,
                          ),
                        AppSpacing.vSpaceLg,
                        ActivityHeader(
                          source: _source(state),
                          selected: _filter,
                          onChanged: loaded.isNotEmpty && state.isConnected
                              ? (filter) => setState(() => _filter = filter)
                              : null,
                        ),
                        if (state.isConnected && loaded.isNotEmpty) ...[
                          AppSpacing.vSpaceSm,
                          TextField(
                            controller: _searchController,
                            maxLength: 100,
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              labelText: 'Search loaded activities',
                              hintText: 'Title, repository, or number',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear activity search',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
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
                          StatusMessageCard(
                            icon: Icons.cloud_off_rounded,
                            message: state.activityFailure == null
                                ? 'Showing saved activity while checking for updates.'
                                : '${failureMessage(state.activityFailure!)} Showing saved activity.',
                            isError: state.activityFailure != null,
                            actionLabel: state.isBusy
                                ? null
                                : state.activityFailure == null
                                ? 'Refresh'
                                : 'Retry',
                            onAction: state.isBusy
                                ? null
                                : () => _refresh(context),
                          ),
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

  void _refresh(BuildContext context) {
    context.read<IntegrationBloc>().add(
      const IntegrationDataRefreshRequested(),
    );
  }

  _ActivityContent _buildBody(
    BuildContext context,
    IntegrationState state,
    List<DeveloperActivity> loaded, {
    required RepositoryActivityScope? scope,
  }) {
    if (!state.isConnected) {
      return _buildDisconnected(context, state);
    }

    // Connected: first load, failure with nothing cached, empty, or data.
    if (!state.hasActivitySnapshot &&
        (state.isBusy || state.activityFailure == null)) {
      return const _ActivityContent(
        details: [
          StatusMessageCard(
            icon: Icons.stream_rounded,
            message: 'Loading recent GitHub activity…',
          ),
        ],
      );
    }

    if (!state.hasActivitySnapshot && state.activityFailure != null) {
      return _ActivityContent(
        details: [
          StatusMessageCard(
            icon: Icons.error_outline_rounded,
            message: failureMessage(state.activityFailure!),
            isError: true,
            actionLabel: 'Retry',
            onAction: () => _refresh(context),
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
    final items = loaded
        .where((activity) {
          if (!_filter.matches(activityTypeFromDomain(activity.type))) {
            return false;
          }
          if (terms.isEmpty) return true;
          final title = activity.title.toLowerCase();
          final repository = activity.repository.toLowerCase();
          final number = activity.identifier?.toLowerCase() ?? '';
          return terms.every(
            (term) =>
                title.contains(term) ||
                repository.contains(term) ||
                number.contains(term),
          );
        })
        .map(ActivityItemData.fromDomain)
        .toList(growable: false);

    if (items.isEmpty) {
      return _ActivityContent(
        details: [
          StatusMessageCard(
            icon: Icons.filter_alt_off_rounded,
            message: terms.isEmpty
                ? 'No ${_filter.label} activity in your recent events. Try another filter.'
                : 'No loaded activities match your search and filters.',
            actionLabel: scope == null
                ? 'Reset activity filters'
                : 'Reset search and type',
            onAction: _resetFilters,
          ),
        ],
      );
    }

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
        AppSpacing.vSpaceMd,
        if (scope == null) ...[
          const ActivityMilestonesCard(),
          AppSpacing.vSpaceLg,
        ],
      ],
      timeline: ActivityTimeline(items: items),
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
