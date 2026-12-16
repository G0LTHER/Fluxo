# Fluxo — Supabase (banco + recuperação de senha por e-mail)

Mesmo banco para a versão web (PC) e para a versão celular.

1. **Banco:** (versão com setores e ciclos da escala; o arquivo já inclui a recuperação por e-mail) Supabase > SQL Editor > New query > cole TODO o `fluxo-banco-completo.sql` > Run.
   (É o seu banco completo + a recuperação por e-mail. Pode rodar de novo quando quiser; não apaga dados.)
   Authentication > Providers > Email: "Confirm email" DESLIGADO.
2. **E-mail de envio (Brevo, grátis):** crie conta em brevo.com, confirme o seu e-mail em Senders e crie uma chave em SMTP & API > API Keys.
3. **Função:** Edge Functions > Deploy a new function > nome `recuperar-senha` > cole `functions/recuperar-senha/index.ts` > Deploy.
   Nas configurações da função, desligue "Verify JWT".
4. **Segredos:** Edge Functions > Secrets > `BREVO_API_KEY` e `EMAIL_REMETENTE` (opcional `EMAIL_NOME`).
5. Publique os arquivos do site (a pasta inteira, inclusive `email-gate.js`).

Como funciona: ao entrar, quem não tem e-mail confirmado vê uma tela pedindo o e-mail e o código enviado a ele.
No login e no "Esqueci a senha" dá para usar utilizador ou e-mail confirmado. O código de recuperação antigo continua valendo.

Se você já tinha rodado uma versão anterior do banco, rode também `fluxo_update_semanas_funcoes.sql` (número de semanas por setor). Quem rodar o `fluxo-banco-completo.sql` novo não precisa dele.
