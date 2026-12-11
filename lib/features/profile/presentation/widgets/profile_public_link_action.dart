import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../auth/presentation/bloc/auth.dart';
import '../../../integrations/presentation/bloc/integration_bloc.dart';

// Build the canonical public URL from the normalized GitHub login, not a
// stored profile URL, app identity, cached profile, or other field.
final _githubLogin = RegExp(r'^[A-Za-z0-9](?:-?[A-Za-z0-9])*$');

Uri? _publicProfile(IntegrationState state) {
  if (!state.isConnected ||
      state.isDisconnecting ||
      state.needsDisconnectRetry) {
    return null;
  }
  final account = state.connection?.account;
  if (account == null || account.providerId != 'github') return null;
  final login = account.username;
  if (login.length > 39 || _githubLogin.stringMatch(login) != login) {
    return null;
  }
  return Uri.https('github.com', '/$login');
}

String? _sessionId(AuthState state) =>
    state is AuthSessionState && state is! AuthSigningOut
    ? state.user.uid
    : null;

/// Reviews exactly one public URL before explicitly copying it on-device.
class ProfilePublicLinkAction extends StatefulWidget {
  const ProfilePublicLinkAction({super.key});

  @override
  State<ProfilePublicLinkAction> createState() =>
      _ProfilePublicLinkActionState();
}

class _ProfilePublicLinkActionState extends State<ProfilePublicLinkAction> {
  bool _dialogOpen = false;

  Future<void> _showPreview(Uri profile, String sessionId) async {
    final integration = context.read<IntegrationBloc>();
    final auth = context.read<AuthBloc>();
    if (_dialogOpen ||
        _publicProfile(integration.state) != profile ||
        _sessionId(auth.state) != sessionId) {
      return;
    }
    _dialogOpen = true;
    try {
      await showDialog<void>(
        context: context,
        builder: (_) => _PublicProfileDialog(
          integration: integration,
          auth: auth,
          profile: profile,
          sessionId: sessionId,
        ),
      );
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.select(
      (IntegrationBloc bloc) => _publicProfile(bloc.state),
    );
    final sessionId = context.select((AuthBloc bloc) => _sessionId(bloc.state));
    if (profile == null || sessionId == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => _showPreview(profile, sessionId),
          icon: const Icon(Icons.share_outlined),
          label: const Text(
            'Share GitHub profile',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class _PublicProfileDialog extends StatefulWidget {
  const _PublicProfileDialog({
    required this.integration,
    required this.auth,
    required this.profile,
    required this.sessionId,
  });

  final IntegrationBloc integration;
  final AuthBloc auth;
  final Uri profile;
  final String sessionId;

  @override
  State<_PublicProfileDialog> createState() => _PublicProfileDialogState();
}

class _PublicProfileDialogState extends State<_PublicProfileDialog> {
  bool _invalidated = false;
  bool _copying = false;
  String? _status;

  bool get _current =>
      !_invalidated &&
      _publicProfile(widget.integration.state) == widget.profile &&
      _sessionId(widget.auth.state) == widget.sessionId;

  void _invalidate() {
    if (!_invalidated) setState(() => _invalidated = true);
  }

  Future<void> _copy() async {
    if (!_current || _copying) return;
    setState(() {
      _copying = true;
      _status = 'Copying public link…';
    });
    var status = 'Public GitHub link copied.';
    try {
      await Clipboard.setData(ClipboardData(text: widget.profile.toString()));
    } on PlatformException {
      status = 'Could not copy. Select the link to copy it.';
    } on MissingPluginException {
      status = 'Could not copy. Select the link to copy it.';
    }
    if (!mounted || !_current) return;
    setState(() {
      _copying = false;
      _status = status;
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return MultiBlocListener(
      listeners: [
        BlocListener<IntegrationBloc, IntegrationState>(
          bloc: widget.integration,
          listenWhen: (_, next) => _publicProfile(next) != widget.profile,
          listener: (_, _) => _invalidate(),
        ),
        BlocListener<AuthBloc, AuthState>(
          bloc: widget.auth,
          listenWhen: (_, next) => _sessionId(next) != widget.sessionId,
          listener: (_, _) => _invalidate(),
        ),
      ],
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        scrollable: true,
        title: const Text('Share public GitHub profile'),
        content: current
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Only this public link will be copied. Nothing is sent.',
                  ),
                  AppSpacing.vSpaceSm,
                  SelectableText(widget.profile.toString()),
                  if (_status case final status?) ...[
                    AppSpacing.vSpaceSm,
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Text(status),
                    ),
                  ],
                ],
              )
            : Semantics(
                liveRegion: true,
                child: const Text(
                  'This public GitHub link is no longer available.',
                ),
              ),
        actions: [
          TextButton(
            autofocus: true,
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () {
              if (!context.mounted ||
                  ModalRoute.of(context)?.isCurrent != true) {
                return;
              }
              Navigator.of(context).pop();
            },
            child: const Text('Close'),
          ),
          if (current)
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _copying ? null : _copy,
              child: const Text('Copy public link'),
            ),
        ],
      ),
    );
  }
}
