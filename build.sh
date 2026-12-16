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

cp "${ROOT}/Sources/dubyu.rip/Info.plist" "${CONTENTS}/Info.plist"

if [[ -d "${ROOT}/Sources/dubyu.rip/Resources" ]]; then
    cp -R "${ROOT}/Sources/dubyu.rip/Resources/"* "${RESOURCES_DIR}/"
fi

# SwiftPM's generated resource bundle (Bundle.module) must ship inside Contents/Resources
RESOURCE_BUNDLE="$(swift build -c release --show-bin-path)/dubyu.rip_dubyu.rip.bundle"
if [[ -d "${RESOURCE_BUNDLE}" ]]; then
    cp -R "${RESOURCE_BUNDLE}" "${RESOURCES_DIR}/"
else
    echo "error: SwiftPM resource bundle not found at ${RESOURCE_BUNDLE}" >&2
    exit 1
fi

echo "==> Applying ad-hoc code signature..."
codesign --force --deep --sign - "${APP_BUNDLE}" || true

echo "==> Creating release archive (${APP_NAME}.zip)..."
(cd "${BUILD_DIR}" && rm -f "${APP_NAME}.zip" && zip -r -y -q "${APP_NAME}.zip" "${APP_NAME}.app")

echo "==> Build complete: ${BUILD_DIR}/${APP_NAME}.app and ${BUILD_DIR}/${APP_NAME}.zip"
