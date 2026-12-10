import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/repository.dart';
import 'repository_list.dart';

/// Sliver for exploring already-loaded repositories in the caller’s viewport.
/// Never fetches extra pages or presents this subset as the user's full catalog.
class RepositoryExplorer extends StatefulWidget {
  const RepositoryExplorer({
    super.key,
    required this.repositories,
    this.onViewActivity,
    this.standalone = false,
  });

  final List<Repository> repositories;

  /// A full route opens directly to search and filters, even for a small page.
  /// Home retains its own collapsible recent-repositories preview.
  final bool standalone;
  final Future<void> Function(Repository)? onViewActivity;

  @override
  State<RepositoryExplorer> createState() => _RepositoryExplorerState();
}

enum _Order { recent, stars, name }

enum _Visibility {
  any('Any visibility'),
  public('Public only'),
  private('Private only');

  const _Visibility(this.label);
  final String label;

  bool accepts(Repository repository) => switch (this) {
    any => true,
    public => !repository.isPrivate,
    private => repository.isPrivate,
  };
}

enum _Kind {
  any('Any type'),
  original('Originals only'),
  fork('Forks only');

  const _Kind(this.label);
  final String label;

  bool accepts(Repository repository) => switch (this) {
    any => true,
    original => !repository.isFork,
    fork => repository.isFork,
  };
}

typedef _RepositoryFilters = ({_Visibility visibility, _Kind kind});
const _noFilters = (visibility: _Visibility.any, kind: _Kind.any);

class _RepositoryExplorerState extends State<RepositoryExplorer> {
  // A device display preference only. Search terms and account data never
  // leave the screen through this key.
  static const _sortKey = 'repository_explorer_sort_v1';
  static const _previewLimit = 3;
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'Repository search');
  final _clearSearchFocus = FocusNode(debugLabel: 'Clear repository search');
  final _filterButtonFocus = FocusNode(debugLabel: 'Repository filters');
  final _exploreFocus = FocusNode(debugLabel: 'Explore repositories');
  final _recentFocus = FocusNode(debugLabel: 'Recent repositories');
  var _expanded = false;
  var _order = _Order.recent;
  var _hasChosenOrder = false;
  var _activityOpen = false;
  var _filterDialogOpen = false;
  _RepositoryFilters _filters = _noFilters;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreOrder());
  }

  Future<void> _restoreOrder() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.get(_sortKey);
      final restored = _Order.values.firstWhere(
        (option) => option.name == saved,
        orElse: () => _Order.recent,
      );
      // A late disk read must not override a choice already made on screen.
      if (!mounted || _hasChosenOrder || restored == _order) return;
      setState(() => _order = restored);
    } catch (_) {
      // A preferences failure should not prevent exploring the loaded data.
    }
  }

  void _chooseOrder(_Order order) {
    _hasChosenOrder = true;
    setState(() => _order = order);
    unawaited(_saveOrder(order));
  }

  Future<void> _saveOrder(_Order order) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      // A newer choice made while preferences loaded takes precedence.
      if (_order != order) return;
      await preferences.setString(_sortKey, order.name);
    } catch (_) {
      // The current selection continues to work for this visit.
    }
  }

  @override
  void dispose() {
    _filterButtonFocus.dispose();
    _exploreFocus.dispose();
    _recentFocus.dispose();
    _searchFocus.dispose();
    _clearSearchFocus.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _openActivity(Repository repository) async {
    final open = widget.onViewActivity;
    if (open == null || _activityOpen) return;
    _activityOpen = true;
    try {
      // Close an active search keyboard, but keep focus history for the
      // repository action that was activated with a keyboard.
      if (_searchFocus.hasFocus) _searchFocus.unfocus();
      await open(repository);
    } finally {
      _activityOpen = false;
    }
  }

  Future<void> _editFilters() async {
    if (_filterDialogOpen) return;
    _filterDialogOpen = true;
    try {
      // Transfer focus from search before opening the dialog so the route
      // restores focus to this button, not the soft keyboard, on dismissal.
      _filterButtonFocus.requestFocus();
      final selection = await showDialog<_RepositoryFilters>(
        context: context,
        builder: (_) => _RepositoryFilterDialog(initial: _filters),
      );
      // The explorer is keyed to its connected account. An old account's
      // dialog can never apply its local selection to a replacement explorer.
      if (!mounted || selection == null || selection == _filters) return;
      setState(() => _filters = selection);
    } finally {
      _filterDialogOpen = false;
    }
  }

  void _clearFilters(_RepositoryFilters next, {bool resetSearch = false}) {
    // The clear button can disappear with its criteria. Move keyboard
    // focus to the stable control instead of losing it to the route.
    _filterButtonFocus.requestFocus();
    setState(() {
      if (resetSearch) _search.clear();
      _filters = next;
    });
  }

  void _toggle() {
    final next = !_expanded;
    final from = next ? _exploreFocus : _recentFocus;
    final to = next ? _recentFocus : _exploreFocus;
    final restoreFocus = from.hasPrimaryFocus;
    setState(() {
      _expanded = next;
      _search.clear();
      _filters = _noFilters;
    });
    if (!restoreFocus) return;
    // The alternate control lives in a different sliver. Move focus only
    // after it is mounted, not to the disappearing control or to a text field.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _expanded != next) return;
      final target = to.context;
      if (target == null || !target.mounted) return;
      to.requestFocus();
      unawaited(Scrollable.ensureVisible(target));
    });
  }

  @override
  Widget build(BuildContext context) {
    final repositories = widget.repositories;
    final hasExpandedView = repositories.length > _previewLimit;
    final openActivity = widget.onViewActivity == null ? null : _openActivity;
    if (!widget.standalone && (!_expanded || !hasExpandedView)) {
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RepositoryList(
              repositories: repositories,
              maxItems: _previewLimit,
              // Small accounts have no expanded result to open instead.
              onViewActivity: hasExpandedView ? null : openActivity,
            ),
            if (hasExpandedView)
              TextButton.icon(
                onPressed: _toggle,
                focusNode: _exploreFocus,
                style: _buttonStyle,
                icon: const Icon(Icons.search_rounded),
                label: Text(
                  'Explore ${repositories.length} loaded repositories',
                ),
              ),
          ],
        ),
      );
    }
    final terms = _search.text.toLowerCase().trim().split(RegExp(r'\s+'));
    final activeFilters = [
      if (_filters.visibility != _Visibility.any) _filters.visibility.label,
      if (_filters.kind != _Kind.any) _filters.kind.label,
    ];
    final matches = repositories.where((repo) {
      if (!_filters.visibility.accepts(repo) || !_filters.kind.accepts(repo)) {
        return false;
      }
      final haystack = [
        repo.fullName,
        repo.name,
        repo.owner,
        repo.language,
        repo.description,
      ].join(' ').toLowerCase();
      return terms.every((term) {
        if (term.startsWith('http://') || term.startsWith('https://')) {
          final reference = _githubRepositoryReference(term);
          return reference != null && repo.fullName.toLowerCase() == reference;
        }
        const prefix = 'branch:';
        if (!term.startsWith(prefix)) return haystack.contains(term);
        final branch = term.substring(prefix.length);
        return branch.isNotEmpty && repo.defaultBranch.toLowerCase() == branch;
      });
    }).toList();
    if (_order != _Order.recent) {
      matches.sort((a, b) {
        if (_order == _Order.stars) {
          final stars = (b.stars ?? -1).compareTo(a.stars ?? -1);
          if (stars != 0) return stars;
        }
        return a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
      });
    }
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!widget.standalone)
                TextButton.icon(
                  onPressed: _toggle,
                  focusNode: _recentFocus,
                  style: _buttonStyle,
                  icon: const Icon(Icons.arrow_back_rounded),
                  label: const Text('Back to recent repositories'),
                ),
              TextField(
                controller: _search,
                focusNode: _searchFocus,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Search loaded repositories',
                  hintText: 'Name, language, or branch:main',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          focusNode: _clearSearchFocus,
                          onPressed: () {
                            final hadClearFocus =
                                _clearSearchFocus.hasPrimaryFocus;
                            setState(_search.clear);
                            // Return keyboard focus without reopening a
                            // dismissed soft keyboard on a touch clear.
                            if (hadClearFocus) _searchFocus.requestFocus();
                          },
                          icon: const Icon(Icons.clear_rounded),
                        ),
                ),
              ),
              AppSpacing.vSpaceSm,
              Wrap(
                spacing: 6,
                children: [
                  for (final option in _Order.values)
                    ChoiceChip(
                      label: Text(switch (option) {
                        _Order.recent => 'Recent',
                        _Order.stars => 'Most stars',
                        _Order.name => 'A–Z',
                      }),
                      selected: option == _order,
                      onSelected: (_) => _chooseOrder(option),
                    ),
                ],
              ),
              AppSpacing.vSpaceSm,
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                children: [
                  OutlinedButton.icon(
                    onPressed: _editFilters,
                    focusNode: _filterButtonFocus,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    icon: const Icon(Icons.filter_list_rounded),
                    label: const Text('Filter repositories'),
                  ),
                  if (activeFilters.isNotEmpty)
                    TextButton(
                      onPressed: () => _clearFilters(_noFilters),
                      style: _buttonStyle,
                      child: const Text('Clear repository filters'),
                    ),
                ],
              ),
              if (activeFilters.length == 2)
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    TextButton(
                      onPressed: () => _clearFilters((
                        visibility: _Visibility.any,
                        kind: _filters.kind,
                      )),
                      style: _buttonStyle,
                      child: const Text('Clear visibility filter'),
                    ),
                    TextButton(
                      onPressed: () => _clearFilters((
                        visibility: _filters.visibility,
                        kind: _Kind.any,
                      )),
                      style: _buttonStyle,
                      child: const Text('Clear repository type filter'),
                    ),
                  ],
                ),
              AppSpacing.vSpaceXs,
              if (activeFilters.isNotEmpty)
                Semantics(
                  container: true,
                  child: Text('Filters: ${activeFilters.join(', ')}'),
                ),
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  matches.isEmpty
                      ? activeFilters.isEmpty
                            ? 'No matches in the loaded list. Try another name, description, or language.'
                            : 'No matches in the loaded list. Change the search or clear filters.'
                      : '${matches.length} of ${repositories.length} loaded repositories',
                ),
              ),
              if (matches.isEmpty &&
                  (_search.text.trim().isNotEmpty || activeFilters.isNotEmpty))
                TextButton(
                  onPressed: () => _clearFilters(_noFilters, resetSearch: true),
                  style: _buttonStyle,
                  child: const Text('Reset repository search and filters'),
                ),
              AppSpacing.vSpaceSm,
            ],
          ),
        ),
        SliverList.separated(
          itemBuilder: (context, index) {
            final repository = matches[index];
            return RepositoryCard(
              key: ValueKey(repository.id),
              repository: repository,
              onViewActivity: openActivity == null
                  ? null
                  : () => openActivity(repository),
            );
          },
          separatorBuilder: (_, _) => AppSpacing.vSpaceSm,
          itemCount: matches.length,
        ),
      ],
    );
  }

  static String? _githubRepositoryReference(String term) {
    final uri = Uri.tryParse(term);
    if (uri == null || uri.scheme != 'https' || uri.authority != 'github.com') {
      return null;
    }
    final match = _repositoryPath.firstMatch(uri.path);
    if (match == null) return null;
    return '${match[1]}/${match[2]}';
  }

  static final _repositoryPath = RegExp(r'^/([a-z0-9-]+)/([a-z0-9_.-]+)/?$');

  static final _buttonStyle = TextButton.styleFrom(
    minimumSize: const Size(48, 48),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
}

class _RepositoryFilterDialog extends StatefulWidget {
  const _RepositoryFilterDialog({required this.initial});

  final _RepositoryFilters initial;

  @override
  State<_RepositoryFilterDialog> createState() =>
      _RepositoryFilterDialogState();
}

class _RepositoryFilterDialogState extends State<_RepositoryFilterDialog> {
  late var _selection = widget.initial;

  @override
  Widget build(BuildContext context) {
    final actionSize = const Size(48, 48);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      scrollable: true,
      title: const Text('Filter loaded repositories'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Only changes what you see in the loaded list.'),
          AppSpacing.vSpaceMd,
          Semantics(header: true, child: const Text('Visibility')),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              for (final option in _Visibility.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: _selection.visibility == option,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(
                    () => _selection = (
                      visibility: option,
                      kind: _selection.kind,
                    ),
                  ),
                ),
            ],
          ),
          AppSpacing.vSpaceSm,
          Semantics(header: true, child: const Text('Repository type')),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: [
              for (final option in _Kind.values)
                ChoiceChip(
                  label: Text(option.label),
                  selected: _selection.kind == option,
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onSelected: (_) => setState(
                    () => _selection = (
                      visibility: _selection.visibility,
                      kind: option,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          style: TextButton.styleFrom(minimumSize: actionSize),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: actionSize),
          onPressed: () => Navigator.of(context).pop(_selection),
          child: const Text('Apply filters'),
        ),
      ],
    );
  }
}
