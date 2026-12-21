# Versão 1.0.5 — preparada, ainda não enviada às lojas

Guardada na branch `versao-1-0-5` (parte da `plano-c` + `etapa1-regras-cobranca`).

Entra: Cancelar pagamento (Cobranças), aviso de instalação do War Room, botão PDF, "Paga por" no painel master.
Fica para a 1.0.6: painel de WhatsApp (branch `whatsapp-automatico`) — falta teste, número oficial e definir quem paga as mensagens.

## Para gerar a build (só com autorização do Daniel e quando houver créditos)
- iPhone: acrescentar uma linha em `flutter_profissional/ios_build.txt` e enviar (isso dispara o envio ao TestFlight).
- Android: Actions > "Android para a loja" > Run workflow.
- Versão já ajustada para 1.0.5 nos dois arquivos em `.github/workflows`.
- Depois: testar no TestFlight, e o Daniel envia para revisão da Apple e do Google.
