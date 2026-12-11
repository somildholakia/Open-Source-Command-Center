import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import 'core/navigation/app_router.dart';
import 'core/preferences/achievement_notice_preference.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_preference.dart';
import 'features/auth/presentation/bloc/auth.dart';
import 'domain/domain.dart';
import 'features/integrations/presentation/bloc/integration_bloc.dart';
import 'features/integrations/presentation/widgets/github_foreground_sync.dart';
import 'features/progress/presentation/bloc/intelligence_bloc.dart';
import 'features/progress/presentation/widgets/in_app_achievement_notice.dart';
import 'services/firebase/auth_service.dart';
import 'services/firebase/firebase_service.dart';
import 'services/github/github_provider.dart';
import 'services/progression/progression_store.dart';

/// Root application widget.
///
/// Configures theme, routing, and app-level settings.
///
/// Phase 2: also owns the app-scoped [IntegrationBloc] (provider connection
/// state + normalized GitHub data shared across all screens).
///
/// Phase 3: owns the app-scoped [IntelligenceBloc], which turns that normalized
/// data into level, XP, streaks, achievements and quests and is the single
/// source of progression state for every screen.
class App extends StatefulWidget {
  final AuthService? authService;

  /// Overrides the default [GitHubProvider] (used by widget tests to avoid
  /// platform-channel storage; production uses the real provider).
  final DeveloperProvider? developerProvider;

  /// Progression persistence. Production passes the SharedPreferences-backed
  /// store loaded in `main`; tests fall back to an in-memory store.
  final ProgressionStore? progressionStore;

  /// Overrides the local progression clock for deterministic rollover tests.
  final DateTime Function()? progressionClock;

  const App({
    super.key,
    this.authService,
    this.developerProvider,
    this.progressionStore,
    this.progressionClock,
  });

  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> with WidgetsBindingObserver {
  late final GoRouter _router;
  final _authMessenger = GlobalKey<ScaffoldMessengerState>();
  AuthSignOutFailed? _shownSignOutFailure;
  String? _lastConnectedAccountId;
  bool _demoSessionActive = false;
  final _achievementPreference = AchievementNoticePreference();
  final _visibleAchievementNotice = ValueNotifier<EarnedAchievementNotice?>(
    null,
  );
  Timer? _achievementNoticeTimer;
  IntegrationState? _previousIntegration;
  ({String sessionId, String accountId})? _achievementBaseline;
  int _foregroundRevision = 0;

  bool get _isForeground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    _router = AppRouter.createRouter();
    _loadTheme();
    WidgetsBinding.instance.addObserver(this);
    _achievementPreference.addListener(_onAchievementPreferenceChanged);
    unawaited(_achievementPreference.load());
  }

  Future<void> _loadTheme() async {
    final mode = await ThemePreference.getThemeMode();
    ThemePreference.notifier.value = mode;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _achievementNoticeTimer?.cancel();
    _achievementPreference.dispose();
    _visibleAchievementNotice.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _foregroundRevision++;
      _dismissAchievementNotice();
    }
  }

  void _dismissAchievementNotice() {
    _achievementNoticeTimer?.cancel();
    _visibleAchievementNotice.value = null;
  }

  void _resetAchievementSession() {
    _achievementBaseline = null;
    _dismissAchievementNotice();
  }

  void _onAchievementPreferenceChanged() {
    if (!_achievementPreference.allowsNotice) _dismissAchievementNotice();
  }

  ({String sessionId, String accountId})? _activeAchievementAccount(
    BuildContext context,
    IntegrationState state,
  ) {
    final auth = context.read<AuthBloc>().state;
    final accountId = _accountIdOf(state);
    if (auth is! AuthAuthenticated ||
        auth.user.uid.isEmpty ||
        auth.user.uid == 'local-demo' ||
        !state.isConnected ||
        state.isDisconnecting ||
        state.needsDisconnectRetry ||
        accountId == null) {
      return null;
    }
    return (sessionId: auth.user.uid, accountId: accountId);
  }

  AchievementNoticeRecipient? _achievementRecipientFor(
    BuildContext context,
    IntegrationState current,
  ) {
    final previous = _previousIntegration;
    _previousIntegration = current;
    final active = _activeAchievementAccount(context, current);
    if (active == null) {
      _resetAchievementSession();
      return null;
    }
    if (_achievementBaseline != active) _resetAchievementSession();
    // The first acknowledged complete refresh in an active session sets a
    // silent baseline. Restore, partial failure and UI-only state changes
    // cannot masquerade as a later complete refresh.
    if (previous == null ||
        !previous.isBusy ||
        _accountIdOf(previous) != active.accountId ||
        current.isBusy ||
        current.isStale ||
        current.failure != null ||
        current.connection?.lastSyncedAt == null ||
        current.connection?.lastSyncedAt == previous.connection?.lastSyncedAt) {
      return null;
    }
    final baselineEstablished = _achievementBaseline == active;
    _achievementBaseline = active;
    if (!baselineEstablished ||
        !_isForeground ||
        !_achievementPreference.allowsNotice) {
      return null;
    }
    return (
      sessionId: active.sessionId,
      preferenceRevision: _achievementPreference.revision,
      foregroundRevision: _foregroundRevision,
    );
  }

  void _onAchievementIntelligence(
    BuildContext context,
    IntelligenceState progress,
  ) {
    if (progress.resetStatus == ProgressionResetStatus.clearing) {
      _dismissAchievementNotice();
      return;
    }
    final notice = progress.achievementNotice;
    final active = _activeAchievementAccount(
      context,
      context.read<IntegrationBloc>().state,
    );
    if (notice == null ||
        active == null ||
        _achievementBaseline != active ||
        notice.accountId != active.accountId ||
        notice.recipient.sessionId != active.sessionId ||
        notice.recipient.preferenceRevision !=
            _achievementPreference.revision ||
        notice.recipient.foregroundRevision != _foregroundRevision ||
        !_achievementPreference.allowsNotice ||
        !_isForeground) {
      return;
    }

    _dismissAchievementNotice();
    _visibleAchievementNotice.value = notice;
    // Assistive navigation can dismiss the banner directly without a timer.
    final shell = _authMessenger.currentContext;
    if (shell == null ||
        MediaQuery.maybeOf(shell)?.accessibleNavigation != true) {
      _achievementNoticeTimer = Timer(
        const Duration(seconds: 8),
        _dismissAchievementNotice,
      );
    }
  }

  Widget _buildMaterialContent(BuildContext context, Widget? child) {
    return AchievementNoticePreferenceScope(
      preference: _achievementPreference,
      child: _ThemeSyncWidget(
        child: ValueListenableBuilder<EarnedAchievementNotice?>(
          valueListenable: _visibleAchievementNotice,
          child: child ?? const SizedBox.shrink(),
          builder: (context, notice, content) => Stack(
            fit: StackFit.expand,
            children: [
              content!,
              if (notice != null)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: InAppAchievementNotice(
                    titles: notice.titles,
                    onDismiss: () {
                      if (mounted &&
                          identical(_visibleAchievementNotice.value, notice)) {
                        _dismissAchievementNotice();
                      }
                    },
                    onOpenProgress: () {
                      if (!identical(_visibleAchievementNotice.value, notice)) {
                        return;
                      }
                      _dismissAchievementNotice();
                      _router.go(AppRouter.progress);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>(
          create: (context) =>
              AuthBloc(authService: widget.authService ?? AuthService.instance),
        ),
        BlocProvider<IntegrationBloc>(
          create: (context) => IntegrationBloc(
            provider: widget.developerProvider ?? GitHubProvider(),
          ),
        ),
        BlocProvider<IntelligenceBloc>(
          create: (context) => IntelligenceBloc(
            widget.progressionStore ?? InMemoryProgressionStore(),
            clock: widget.progressionClock,
          ),
        ),
      ],
      child: BlocListener<AuthBloc, AuthState>(
        // Only react to actual session transitions, not repeated emissions.
        listenWhen: (previous, current) =>
            (current is AuthAuthenticated && previous is! AuthAuthenticated) ||
            (current is AuthUnauthenticated &&
                previous is! AuthUnauthenticated) ||
            (current is AuthSigningOut && previous is! AuthSigningOut) ||
            current is AuthSignOutFailed,
        listener: (context, state) {
          final integration = context.read<IntegrationBloc>();
          if (state is AuthAuthenticated) {
            _resetAchievementSession();
            if (state.user.uid == 'local-demo') {
              // The local preview must not load or mutate a real GitHub session.
              _demoSessionActive = true;
              integration.add(const IntegrationPreviewStarted());
            } else {
              if (_demoSessionActive) {
                integration.add(const IntegrationPreviewEnded());
              }
              _demoSessionActive = false;
              integration.add(const IntegrationStarted());
            }
          } else if (state is AuthSigningOut) {
            _resetAchievementSession();
            _shownSignOutFailure = null;
            _authMessenger.currentState?.hideCurrentSnackBar();
          } else if (state is AuthSignOutFailed) {
            final messenger = _authMessenger.currentState;
            if (messenger != null) {
              _shownSignOutFailure = state;
              final auth = context.read<AuthBloc>();
              final colors = Theme.of(messenger.context).colorScheme;
              messenger.showSnackBar(
                SnackBar(
                  // Give large text and the retry control separate lines.
                  // A floating action row can overflow behind Settings.
                  behavior: SnackBarBehavior.fixed,
                  persist: true,
                  backgroundColor: colors.error,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        state.message,
                        style: TextStyle(color: colors.onError),
                      ),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.onError,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () {
                              if (messenger.mounted &&
                                  !auth.isClosed &&
                                  identical(_shownSignOutFailure, state)) {
                                _shownSignOutFailure = null;
                                messenger.hideCurrentSnackBar();
                              }
                            },
                            child: const Text('Dismiss'),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: colors.onError,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () {
                              if (!auth.isClosed &&
                                  identical(auth.state, state)) {
                                auth.add(const AuthSignOutRequested());
                              }
                            },
                            child: const Text('Retry sign-out'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }
          } else if (state is AuthUnauthenticated) {
            _resetAchievementSession();
            if (_demoSessionActive || !FirebaseService.instance.isInitialized) {
              // A local preview or unavailable Firebase setup has no Firebase
              // session whose sign-out should erase a stored GitHub connection.
              if (_demoSessionActive) {
                integration.add(const IntegrationPreviewEnded());
              }
              _demoSessionActive = false;
            } else {
              integration.add(const IntegrationResetRequested());
            }
            final path = _router.routeInformationProvider.value.uri.path;
            if (path != AppRouter.splash &&
                path != AppRouter.login &&
                path != AppRouter.signup) {
              // The user may have changed tabs while sign-out was pending.
              _router.go(AppRouter.login);
            }
          }
        },
        child: BlocListener<IntegrationBloc, IntegrationState>(
          // Recompute progression only when something that affects it changed
          // (data, connection phase, busy flag, failure or last sync).
          listenWhen: (previous, current) =>
              _intelligenceSourceChanged(previous, current),
          listener: (context, state) {
            final intelligenceBloc = context.read<IntelligenceBloc>();
            final currentAccountId = _accountIdOf(state);
            final previousAccountId = _lastConnectedAccountId;

            if (state.phase == IntegrationPhase.disconnected) {
              if (previousAccountId != null) {
                intelligenceBloc.add(
                  IntelligenceAccountDisconnected(previousAccountId),
                );
              }
              _lastConnectedAccountId = null;
            } else if (currentAccountId != null) {
              if (previousAccountId != null &&
                  previousAccountId != currentAccountId) {
                intelligenceBloc.add(
                  IntelligenceAccountDisconnected(previousAccountId),
                );
              }
              _lastConnectedAccountId = currentAccountId;
            }

            intelligenceBloc.add(
              _intelligenceSourceOf(
                state,
                noticeRecipient: _achievementRecipientFor(context, state),
              ),
            );
          },
          child: BlocListener<IntelligenceBloc, IntelligenceState>(
            listenWhen: (before, after) =>
                (!identical(
                      before.achievementNotice,
                      after.achievementNotice,
                    ) &&
                    after.achievementNotice != null) ||
                (before.resetStatus != after.resetStatus &&
                    after.resetStatus == ProgressionResetStatus.clearing),
            listener: _onAchievementIntelligence,
            child: GitHubForegroundSync(
              onForegroundReturn: (context) {
                final source = context.read<IntegrationBloc>().state;
                final accountId = _accountIdOf(source);
                if (accountId == null ||
                    !source.isConnected ||
                    source.isDisconnecting ||
                    source.needsDisconnectRetry) {
                  return;
                }
                context.read<IntelligenceBloc>().add(
                  IntelligenceLocalDayRecheck(expectedAccountId: accountId),
                );
              },
              child: ValueListenableBuilder<ThemeMode>(
                valueListenable: ThemePreference.notifier,
                builder: (context, themeMode, _) {
                  return MaterialApp.router(
                    title: 'Open Source Command Center',
                    debugShowCheckedModeBanner: false,
                    theme: AppTheme.lightTheme,
                    darkTheme: AppTheme.darkTheme,
                    themeMode: themeMode,
                    routerConfig: _router,
                    scaffoldMessengerKey: _authMessenger,
                    builder: _buildMaterialContent,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Source status the intelligence layer should act on.
IntelligenceSourceStatus _intelligenceStatusOf(IntegrationState state) {
  switch (state.phase) {
    case IntegrationPhase.connected:
      return IntelligenceSourceStatus.connected;
    case IntegrationPhase.expired:
      return IntelligenceSourceStatus.expired;
    case IntegrationPhase.error:
      return IntelligenceSourceStatus.failed;
    case IntegrationPhase.preview:
    case IntegrationPhase.unknown:
    case IntegrationPhase.disconnected:
    case IntegrationPhase.connecting:
      return IntelligenceSourceStatus.disconnected;
  }
}

/// Progression history is scoped to the connected account, so signing in as a
/// different developer never shows someone else's achievements.
String? _accountIdOf(IntegrationState state) {
  final record = state.connection;
  final account = record?.account;
  final username = account?.username;
  if (record == null || username == null || username.isEmpty) return null;
  return '${account?.providerId ?? record.providerId}:$username';
}

IntelligenceSourceChanged _intelligenceSourceOf(
  IntegrationState state, {
  AchievementNoticeRecipient? noticeRecipient,
}) {
  return IntelligenceSourceChanged(
    accountId: _accountIdOf(state),
    activities: state.activities,
    contributions: state.contributions,
    repositories: state.repositories,
    status: _intelligenceStatusOf(state),
    // `unknown` is the session-restore phase: treat it as loading.
    busy: state.isBusy || state.phase == IntegrationPhase.unknown,
    failure: state.failure,
    lastSyncedAt: state.connection?.lastSyncedAt,
    achievementNoticeRecipient: noticeRecipient,
  );
}

bool _intelligenceSourceChanged(
  IntegrationState previous,
  IntegrationState current,
) {
  return current.phase != previous.phase ||
      current.isBusy != previous.isBusy ||
      current.isDisconnecting != previous.isDisconnecting ||
      current.failure != previous.failure ||
      current.connection?.lastSyncedAt != previous.connection?.lastSyncedAt ||
      _accountIdOf(current) != _accountIdOf(previous) ||
      !identical(current.activities, previous.activities) ||
      !identical(current.contributions, previous.contributions) ||
      !identical(current.repositories, previous.repositories);
}

/// Keeps [AppColors] static token resolution in sync with the theme
/// MaterialApp actually applies (theme + darkTheme + themeMode).
///
/// MaterialApp evaluates its theme getters in a fixed order regardless of
/// [ThemeMode], so the static flag set during ThemeData construction can go
/// stale. This widget reads the effective theme below MaterialApp and
/// re-configures the tokens; widgets build after it, so every screen reads
/// fresh, theme-consistent values.
class _ThemeSyncWidget extends StatelessWidget {
  final Widget child;

  const _ThemeSyncWidget({required this.child});

  @override
  Widget build(BuildContext context) {
    AppColors.configureForBrightness(Theme.of(context).brightness);
    return child;
  }
}
