import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/core/config/app_build_identity.dart';

void main() {
  const revision = '0efbc4d297267d87a606e777773d8829ad5aac12';

  test('fingerprint exposes only full source revision and version', () {
    const identity = AppBuildIdentity(
      sourceRevision: revision,
      version: '2.0.0-rc.5+42',
    );
    expect(identity.isStamped, isTrue);
    expect(
      identity.fingerprint,
      'Open Source Developer Command Center | version 2.0.0-rc.5+42 | Git $revision',
    );
  });

  test('missing or invalid build metadata can never look stamped', () {
    for (final revisionValue in [
      '',
      revision.substring(0, 8),
      revision.toUpperCase(),
      '$revision\n',
    ]) {
      expect(
        AppBuildIdentity(
          sourceRevision: revisionValue,
          version: '1.0.0+1',
        ).fingerprint,
        isNull,
      );
    }
    for (final versionValue in [
      '',
      '1.0.0',
      '1.0.0+0',
      '1.0.0+8\n',
      '1.0.0 with account data',
    ]) {
      expect(
        AppBuildIdentity(
          sourceRevision: revision,
          version: versionValue,
        ).fingerprint,
        isNull,
      );
    }
  });
}
