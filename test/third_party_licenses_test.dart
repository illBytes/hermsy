import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hermes_app/config/third_party_licenses.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('espeak-ng and the models are on the licence page', () async {
    registerThirdPartyLicenses();
    final entries = await LicenseRegistry.licenses.toList();
    final packages = {for (final entry in entries) ...entry.packages};
    expect(
      packages,
      containsAll([
        'espeak-ng',
        'piper-phonemize',
        'Kokoro 82M',
        'Silero VAD',
        'jieba',
      ]),
    );
    final gpl = entries
        .firstWhere((entry) => entry.packages.contains('espeak-ng'))
        .paragraphs
        .map((paragraph) => paragraph.text)
        .join('\n');
    expect(gpl, contains(thirdPartySourceUrl));
    expect(gpl, contains('GNU GENERAL PUBLIC LICENSE'));
  });
}
