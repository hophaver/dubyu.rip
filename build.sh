#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="dubyu.rip"
BUILD_DIR="${ROOT}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS}/MacOS"
RESOURCES_DIR="${CONTENTS}/Resources"

echo "==> Building ${APP_NAME} in release mode..."
cd "${ROOT}"
swift build -c release

RELEASE_BIN="$(swift build -c release --show-bin-path)/dubyu.rip"
if [[ ! -f "${RELEASE_BIN}" ]]; then
    RELEASE_BIN="$(swift build -c release --show-bin-path)/Mp3DuBloader"
fi

echo "==> Packaging ${APP_NAME}.app bundle..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${RELEASE_BIN}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

cp "${ROOT}/Sources/Mp3DuBloader/Info.plist" "${CONTENTS}/Info.plist"

if [[ -d "${ROOT}/Sources/Mp3DuBloader/Resources" ]]; then
    cp -R "${ROOT}/Sources/Mp3DuBloader/Resources/"* "${RESOURCES_DIR}/"
fi

echo "==> Applying ad-hoc code signature..."
codesign --force --deep --sign - "${APP_BUNDLE}" || true

echo "==> Creating release archive (${APP_NAME}.zip)..."
(cd "${BUILD_DIR}" && rm -f "${APP_NAME}.zip" && zip -r -y -q "${APP_NAME}.zip" "${APP_NAME}.app")

echo "==> Build complete: ${BUILD_DIR}/${APP_NAME}.app and ${BUILD_DIR}/${APP_NAME}.zip"
