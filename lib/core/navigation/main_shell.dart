import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_spacing.dart';
import '../utils/responsive_helper.dart';

/// Route navigation shared by compact phones, tablets, and desktops.
class MainShell extends StatefulWidget {
  final Widget child;

  const MainShell({super.key, required this.child});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final _contentFocus = FocusNode(debugLabel: 'Page content');
  final _tabFocus = {
    for (final tab in _destinations)
      tab.path: FocusNode(debugLabel: 'Navigation: ${tab.label}'),
  };

  @override
  void dispose() {
    _contentFocus.dispose();
    for (final node in _tabFocus.values) {
      node.dispose();
    }
    super.dispose();
  }

  void _moveBetweenRegions() {
    if (_tabFocus.values.any((node) => node.hasFocus)) {
      _contentFocus.requestFocus();
      return;
    }
    final destination = _tabFocus[_selectedPath(context)] ?? _tabFocus['/']!;
    FocusTraversalPolicy.defaultTraversalRequestFocusCallback(
      destination,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final content = Focus(
      focusNode: _contentFocus,
      skipTraversal: true,
      includeSemantics: false,
      child: widget.child,
    );

    return CallbackShortcuts(
      bindings: {
        // Route-local focus scopes can trap Tab in the page. F6 moves between
        // the page and the global tab group, as in other keyboard-first apps.
        const SingleActivator(LogicalKeyboardKey.f6): _moveBetweenRegions,
        const SingleActivator(LogicalKeyboardKey.f6, shift: true):
            _moveBetweenRegions,
      },
      child: context.isTabletOrLarger
          ? Scaffold(
              body: Row(
                children: [
                  _SideNavigation(focusNodes: _tabFocus),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: colorScheme.outline,
                  ),
                  Expanded(
                    // Keep the nested Navigator's route/modal blocking inside
                    // the page. Without a boundary it hides the earlier
                    // sibling rail from the rendered accessibility tree.
                    child: Semantics(
                      container: true,
                      explicitChildNodes: true,
                      child: content,
                    ),
                  ),
                ],
              ),
            )
          : Scaffold(
              body: content,
              bottomNavigationBar: _BottomNavigation(focusNodes: _tabFocus),
            ),
    );
  }
}

typedef _Destination = ({String path, String label, IconData icon});

const _destinations = <_Destination>[
  (path: '/', label: 'Home', icon: Icons.home_rounded),
  (path: '/activity', label: 'Activity', icon: Icons.list_rounded),
  (
    path: '/contributions',
    label: 'Contributions',
    icon: Icons.bar_chart_rounded,
  ),
  (path: '/progress', label: 'Progress', icon: Icons.emoji_events_rounded),
  (path: '/profile', label: 'Profile', icon: Icons.person_rounded),
];

String _selectedPath(BuildContext context) {
  final path = GoRouterState.of(context).uri.path;
  // Profile drill-downs keep their parent destination selected.
  return path == '/settings' || path.startsWith('/profile/')
      ? '/profile'
      : path;
}

class _BottomNavigation extends StatelessWidget {
  const _BottomNavigation({required this.focusNodes});

  final Map<String, FocusNode> focusNodes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = _selectedPath(context);
    return Material(
      color: colors.surface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final labelSize = MediaQuery.textScalerOf(context).scale(12);
              // Avoid packing five large-text controls into a narrow row.
              final split = constraints.maxWidth < 480 && labelSize >= 18;
              Widget row(List<_Destination> entries) => IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final destination in entries)
                      Expanded(
                        child: _DestinationTile(
                          destination: destination,
                          focusNode: focusNodes[destination.path]!,
                          selected: selected == destination.path,
                        ),
                      ),
                  ],
                ),
              );
              return _NavigationSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    row(split ? _destinations.sublist(0, 3) : _destinations),
                    if (split) row(_destinations.sublist(3)),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SideNavigation extends StatelessWidget {
  const _SideNavigation({required this.focusNodes});

  final Map<String, FocusNode> focusNodes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = _selectedPath(context);
    return Material(
      color: colors.surface,
      child: SizedBox(
        width: 112,
        child: SafeArea(
          right: false,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: _NavigationSemantics(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final destination in _destinations)
                        SizedBox(
                          width: double.infinity,
                          child: _DestinationTile(
                            destination: destination,
                            focusNode: focusNodes[destination.path]!,
                            selected: selected == destination.path,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavigationSemantics extends StatelessWidget {
  const _NavigationSemantics({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.tabBar,
      label: 'Main navigation',
      child: child,
    ),
  );
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.destination,
    required this.selected,
    required this.focusNode,
  });

  final _Destination destination;
  final bool selected;
  final FocusNode focusNode;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected
        ? colors.onPrimaryContainer
        : colors.onSurfaceVariant;
    void activate() => context.go(destination.path);

    return Semantics(
      key: ValueKey('navigation-${destination.path}'),
      container: true,
      role: SemanticsRole.tab,
      label: destination.label,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      onTap: activate,
      child: Tooltip(
        message: destination.label,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: activate,
          focusNode: focusNode,
          excludeFromSemantics: true,
          focusColor: colors.secondaryContainer,
          borderRadius: AppSpacing.borderRadiusSm,
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: selected
                            ? colors.primaryContainer
                            : Colors.transparent,
                        borderRadius: AppSpacing.borderRadiusFull,
                        border: Border.all(
                          color: selected ? colors.primary : Colors.transparent,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 1,
                        ),
                        child: Icon(
                          destination.icon,
                          color: foreground,
                          size: 20,
                        ),
                      ),
                    ),
                    AppSpacing.vSpaceXxs,
                    Text(
                      destination.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: selected
                            ? colors.onSurface
                            : colors.onSurfaceVariant,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
