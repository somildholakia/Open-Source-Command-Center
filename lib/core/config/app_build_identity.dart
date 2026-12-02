/// Public compile-time provenance for a stamped review build.
///
/// This identifies the source and app version, not a signature or an APK hash.
/// It never reads account data, a Git checkout, or an external service at runtime.
class AppBuildIdentity {
  const AppBuildIdentity({required this.sourceRevision, required this.version});

  static final current = AppBuildIdentity.fromStamp(
    const String.fromEnvironment('OSCC_REVIEW_STAMP'),
  );

  factory AppBuildIdentity.fromStamp(String stamp) {
    // One complete, delimited record is also verified inside the shipped APK.
    const unstamped = AppBuildIdentity(sourceRevision: '', version: '');
    if (stamp.length > 132) return unstamped;
    final parts = stamp.split('|');
    if (parts.length != 4 ||
        parts.first != 'OSCC_REVIEW_V1' ||
        parts.last != 'END') {
      return unstamped;
    }
    final identity = AppBuildIdentity(
      sourceRevision: parts[1],
      version: parts[2],
    );
    return identity.isStamped ? identity : unstamped;
  }

  final String sourceRevision;
  final String version;

  static final _revisionFormat = RegExp(r'^[0-9a-f]{40}$');
  static final _versionFormat = RegExp(
    r'^[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?\+[1-9][0-9]*$',
  );

  bool get isStamped =>
      sourceRevision.length == 40 &&
      _revisionFormat.hasMatch(sourceRevision) &&
      version.length <= 64 &&
      !version.contains(RegExp(r'\s')) &&
      _versionFormat.hasMatch(version);

  /// A copyable, non-secret string that can accompany QA evidence.
  String? get fingerprint => isStamped
      ? 'Open Source Developer Command Center | version $version | Git $sourceRevision'
      : null;
}
