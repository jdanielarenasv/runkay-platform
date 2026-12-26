#!/usr/bin/env bash
# Moves the API's mail to Resend (render.yaml has the server, user and sender). The owner runs it on
# their computer and pastes the API key here: it is never shown and never leaves this computer
# except to Resend and to the API's server.
#
# 1. Sends a test mail with the key, so a wrong key or an unverified domain stops before any change.
# 2. Checks that only the mail settings would change on the server.
# 3. Saves the key as SMTP_PASSWORD in .env.beta and runs deploy-api.sh --env-only.
# If the API does not come back, it restores the previous settings here and on the server.
# Usage: scripts/beta/switch-mail-to-resend.sh
set -euo pipefail
umask 077
ROOT="$(git rev-parse --show-toplevel)"
source "$ROOT/scripts/beta/load-env.sh"
: "${BETA_API_HOST:?missing in .env.beta}" "${BETA_API_URL:?missing in .env.beta}"
: "${BETA_ADMIN_EMAIL:?missing in .env.beta}"
SSH=(ssh -i "${BETA_API_SSH_KEY:-$HOME/.ssh/runkay-beta-vultr}" -o BatchMode=yes "root@$BETA_API_HOST")
MAIL_KEYS='RUNKAY_MAIL_PROVIDER RUNKAY_MAIL_FROM SMTP_HOST SMTP_PORT SMTP_SECURE SMTP_USER SMTP_PASSWORD'
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

read -rsp 'Pega la clave de Resend (no se verá) y pulsa Enter: ' KEY
echo
if [[ ! "$KEY" =~ ^re_[A-Za-z0-9_]+$ ]]; then
  echo 'Eso no parece una clave de Resend: empiezan con «re_». No se cambió nada.' >&2
  exit 1
fi

echo "1/3 Enviando un correo de prueba a $BETA_ADMIN_EMAIL"
cat > "$WORK/mail.json" <<JSON
{"from":"Runkay <no-responder@runkay.com>","to":["$BETA_ADMIN_EMAIL"],"reply_to":"hola@runkay.com",
"subject":"Prueba de correo de Runkay","text":"Si lees esto, Runkay ya puede enviar con Resend."}
JSON
# The key goes in through standard input: as an argument, other programs could read it.
STATUS="$(printf 'header = "Authorization: Bearer %s"\n' "$KEY" |
  curl -sS --config - -o "$WORK/answer" -w '%{http_code}' -H 'Content-Type: application/json' \
    --data "@$WORK/mail.json" https://api.resend.com/emails)"
if [[ "$STATUS" != 200 ]]; then
  echo "Resend no aceptó el correo ($STATUS). No se cambió nada. Respuesta:" >&2
  cat "$WORK/answer" >&2
  exit 1
fi

echo '2/3 Comparando con la configuración del servidor'
python3 - "$BETA_ENV_FILE" "$WORK/env.beta" 3<<<"$KEY" <<'PY'
import os
import sys

key = os.fdopen(3).read().strip()
lines = open(sys.argv[1], encoding='utf-8').read().splitlines()
kept = [line for line in lines if not line.strip().startswith('SMTP_PASSWORD=')]
open(sys.argv[2], 'w', encoding='utf-8').write('\n'.join([*kept, f'SMTP_PASSWORD={key}']) + '\n')
PY
python3 "$ROOT/scripts/beta/api-env.py" "$ROOT/render.yaml" "$WORK/env.beta" > "$WORK/next"
"${SSH[@]}" cat /opt/runkay/api.env > "$WORK/current"
OTHERS="$(python3 - "$WORK/current" "$WORK/next" "$MAIL_KEYS" <<'PY'
import sys

read = lambda path: dict(line.rstrip('\n').split('=', 1) for line in open(path, encoding='utf-8') if '=' in line)
before, after = read(sys.argv[1]), read(sys.argv[2])
changed = {key for key in before.keys() | after.keys() if before.get(key) != after.get(key)}
print(' '.join(sorted(changed - set(sys.argv[3].split()))))
PY
)"
if [[ -n "$OTHERS" ]]; then
  echo "También cambiarían otras variables: $OTHERS" >&2
  echo 'No se cambió nada. Avisa a Claude con esa lista (son solo nombres, sin valores).' >&2
  exit 1
fi

echo '3/3 Guardando la clave y reiniciando la API'
cp "$BETA_ENV_FILE" "$BETA_ENV_FILE.before-resend"
"${SSH[@]}" 'cp -p /opt/runkay/api.env /opt/runkay/api.env.before-resend'
cat "$WORK/env.beta" > "$BETA_ENV_FILE"
if ! "$ROOT/scripts/beta/deploy-api.sh" --env-only; then
  echo 'La API no respondió: vuelvo a la configuración anterior.' >&2
  cat "$BETA_ENV_FILE.before-resend" > "$BETA_ENV_FILE"
  "${SSH[@]}" 'cp -p /opt/runkay/api.env.before-resend /opt/runkay/api.env; docker rm -f runkay-api >/dev/null 2>&1; docker run -d --name runkay-api --restart unless-stopped --memory 700m -p 127.0.0.1:4000:4000 --env-file /opt/runkay/api.env runkay-beta-api:latest >/dev/null'
  exit 1
fi
echo "Listo: Runkay ya envía con Resend. Revisa que la prueba llegó a $BETA_ADMIN_EMAIL (mira también en Spam)."
