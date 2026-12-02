import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opensource_command_center/core/theme/app_typography.dart';

const fontAssets = {
  'Inter': 'Inter',
  'JetBrains Mono': 'JetBrainsMono',
  'Space Grotesk': 'SpaceGrotesk',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('typography uses the named local family for each role', () {
    expect(AppTypography.headingLarge.fontFamily, 'Space Grotesk');
    expect(AppTypography.bodyMedium.fontFamily, 'Inter');
    expect(AppTypography.monoMedium.fontFamily, 'JetBrains Mono');
  });

  test(
    'all twelve packaged font weights and notices resolve locally',
    () async {
      AppTypography.registerBundledLicenses();
      AppTypography.registerBundledLicenses();
      for (final entry in fontAssets.entries) {
        for (final weight in [400, 500, 600, 700]) {
          final bytes = await rootBundle.load(
            'assets/fonts/${entry.value}-$weight.ttf',
          );
          expect(bytes.lengthInBytes, greaterThan(20000));
        }
        final notice = await rootBundle.loadString(
          'assets/fonts/${entry.value}-OFL.txt',
        );
        expect(notice, contains('SIL OPEN FONT LICENSE'));
      }
      final notices = await LicenseRegistry.licenses
          .where((entry) => entry.packages.any(fontAssets.containsKey))
          .toList();
      expect(notices, hasLength(3));
    },
  );
}
