#!/usr/bin/env bash
# Builds one self-contained release tarball: Laravel (no dev packages) with the Flutter
# customer app under public/app and the admin console under public/console.
# Usage: deploy/build_release.sh https://chatflex.aljidartech.com [output-dir]
set -euo pipefail

API_URL="${1:?Usage: build_release.sh <https-api-url> [output-dir]}"
OUT="${2:-dist}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SHA="$(git -C "$ROOT" rev-parse --short HEAD)"
STAGE="$(mktemp -d)/chatflex"

case "$API_URL" in https://*) ;; *) echo "The API URL must use HTTPS." >&2; exit 1 ;; esac

mkdir -p "$STAGE"
git -C "$ROOT" archive HEAD services/api | tar -x -C "$STAGE" --strip-components=2
(cd "$STAGE" && composer install --no-dev --no-interaction --no-progress --prefer-dist --optimize-autoloader)

# «نانو ليبو» sends these to Kaggle from the server.
mkdir -p "$STAGE/resources/nano_libo"
git -C "$ROOT" archive HEAD tools/nano_libo/train tools/nano_libo/eval_prompts.txt | tar -x -C "$STAGE/resources/nano_libo" --strip-components=2

for app in customer_app:app admin_console:console; do
  dir="${app%%:*}"; path="${app##*:}"
  (cd "$ROOT/apps/$dir" && flutter pub get && flutter build web --release \
    --base-href "/$path/" --dart-define=CHATFLEX_API_URL="$API_URL")
  rm -rf "$STAGE/public/$path"
  cp -R "$ROOT/apps/$dir/build/web" "$STAGE/public/$path"
done

rm -rf "$STAGE/tests" "$STAGE/.env" "$STAGE/storage" "$STAGE/database/database.sqlite"
echo "$SHA" > "$STAGE/REVISION"
mkdir -p "$ROOT/$OUT"
# No macOS AppleDouble (._*) files or extended attributes in the tarball.
find "$STAGE" -name '._*' -delete
COPYFILE_DISABLE=1 tar -czf "$ROOT/$OUT/chatflex-$SHA.tar.gz" -C "$(dirname "$STAGE")" chatflex
echo "$ROOT/$OUT/chatflex-$SHA.tar.gz"
