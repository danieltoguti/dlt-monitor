#!/usr/bin/env bash
# Verifica cada linha de sites.txt e avisa no Telegram quando um sistema cai, volta, ou continua fora (lembrete a cada hora).
# O estado anterior fica em estado/<nome>.txt (up|down). Token e chat vêm dos segredos do GitHub (TELEGRAM_TOKEN, TELEGRAM_CHAT).
set -uo pipefail
cd "$(dirname "$0")"; mkdir -p estado
avisar() {
  [ -n "${TELEGRAM_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT:-}" ] || { echo "sem token/chat: $1"; return; }
  curl -fsS -m 20 "https://api.telegram.org/bot${TELEGRAM_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TELEGRAM_CHAT}" --data-urlencode "text=$1" >/dev/null 2>&1 || echo "falha ao avisar no Telegram"
}
verificar() { # $1 url  $2 texto esperado -> 0 = ok
  local i corpo cod
  for i in 1 2 3; do
    corpo="$(curl -s -m 8 --connect-timeout 5 -w '\n%{http_code}' "$1" 2>/dev/null)"; cod="${corpo##*$'\n'}"; corpo="${corpo%$'\n'*}"
    if [ "$cod" = 200 ] && { [ -z "$2" ] || grep -qF -- "$2" <<<"$corpo"; }; then return 0; fi
    sleep 3
  done
  return 1
}
HORA="$(TZ=America/Sao_Paulo date '+%d/%m %H:%M')"; MIN="$(TZ=America/Sao_Paulo date +%M)"
LINHAS="$(grep -vE '^\s*(#|$)' sites.txt)"; [ -n "${EXTRA:-}" ] && LINHAS="$LINHAS"$'\n'"$EXTRA"
while IFS='|' read -r nome url esperado; do
  [ -n "$nome" ] || continue
  arq="estado/${nome}.txt"; [ "$nome" = TESTE ] && arq=/dev/null
  antes="$(cat "$arq" 2>/dev/null || echo novo)"
  if verificar "$url" "$esperado"; then agora=up; else agora=down; fi
  echo "$nome: $agora (antes: $antes)"
  if [ "$agora" = down ]; then
    if [ "$antes" != down ] || [ "$MIN" -lt 5 ]; then avisar "🔴 $nome fora do ar ($HORA). Endereço: $url"; fi
  elif [ "$antes" = down ]; then avisar "🟢 $nome voltou ($HORA)."
  elif [ "$antes" = novo ]; then avisar "✅ Monitor ligado: $nome está no ar ($HORA)."
  fi
  [ "$arq" = /dev/null ] || echo "$agora" > "$arq"
done <<<"$LINHAS"
# Atividade mínima: uma vez por semana o estado registra a semana, para o GitHub não desligar a tarefa agendada por inatividade.
SEM="$(date +%G-%V)"; [ "$(cat estado/semana.txt 2>/dev/null)" = "$SEM" ] || echo "$SEM" > estado/semana.txt
