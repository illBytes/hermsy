# Voice models: where they come from, and how to update them

Calls and dictation run on the phone with three models: Silero VAD (hears when you talk), Parakeet (speech to text) and Kokoro (text to speech). The app downloads them on first use and checks every file against a size and SHA-256 pinned in `lib/services/voice_models.dart`. A file that doesn't match is thrown away, so nobody runs a tampered or broken model.

## The rule: download only from sources that never change

A pin only works if the file behind its URL never changes. So the app downloads only from:

| Model | Source | Why it never changes |
|---|---|---|
| Silero VAD, Kokoro 82M, Kokoro full precision | Our mirror: the [`voice-models-v1`](https://github.com/illBytes/hermsy/releases/tag/voice-models-v1) release of illBytes/hermsy | We never edit a published mirror release. A new version gets a new tag. |
| Parakeet TDT 0.6B | Hugging Face, at a fixed commit (`resolve/<commit>/…`) | A commit's files can't change. |

**Never point the app at sherpa-onnx's own releases** (`github.com/k2-fsa/sherpa-onnx/releases/...`). They replace assets in place. On 2026-10-26 they repacked both Kokoro archives, so every Hermsy built before then failed Kokoro downloads at 100%. A test (`the shipped catalog adds up` in `test/voice_models_test.dart`) fails if any model URL points elsewhere.

The mirror holds sherpa-onnx's files **unmodified**, byte for byte, checked against the SHA-256 sherpa-onnx publishes.

## You never have to update

Once an app version ships, the release it downloads from stays exactly as it is, so that version keeps working. Update the models only when you want something new: a better model, new voices, or a new sherpa-onnx in the app (see below).

If a file ever changes behind a pin anyway, the app stops at the start of the download and says the file "has changed on its server". It doesn't fail at 100%.

## Making a new mirror

Make a new mirror when you want newer models, or when you upgrade `sherpa_onnx` in `pubspec.yaml`. A sherpa-onnx upgrade changes the espeak-ng built into the app, so its source has to be published again (see "Licences").

1. Pick the next tag: `voice-models-v2`, `v3`, and so on. Never reuse or edit a published one.
2. If you want different models, edit the `models=(...)` list at the top of `tool/mirror_voice_models.sh` (sherpa-onnx release name and asset name).
3. Build and check it, without publishing:
   ```bash
   tool/mirror_voice_models.sh voice-models-v2
   ```
   It downloads each model and refuses any file whose SHA-256 doesn't match the digest sherpa-onnx publishes. It also fetches the licences and the espeak-ng, piper-phonemize and sherpa-onnx source for the app's sherpa-onnx version, and writes `NOTICE.md`. Everything lands in `build/voice-models-mirror/<tag>/`. It prints each model's size and SHA-256.
4. If a Kokoro archive changed, unpack it once and check that the files listed under `unpacked:` in `voice_models.dart` are still there. Update `diskBytes` to the unpacked size.
5. Publish it:
   ```bash
   tool/mirror_voice_models.sh voice-models-v2 --publish
   ```
   This creates the GitHub release with every file and uses `NOTICE.md` as its description.
6. In the app:
   - `lib/services/voice_models.dart`: point `_mirror` at the new tag and paste the new sizes and SHA-256s.
   - `lib/config/third_party_licenses.dart`: point `thirdPartySourceUrl` at the new tag.
   - If a licence text changed, update `assets/licenses/`.
7. Run `flutter test`, download the models on a phone (Settings › Voice › Voice models), then release the app.

Keep old mirror releases. Older app versions still download from them.

## Licences

Mirroring is allowed under each licence, as long as the licence texts and the GPL source come along. The script includes them in every release.

| Part | Where it is | Licence | What it asks |
|---|---|---|---|
| Kokoro 82M (hexgrad), converted by sherpa-onnx | Kokoro archives | Apache 2.0 | Keep the licence (it's inside each archive) |
| espeak-ng data (`espeak-ng-data/`) | Kokoro archives | GPL-3.0-or-later | Licence text, plus the complete source |
| jieba dictionaries (`dict/`) | Kokoro archives | MIT | Keep the notice |
| Silero VAD | `silero_vad.onnx` | MIT | Keep the notice |
| espeak-ng code | Inside the app's sherpa-onnx native library | GPL-3.0-or-later (some parts BSD-2, Apache 2.0, Unicode) | Licence text, plus the complete source |
| piper-phonemize | Inside the app's sherpa-onnx native library | MIT | Keep the notice |
| sherpa-onnx | The app | Apache 2.0 | Keep the licence (Flutter lists it, as a pub package) |

What this means for Hermsy:

- **The mirror release** carries every licence text, plus the espeak-ng source at the exact commit the app's sherpa-onnx builds (read from sherpa-onnx's `cmake/espeak-ng-for-piper.cmake`). It also carries the piper-phonemize and sherpa-onnx source.
- **The app** shows all of these under Settings › About › Open-source licences. That page says Hermsy includes GPL-licensed espeak-ng and links to the source in the mirror release. The texts live in `assets/licenses/`, and `lib/config/third_party_licenses.dart` lists them.
- **Hermsy's own code stays MIT.** Because the Android app includes espeak-ng, the app as distributed also falls under GPL-3.0's terms. MIT code may be combined with GPL code, and Hermsy's source is public, so the requirements are met by: the licence texts in the app, the source offered in the mirror release, and this repository.

This is our reading of the licences, not legal advice. If Hermsy becomes a business, have it checked by someone qualified.
