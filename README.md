# Fluxo (projeto único, só navegador)

Um só projeto para PC e celular. O mesmo banco (Supabase) para os dois.

- Tela larga (acima de 760 px): visual do PC (`pc.css`, menu lateral).
- Tela pequena (até 760 px): visual do celular (`mobile.css` + `mobile.js`, menu de baixo com "+").
- O visual troca sozinho conforme a largura da tela.
- Para publicar: envie todos os arquivos desta pasta para a hospedagem (mantenha a pasta `supabase/` só para guardar o SQL).

## Login sem e-mail
- Entra só com utilizador e senha. Não há confirmação nem cadastro de e-mail.
- Esqueci a senha: utilizador + código de recuperação (gerado em Perfil > Segurança) + nova senha.
- Função `recuperar-senha` (Edge Function) e o Brevo não são mais usados.
