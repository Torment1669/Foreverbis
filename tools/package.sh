#!/usr/bin/env bash
# Build build/ForeverBIS-<version>.zip with the ForeverBIS folder at the zip root (what WowUp expects).
# Only the .toc and the files it lists are packaged.
set -euo pipefail
VERSION="${1:?usage: tools/package.sh v0.1.0}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
SRC="$ROOT/ForeverBIS"
rm -rf "$BUILD"
mkdir -p "$BUILD/ForeverBIS"
cp "$SRC/ForeverBIS.toc" "$BUILD/ForeverBIS/"
grep -E '^[^#].*\.(lua|xml)\s*$' "$SRC/ForeverBIS.toc" | tr -d '\r' | sed 's#\\#/#g' | while read -r f; do
  f="$(echo "$f" | xargs)"
  [ -f "$SRC/$f" ] || { echo "missing file listed in TOC: $f" >&2; exit 1; }
  mkdir -p "$BUILD/ForeverBIS/$(dirname "$f")"
  cp "$SRC/$f" "$BUILD/ForeverBIS/$f"
done
sed -i "s/@project-version@/${VERSION#v}/" "$BUILD/ForeverBIS/ForeverBIS.toc"
(cd "$BUILD" && zip -qr "ForeverBIS-$VERSION.zip" ForeverBIS)
echo "$BUILD/ForeverBIS-$VERSION.zip"
