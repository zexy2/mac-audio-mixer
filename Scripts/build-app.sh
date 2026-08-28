#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h}/.."
cd "$ROOT_DIR"

swift build -c release --product MacMixer

APP_DIR="$ROOT_DIR/build/MacMixer.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

BUILT_BINARY="$(swift build -c release --show-bin-path)/MacMixer"
if [[ ! -x "$BUILT_BINARY" ]]; then
    echo "Release binary not found at $BUILT_BINARY" >&2
    exit 1
fi

cp "$BUILT_BINARY" "$MACOS_DIR/MacMixer"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

codesign --force --deep --sign - "$APP_DIR"
echo "Built $APP_DIR"
