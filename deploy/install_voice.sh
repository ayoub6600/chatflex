#!/usr/bin/env bash
# Installs (or updates) the ChatFlex voice service on a shared CPU server as a
# low-priority systemd service, so the server's own apps always come first.
#
# Run as root from a copy of services/voice:
#   VOICE_CPUS=3 VOICE_MEMORY=8G bash install_voice.sh /tmp/chatflex-voice-src
#
# - Listens on 127.0.0.1:8077 only. Another server reaches it through an HTTPS
#   reverse proxy, never directly.
# - The token lives in /etc/chatflex-voice.env (root, 600). The first install
#   reads it from stdin when piped, otherwise makes a new one.
# - Limits: VOICE_CPUS cores at most, VOICE_MEMORY RAM, lowest CPU and disk
#   priority, and the service itself answers "busy" when the server's other
#   programs use more than half the CPU.
set -euo pipefail

SRC="${1:?Usage: install_voice.sh <path to services/voice>}"
CPUS="${VOICE_CPUS:-2}"
MEMORY="${VOICE_MEMORY:-8G}"
HOME_DIR=/opt/chatflex-voice
ENV_FILE=/etc/chatflex-voice.env

[ "$(id -u)" = 0 ] || { echo "Run as root." >&2; exit 1; }
[ -f "$SRC/voice_service.py" ] || { echo "No voice_service.py in $SRC." >&2; exit 1; }

missing=()
for pkg in python3-venv ffmpeg libsndfile1; do
  dpkg -s "$pkg" >/dev/null 2>&1 || missing+=("$pkg")
done
if [ "${#missing[@]}" -gt 0 ]; then
  apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq --no-install-recommends "${missing[@]}"
fi

id chatflex-voice >/dev/null 2>&1 || useradd --system --home-dir "$HOME_DIR" --shell /usr/sbin/nologin chatflex-voice
mkdir -p "$HOME_DIR/app" "$HOME_DIR/cache"
cp "$SRC/voice_service.py" "$SRC/requirements.txt" "$HOME_DIR/app/"
rm -rf "$HOME_DIR/app/voices" && cp -r "$SRC/voices" "$HOME_DIR/app/voices"

if [ ! -x "$HOME_DIR/venv/bin/python" ]; then
  python3 -m venv "$HOME_DIR/venv"
fi
"$HOME_DIR/venv/bin/pip" install -q --upgrade pip
"$HOME_DIR/venv/bin/pip" install -q --extra-index-url https://download.pytorch.org/whl/cpu \
  torch==2.6.0+cpu torchaudio==2.6.0+cpu
"$HOME_DIR/venv/bin/pip" install -q -r "$HOME_DIR/app/requirements.txt"
chown -R chatflex-voice: "$HOME_DIR"

if [ ! -s "$ENV_FILE" ]; then
  if [ ! -t 0 ]; then token="$(head -c 200 | tr -d '\r\n ')"; else token=""; fi
  [ "${#token}" -ge 24 ] || token="$(openssl rand -hex 32)"
  umask 077
  printf 'VOICE_TOKEN=%s\n' "$token" > "$ENV_FILE"
  unset token
fi
chmod 600 "$ENV_FILE"

cat > /etc/systemd/system/chatflex-voice.service <<UNIT
[Unit]
Description=ChatFlex voice (Chatterbox, low priority)
After=network-online.target

[Service]
User=chatflex-voice
WorkingDirectory=$HOME_DIR/app
EnvironmentFile=$ENV_FILE
Environment=VOICE_DIR=$HOME_DIR/app/voices HF_HOME=$HOME_DIR/cache VOICE_PRELOAD=1
Environment=HOME=$HOME_DIR/cache XDG_CACHE_HOME=$HOME_DIR/cache
Environment=VOICE_THREADS=$CPUS VOICE_MAX_OTHERS_SHARE=0.5 VOICE_MAX_WAITING=3
ExecStart=$HOME_DIR/venv/bin/uvicorn voice_service:app --host 127.0.0.1 --port 8077 --workers 1
Restart=on-failure
RestartSec=10
# The server's own apps come first.
Nice=15
CPUWeight=20
IOWeight=20
CPUQuota=${CPUS}00%
MemoryHigh=$MEMORY
MemoryMax=$MEMORY
MemorySwapMax=0
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=$HOME_DIR/cache
PrivateTmp=true

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable chatflex-voice >/dev/null
systemctl restart chatflex-voice

echo "Waiting for the model to load (the first start downloads about 3 GB)..."
for _ in $(seq 1 180); do
  if curl -fsS http://127.0.0.1:8077/health >/dev/null 2>&1; then
    curl -fsS http://127.0.0.1:8077/health; echo
    exit 0
  fi
  sleep 5
done
echo "The service did not answer in 15 minutes: journalctl -u chatflex-voice -n 50" >&2
exit 1
