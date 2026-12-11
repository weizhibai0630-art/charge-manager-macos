#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="ChargeManager"
BUNDLE_ID="com.chargemanager.mac"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_BINARY="$APP_CONTENTS/MacOS/$APP_NAME"

case "$MODE" in
    run|--build-only|--debug|--logs|--telemetry|--verify) ;;
    *)
        echo "用法：$0 [--build-only|--debug|--logs|--telemetry|--verify]" >&2
        exit 2
        ;;
esac

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "此脚本需要在装有 Xcode 26 或更新版本的 Mac 上运行。" >&2
    exit 1
fi

SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
if (( ${SDK_VERSION%%.*} < 26 )); then
    echo "当前 macOS SDK 为 $SDK_VERSION。请使用 Xcode 26 或更新版本。" >&2
    exit 1
fi

cd "$ROOT_DIR"
pkill -x "$APP_NAME" >/dev/null 2>&1 || true

CONFIGURATION="debug"
if [[ "$MODE" == "--build-only" ]]; then CONFIGURATION="release"; fi
swift build --configuration "$CONFIGURATION" --product "$APP_NAME"
BUILD_BINARY="$(swift build --configuration "$CONFIGURATION" --show-bin-path)/$APP_NAME"

mkdir -p "$APP_CONTENTS/MacOS" "$APP_CONTENTS/Resources"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_CONTENTS/Info.plist"
cp "$ROOT_DIR/Resources/ChargeManager.icns" "$APP_CONTENTS/Resources/"
/usr/bin/plutil -lint "$APP_CONTENTS/Info.plist"
/usr/bin/codesign --force --sign "${CHARGE_CODESIGN_IDENTITY:--}" "$APP_BUNDLE"
/usr/bin/codesign --verify "$APP_BUNDLE"

open_app() {
    /usr/bin/open "$APP_BUNDLE"
}

case "$MODE" in
    run) open_app ;;
    --build-only) printf '%s\n' "$APP_BUNDLE" ;;
    --debug)
        open_app
        xcrun lldb -n "$APP_NAME"
        ;;
    --logs)
        open_app
        /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
        ;;
    --telemetry)
        open_app
        /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
        ;;
    --verify)
        open_app
        for _ in {1..10}; do
            if pgrep -x "$APP_NAME" >/dev/null; then exit 0; fi
            sleep 1
        done
        echo "应用已交给系统打开，但未能确认正在运行。" >&2
        exit 1
        ;;
esac
