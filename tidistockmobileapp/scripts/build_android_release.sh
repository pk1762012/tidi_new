#!/usr/bin/env bash
# Build a signed Android release of Tidi Wealth against the latest SDK develop.
#
# The app depends on aq_mobile_sdk as a path dependency
# (../../alphaquark-mobile-sdk/packages/flutter), so a local build ships
# whatever is on disk there. This script makes that checkout equal to
# origin/develop before building, and refuses to build if it cannot:
#   - the SDK checkout has uncommitted changes
#   - it is not on the develop branch
#   - it has commits that are not on origin/develop (unpushed / diverged)
# iOS CI does the same thing (ios-build.yml: empty sdk_ref = develop head).
#
# Usage (from anywhere):
#   tidistockmobileapp/scripts/build_android_release.sh            # Play Store .aab
#   tidistockmobileapp/scripts/build_android_release.sh apk        # signed .apk
#   tidistockmobileapp/scripts/build_android_release.sh apk --dart-define=SCREEN_PROTECTION_ENABLED=false
# Extra arguments after the target are passed to `flutter build`.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK_DIR="$(cd "$APP_DIR/../.." && pwd)/alphaquark-mobile-sdk"
SDK_BRANCH=develop

TARGET="${1:-aab}"
[ $# -gt 0 ] && shift
case "$TARGET" in
  aab) FLUTTER_TARGET=appbundle ;;
  apk) FLUTTER_TARGET=apk ;;
  *) echo "ERROR: target must be 'aab' or 'apk' (got '$TARGET')"; exit 1 ;;
esac

# --- 1. SDK: sync to origin/develop ------------------------------------------
if [ ! -d "$SDK_DIR/.git" ]; then
  echo "ERROR: SDK checkout not found at $SDK_DIR"
  exit 1
fi
if [ -n "$(git -C "$SDK_DIR" status --porcelain)" ]; then
  echo "ERROR: SDK checkout has uncommitted changes — commit/push or stash them first:"
  git -C "$SDK_DIR" status --short
  exit 1
fi
CURRENT_BRANCH="$(git -C "$SDK_DIR" rev-parse --abbrev-ref HEAD)"
if [ "$CURRENT_BRANCH" != "$SDK_BRANCH" ]; then
  echo "ERROR: SDK checkout is on '$CURRENT_BRANCH', expected '$SDK_BRANCH'."
  exit 1
fi
git -C "$SDK_DIR" fetch --quiet origin "$SDK_BRANCH"
if [ -n "$(git -C "$SDK_DIR" rev-list "origin/$SDK_BRANCH..HEAD")" ]; then
  echo "ERROR: SDK $SDK_BRANCH has commits not on origin/$SDK_BRANCH — push them first:"
  git -C "$SDK_DIR" log --oneline "origin/$SDK_BRANCH..HEAD"
  exit 1
fi
git -C "$SDK_DIR" merge --quiet --ff-only "origin/$SDK_BRANCH"
SDK_SHA="$(git -C "$SDK_DIR" rev-parse HEAD)"
test "$SDK_SHA" = "$(git -C "$SDK_DIR" rev-parse "origin/$SDK_BRANCH")"
echo "SDK: $SDK_BRANCH @ $SDK_SHA ($(git -C "$SDK_DIR" log -1 --format='%cs %s'))"

# --- 2. Build -----------------------------------------------------------------
cd "$APP_DIR"

# No full-access key pair may ship in a release binary.
bash scripts/check_release_env.sh .env.production
VERSION_LINE="$(grep -E '^version:' pubspec.yaml | awk '{print $2}')"
VERSION_NAME="${VERSION_LINE%+*}"
VERSION_CODE="${VERSION_LINE#*+}"
APP_SHA="$(git rev-parse --short HEAD)"
if [ -n "$(git status --porcelain -- lib pubspec.yaml android)" ]; then
  echo "WARNING: app has uncommitted changes in lib/, pubspec.yaml or android/ — the build will include them."
fi

# .env.test is declared as an asset (debug builds load it), so Flutter bundles
# it into release builds too, even though release reads only .env.production.
# Build with the blank template in its place so a release binary never carries
# a developer's .env.test values; restore the local copy afterwards.
ENV_TEST_BACKUP=""
if [ -f .env.test ]; then
  ENV_TEST_BACKUP="$(mktemp)"
  cp .env.test "$ENV_TEST_BACKUP"
fi
restore_env_test() {
  if [ -n "$ENV_TEST_BACKUP" ]; then
    mv "$ENV_TEST_BACKUP" .env.test
  else
    rm -f .env.test
  fi
}
trap restore_env_test EXIT
cp .env.test.example .env.test

flutter pub get
flutter build "$FLUTTER_TARGET" --release "$@"

if [ "$TARGET" = aab ]; then
  OUT="build/app/outputs/bundle/release/app-release.aab"
else
  OUT="build/app/outputs/flutter-apk/app-release.apk"
fi
NAMED="$(dirname "$OUT")/Tidi-Wealth-${VERSION_NAME}-${VERSION_CODE}-release.${TARGET}"
cp "$OUT" "$NAMED"

# --- 3. Release record (paste into docs/SDK_CHANGELOG.md) ---------------------
echo
echo "=== Android release built ==="
echo "Artifact:     $APP_DIR/$NAMED"
echo "Version:      $VERSION_NAME / code $VERSION_CODE"
echo "App commit:   $APP_SHA"
echo "SDK commit:   $SDK_SHA ($SDK_BRANCH)"
echo "SHA-256:      $(sha256sum "$NAMED" | cut -d' ' -f1)"
[ $# -gt 0 ] && echo "Build flags:  $*"
exit 0
