#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
export ANDROID_HOME=${ANDROID_HOME:-$HOME/Android/Sdk}
sdk=${HMGAPI_SDK:?Set HMGAPI_SDK to the extracted HMG-API 2.0 SDK}
: "${APP_KEYSTORE:?Set APP_KEYSTORE to the app keystore}"
: "${APP_PASS_FILE:?Set APP_PASS_FILE to the keystore password file}"
: "${APP_KEY_ALIAS:?Set APP_KEY_ALIAS to the signing alias}"
: "${MOD_KEY:?Set MOD_KEY to the HMG-API mod signing key}"
bt=$ANDROID_HOME/build-tools/${BUILD_TOOLS_VERSION:-36.0.0}
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mod=$t/drive-log-creta
src=examples/creta-electric
mkdir -p "$mod/svc"
cp drive-log/svc/{drive-log,usb-idle}.sh "$src"/{flavour,export,eject,setup}.sh "$mod/svc/"
cp "$src/mod.json" "$mod/"
cp -R "$src/app" "$mod/"
sh "$sdk/bin/build-mod.sh" "$mod" "$t/bin" "$t/work"
"$bt/apksigner" sign --ks "$APP_KEYSTORE" --ks-pass "file:$APP_PASS_FILE" --ks-key-alias "$APP_KEY_ALIAS" --min-sdk-version 19 --v4-signing-enabled false --out "$t/bin/app/DriveLog.apk" "$t/work/app/aligned.apk"
"$bt/apksigner" verify --min-sdk-version 19 --print-certs "$t/bin/app/DriveLog.apk" |grep SHA-256
HMGAPI_MOD_BUILD="$t/bin" sh "$sdk/bin/mkmodpkg.sh" "$mod" "$MOD_KEY"
