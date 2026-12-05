import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../domain/domain.dart';
import '../../../../services/progression/progression_store.dart';

/// How the intelligence's data source is doing, so screens can tell
/// "nothing connected yet" apart from "connection expired" and "last sync
/// failed" without reading the integration bloc.
enum IntelligenceSourceStatus {
  /// No provider connection (or signed out).
  disconnected,

  /// A provider connection exists; data may be loading, present or partial.
  connected,

  /// The stored authorization was rejected — the user must reconnect.
  expired,

  /// The last provider request failed; previously loaded data may still exist.
  failed,
}

typedef AchievementNoticeRecipient = ({
  String sessionId,
  int preferenceRevision,
  int foregroundRevision,
});

/// A transient UI event tied to an acknowledged save and the initiating app
/// session. It is not saved, replayed, or sent over the network.
class EarnedAchievementNotice extends Equatable {
  const EarnedAchievementNotice({
    required this.accountId,
    required this.recipient,
    required this.titles,
  });

  final String accountId;
  final AchievementNoticeRecipient recipient;
  final List<String> titles;

  @override
  List<Object?> get props => [accountId, recipient, titles];
}

/// Events driving the derived developer intelligence.
sealed class IntelligenceEvent {
  const IntelligenceEvent();
}

/// Provider data changed (or its connection state did): recompute.
class IntelligenceSourceChanged extends IntelligenceEvent {
  /// Connected account key (`<providerId>:<username>`), or null when
  /// disconnected.
  ///
  /// Progression history is scoped by account, so this decides whose record is
  /// loaded.
  final String? accountId;

  final List<DeveloperActivity> activities;
  final ContributionSummary? contributions;
  final List<Repository> repositories;
  final IntelligenceSourceStatus status;

  /// True while the source is loading or refreshing.
  final bool busy;

  /// Last source failure, when any.
  final ProviderFailure? failure;

  /// When the connection last synced successfully, when known.
  final DateTime? lastSyncedAt;

  /// Only supplied for a subsequent complete refresh of the active account.
  final AchievementNoticeRecipient? achievementNoticeRecipient;

  const IntelligenceSourceChanged({
    this.accountId,
    this.activities = const [],
    this.contributions,
    this.repositories = const [],
    this.status = IntelligenceSourceStatus.disconnected,
    this.busy = false,
    this.failure,
    this.lastSyncedAt,
    this.achievementNoticeRecipient,
  });
}

/// Rechecks local quest and streak windows on a genuine foreground return.
class IntelligenceLocalDayRecheck extends IntelligenceEvent {
  final String expectedAccountId;

  const IntelligenceLocalDayRecheck({required this.expectedAccountId});
}

/// The developer asked to forget persisted progression history for the
/// connected account.
///
/// Achievements that the current data still satisfies legitimately remain
/// unlocked (they are derived, not stored); what is dropped is the recorded
/// history the data window can no longer recreate.
class IntelligenceProgressionResetRequested extends IntelligenceEvent {
  /// The account reviewed in the confirmation dialog.
  final String? expectedAccountId;

  /// Rechecks the initiating app and provider session without storing it.
  /// The Settings gesture supplies this and the storage worker calls it again
  /// after earlier writes settle, immediately before irreversible deletion.
  final bool Function()? canClearReviewedHistory;

  const IntelligenceProgressionResetRequested({
    this.expectedAccountId,
    this.canClearReviewedHistory,
  });
}

/// The provider account was disconnected or replaced by another account.
///
/// Persisted progression history is account-scoped and should not remain on a
/// shared device after the user disconnects that account.
class IntelligenceAccountDisconnected extends IntelligenceEvent {
  final String accountId;

  const IntelligenceAccountDisconnected(this.accountId);
}

enum ProgressionResetStatus { idle, clearing, succeeded, failed }

/// Developer progression resolved from the source data.
class IntelligenceState extends Equatable {
  /// Deterministic intelligence; never null. Zeroed while there is no data.
  final DeveloperIntelligence intelligence;

  /// Persisted progression history for [accountId].
  final ProgressionRecord progression;

  /// Outcome of clearing local history for this account, not a sync status.
  final ProgressionResetStatus resetStatus;

  final IntelligenceSourceStatus status;

  /// True while the source is loading or refreshing.
  final bool busy;

  /// Account whose progression is loaded, or null when disconnected.
  final String? accountId;

  /// Last source failure, when any.
  final ProviderFailure? failure;

  /// When the connection last synced successfully, when known.
  final DateTime? lastSyncedAt;

  /// When the intelligence was last recomputed.
  final DateTime? computedAt;

  final EarnedAchievementNotice? achievementNotice;

  const IntelligenceState({
    required this.intelligence,
    this.progression = ProgressionRecord.empty,
    this.resetStatus = ProgressionResetStatus.idle,
    this.status = IntelligenceSourceStatus.disconnected,
    this.busy = false,
    this.accountId,
    this.failure,
    this.lastSyncedAt,
    this.computedAt,
    this.achievementNotice,
  });

  /// State before any provider data was seen: zeroed, no connection.
  factory IntelligenceState.empty() => IntelligenceState(
    intelligence: DeveloperIntelligenceEngine.compute(activities: const []),
  );

  /// Whether real provider data backs the current intelligence.
  bool get hasData => intelligence.hasData;

  /// Whether a usable connection exists (data may still be loading).
  bool get connected =>
      status == IntelligenceSourceStatus.connected ||
      status == IntelligenceSourceStatus.failed;

  /// Whether progress is blocked on connecting (or reconnecting) a provider.
  bool get needsConnection =>
      status == IntelligenceSourceStatus.disconnected ||
      status == IntelligenceSourceStatus.expired;

  /// Whether the data on screen is stale because the last sync failed after
  /// data had already been loaded.
  bool get isStale => failure != null && intelligence.hasData;

  IntelligenceState copyWith({
    DeveloperIntelligence? intelligence,
    ProgressionRecord? progression,
    ProgressionResetStatus? resetStatus,
    IntelligenceSourceStatus? status,
    bool? busy,
    String? accountId,
    bool clearAccountId = false,
    ProviderFailure? failure,
    bool clearFailure = false,
    DateTime? lastSyncedAt,
    DateTime? computedAt,
  }) {
    return IntelligenceState(
      intelligence: intelligence ?? this.intelligence,
      progression: progression ?? this.progression,
      resetStatus: resetStatus ?? this.resetStatus,
      status: status ?? this.status,
      busy: busy ?? this.busy,
      accountId: clearAccountId ? null : (accountId ?? this.accountId),
      failure: clearFailure ? null : (failure ?? this.failure),
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      computedAt: computedAt ?? this.computedAt,
    );
  }

  @override
  List<Object?> get props => [
    intelligence,
    progression,
    resetStatus,
    status,
    busy,
    accountId,
    failure,
    lastSyncedAt,
    computedAt,
    achievementNotice,
  ];
}

/// Derives and publishes developer intelligence from normalized provider data.
///
/// This bloc owns no provider/network concerns: it receives an
/// [IntelligenceSourceChanged] snapshot, recomputes the pure-Dart engine, and
/// persists only the non-derivable progression history. Screens therefore read
/// one state for XP, level, streak, achievements and quests.
class IntelligenceBloc extends Bloc<IntelligenceEvent, IntelligenceState> {
  final ProgressionStore _store;
  final DateTime Function() _clock;
  final Map<String, ProgressionRecord> _progressionByAccount = {};
  // Serialize writes and clears per account. A save that started before a
  // disconnect/reset must finish before the clear, otherwise it can resurrect
  // history after the user explicitly removed it.
  final Map<String, Future<void>> _persistenceTails = {};
  final _resetsInFlight = <String>{};
  IntelligenceSourceChanged? _lastSource;
  int _sourceGeneration = 0;

  IntelligenceBloc(this._store, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      super(IntelligenceState.empty()) {
    on<IntelligenceSourceChanged>(_onSourceChanged);
    on<IntelligenceLocalDayRecheck>(_onLocalDayRecheck);
    on<IntelligenceProgressionResetRequested>(_onProgressionResetRequested);
    on<IntelligenceAccountDisconnected>(_onAccountDisconnected);
  }

  ProgressionRecord _progressionFor(String accountId) {
    return _progressionByAccount.putIfAbsent(
      accountId,
      () => _store.load(accountId),
    );
  }

  Future<void> _enqueuePersistence(
    String accountId,
    Future<void> Function() operation,
  ) {
    final previous = _persistenceTails[accountId] ?? Future<void>.value();
    final next = previous.catchError((Object _) {}).then((_) => operation());
    _persistenceTails[accountId] = next;
    return next;
  }

  Future<void> _onSourceChanged(
    IntelligenceSourceChanged event,
    Emitter<IntelligenceState> emit,
  ) async {
    await _evaluateSource(
      event,
      emit,
      achievementNoticeRecipient: event.achievementNoticeRecipient,
    );
  }

  Future<void> _evaluateSource(
    IntelligenceSourceChanged event,
    Emitter<IntelligenceState> emit, {
    AchievementNoticeRecipient? achievementNoticeRecipient,
  }) async {
    final generation = ++_sourceGeneration;
    _lastSource = event;

    final accountId = event.accountId;
    // Remember the newest data, but don't re-save prior history while this
    // account's user-requested clear is still in flight.
    if (_resetsInFlight.contains(accountId)) return;
    var progression = accountId == null
        ? ProgressionRecord.empty
        : _progressionFor(accountId);

    final now = _clock();
    var intelligence = DeveloperIntelligenceEngine.compute(
      activities: event.activities,
      contributions: event.contributions,
      repositories: event.repositories,
      progression: progression,
      now: now,
    );

    EarnedAchievementNotice? achievementNotice;
    if (accountId != null && _hasNewProgression(intelligence)) {
      // Do not enqueue a write from a source event that has already lost a
      // race with disconnect, reset, or a newer account/source event.
      if (isClosed || generation != _sourceGeneration) return;
      for (final id in intelligence.newlyUnlockedAchievementIds) {
        progression = progression.withAchievement(id, now);
      }
      for (final key in intelligence.newlyCompletedQuestKeys) {
        progression = progression.withQuestCompleted(key);
      }
      _progressionByAccount[accountId] = progression;
      try {
        await _enqueuePersistence(
          accountId,
          () => _store.save(accountId, progression),
        );
        if (achievementNoticeRecipient != null &&
            _store is PersistentProgressionStore &&
            intelligence.newlyUnlockedAchievementIds.isNotEmpty) {
          achievementNotice = EarnedAchievementNotice(
            accountId: accountId,
            recipient: achievementNoticeRecipient,
            titles: List.unmodifiable([
              for (final achievement in intelligence.achievements)
                if (intelligence.newlyUnlockedAchievementIds.contains(
                  achievement.definition.id,
                ))
                  achievement.definition.title,
            ]),
          );
        }
      } catch (_) {
        // Persistence is best-effort: progression still works this session.
      }
      if (isClosed || generation != _sourceGeneration) return;

      // Recompute so recorded unlocks carry their timestamps and nothing is
      // reported as new twice.
      intelligence = DeveloperIntelligenceEngine.compute(
        activities: event.activities,
        contributions: event.contributions,
        repositories: event.repositories,
        progression: progression,
        now: now,
      );
    }

    if (isClosed || generation != _sourceGeneration) return;
    emit(
      IntelligenceState(
        intelligence: intelligence,
        progression: progression,
        resetStatus: state.accountId == accountId
            ? state.resetStatus
            : ProgressionResetStatus.idle,
        status: event.status,
        busy: event.busy,
        accountId: accountId,
        failure: event.failure,
        lastSyncedAt: event.lastSyncedAt,
        computedAt: now,
        achievementNotice: achievementNotice,
      ),
    );
  }

  Future<void> _onLocalDayRecheck(
    IntelligenceLocalDayRecheck event,
    Emitter<IntelligenceState> emit,
  ) async {
    final source = _lastSource;
    final accountId = event.expectedAccountId;
    if (source == null ||
        source.accountId != accountId ||
        state.accountId != accountId ||
        _resetsInFlight.contains(accountId)) {
      return;
    }

    // Compare against the evaluated period, not the age of the GitHub
    // snapshot. A loaded zero-only calendar can still age out of Home’s
    // Today card even when Progress has no positive data. Reuse the source
    // freshness and history without requesting a refresh.
    final now = _clock();
    final dayChanged = state.intelligence.quests.any(
      (quest) =>
          quest.definition.period == QuestPeriod.daily &&
          quest.periodKey != quest.definition.periodKey(now),
    );
    if (!dayChanged) return;

    await _evaluateSource(source, emit);
  }

  bool _hasNewProgression(DeveloperIntelligence intelligence) =>
      intelligence.newlyUnlockedAchievementIds.isNotEmpty ||
      intelligence.newlyCompletedQuestKeys.isNotEmpty;

  Future<void> _onAccountDisconnected(
    IntelligenceAccountDisconnected event,
    Emitter<IntelligenceState> _,
  ) async {
    // Invalidate a refresh/source event still writing the disconnected
    // account's history. This event intentionally does not recompute derived
    // achievements, because the account is no longer connected.
    ++_sourceGeneration;
    if (_lastSource?.accountId == event.accountId) _lastSource = null;
    _progressionByAccount.remove(event.accountId);
    try {
      await _enqueuePersistence(
        event.accountId,
        () => _store.clear(event.accountId),
      );
    } catch (_) {
      // Best-effort cleanup must not block the connection lifecycle.
    }
    _progressionByAccount.remove(event.accountId);
  }

  Future<void> _onProgressionResetRequested(
    IntelligenceProgressionResetRequested event,
    Emitter<IntelligenceState> emit,
  ) async {
    final accountId = state.accountId;
    bool stillAuthorized() =>
        !isClosed &&
        state.accountId == accountId &&
        _lastSource?.accountId == accountId &&
        event.canClearReviewedHistory?.call() != false;
    if (accountId == null ||
        (event.expectedAccountId != null &&
            event.expectedAccountId != accountId) ||
        !stillAuthorized() ||
        !_resetsInFlight.add(accountId)) {
      return;
    }

    // Invalidate any source event still awaiting persistence before resetting.
    ++_sourceGeneration;
    emit(state.copyWith(resetStatus: ProgressionResetStatus.clearing));
    var result = ProgressionResetStatus.idle;
    try {
      await _enqueuePersistence(accountId, () async {
        // A previously authorized reset may have been waiting behind a save
        // while the user signed out, disconnected, or restored a session.
        if (!stillAuthorized()) return;
        await _store.clear(accountId);
        _progressionByAccount.remove(accountId);
        result = ProgressionResetStatus.succeeded;
      });
    } catch (_) {
      // Keep the last-known record in this session if storage did not
      // acknowledge the clear. Do not expose the platform exception.
      result = ProgressionResetStatus.failed;
    } finally {
      _resetsInFlight.remove(accountId);
    }

    if (isClosed || state.accountId != accountId) return;
    final source = _lastSource;
    if (source == null || source.accountId != accountId) return;
    // Completion from an old context must not be announced in a new one.
    emit(
      state.copyWith(
        resetStatus: stillAuthorized() ? result : ProgressionResetStatus.idle,
      ),
    );
    // Do not enqueue an old snapshot behind a newer account/source event.
    await _evaluateSource(source, emit);
  }
}
