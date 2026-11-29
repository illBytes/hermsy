import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where the source for the GPL parts is kept: the voice models release,
/// which carries espeak-ng's source at the commit the app is built with.
const thirdPartySourceUrl =
    'https://github.com/illBytes/hermsy/releases/tag/voice-models-v1';

/// Licences Flutter cannot find on its own: code inside sherpa-onnx's
/// native library, and the models the app downloads. Pub packages
/// (sherpa_onnx itself among them) are listed by Flutter already.
const _licenses = [
  (
    ['espeak-ng'],
    'assets/licenses/espeak-ng-GPL-3.0.txt',
    'Built into the app through sherpa-onnx, and its data comes with Kokoro. '
        'GPL-3.0-or-later. Source: $thirdPartySourceUrl',
  ),
  (['espeak-ng'], 'assets/licenses/espeak-ng-BSD-2.txt', null),
  (['espeak-ng'], 'assets/licenses/espeak-ng-UCD.txt', null),
  (['espeak-ng'], 'assets/licenses/kokoro-Apache-2.0.txt', null),
  (['piper-phonemize'], 'assets/licenses/piper-phonemize-MIT.txt', null),
  (
    ['Kokoro 82M'],
    'assets/licenses/kokoro-Apache-2.0.txt',
    'The voice model Hermsy downloads, converted by sherpa-onnx.',
  ),
  (['Silero VAD'], 'assets/licenses/silero-vad-MIT.txt', null),
  (['jieba'], 'assets/licenses/cppjieba-MIT.txt', 'Dictionaries in Kokoro.'),
];

/// Adds them to the licence page (showLicensePage). Read lazily, so it
/// costs nothing until the page opens.
void registerThirdPartyLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final (packages, asset, note) in _licenses) {
      final text = await rootBundle.loadString(asset);
      yield LicenseEntryWithLineBreaks(
        packages,
        note == null ? text : '$note\n\n$text',
      );
    }
  });
}
