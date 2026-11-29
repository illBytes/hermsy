#!/usr/bin/env bash
# Builds the voice models mirror: a release of illBytes/hermsy that holds the
# on-device models exactly as sherpa-onnx published them, with their licences
# and the source code GPL-3.0 asks for. The app downloads from this release,
# never from sherpa-onnx, so a repacked upstream asset cannot break it.
# See docs/voice-models.md for when and how to make a new one.
#
#   tool/mirror_voice_models.sh voice-models-v1            # build and check
#   tool/mirror_voice_models.sh voice-models-v1 --publish  # then publish
#
# Prints the sizes and SHA-256 sums to pin in lib/services/voice_models.dart.
# A published release is never changed: make a new tag instead.
set -euo pipefail

tag="${1:?usage: tool/mirror_voice_models.sh <tag> [--publish]}"
publish="${2:-}"
repo="illBytes/hermsy"
here="$(cd "$(dirname "$0")/.." && pwd)"
out="$here/build/voice-models-mirror/$tag"

# The sherpa-onnx version the app is built with: its native library carries
# espeak-ng and piper-phonemize, and the espeak-ng data in the Kokoro
# archives must match that espeak-ng.
sherpa="$(grep -E '^  sherpa_onnx:' "$here/pubspec.yaml" | awk '{print $2}')"

# (sherpa-onnx release, asset) for every model the mirror carries.
models=(
  "asr-models silero_vad.onnx"
  "tts-models kokoro-int8-multi-lang-v1_0.tar.bz2"
  "tts-models kokoro-multi-lang-v1_0.tar.bz2"
)

draft="$(gh api "repos/$repo/releases" --jq ".[] | select(.tag_name == \"$tag\") | .draft")"
if [ "$draft" = "false" ]; then
  echo "$tag is already published on $repo; releases are never changed. Pick a new tag." >&2
  exit 1
fi

rm -rf "$out"
mkdir -p "$out"
cd "$out"

fetch() { # url file
  curl -fsSL --retry 3 -o "$2" "$1"
}

sha() { shasum -a 256 "$1" | awk '{print $1}'; }

echo "Models, checked against sherpa-onnx's published digests:"
rows=""
for entry in "${models[@]}"; do
  read -r release asset <<<"$entry"
  want="$(gh api "repos/k2-fsa/sherpa-onnx/releases/tags/$release" \
    --jq ".assets[] | select(.name == \"$asset\") | .digest" | sed 's/^sha256://')"
  updated="$(gh api "repos/k2-fsa/sherpa-onnx/releases/tags/$release" \
    --jq ".assets[] | select(.name == \"$asset\") | .updated_at")"
  fetch "https://github.com/k2-fsa/sherpa-onnx/releases/download/$release/$asset" "$asset"
  got="$(sha "$asset")"
  if [ -z "$want" ] || [ "$got" != "$want" ]; then
    echo "  $asset: SHA-256 $got does not match sherpa-onnx's ${want:-<none>}" >&2
    exit 1
  fi
  size="$(stat -f %z "$asset" 2>/dev/null || stat -c %s "$asset")"
  echo "  $asset  size: $size  sha256: $got"
  rows+="| \`$asset\` | $size | \`$got\` | sherpa-onnx \`$release\`, uploaded $updated |"$'\n'
done

# The exact source sherpa-onnx builds espeak-ng and piper-phonemize from.
cmake="https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v$sherpa/cmake"
espeak_url="$(curl -fsSL "$cmake/espeak-ng-for-piper.cmake" | grep -m1 'set(espeak_ng_URL' | sed -E 's/.*"(.*)".*/\1/')"
piper_url="$(curl -fsSL "$cmake/piper-phonemize.cmake" | grep -m1 'set(piper_phonemize_URL' | sed -E 's/.*"(.*)".*/\1/')"
espeak_commit="$(basename "$espeak_url" .zip)"
piper_commit="$(basename "$piper_url" .zip)"
fetch "$espeak_url" "source-espeak-ng-$espeak_commit.zip"
fetch "$piper_url" "source-piper-phonemize-$piper_commit.zip"
fetch "https://github.com/k2-fsa/sherpa-onnx/archive/refs/tags/v$sherpa.zip" "source-sherpa-onnx-v$sherpa.zip"

# Licence texts, from each project.
espeak_raw="https://raw.githubusercontent.com/csukuangfj/espeak-ng/$espeak_commit"
fetch "$espeak_raw/COPYING" LICENSE-espeak-ng-GPL-3.0.txt
fetch "$espeak_raw/COPYING.BSD2" LICENSE-espeak-ng-BSD-2.txt
fetch "$espeak_raw/COPYING.APACHE" LICENSE-espeak-ng-Apache-2.0.txt
fetch "$espeak_raw/COPYING.UCD" LICENSE-espeak-ng-UCD.txt
fetch "https://raw.githubusercontent.com/csukuangfj/piper-phonemize/$piper_commit/LICENSE.md" LICENSE-piper-phonemize-MIT.txt
fetch "https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v$sherpa/LICENSE" LICENSE-sherpa-onnx-Apache-2.0.txt
fetch "https://raw.githubusercontent.com/snakers4/silero-vad/master/LICENSE" LICENSE-silero-vad-MIT.txt
fetch "https://raw.githubusercontent.com/yanyiwu/cppjieba/master/LICENSE" LICENSE-cppjieba-MIT.txt
# Kokoro's own licence travels inside each Kokoro archive (Apache 2.0); a
# copy sits beside them so it can be read without unpacking.
tar -xjf kokoro-int8-multi-lang-v1_0.tar.bz2 -O kokoro-int8-multi-lang-v1_0/LICENSE >LICENSE-kokoro-Apache-2.0.txt

cat >NOTICE.md <<EOF
# Hermsy voice models ($tag)

The on-device models Hermsy downloads, mirrored here so the files never
change under the app. Each model file is **unmodified**: byte for byte the
asset sherpa-onnx published, checked against its published SHA-256.

| File | Bytes | SHA-256 | From |
|---|---|---|---|
$rows
## What is inside, and its licence

| Part | Where | Licence |
|---|---|---|
| Kokoro 82M (hexgrad), converted by sherpa-onnx | both Kokoro archives | Apache 2.0 (\`LICENSE\` inside each archive; \`LICENSE-kokoro-Apache-2.0.txt\`) |
| espeak-ng data (\`espeak-ng-data/\`) | both Kokoro archives | GPL-3.0-or-later (\`LICENSE-espeak-ng-GPL-3.0.txt\`) |
| jieba dictionaries (\`dict/\`) | both Kokoro archives | MIT (\`LICENSE-cppjieba-MIT.txt\`) |
| Silero VAD | \`silero_vad.onnx\` | MIT (\`LICENSE-silero-vad-MIT.txt\`) |

The Hermsy Android app is built with sherpa-onnx $sherpa (Apache 2.0), whose
native library includes espeak-ng (GPL-3.0-or-later; parts BSD-2, Apache 2.0
and Unicode licensed) and piper-phonemize (MIT).

## Source code

espeak-ng is licensed under the GNU GPL version 3 or later. Its complete
source, at the exact commit sherpa-onnx $sherpa builds into the app, is
attached here. The \`espeak-ng-data/\` folder in the Kokoro archives is data
compiled from espeak-ng's sources, which that espeak-ng reads.

- \`source-espeak-ng-$espeak_commit.zip\` (from $espeak_url)
- \`source-piper-phonemize-$piper_commit.zip\` (from $piper_url)
- \`source-sherpa-onnx-v$sherpa.zip\` (from https://github.com/k2-fsa/sherpa-onnx/tree/v$sherpa)

Hermsy's own source is this repository (MIT). Nothing here was modified.
EOF

echo
echo "Built $tag in $out:"
ls -l "$out" | tail -n +2 | awk '{printf "  %12s  %s\n", $5, $9}'

if [ "$publish" = "--publish" ]; then
  # A draft first, then one file at a time with retries (big uploads time
  # out on a slow link), then public only once every file is there whole.
  # A draft left by an interrupted run is picked up again.
  if [ -z "$draft" ]; then
    gh release create "$tag" --repo "$repo" --target main --draft \
      --title "Voice models ($tag)" --notes-file NOTICE.md
  fi
  uploaded() { # file -> its size in the release, once uploaded
    gh api "repos/$repo/releases" --jq ".[] | select(.tag_name == \"$tag\") | .assets[] | select(.name == \"$1\" and .state == \"uploaded\") | .size"
  }
  for file in *; do
    size="$(stat -f %z "$file" 2>/dev/null || stat -c %s "$file")"
    for attempt in 1 2 3 4 5; do
      [ "$(uploaded "$file")" = "$size" ] && break
      echo "Uploading $file (try $attempt)"
      gh release upload "$tag" "$file" --repo "$repo" --clobber || sleep 10
    done
    if [ "$(uploaded "$file")" != "$size" ]; then
      echo "Could not upload $file; the release stays a draft. Run again to resume." >&2
      exit 1
    fi
  done
  gh release edit "$tag" --repo "$repo" --draft=false
  echo "Published https://github.com/$repo/releases/tag/$tag"
fi
