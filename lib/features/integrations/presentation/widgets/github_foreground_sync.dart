import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../auth/presentation/bloc/auth.dart';
import '../bloc/integration_bloc.dart';

/// Bridges a genuine background return to the existing connected sync flow.
/// The BLoC owns retry eligibility and never schedules background work.
class GitHubForegroundSync extends StatefulWidget {
  const GitHubForegroundSync({
    super.key,
    required this.child,
    this.onForegroundReturn,
  });

  final Widget child;

  /// An optional local app action, independent of GitHub retry eligibility.
  final ValueChanged<BuildContext>? onForegroundReturn;

  @override
  State<GitHubForegroundSync> createState() => _GitHubForegroundSyncState();
}

class _GitHubForegroundSyncState extends State<GitHubForegroundSync>
    with WidgetsBindingObserver {
  bool _wasBackgrounded = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _wasBackgrounded = true;
      return;
    }
    if (state == AppLifecycleState.detached) {
      _wasBackgrounded = false;
      return;
    }
    if (state != AppLifecycleState.resumed || !_wasBackgrounded || !mounted) {
      return;
    }
    _wasBackgrounded = false;

    final auth = context.read<AuthBloc>().state;
    if (auth is! AuthAuthenticated || auth.user.uid == 'local-demo') return;
    widget.onForegroundReturn?.call(context);
    context.read<IntegrationBloc>().add(
      const IntegrationForegroundResumeRequested(),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
