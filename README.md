# dlt-monitor

Monitor externo de todos os sistemas do Daniel (SIGAMAC e, depois, os outros). Verifica de fora se estão no ar e avisa pelo Telegram. Roda a cada 5 minutos no GitHub Actions.

- `sites.txt`: um sistema por linha (`nome|endereço|texto esperado`). Para incluir outro, acrescente uma linha.
- `checar.sh`: faz a verificação e manda os avisos (🔴 caiu só depois de 3 verificações seguidas falharem, 🟢 voltou, lembrete de hora em hora enquanto estiver fora; avisos da mesma rodada numa mensagem só).
- Segunda opinião: quando a falha é de conexão, antes de avisar queda o monitor pergunta ao check-host.net; se algum ponto de fora receber 200, não avisa. Se o serviço não responder, avisa normalmente.
- Segredos (não ficam no código): `TELEGRAM_TOKEN` e `TELEGRAM_CHAT`, em Settings → Secrets and variables → Actions.
- O GitHub pode atrasar a execução em alguns minutos: é aviso de queda, não relógio de precisão.
