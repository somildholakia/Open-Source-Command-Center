import 'package:equatable/equatable.dart';

import '../../../../services/firebase/auth_error.dart';
import '../../data/models/user_model.dart';

/// Represents the current authentication state.
abstract class AuthState extends Equatable {
  const AuthState();

  @override
  List<Object?> get props => [];
}

/// Initial state while app is loading.
class AuthInitial extends AuthState {
  const AuthInitial();
}

/// Authentication state is being checked (e.g., checking cached session).
class AuthLoading extends AuthState {
  const AuthLoading();
}

/// User is not authenticated (logged out).
class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated();
}

/// The current session still has an account, including during sign-out.
abstract class AuthSessionState extends AuthState {
  final UserModel user;

  const AuthSessionState({required this.user});

  @override
  List<Object?> get props => [user];
}

/// User is authenticated with their profile data.
class AuthAuthenticated extends AuthSessionState {
  const AuthAuthenticated({required super.user});
}

/// The auth service has not yet confirmed the user requested sign-out.
class AuthSigningOut extends AuthSessionState {
  const AuthSigningOut({required super.user});
}

/// A sign-out attempt failed while the Firebase session remains active.
/// Keeps the authenticated screen available so the user can retry.
class AuthSignOutFailed extends AuthSessionState {
  final String message;

  const AuthSignOutFailed({required super.user, required this.message});

  @override
  List<Object?> get props => [user, message];
}

/// Authentication encountered an error.
class AuthError extends AuthState {
  final String message;
  final AuthErrorType type;

  const AuthError({required this.message, required this.type});

  @override
  List<Object?> get props => [message, type];
}

/// One reset request is awaiting its provider response.
class AuthPasswordResetInProgress extends AuthState {
  const AuthPasswordResetInProgress();
}

/// Result of a password-reset request, emitted only after the service responds.
class AuthPasswordResetResult extends AuthState {
  final bool success;
  final String message;

  const AuthPasswordResetResult({required this.success, required this.message});

  @override
  List<Object?> get props => [success, message];
}
