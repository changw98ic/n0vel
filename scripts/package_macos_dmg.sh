#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

flutter_cmd="${FLUTTER_BIN:-flutter}"
arch_name="$(uname -m)"
if [[ "$arch_name" != "arm64" && "${ALLOW_NON_ARM64:-0}" != "1" ]]; then
  echo "Expected Apple Silicon arm64 runner, got: $arch_name" >&2
  exit 1
fi

raw_version="${RELEASE_VERSION:-}"
if [[ -z "$raw_version" ]]; then
  raw_version="$(awk '/^version:/ {print $2; exit}' pubspec.yaml | cut -d+ -f1)"
fi
version="${raw_version#v}"
build_name="${version%%-*}"

"$flutter_cmd" build macos --release --no-pub --build-name="$build_name"

app_path="build/macos/Build/Products/Release/novel_writer.app"
if [[ ! -d "$app_path" ]]; then
  echo "Expected app bundle not found: $app_path" >&2
  exit 1
fi

mkdir -p dist
dmg_path="dist/n0vel-${version}-macos-${arch_name}.dmg"
rm -f "$dmg_path" "$dmg_path.sha256"

staging_dir="$(mktemp -d)"
trap 'rm -rf "$staging_dir"' EXIT

ditto "$app_path" "$staging_dir/n0vel.app"
pi_sidecar="sidecar/pi-agent/dist/n0vel-pi-sidecar"
if [[ ! -x "$pi_sidecar" ]]; then
  echo "Expected compiled Pi sidecar binary not found: $pi_sidecar" >&2
  exit 1
fi
cp "$pi_sidecar" "$staging_dir/n0vel.app/Contents/Resources/n0vel-pi-sidecar"
chmod 0755 "$staging_dir/n0vel.app/Contents/Resources/n0vel-pi-sidecar"
codesign --force --sign - "$staging_dir/n0vel.app/Contents/Resources/n0vel-pi-sidecar"
codesign --force --deep --sign - "$staging_dir/n0vel.app"
codesign --verify --deep --strict --verbose=2 "$staging_dir/n0vel.app"
ln -s /Applications "$staging_dir/Applications"

hdiutil create \
  -volname "n0vel ${version}" \
  -srcfolder "$staging_dir" \
  -ov \
  -format UDZO \
  "$dmg_path"

(cd dist && shasum -a 256 "$(basename "$dmg_path")" > "$(basename "$dmg_path").sha256")
cat "$dmg_path.sha256"
