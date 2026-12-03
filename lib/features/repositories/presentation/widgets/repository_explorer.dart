import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/repository.dart';
import 'repository_list.dart';

/// Sliver for exploring already-loaded repositories in Home's own viewport.
/// Never fetches extra pages or presents this subset as the user's full catalog.
class RepositoryExplorer extends StatefulWidget {
  const RepositoryExplorer({super.key, required this.repositories});

  final List<Repository> repositories;

  @override
  State<RepositoryExplorer> createState() => _RepositoryExplorerState();
}

enum _Order { recent, stars, name }

class _RepositoryExplorerState extends State<RepositoryExplorer> {
  final _search = TextEditingController();
  var _expanded = false;
  var _order = _Order.recent;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      _search.clear();
      _order = _Order.recent;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repositories = widget.repositories;
    if (!_expanded || repositories.length <= 3) {
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RepositoryList(repositories: repositories),
            if (repositories.length > 3)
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
                      onSelected: (_) => setState(() => _order = option),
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
