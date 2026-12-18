#!/bin/sh
# Flutter wraps native-asset libraries (llamadart's llama.cpp for «وضع بلا إنترنت»)
# in frameworks whose Info.plist says MinimumOSVersion 13.0, while the code needs
# iOS 16.4. App Store Connect rejects that mismatch, so raise every embedded
# framework that claims less than the app's deployment target, then sign it again.
set -e
FRAMEWORKS="${TARGET_BUILD_DIR}/${FRAMEWORKS_FOLDER_PATH}"
TARGET="${IPHONEOS_DEPLOYMENT_TARGET}"
[ -d "$FRAMEWORKS" ] && [ -n "$TARGET" ] || exit 0

# 1 when version $1 is lower than version $2 (dotted numbers).
lower() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    n = split(a, x, "."); m = split(b, y, ".");
    for (i = 1; i <= (n > m ? n : m); i++) {
      if ((x[i] + 0) < (y[i] + 0)) { print 1; exit }
      if ((x[i] + 0) > (y[i] + 0)) { print 0; exit }
    }
    print 0
  }'
}

for plist in "$FRAMEWORKS"/*.framework/Info.plist; do
  [ -f "$plist" ] || continue
  current=$(/usr/libexec/PlistBuddy -c "Print :MinimumOSVersion" "$plist" 2>/dev/null) || continue
  [ "$(lower "$current" "$TARGET")" = 1 ] || continue
  framework=$(dirname "$plist")
  echo "Raising MinimumOSVersion $current -> $TARGET in $(basename "$framework")"
  /usr/libexec/PlistBuddy -c "Set :MinimumOSVersion $TARGET" "$plist"
  if [ "${CODE_SIGNING_ALLOWED}" != "NO" ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY}" ]; then
    codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY}" --preserve-metadata=identifier,flags "$framework"
  fi
done
