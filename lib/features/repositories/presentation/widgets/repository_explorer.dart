import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/repository.dart';
import 'repository_list.dart';

/// Sliver for exploring already-loaded repositories in Home's own viewport.
/// Never fetches extra pages or presents this subset as the user's full catalog.
class RepositoryExplorer extends StatefulWidget {
  const RepositoryExplorer({
    super.key,
    required this.repositories,
    this.onViewActivity,
  });

  final List<Repository> repositories;
  final Future<void> Function(Repository)? onViewActivity;

  @override
  State<RepositoryExplorer> createState() => _RepositoryExplorerState();
}

enum _Order { recent, stars, name }

class _RepositoryExplorerState extends State<RepositoryExplorer> {
  // A device display preference only. Search terms and account data never
  // leave the screen through this key.
  static const _sortKey = 'repository_explorer_sort_v1';
  static const _previewLimit = 3;
  final _search = TextEditingController();
  var _expanded = false;
  var _order = _Order.recent;
  var _hasChosenOrder = false;
  var _activityOpen = false;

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
    _search.dispose();
    super.dispose();
  }

  Future<void> _openActivity(Repository repository) async {
    final open = widget.onViewActivity;
    if (open == null || _activityOpen) return;
    _activityOpen = true;
    try {
      FocusManager.instance.primaryFocus?.unfocus();
      await open(repository);
    } finally {
      _activityOpen = false;
    }
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      _search.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final repositories = widget.repositories;
    final hasExpandedView = repositories.length > _previewLimit;
    final openActivity = widget.onViewActivity == null ? null : _openActivity;
    if (!_expanded || !hasExpandedView) {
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
    final matches = repositories.where((repo) {
      final haystack =
          '${repo.fullName} ${repo.name} ${repo.language} ${repo.description}'
              .toLowerCase();
      return terms.every(haystack.contains);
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
              TextButton.icon(
                onPressed: _toggle,
                style: _buttonStyle,
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Back to recent repositories'),
              ),
              TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Search loaded repositories',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => setState(_search.clear),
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
              Semantics(
                liveRegion: true,
                child: Text(
                  matches.isEmpty
                      ? 'No matching repositories. Try another name, description, or language.'
                      : '${matches.length} of ${repositories.length} loaded repositories',
                ),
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

  static final _buttonStyle = TextButton.styleFrom(
    minimumSize: const Size(48, 48),
    tapTargetSize: MaterialTapTargetSize.padded,
  );
}
