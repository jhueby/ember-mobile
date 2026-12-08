#!/usr/bin/env bash
# Turn an unsigned .xcarchive into an unsigned .ipa.
# Usage: package-ipa.sh <AppName> <version>
# Prints the .ipa path on stdout (so the workflow can capture it).
# Runs on a GitHub Actions macOS runner and on a local Mac alike.
set -euo pipefail

APP_NAME="${1:?app name required}"
VERSION="${2:?version required}"

ARCHIVE="build/${APP_NAME}.xcarchive"
APP_PATH="${ARCHIVE}/Products/Applications/${APP_NAME}.app"

if [ ! -d "${APP_PATH}" ]; then
  echo "error: ${APP_PATH} not found; did the archive step run?" >&2
  exit 1
fi

OUT="build/${APP_NAME}-ios-unsigned-v${VERSION}.ipa"

rm -rf build/Payload "${OUT}"
mkdir -p build/Payload
cp -R "${APP_PATH}" "build/Payload/"

# A CODE_SIGNING_ALLOWED=NO build is already unsigned, but strip any residue so
# AltStore/SideStore/Sideloadly always start from a clean, unsigned bundle.
rm -rf "build/Payload/${APP_NAME}.app/_CodeSignature"
rm -f  "build/Payload/${APP_NAME}.app/embedded.mobileprovision"

# -0 store (no compression tricks), -X strip extra file attrs. An .ipa is just a
# zip whose top-level folder is Payload/.
( cd build && zip -0 -y -r -X "${APP_NAME}-ios-unsigned-v${VERSION}.ipa" Payload >/dev/null )

echo "${OUT}"
