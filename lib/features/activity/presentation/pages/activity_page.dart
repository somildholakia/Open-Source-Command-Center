import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/widgets/cartoon_page_banner.dart';
import '../../../../core/widgets/responsive_layout.dart';
import '../../../../core/widgets/sample_data_banner.dart';
import '../../../../core/widgets/status_message_card.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';
import '../../../integrations/presentation/utils/failure_message.dart';
import '../../../integrations/presentation/widgets/github_authorization_prompt_card.dart';
import '../../../integrations/presentation/widgets/github_connect_callout.dart';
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
/// Search and type filters operate only on loaded events and make no requests.
class ActivityPage extends StatefulWidget {
  const ActivityPage({super.key});

  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  ActivityFilter _filter = ActivityFilter.all;
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _query = '';
      _filter = ActivityFilter.all;
    });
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
    return account == null ? null : '${account.providerId}:${account.username}';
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
      ),
      body: SafeArea(
        child: BlocConsumer<IntegrationBloc, IntegrationState>(
          listenWhen: (previous, current) =>
              _activityAccount(previous) != _activityAccount(current),
          listener: (_, _) => _resetFilters(),
          builder: (context, state) {
            return ResponsiveContainer(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CartoonPageBanner(
                      eyebrow: 'Your journey',
                      title: 'Every commit tells a story',
                      subtitle:
                          'Pick up where your open-source adventure left off.',
                      icon: Icons.rocket_launch_rounded,
                      accent: Color(0xFF008F86),
                    ),
                    AppSpacing.vSpaceLg,
                    ActivityHeader(
                      source: _source(state),
                      selected: _filter,
                      onChanged:
                          state.activities.isNotEmpty && state.isConnected
                          ? (filter) => setState(() => _filter = filter)
                          : null,
                    ),
                    if (state.isConnected && state.activities.isNotEmpty) ...[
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
                        onChanged: (query) => setState(() => _query = query),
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
                        onAction: state.isBusy ? null : () => _refresh(context),
                      ),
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

  void _refresh(BuildContext context) {
    context.read<IntegrationBloc>().add(
      const IntegrationDataRefreshRequested(),
    );
  }

  List<Widget> _buildBody(BuildContext context, IntegrationState state) {
    if (!state.isConnected) {
      return _buildDisconnected(context, state);
    }

    // Connected: first load, failure with nothing cached, empty, or data.
    if (!state.hasActivitySnapshot &&
        (state.isBusy || state.activityFailure == null)) {
      return const [
        StatusMessageCard(
          icon: Icons.stream_rounded,
          message: 'Loading recent GitHub activity…',
        ),
      ];
    }

    if (!state.hasActivitySnapshot && state.activityFailure != null) {
      return [
        StatusMessageCard(
          icon: Icons.error_outline_rounded,
          message: failureMessage(state.activityFailure!),
          isError: true,
          actionLabel: 'Retry',
          onAction: () => _refresh(context),
        ),
      ];
    }

    if (state.activities.isEmpty) {
      return [
        StatusMessageCard(
          icon: Icons.inbox_rounded,
          message: state.isActivitySaved
              ? 'No public activity was present at the last successful sync.'
              : 'No recent public activity found. GitHub may still be '
                    'processing your latest events.',
        ),
      ];
    }

    final terms = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .toList(growable: false);
    final items = state.activities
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
      return [
        StatusMessageCard(
          icon: Icons.filter_alt_off_rounded,
          message: terms.isEmpty
              ? 'No ${_filter.label} activity in your recent events. Try another filter.'
              : 'No loaded activities match your search and filters.',
          actionLabel: 'Reset activity filters',
          onAction: _resetFilters,
        ),
      ];
    }

    return [
      Semantics(
        liveRegion: true,
        child: Text(
          '${items.length} of ${state.activities.length} loaded '
          '${state.activities.length == 1 ? 'activity' : 'activities'}',
          style: AppTypography.bodySmall,
        ),
      ),
      AppSpacing.vSpaceMd,
      const ActivityMilestonesCard(),
      AppSpacing.vSpaceLg,
      ActivityTimeline(items: items),
    ];
  }

  List<Widget> _buildDisconnected(
    BuildContext context,
    IntegrationState state,
  ) {
    if (state.phase == IntegrationPhase.connecting) {
      return const [GitHubAuthorizationPromptCard()];
    }

    return [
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
      const ActivityTimelinePlaceholder(),
    ];
  }
}
