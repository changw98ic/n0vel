#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

flutter_cmd="${FLUTTER_BIN:-flutter}"
raw_version="${RELEASE_VERSION:-}"
if [[ -z "$raw_version" ]]; then
  raw_version="$(awk '/^version:/ {print $2; exit}' pubspec.yaml | cut -d+ -f1)"
fi
version="${raw_version#v}"
build_name="${version%%-*}"
deb_version="${version//-/\~}"

"$flutter_cmd" build linux --release --no-pub --build-name="$build_name"

bundle_dir="build/linux/x64/release/bundle"
if [[ ! -x "$bundle_dir/novel_writer" ]]; then
  echo "Expected Linux bundle binary not found: $bundle_dir/novel_writer" >&2
  exit 1
fi

staging_dir="$(mktemp -d)"
trap 'rm -rf "$staging_dir"' EXIT

pkg_dir="$staging_dir/pkg"
mkdir -p \
  "$pkg_dir/DEBIAN" \
  "$pkg_dir/opt/novel_writer" \
  "$pkg_dir/usr/bin" \
  "$pkg_dir/usr/share/applications" \
  "$pkg_dir/usr/share/icons/hicolor/512x512/apps"

cp -a "$bundle_dir/." "$pkg_dir/opt/novel_writer/"
chmod 0755 "$pkg_dir/opt/novel_writer/novel_writer"
pi_sidecar="sidecar/pi-agent/dist/n0vel-pi-sidecar"
if [[ ! -x "$pi_sidecar" ]]; then
  echo "Expected compiled Pi sidecar binary not found: $pi_sidecar" >&2
  exit 1
fi
cp "$pi_sidecar" "$pkg_dir/opt/novel_writer/n0vel-pi-sidecar"
chmod 0755 "$pkg_dir/opt/novel_writer/n0vel-pi-sidecar"
ln -s /opt/novel_writer/novel_writer "$pkg_dir/usr/bin/novel_writer"

mkdir -p "$pkg_dir/opt/novel_writer/lib"
sqlite_lib="$(ldconfig -p | awk '/libsqlite3\.so\.0.*x86-64/ {print $NF; exit}')"
if [[ -n "$sqlite_lib" && -f "$sqlite_lib" ]]; then
  cp -L "$sqlite_lib" "$pkg_dir/opt/novel_writer/lib/libsqlite3.so.0"
  ln -sf libsqlite3.so.0 "$pkg_dir/opt/novel_writer/lib/libsqlite3.so"
fi

if [[ -f "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png" ]]; then
  cp "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png" \
    "$pkg_dir/usr/share/icons/hicolor/512x512/apps/novel_writer.png"
fi

cat > "$pkg_dir/usr/share/applications/novel_writer.desktop" <<'EOF'
[Desktop Entry]
Name=n0vel
GenericName=Focus-first Writing Studio
Comment=Local-first AI writing studio for long-form fiction
Exec=/usr/bin/novel_writer
Icon=novel_writer
Terminal=false
Type=Application
Categories=Office;WordProcessor;TextEditor;
StartupWMClass=novel_writer
EOF

installed_size="$(du -sk "$pkg_dir/opt" | awk '{print $1}')"

cat > "$pkg_dir/DEBIAN/control" <<EOF
Package: novel-writer
Version: ${deb_version}
Section: editors
Priority: optional
Architecture: amd64
Installed-Size: ${installed_size}
Maintainer: n0vel <noreply@github.com>
Depends: libgtk-3-0, libsqlite3-0, libstdc++6, zenity | kdialog, zip, unzip
Description: n0vel - Focus-first Writing Studio
 Local-first writing studio for planning, drafting, reviewing, and polishing
 long-form fiction.
EOF

mkdir -p dist
deb_path="dist/n0vel_${version}_amd64.deb"
rm -f "$deb_path" "$deb_path.sha256"

dpkg-deb --root-owner-group --build "$pkg_dir" "$deb_path"

(cd dist && sha256sum "$(basename "$deb_path")" > "$(basename "$deb_path").sha256")
cat "$deb_path.sha256"
