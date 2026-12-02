/// Public compile-time provenance for a stamped review build.
///
/// This identifies the source and app version, not a signature or an APK hash.
/// It never reads account data, a Git checkout, or an external service at runtime.
class AppBuildIdentity {
  const AppBuildIdentity({required this.sourceRevision, required this.version});

  static const current = AppBuildIdentity(
    sourceRevision: String.fromEnvironment('OSCC_REVIEW_REVISION'),
    version: String.fromEnvironment('OSCC_REVIEW_VERSION'),
  );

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
