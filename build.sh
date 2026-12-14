#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="AlwaysActive"
BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"

# SDK и локальный кэш модулей: сборка работает и из песочницы, и из терминала.
SDK="${SDKROOT:-}"
if [[ -z "$SDK" ]]; then
    SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || true)"
fi
if [[ -z "$SDK" ]]; then
    SDK="/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
fi

mkdir -p "$BUILD_DIR/modulecache"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp Resources/Info.plist "$APP/Contents/Info.plist"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

ARCH="$(uname -m)"
swiftc -sdk "$SDK" \
    -module-cache-path "$PWD/$BUILD_DIR/modulecache" \
    -O -target "$ARCH-apple-macosx13.0" \
    -o "$APP/Contents/MacOS/$APP_NAME" \
    Sources/*.swift

# Ad-hoc подпись. Явный designated requirement по bundle id (а не по cdhash)
# нужен, чтобы выданный «Универсальный доступ» переживал пересборки:
# иначе macOS привязывает TCC-разрешение к хэшу конкретного бинаря.
codesign --force --sign - \
    --identifier ru.ozon.alwaysactive \
    -r '=designated => identifier "ru.ozon.alwaysactive"' \
    "$APP" >/dev/null 2>&1 || true

echo "Собрано: $APP"

if [[ "${1:-}" == "install" ]]; then
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP" "/Applications/$APP_NAME.app"
    echo "Установлено: /Applications/$APP_NAME.app"
    echo "Запуск: open /Applications/$APP_NAME.app"
fi
