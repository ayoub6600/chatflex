#!/usr/bin/env bash
# Installs a release tarball on the server as the site user, keeping the last 5 releases.
# Usage: install_release.sh /path/chatflex-<sha>.tar.gz     (install and switch)
#        install_release.sh --rollback                      (switch back to the previous release)
# Layout under $BASE: releases/<time>-<sha>/, shared/.env, shared/storage/, current -> releases/...
# The site docroot (/home/chatflex/htdocs/chatflex.aljidartech.com) is a symlink to $BASE/current/public.
set -euo pipefail

BASE="${CHATFLEX_BASE:-/home/chatflex/deploy}"
PHP="${CHATFLEX_PHP:-php8.4}"
cd "$BASE"

if [ "${1:-}" = "--rollback" ]; then
  previous="$(ls -1d releases/* | sort | tail -n 2 | head -n 1)"
  [ -n "$previous" ] && [ "$previous" != "$(readlink current)" ] || { echo "No previous release." >&2; exit 1; }
  ln -sfn "$previous" current.tmp && mv -Tf current.tmp current
  "$PHP" current/artisan optimize
  echo "Rolled back to $previous (database migrations are not reversed)."
  exit 0
fi

TARBALL="${1:?Usage: install_release.sh <tarball> | --rollback}"
[ -f shared/.env ] || { echo "Missing $BASE/shared/.env; create it first (see docs/DOMAIN_AND_DEPLOYMENT.md)." >&2; exit 1; }

mkdir -p releases shared/storage/{app/public,framework/{cache/data,sessions,views},logs}
RELEASE="releases/$(date -u +%Y%m%d%H%M%S)"
mkdir -p "$RELEASE"
tar -xzf "$TARBALL" -C "$RELEASE" --strip-components=1
RELEASE="$RELEASE-$(cat "$RELEASE/REVISION")" && mv "${RELEASE%-*}" "$RELEASE"

ln -sfn "$BASE/shared/.env" "$RELEASE/.env"
ln -sfn "$BASE/shared/storage" "$RELEASE/storage"
# Shared Android APKs (/download/chatflex.apk) survive every release.
mkdir -p shared/downloads && ln -sfn "$BASE/shared/downloads" "$RELEASE/public/download"
mkdir -p "$RELEASE/bootstrap/cache"

"$PHP" "$RELEASE/artisan" migrate --force
"$PHP" "$RELEASE/artisan" optimize
"$PHP" "$RELEASE/artisan" storage:link --force >/dev/null 2>&1 || true

ln -sfn "$RELEASE" current.tmp && mv -Tf current.tmp current
"$PHP" current/artisan queue:restart >/dev/null 2>&1 || true

ls -1d releases/* | sort | head -n -5 | xargs -r rm -rf
echo "Live: $RELEASE"
