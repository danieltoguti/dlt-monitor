#!/usr/bin/env bash
# Verifica cada linha de sites.txt e avisa no Telegram quando um sistema cai, volta, ou continua fora (lembrete a cada hora).
# Para não dar alarme falso (soluço de rede do GitHub), a QUEDA só é avisada depois de FALHAS_PARA_AVISAR rodadas seguidas
# falhando (padrão 3). Uma rodada que acerta zera a contagem sem avisar nada. Avisos da mesma rodada vão numa mensagem só.
# As falhas só contam como "seguidas" se a verificação anterior foi há no máximo JANELA_FALHAS segundos (padrão 1200 = 20 min):
# rodadas muito espaçadas (notebook desligado, GitHub atrasado) não somam falhas antigas.
# Estado em estado/<nome>.txt (up|down), .falhas (seguidas), .quando (hora da última verificação) e .lembrete. Segredos: TELEGRAM_TOKEN, TELEGRAM_CHAT.
set -uo pipefail
cd "$(dirname "$0")"
ESTADO="${ESTADO:-estado}"; SITES="${SITES:-sites.txt}"; LIMITE="${FALHAS_PARA_AVISAR:-3}"; JANELA="${JANELA_FALHAS:-1200}"
mkdir -p "$ESTADO"
avisar() {
  [ -n "${TELEGRAM_TOKEN:-}" ] && [ -n "${TELEGRAM_CHAT:-}" ] || { echo "sem token/chat: $1"; return; }
  curl -fsS -m 20 "https://api.telegram.org/bot${TELEGRAM_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TELEGRAM_CHAT}" --data-urlencode "text=$1" >/dev/null 2>&1 || echo "falha ao avisar no Telegram"
}
MOTIVO=""
verificar() { # $1 url  $2 texto esperado -> 0 = ok; MOTIVO fica com o código do curl (28 = tempo esgotado, 7 = recusou, 35/60 = TLS)
  local i corpo cod rc
  for i in 1 2 3; do
    corpo="$(curl -s -m 8 --connect-timeout 5 -w '\n%{http_code}' "$1" 2>/dev/null)"; rc=$?; cod="${corpo##*$'\n'}"; corpo="${corpo%$'\n'*}"
    if [ "$rc" = 0 ] && [ "$cod" = 200 ] && { [ -z "$2" ] || grep -qF -- "$2" <<<"$corpo"; }; then return 0; fi
    MOTIVO="curl=$rc http=$cod"; sleep 4
  done
  return 1
}
# Segunda opinião: parte dos runners do GitHub não consegue chegar ao servidor mesmo com ele no ar (alarme falso de 22/12).
# Antes de avisar queda ou lembrete por falha de conexão, pergunta ao check-host.net (outras redes). 0 = algum ponto de fora
# recebeu 200. Se o serviço não responder, vale o que o runner viu (avisa). Resposta com erro ou texto errado não passa por aqui.
EXTERNA="${CHECAGEM_EXTERNA:-https://check-host.net}"
alcancavel_de_fora() { # $1 url
  case "$MOTIVO" in "curl=0 "*) return 1;; esac
  local pedido id res n
  pedido="$(curl -fsS -m 15 -G -H 'Accept: application/json' --data-urlencode "host=$1" --data 'max_nodes=3' "$EXTERNA/check-http" 2>/dev/null)"
  id="$(sed -nE 's/.*"request_id":"([A-Za-z0-9]+)".*/\1/p' <<<"$pedido")"
  [ -n "$id" ] || { echo "checagem externa indisponível"; return 1; }
  for n in 1 2 3 4; do
    sleep 5
    res="$(curl -fsS -m 10 -H 'Accept: application/json' "$EXTERNA/check-result/$id" 2>/dev/null)"
    grep -qE '\[\[1,[0-9.]+,"[^"]*","200"' <<<"$res" && return 0
  done
  return 1
}
AGORA="$(date +%s)"
HORA="$(TZ=America/Sao_Paulo date '+%d/%m %H:%M')"
LINHAS="$(grep -vE '^\s*(#|$)' "$SITES")"; [ -n "${EXTRA:-}" ] && LINHAS="$LINHAS"$'\n'"$EXTRA"
CAIU=""; LEMBRETE=""; VOLTOU=""; LIGADO=""
while IFS='|' read -r nome url esperado; do
  [ -n "$nome" ] || continue
  arq="$ESTADO/${nome}.txt"; farq="$ESTADO/${nome}.falhas"; larq="$ESTADO/${nome}.lembrete"; qarq="$ESTADO/${nome}.quando"
  [ "$nome" = TESTE ] && { arq=/dev/null; farq=/dev/null; larq=/dev/null; qarq=/dev/null; }
  antes="$(cat "$arq" 2>/dev/null || echo novo)"; falhas="$(cat "$farq" 2>/dev/null || echo 0)"; ultimo="$(cat "$larq" 2>/dev/null || echo 0)"; quando="$(cat "$qarq" 2>/dev/null || echo 0)"
  if [ "$falhas" -gt 0 ] && [ "$antes" != down ] && [ $((AGORA-quando)) -gt "$JANELA" ]; then
    echo "$nome: $falhas falha(s) antiga(s) (há mais de $((JANELA/60)) min) descartada(s)"; falhas=0
  fi
  MOTIVO=""
  if verificar "$url" "$esperado"; then
    [ "$falhas" -gt 0 ] && [ "$antes" != down ] && echo "$nome: soluço ($falhas falha(s) seguida(s) e voltou), sem aviso"
    if [ "$antes" = down ]; then VOLTOU="$VOLTOU"$'\n'"• $nome"
    elif [ "$antes" = novo ]; then LIGADO="$LIGADO"$'\n'"• $nome"; fi
    agora=up; falhas=0; ultimo=0
  else
    falhas=$((falhas+1))
    if [ "$antes" = down ]; then
      agora=down
      if [ $((AGORA-ultimo)) -ge 3500 ] && ! alcancavel_de_fora "$url"; then LEMBRETE="$LEMBRETE"$'\n'"• $nome ($url)"; ultimo="$AGORA"; fi
    elif [ "$falhas" -ge "$LIMITE" ] && alcancavel_de_fora "$url"; then
      agora=up; echo "$nome: falhou $falhas vezes daqui, mas responde de fora; sem aviso"
    elif [ "$falhas" -ge "$LIMITE" ]; then
      agora=down; CAIU="$CAIU"$'\n'"• $nome ($url)"; ultimo="$AGORA"
    else
      agora=up; echo "$nome: falhou $falhas de $LIMITE, ainda sem aviso"
    fi
  fi
  echo "$nome: $agora (antes: $antes, falhas seguidas: $falhas${MOTIVO:+, último erro: $MOTIVO})"
  [ "$arq" = /dev/null ] || { echo "$agora" > "$arq"; echo "$falhas" > "$farq"; echo "$ultimo" > "$larq"; echo "$AGORA" > "$qarq"; }
done <<<"$LINHAS"
[ -n "$CAIU" ]     && avisar "🔴 Fora do ar ($HORA), $LIMITE verificações seguidas falharam:$CAIU"
[ -n "$LEMBRETE" ] && avisar "🔴 Continua fora do ar ($HORA):$LEMBRETE"
[ -n "$VOLTOU" ]   && avisar "🟢 Voltou ($HORA):$VOLTOU"
[ -n "$LIGADO" ]   && avisar "✅ Monitor ligado, no ar ($HORA):$LIGADO"
# Atividade mínima: uma vez por semana o estado registra a semana, para o GitHub não desligar a tarefa agendada por inatividade.
SEM="$(date +%G-%V)"; [ "$(cat "$ESTADO/semana.txt" 2>/dev/null)" = "$SEM" ] || echo "$SEM" > "$ESTADO/semana.txt"
exit 0
