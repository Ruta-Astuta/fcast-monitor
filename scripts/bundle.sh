#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-1.0.0}"
APP_NAME="FcastMonitor"
EXEC_NAME="MonitorApp"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ARCH="$(uname -m)"

echo "==> Building release ${EXEC_NAME} v${VERSION} (${ARCH}) via SwiftPM..."
CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-module-cache}" \
SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-/tmp/swift-module-cache}" \
swift build --disable-sandbox --package-path "${ROOT_DIR}" -c release --product "${EXEC_NAME}"

BIN_PATH="$(CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-module-cache}" \
SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-/tmp/swift-module-cache}" \
swift build --disable-sandbox --package-path "${ROOT_DIR}" -c release --show-bin-path)/${EXEC_NAME}"

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"
cp "${BIN_PATH}" "${MACOS_DIR}/${EXEC_NAME}"
chmod +x "${MACOS_DIR}/${EXEC_NAME}"

echo "==> Generating custom AppIcon.icns..."
ICONSET_DIR="$(mktemp -d /tmp/fcast-icon.XXXXXX)/AppIcon.iconset"
CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-/tmp/clang-module-cache}" \
SWIFT_MODULECACHE_PATH="${SWIFT_MODULECACHE_PATH:-/tmp/swift-module-cache}" \
swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ICONSET_DIR}"
/usr/bin/iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"
rm -rf "$(dirname "${ICONSET_DIR}")"

cat > "${CONTENTS_DIR}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>MonitorApp</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.frankenforecast.fcast-monitor</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>FcastMonitor</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

echo "==> Validating Info.plist..."
/usr/bin/plutil -lint "${CONTENTS_DIR}/Info.plist"

echo "==> Ad-hoc codesigning ${APP_BUNDLE}..."
/usr/bin/codesign --force --deep --sign - "${APP_BUNDLE}"
/usr/bin/codesign --verify --deep --strict "${APP_BUNDLE}"

ZIP_NAME="${APP_NAME}-v${VERSION}-macos-${ARCH}.zip"
ZIP_PATH="${DIST_DIR}/${ZIP_NAME}"
rm -f "${ZIP_PATH}" "${ZIP_PATH}.sha256"
echo "==> Packaging ${ZIP_NAME}..."
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"
(cd "${DIST_DIR}" && /usr/bin/shasum -a 256 "${ZIP_NAME}" > "${ZIP_NAME}.sha256")

DMG_NAME="${APP_NAME}-v${VERSION}-macos-${ARCH}.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"
rm -f "${DMG_PATH}" "${DMG_PATH}.sha256"
echo "==> Packaging ${DMG_NAME}..."
DMG_STAGE="$(mktemp -d /tmp/fcast-dmg.XXXXXX)"
cp -R "${APP_BUNDLE}" "${DMG_STAGE}/"
ln -s /Applications "${DMG_STAGE}/Applications"
/usr/bin/hdiutil create -volname "${APP_NAME} ${VERSION}" -srcfolder "${DMG_STAGE}" -ov -format UDZO "${DMG_PATH}" >/dev/null
rm -rf "${DMG_STAGE}"
(cd "${DIST_DIR}" && /usr/bin/shasum -a 256 "${DMG_NAME}" > "${DMG_NAME}.sha256")

echo "==> Release artifacts ready in ${DIST_DIR}:"
ls -lh "${APP_BUNDLE}" "${ZIP_PATH}" "${ZIP_PATH}.sha256" "${DMG_PATH}" "${DMG_PATH}.sha256"
