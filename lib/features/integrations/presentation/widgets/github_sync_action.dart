import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/integration_bloc.dart';

/// A deliberate refresh of the shared GitHub snapshot, online or saved.
class GitHubSyncAction extends StatelessWidget {
  const GitHubSyncAction({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocSelector<IntegrationBloc, IntegrationState, (bool, bool)>(
      selector: (state) => (
        state.isConnected &&
            !state.isDisconnecting &&
            state.connection?.providerId == 'github',
        state.isBusy,
      ),
      builder: (context, status) {
        final (connected, busy) = status;
        if (!connected) return const SizedBox.shrink();

        const refreshing = 'Refreshing GitHub data';
        return Semantics(
          liveRegion: busy,
          label: busy ? refreshing : null,
          excludeSemantics: busy,
          child: IconButton(
            tooltip: busy ? refreshing : 'Refresh GitHub data',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: busy
                ? null
                : () => context.read<IntegrationBloc>().add(
                    const IntegrationDataRefreshRequested(),
                  ),
            icon: busy
                ? const ExcludeSemantics(
                    child: SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        );
      },
    );
  }
}
