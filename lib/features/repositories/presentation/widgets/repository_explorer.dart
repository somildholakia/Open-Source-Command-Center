import 'package:flutter/material.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../domain/entities/repository.dart';
import 'repository_list.dart';

/// Explores the already-loaded provider page, including during offline use.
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
  var _limit = 10;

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
      _limit = 10;
    });
  }

  @override
  Widget build(BuildContext context) {
    final repositories = widget.repositories;
    if (!_expanded || repositories.length <= 3) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RepositoryList(repositories: repositories),
          if (repositories.length > 3)
            TextButton.icon(
              onPressed: _toggle,
              icon: const Icon(Icons.search_rounded),
              label: Text('Explore ${repositories.length} loaded repositories'),
            ),
        ],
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _search,
          onChanged: (_) => setState(() => _limit = 10),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Search loaded repositories',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () => setState(() {
                      _search.clear();
                      _limit = 10;
                    }),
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
                onSelected: (_) => setState(() {
                  _order = option;
                  _limit = 10;
                }),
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
        RepositoryList(repositories: matches, maxItems: _limit),
        if (matches.length > _limit)
          TextButton(
            onPressed: () => setState(() => _limit += 10),
            child: const Text('Show more repositories'),
          ),
        TextButton(
          onPressed: _toggle,
          child: const Text('Back to recent repositories'),
        ),
      ],
    );
  }
}
