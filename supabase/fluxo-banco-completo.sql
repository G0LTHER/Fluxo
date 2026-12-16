-- =====================================================================
--  FLUXO — BANCO DE DADOS COMPLETO (Supabase / PostgreSQL)
--  Versão unificada: banco completo + chat entre pessoas + envio de PDF,
--  imagem e TXT + RECUPERAÇÃO DE SENHA POR E-MAIL + entrar com e-mail.
--  Cobre: index, menu (com chat flutuante), perfil, escala, calendario
--  (versão web e versão celular usam o MESMO banco).
--
--  COMO USAR
--  1. Supabase > SQL Editor > New query > cole TUDO > Run.
--  2. Pode rodar de novo quando quiser: NÃO apaga dados (mensagens,
--     relatórios, escala, contas). Só recria as funções, as políticas
--     de segurança e acrescenta o que faltar.
--  3. Authentication > Providers > Email: deixe "Confirm email" DESLIGADO
--     (o login usa utilizador@fluxo.com, que não é um e-mail real).
--  4. Para o envio do e-mail: crie a Edge Function "recuperar-senha"
--     (arquivo supabase/functions/recuperar-senha/index.ts) e cadastre
--     os segredos BREVO_API_KEY e EMAIL_REMETENTE.
--
--  REGRAS
--  - Login (auth/perfis) e Escala NUNCA são apagados pela limpeza.
--  - Chat avisa aos 800 MB; limpeza automática aos 4 GB
--    (FAAs / provisórias / SAME concluídas e mensagens antigas).
--  - Tudo é privado por padrão (RLS): só você e quem você aceitou veem.
--  - O Fluxo Bot não usa banco.
--
--  NOVO NESTA VERSÃO (escala por SETOR e CICLO por setor)
--  - Tabelas escala_setores / escala_setor_pessoas / escala_turnos e as
--    funções setores_listar, setor_criar, setor_apagar, setor_pessoa,
--    setor_turno, setor_semana e escala_semana_geral fazem parte DESTE arquivo.
--  - CONVIDADOS: pessoas sem conta no Fluxo entram na escala do setor
--    (escala_setor_convidados / escala_turnos_conv).
--  - CICLO: cada setor tem Semana 1 a 4 com giro por pessoa
--    (escala_setor_ciclo / escala_setor_config, funções setor_ciclo_* e
--    escala_ciclo_geral para a semana da dashboard).
--  - Acesso: só quem criou o setor, quem está nele e os contatos de quem
--    criou enxergam e editam. Nome do setor é único por criador.
--
--  (recuperação por e-mail)
--  - perfis.email_verificado: o e-mail só vale para recuperar a senha
--    depois de confirmado com um código de 6 dígitos.
--  - recuperacao_codigos: guarda os códigos (só o hash, valem 10 min).
--  - confirmar_email / redefinir_senha_email / meu_email_recuperacao.
--  - resolver_login: permite ENTRAR e recuperar a senha digitando o
--    e-mail (somente e-mail confirmado e de uma única conta).
--  - O código de recuperação antigo (redefinir_senha) continua valendo.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;
create extension if not exists pg_trgm  with schema extensions;

-- ---------------------------------------------------------------------
-- 0. Remove versões antigas das funções (as tabelas e os dados ficam)
-- ---------------------------------------------------------------------
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prokind = 'f' and p.proname in (
      '_hoje','_segunda','_nome','_uid_de','_amigos','_esc_agora','_troca_json','_uso_chat','_perfis_email_trg',
      'handle_new_user','marcar_presenca','listar_contatos','contato_solicitar','contato_responder',
      'contato_cancelar','remover_contato','contato_pedidos','contato_pedidos_qtd','contato_sugestoes',
      'atualizar_status','status_recuperacao','gerar_codigo_recuperacao','redefinir_senha','apagar_minha_conta',
      'meu_email_recuperacao','confirmar_email','redefinir_senha_email','resolver_login',
      'chat_conversa','chat_resumo','chat_marcar_lidas','chat_enviar','chat_enviar_pdf','chat_enviar_arquivo','chat_arquivo_obter',
      'chat_apagar_mensagem','chat_apagar_conversa','chat_uso','chat_limpar','chamar_limpeza_manual','limpeza_automatica',
      'escala_ver','escala_donos','escala_salvar_semana','escala_definir_vigente','escala_apagar_semana','escala_hoje',
      'escala_trocas','escala_trocas_qtd','escala_trocas_periodo','escala_troca_pedir','escala_troca_responder','escala_troca_cancelar',
      'cal_pessoas','cal_eventos','cal_evento_salvar','cal_evento_apagar',
      '_setor_acesso','setores_listar','setor_criar','setor_apagar','setor_pessoa','setor_turno','setor_semana','escala_semana_geral','setor_convidado_add','setor_convidado_rem','setor_turno_conv',
      'setor_ciclo_ver','setor_ciclo_linha','setor_ciclo_linha_rem','setor_ciclo_limpar','setor_ciclo_vigente','setor_ciclo_semanas','escala_ciclo_geral')
  loop
    execute format('drop function if exists %s cascade', f.sig);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 1. TABELAS
-- ---------------------------------------------------------------------
-- VERIFICAÇÃO GERAL: se alguma tabela já existente é de uma versão antiga
-- (faltam colunas essenciais), ela é guardada com outro nome
-- (nome_antiga_AAAAMMDDHHMMSS) e recriada no formato novo logo abaixo.
-- Nada é apagado. As tabelas "filhas" acompanham a "mãe".
do $$
declare
  v_suf text := to_char(now(), 'YYYYMMDDHH24MISS');
  v_def text[] := array[
    'fluxo_config:chave,valor',
    'perfis:user_id,usuario',
    'relatorio:id,user_id,data,categoria,descricao,status',
    'relatorio_comentarios:id,relatorio_id,user_id,texto,criado_em',
    'relatorio_anexos:id,relatorio_id,user_id,nome,conteudo,criado_em',
    'listas:user_id,categoria,texto,dados',
    'chat_mensagens:id,de,para,texto,criado_em',
    'chat_arquivos:id,mensagem_id,de,para,nome,base64',
    'escala_semanas:dono,numero,nome',
    'escala_linhas:id,dono,numero,usuario_id,convidado,ordem,dias',
    'escala_config:dono,vigente_numero,vigente_segunda',
    'escala_trocas:id,dono,data,de,para,status,criado_em',
    'cal_eventos:id,dono_id,titulo,inicio,fim,tipo',
    'limpeza_log:id,banco_bytes,relatorios,mensagens'];
  v_bad text[] := '{}';
  v_item text; v_t text; v_c text; v_old text; v_seq text; r record;
begin
  foreach v_item in array v_def loop
    v_t := split_part(v_item, ':', 1);
    if to_regclass('public.' || v_t) is null then continue; end if;
    foreach v_c in array string_to_array(split_part(v_item, ':', 2), ',') loop
      -- a coluna precisa existir e, se for de usuário (uuid), ter o tipo certo
      if not exists (select 1 from information_schema.columns
                     where table_schema = 'public' and table_name = v_t and column_name = v_c
                       and (v_c not in ('user_id','de','para','dono','dono_id','usuario_id') or data_type = 'uuid')) then
        v_bad := v_bad || v_t;
        exit;
      end if;
    end loop;
  end loop;

  if 'relatorio' = any (v_bad)      then v_bad := v_bad || array['relatorio_comentarios', 'relatorio_anexos']; end if;
  if 'chat_mensagens' = any (v_bad) then v_bad := v_bad || array['chat_arquivos']; end if;
  if 'escala_semanas' = any (v_bad) then v_bad := v_bad || array['escala_linhas']; end if;
  v_bad := array(select distinct x from unnest(v_bad) x);

  foreach v_t in array v_bad loop
    if to_regclass('public.' || v_t) is null then continue; end if;
    v_old := v_t || '_antiga_' || v_suf;
    v_seq := null;
    if exists (select 1 from information_schema.columns
               where table_schema = 'public' and table_name = v_t and column_name = 'id') then
      v_seq := pg_get_serial_sequence('public.' || quote_ident(v_t), 'id');
    end if;
    execute format('alter table public.%I rename to %I', v_t, v_old);
    for r in select indexname from pg_indexes where schemaname = 'public' and tablename = v_old loop
      execute format('alter index public.%I rename to %I', r.indexname, left(r.indexname, 40) || '_' || v_suf);
    end loop;
    if v_seq is not null then
      execute format('alter sequence %s rename to %I', v_seq, left(v_t, 35) || '_seq_' || v_suf);
    end if;
    raise notice 'Tabela antiga % guardada como %', v_t, v_old;
  end loop;
end $$;

create table if not exists public.fluxo_config (
  chave text primary key,
  valor bigint not null
);
insert into public.fluxo_config (chave, valor) values
  ('aviso_bytes',  800::bigint * 1024 * 1024),
  ('limite_bytes', 4::bigint * 1024 * 1024 * 1024),
  ('dias_relatorio', 90),
  ('dias_chat', 30)
on conflict (chave) do nothing;

create table if not exists public.perfis (
  user_id uuid primary key references auth.users(id) on delete cascade,
  usuario text not null,
  nome text,
  foto text,
  email_contato text,
  email_verificado boolean not null default false,
  ano_nascimento int,
  ultima_presenca timestamptz,
  recovery_hash text,
  recovery_falhas int not null default 0,
  recovery_bloqueado_ate timestamptz,
  criado_em timestamptz not null default now()
);
alter table public.perfis add column if not exists nome text;
alter table public.perfis add column if not exists foto text;
alter table public.perfis add column if not exists email_contato text;
alter table public.perfis add column if not exists email_verificado boolean not null default false;
alter table public.perfis add column if not exists ano_nascimento int;
alter table public.perfis add column if not exists ultima_presenca timestamptz;
alter table public.perfis add column if not exists recovery_hash text;
alter table public.perfis add column if not exists recovery_falhas int not null default 0;
alter table public.perfis add column if not exists recovery_bloqueado_ate timestamptz;
alter table public.perfis add column if not exists criado_em timestamptz not null default now();
create unique index if not exists perfis_usuario_uq on public.perfis (lower(usuario));

-- Códigos de 6 dígitos enviados por e-mail (confirmar e-mail / recuperar senha).
-- Só o hash fica guardado e vale 10 minutos. O app não lê esta tabela:
-- só a Edge Function (servidor) e as funções do banco.
create table if not exists public.recuperacao_codigos (
  user_id uuid not null references auth.users(id) on delete cascade,
  tipo text not null check (tipo in ('confirmar','recuperar')),
  email text not null,
  codigo_hash text not null,
  expira_em timestamptz not null,
  falhas int not null default 0,
  bloqueado_ate timestamptz,
  criado_em timestamptz not null default now(),
  primary key (user_id, tipo)
);

-- MIGRAÇÃO: se a tabela "contatos" é de uma versão antiga (sem as colunas
-- "de" e "para"), ela é guardada com outro nome (contatos_antiga_AAAAMMDDHHMMSS),
-- a tabela nova é criada e os contatos antigos são copiados (quando as colunas
-- antigas são reconhecidas). Nada é apagado.
do $$
declare
  v_suf text := to_char(now(), 'YYYYMMDDHH24MISS');
  v_old text := 'contatos_antiga_' || to_char(now(), 'YYYYMMDDHH24MISS');
  v_pares text[] := array[
    'user_id,contato_id','usuario_id,contato_id','usuario_id,amigo_id','user_id,amigo_id',
    'user_id,friend_id','solicitante,destinatario','remetente,destinatario','user_a,user_b',
    'de_id,para_id','origem,destino','de,destino','origem,para','usuario,contato','a,b'];
  v_par text; v_c1 text; v_c2 text; v_st text; v_expr text; v_n bigint; r record;
begin
  if to_regclass('public.contatos') is null then return; end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'contatos' and column_name = 'de')
     and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'contatos' and column_name = 'para') then
    return;   -- já está no formato novo
  end if;

  execute format('alter table public.contatos rename to %I', v_old);
  for r in select indexname from pg_indexes where schemaname = 'public' and tablename = v_old loop
    execute format('alter index public.%I rename to %I', r.indexname, left(r.indexname, 40) || '_' || v_suf);
  end loop;

  create table public.contatos (
    de uuid not null references auth.users(id) on delete cascade,
    para uuid not null references auth.users(id) on delete cascade,
    status text not null default 'pendente' check (status in ('pendente','aceito')),
    criado_em timestamptz not null default now(),
    aceito_em timestamptz,
    primary key (de, para),
    check (de <> para)
  );

  foreach v_par in array v_pares loop
    v_c1 := split_part(v_par, ',', 1);
    v_c2 := split_part(v_par, ',', 2);
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = v_old and column_name = v_c1 and data_type = 'uuid')
       and exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = v_old and column_name = v_c2 and data_type = 'uuid') then
      select column_name into v_st from information_schema.columns
       where table_schema = 'public' and table_name = v_old and column_name = 'status';
      if v_st is null then
        v_expr := '''aceito''';
      else
        v_expr := 'case when lower(o.status::text) in (''aceito'',''aceita'',''accepted'',''ativo'') then ''aceito'' else ''pendente'' end';
      end if;
      execute format(
        'insert into public.contatos (de, para, status, aceito_em) '
        'select o.%1$I, o.%2$I, %3$s, case when %3$s = ''aceito'' then now() end '
        'from public.%4$I o '
        'where o.%1$I <> o.%2$I '
        'and exists (select 1 from auth.users u where u.id = o.%1$I) '
        'and exists (select 1 from auth.users u where u.id = o.%2$I) '
        'on conflict do nothing', v_c1, v_c2, v_expr, v_old);
      get diagnostics v_n = row_count;
      raise notice 'Contatos copiados da tabela antiga (%, %): %', v_c1, v_c2, v_n;
      exit;
    end if;
  end loop;
  raise notice 'Tabela antiga guardada como %', v_old;
end $$;

create table if not exists public.contatos (
  de uuid not null references auth.users(id) on delete cascade,
  para uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pendente' check (status in ('pendente','aceito')),
  criado_em timestamptz not null default now(),
  aceito_em timestamptz,
  primary key (de, para),
  check (de <> para)
);
create index if not exists contatos_para_idx on public.contatos (para, status);

-- Contatos duplicados: se existem as duas linhas (A->B e B->A), as duas
-- pessoas se querem como contato, então vira "aceito" e fica só uma linha.
update public.contatos c
   set status = 'aceito', aceito_em = coalesce(c.aceito_em, now())
 where c.status <> 'aceito'
   and exists (select 1 from public.contatos d where d.de = c.para and d.para = c.de);

with r as (
  select de, para,
         row_number() over (
           partition by least(de, para), greatest(de, para)
           order by (status = 'aceito') desc, criado_em, de) as rn
  from public.contatos)
delete from public.contatos c
using r
where r.rn > 1 and c.de = r.de and c.para = r.para;

-- Impede que o par duplicado volte (A->B e B->A ao mesmo tempo)
create unique index if not exists contatos_par_uq
  on public.contatos (least(de, para), greatest(de, para));

create table if not exists public.relatorio (
  id bigserial primary key,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  data date not null default current_date,
  categoria text not null default 'faa',
  responsavel text,
  descricao text not null default '',
  detalhe text not null default '',
  status text not null default 'pendente' check (status in ('pendente','executando','concluido')),
  executor text,
  executor_id uuid references auth.users(id) on delete set null,
  iniciado_em timestamptz,
  concluido_em timestamptz,
  prazo_urgente smallint check (prazo_urgente between 1 and 3),
  urgente_desde date,
  criado_em timestamptz not null default now()
);
alter table public.relatorio add column if not exists responsavel text;
alter table public.relatorio add column if not exists detalhe text not null default '';
alter table public.relatorio add column if not exists executor text;
alter table public.relatorio add column if not exists executor_id uuid references auth.users(id) on delete set null;
alter table public.relatorio add column if not exists iniciado_em timestamptz;
alter table public.relatorio add column if not exists concluido_em timestamptz;
alter table public.relatorio add column if not exists prazo_urgente smallint;
alter table public.relatorio add column if not exists urgente_desde date;
alter table public.relatorio add column if not exists criado_em timestamptz not null default now();
create index if not exists relatorio_user_idx   on public.relatorio (user_id);
create index if not exists relatorio_status_idx on public.relatorio (status, categoria, concluido_em);
create index if not exists relatorio_desc_trgm  on public.relatorio using gin (descricao extensions.gin_trgm_ops);

create table if not exists public.relatorio_comentarios (
  id bigserial primary key,
  relatorio_id bigint not null references public.relatorio(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  autor text,
  texto text not null check (length(texto) between 1 and 2000),
  criado_em timestamptz not null default now()
);
create index if not exists relcom_rel_idx on public.relatorio_comentarios (relatorio_id, criado_em);

create table if not exists public.relatorio_anexos (
  id bigserial primary key,
  relatorio_id bigint not null references public.relatorio(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  nome text not null,
  tamanho bigint not null default 0 check (tamanho <= 5 * 1024 * 1024),
  conteudo text not null,
  criado_em timestamptz not null default now()
);
create index if not exists relanx_rel_idx on public.relatorio_anexos (relatorio_id, criado_em);

create table if not exists public.listas (
  user_id uuid not null references auth.users(id) on delete cascade,
  categoria text not null,
  texto text not null default '',
  dados jsonb not null default '[]'::jsonb,
  atualizado_em timestamptz not null default now(),
  primary key (user_id, categoria)
);

create table if not exists public.chat_mensagens (
  id bigserial primary key,
  de uuid not null references auth.users(id) on delete cascade,
  para uuid not null references auth.users(id) on delete cascade,
  texto text not null,
  criado_em timestamptz not null default now(),
  lida_em timestamptz
);
alter table public.chat_mensagens add column if not exists lida_em timestamptz;
create index if not exists chat_msg_para_idx on public.chat_mensagens (para, lida_em);
create index if not exists chat_msg_par_idx  on public.chat_mensagens (de, para, id);

create table if not exists public.chat_arquivos (
  id bigserial primary key,
  mensagem_id bigint unique references public.chat_mensagens(id) on delete cascade,
  de uuid not null references auth.users(id) on delete cascade,
  para uuid not null references auth.users(id) on delete cascade,
  nome text not null,
  tamanho bigint not null default 0,
  base64 text not null,
  tipo text not null default 'application/pdf',
  criado_em timestamptz not null default now()
);

create table if not exists public.escala_semanas (
  dono uuid not null references auth.users(id) on delete cascade,
  numero smallint not null check (numero between 1 and 4),
  nome text,
  atualizado_em timestamptz not null default now(),
  primary key (dono, numero)
);
create table if not exists public.escala_linhas (
  id bigserial primary key,
  dono uuid not null,
  numero smallint not null,
  usuario_id uuid references auth.users(id) on delete cascade,
  convidado text,
  ordem int not null default 0,
  dias jsonb not null default '["","","","","","",""]'::jsonb,
  foreign key (dono, numero) references public.escala_semanas(dono, numero) on delete cascade,
  check ((usuario_id is null) <> (convidado is null))
);
create unique index if not exists escala_linha_user_uq on public.escala_linhas (dono, numero, usuario_id) where usuario_id is not null;
create unique index if not exists escala_linha_conv_uq on public.escala_linhas (dono, numero, lower(convidado)) where convidado is not null;
create index if not exists escala_linha_user_idx on public.escala_linhas (usuario_id);

create table if not exists public.escala_config (
  dono uuid primary key references auth.users(id) on delete cascade,
  vigente_numero smallint,
  vigente_segunda date
);
create table if not exists public.escala_trocas (
  id bigserial primary key,
  dono uuid not null references auth.users(id) on delete cascade,
  data date not null,
  de uuid not null references auth.users(id) on delete cascade,
  para uuid not null references auth.users(id) on delete cascade,
  nota text,
  status text not null default 'pendente' check (status in ('pendente','aceita')),
  criado_em timestamptz not null default now(),
  respondido_em timestamptz,
  check (de <> para)
);
create index if not exists escala_trocas_data_idx on public.escala_trocas (data, status);

create table if not exists public.cal_eventos (
  id bigserial primary key,
  dono_id uuid not null references auth.users(id) on delete cascade,
  titulo text not null,
  descricao text not null default '',
  inicio date not null,
  fim date not null,
  hora_ini text,
  hora_fim text,
  cor text not null default 'azul',
  partilhado boolean not null default false,
  tipo text not null default 'evento' check (tipo in ('evento','folga')),
  criado_em timestamptz not null default now(),
  check (fim >= inicio)
);
create index if not exists cal_eventos_dono_idx on public.cal_eventos (dono_id, inicio, fim);

create table if not exists public.limpeza_log (
  id bigserial primary key,
  em timestamptz not null default now(),
  banco_bytes bigint,
  relatorios int,
  mensagens int
);

-- Garante TODAS as colunas nas tabelas que já existiam (versões antigas).
alter table public.relatorio_comentarios add column if not exists autor text;
alter table public.relatorio_comentarios add column if not exists criado_em timestamptz not null default now();
alter table public.relatorio_anexos add column if not exists tamanho bigint not null default 0;
alter table public.relatorio_anexos add column if not exists criado_em timestamptz not null default now();
alter table public.listas add column if not exists texto text not null default '';
alter table public.listas add column if not exists dados jsonb not null default '[]'::jsonb;
alter table public.listas add column if not exists atualizado_em timestamptz not null default now();
alter table public.chat_arquivos add column if not exists tamanho bigint not null default 0;
alter table public.chat_arquivos add column if not exists tipo text not null default 'application/pdf';
alter table public.chat_arquivos add column if not exists criado_em timestamptz not null default now();
alter table public.escala_semanas add column if not exists nome text;
alter table public.escala_semanas add column if not exists atualizado_em timestamptz not null default now();
alter table public.escala_linhas add column if not exists ordem int not null default 0;
alter table public.escala_linhas add column if not exists dias jsonb not null default '["","","","","","",""]'::jsonb;
alter table public.escala_config add column if not exists vigente_numero smallint;
alter table public.escala_config add column if not exists vigente_segunda date;
alter table public.escala_trocas add column if not exists nota text;
alter table public.escala_trocas add column if not exists respondido_em timestamptz;
alter table public.cal_eventos add column if not exists descricao text not null default '';
alter table public.cal_eventos add column if not exists hora_ini text;
alter table public.cal_eventos add column if not exists hora_fim text;
alter table public.cal_eventos add column if not exists cor text not null default 'azul';
alter table public.cal_eventos add column if not exists partilhado boolean not null default false;
alter table public.cal_eventos add column if not exists criado_em timestamptz not null default now();
alter table public.limpeza_log add column if not exists em timestamptz not null default now();

-- ---------------------------------------------------------------------
-- 2. FUNÇÕES AUXILIARES
-- ---------------------------------------------------------------------
create function public._hoje() returns date
language sql stable as $$ select (now() at time zone 'America/Sao_Paulo')::date $$;

create function public._segunda(d date) returns date
language sql immutable as $$ select date_trunc('week', d::timestamp)::date $$;

-- Aceita "@usuario" e espaços ao procurar a pessoa
create function public._uid_de(p_usuario text) returns uuid
language sql stable security definer set search_path = public as $$
  select user_id from public.perfis
  where lower(usuario) = lower(regexp_replace(btrim(coalesce(p_usuario, '')), '^@', '')) limit 1
$$;

create function public._nome(u uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(nullif(nome, ''), usuario) from public.perfis where user_id = u
$$;

create function public._amigos(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select a is not null and b is not null and (a = b or exists (
    select 1 from public.contatos c
    where c.status = 'aceito' and ((c.de = a and c.para = b) or (c.de = b and c.para = a))))
$$;

create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_usuario text;
begin
  v_usuario := lower(coalesce(nullif(new.raw_user_meta_data->>'usuario', ''), split_part(new.email, '@', 1)));
  insert into public.perfis (user_id, usuario, nome, email_contato)
  values (new.id, v_usuario,
          nullif(btrim(coalesce(new.raw_user_meta_data->>'nome','') || ' ' || coalesce(new.raw_user_meta_data->>'sobrenome','')), ''),
          nullif(new.raw_user_meta_data->>'email_contato', ''))
  on conflict do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

insert into public.perfis (user_id, usuario, nome, email_contato)
select u.id, lower(coalesce(nullif(u.raw_user_meta_data->>'usuario',''), split_part(u.email,'@',1))),
       nullif(btrim(coalesce(u.raw_user_meta_data->>'nome','') || ' ' || coalesce(u.raw_user_meta_data->>'sobrenome','')), ''),
       nullif(u.raw_user_meta_data->>'email_contato','')
from auth.users u
where not exists (select 1 from public.perfis p where p.user_id = u.id)
on conflict do nothing;

-- Se a pessoa troca o e-mail no perfil, ele volta a ficar "não confirmado".
create function public._perfis_email_trg() returns trigger
language plpgsql as $$
begin
  if new.email_contato is distinct from old.email_contato
     and coalesce(current_setting('fluxo.confirmando', true), '') <> '1' then
    new.email_verificado := false;
  end if;
  return new;
end $$;
drop trigger if exists perfis_email_trg on public.perfis;
create trigger perfis_email_trg before update on public.perfis
  for each row execute function public._perfis_email_trg();

create function public.marcar_presenca() returns void
language sql security definer set search_path = public as $$
  update public.perfis set ultima_presenca = now() where user_id = auth.uid()
$$;

-- ---------------------------------------------------------------------
-- 3. CONTATOS
-- ---------------------------------------------------------------------
-- nunca devolve a mesma pessoa duas vezes
create function public.listar_contatos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('user_id', x.user_id, 'usuario', x.usuario, 'nome', x.nome, 'foto', x.foto)
                            order by coalesce(nullif(x.nome,''), x.usuario)), '[]'::jsonb)
  from (select distinct p.user_id, p.usuario, p.nome, p.foto
        from public.contatos c
        join public.perfis p on p.user_id = case when c.de = auth.uid() then c.para else c.de end
        where c.status = 'aceito' and auth.uid() in (c.de, c.para)) x
$$;

-- sem erro se as duas pessoas pedirem ao mesmo tempo
create function public.contato_solicitar(p_usuario text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); alvo uuid;
begin
  if me is null then return 'sem_permissao'; end if;
  alvo := public._uid_de(p_usuario);
  if alvo is null then return 'nao_encontrado'; end if;
  if alvo = me then return 'proprio'; end if;
  if public._amigos(me, alvo) then return 'ja_contato'; end if;
  if exists (select 1 from public.contatos where de = me and para = alvo and status = 'pendente') then return 'ja_pendente'; end if;
  if exists (select 1 from public.contatos where de = alvo and para = me and status = 'pendente') then
    update public.contatos set status = 'aceito', aceito_em = now() where de = alvo and para = me;
    return 'aceito';
  end if;
  insert into public.contatos (de, para) values (me, alvo) on conflict do nothing;
  return 'ok';
end $$;

create function public.contato_responder(p_usuario text, p_aceitar boolean) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); alvo uuid;
begin
  if me is null then return 'sem_permissao'; end if;
  alvo := public._uid_de(p_usuario);
  if alvo is null or not exists (select 1 from public.contatos where de = alvo and para = me and status = 'pendente') then
    return 'nao_encontrado';
  end if;
  if p_aceitar then
    update public.contatos set status = 'aceito', aceito_em = now() where de = alvo and para = me;
    return 'ok';
  end if;
  delete from public.contatos where de = alvo and para = me and status = 'pendente';
  return 'recusado';
end $$;

create function public.contato_cancelar(p_usuario text) returns text
language plpgsql security definer set search_path = public as $$
declare alvo uuid := public._uid_de(p_usuario);
begin
  delete from public.contatos where de = auth.uid() and para = alvo and status = 'pendente';
  return 'ok';
end $$;

create function public.remover_contato(p_usuario text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); alvo uuid := public._uid_de(p_usuario);
begin
  delete from public.contatos where status = 'aceito' and ((de = me and para = alvo) or (de = alvo and para = me));
  return 'ok';
end $$;

create function public.contato_pedidos() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'recebidos', coalesce((select jsonb_agg(jsonb_build_object('usuario', p.usuario, 'nome', p.nome, 'foto', p.foto) order by c.criado_em)
                           from public.contatos c join public.perfis p on p.user_id = c.de
                           where c.para = auth.uid() and c.status = 'pendente'), '[]'::jsonb),
    'enviados',  coalesce((select jsonb_agg(jsonb_build_object('usuario', p.usuario, 'nome', p.nome, 'foto', p.foto) order by c.criado_em)
                           from public.contatos c join public.perfis p on p.user_id = c.para
                           where c.de = auth.uid() and c.status = 'pendente'), '[]'::jsonb))
$$;

create function public.contato_pedidos_qtd() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.contatos where para = auth.uid() and status = 'pendente'
$$;

create function public.contato_sugestoes() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(x order by lower(coalesce(x->>'nome', x->>'usuario'))), '[]'::jsonb) from (
    select jsonb_build_object(
      'usuario', p.usuario, 'nome', p.nome, 'foto', p.foto,
      'recebido', exists (select 1 from public.contatos c where c.de = p.user_id and c.para = auth.uid() and c.status = 'pendente'),
      'enviado',  exists (select 1 from public.contatos c where c.de = auth.uid() and c.para = p.user_id and c.status = 'pendente')) as x
    from public.perfis p
    where auth.uid() is not null and p.user_id <> auth.uid() and not public._amigos(auth.uid(), p.user_id)
    order by p.criado_em desc
    limit 50) s
$$;

-- ---------------------------------------------------------------------
-- 4. RELATÓRIO: mudança de status
-- ---------------------------------------------------------------------
create function public.atualizar_status(p_id bigint, p_status text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r public.relatorio; meu_nome text; dono boolean; meu boolean; livre boolean;
begin
  if me is null then return 'sem_permissao'; end if;
  select * into r from public.relatorio where id = p_id;
  if not found or not public._amigos(me, r.user_id) then return 'nao_encontrado'; end if;
  dono := r.user_id = me; meu := r.executor_id = me; livre := r.executor_id is null;
  meu_nome := public._nome(me);

  if p_status = 'executando' then
    if not (livre or meu or dono) then return 'ocupado'; end if;
    update public.relatorio set status = 'executando', executor_id = me, executor = meu_nome,
           iniciado_em = coalesce(iniciado_em, now()), concluido_em = null where id = p_id;
  elsif p_status = 'concluido' then
    if not (livre or meu or dono) then return 'ocupado'; end if;
    update public.relatorio set status = 'concluido',
           executor_id = coalesce(executor_id, me), executor = coalesce(executor, meu_nome),
           iniciado_em = coalesce(iniciado_em, now()), concluido_em = now() where id = p_id;
  elsif p_status = 'pendente' then
    if not (dono or meu) then return 'sem_permissao'; end if;
    update public.relatorio set status = 'pendente', executor_id = null, executor = null,
           iniciado_em = null, concluido_em = null where id = p_id;
  else
    return 'status_invalido';
  end if;
  return 'ok';
end $$;

-- ---------------------------------------------------------------------
-- 5. RECUPERAÇÃO DE SENHA E CONTA
--    a) código de recuperação (guardado no perfil)   b) código por e-mail
-- ---------------------------------------------------------------------
create function public.status_recuperacao() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select recovery_hash is not null from public.perfis where user_id = auth.uid()), false)
$$;

create function public.gerar_codigo_recuperacao() returns text
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := auth.uid(); raw text; bruto text;
begin
  if me is null then return null; end if;
  bruto := upper(encode(gen_random_bytes(8), 'hex'));
  raw := substr(bruto,1,4) || '-' || substr(bruto,5,4) || '-' || substr(bruto,9,4) || '-' || substr(bruto,13,4);
  update public.perfis set recovery_hash = crypt(bruto, gen_salt('bf')), recovery_falhas = 0, recovery_bloqueado_ate = null
  where user_id = me;
  return raw;
end $$;

-- Sem login (tela "esqueci a senha"). 5 erros = bloqueio de 15 minutos.
create function public.redefinir_senha(p_usuario text, p_codigo text, p_nova text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare p public.perfis; norm text := upper(regexp_replace(coalesce(p_codigo, ''), '[^A-Za-z0-9]', '', 'g')); falhas int;
begin
  select * into p from public.perfis where lower(usuario) = lower(btrim(coalesce(p_usuario, '')));
  if not found or p.recovery_hash is null then perform pg_sleep(0.4); return false; end if;
  if p.recovery_bloqueado_ate is not null and p.recovery_bloqueado_ate > now() then return false; end if;
  if length(coalesce(p_nova, '')) < 6 then return false; end if;

  if crypt(norm, p.recovery_hash) = p.recovery_hash then
    update auth.users set encrypted_password = crypt(p_nova, gen_salt('bf')), updated_at = now() where id = p.user_id;
    update public.perfis set recovery_hash = null, recovery_falhas = 0, recovery_bloqueado_ate = null where user_id = p.user_id;
    return true;
  end if;

  falhas := p.recovery_falhas + 1;
  update public.perfis
     set recovery_falhas = case when falhas >= 5 then 0 else falhas end,
         recovery_bloqueado_ate = case when falhas >= 5 then now() + interval '15 minutes' else null end
   where user_id = p.user_id;
  return false;
end $$;

-- E-mail da própria pessoa e se já foi confirmado
create function public.meu_email_recuperacao() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce((select jsonb_build_object('email', nullif(email_contato, ''), 'verificado', email_verificado)
                   from public.perfis where user_id = auth.uid()),
                  jsonb_build_object('email', null, 'verificado', false))
$$;

-- Confirma o e-mail com o código de 6 dígitos recebido (usuário logado)
create function public.confirmar_email(p_codigo text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare me uuid := auth.uid(); r public.recuperacao_codigos;
        norm text := regexp_replace(coalesce(p_codigo, ''), '\D', '', 'g');
begin
  if me is null then return 'sem_sessao'; end if;
  select * into r from public.recuperacao_codigos where user_id = me and tipo = 'confirmar';
  if not found then return 'sem_codigo'; end if;
  if r.bloqueado_ate is not null and r.bloqueado_ate > now() then return 'bloqueado'; end if;
  if r.expira_em < now() then return 'expirado'; end if;

  if encode(extensions.digest(norm, 'sha256'), 'hex') <> r.codigo_hash then
    update public.recuperacao_codigos
       set falhas = case when falhas + 1 >= 5 then 0 else falhas + 1 end,
           bloqueado_ate = case when falhas + 1 >= 5 then now() + interval '15 minutes' else null end
     where user_id = me and tipo = 'confirmar';
    return 'incorreto';
  end if;

  perform set_config('fluxo.confirmando', '1', true);
  update public.perfis set email_contato = r.email, email_verificado = true where user_id = me;
  delete from public.recuperacao_codigos where user_id = me and tipo = 'confirmar';
  return 'ok';
end $$;

-- Sem login (tela "esqueci a senha"): código de 6 dígitos recebido por e-mail.
-- 5 erros = bloqueio de 15 minutos. Sai dos outros aparelhos ao trocar a senha.
create function public.redefinir_senha_email(p_usuario text, p_codigo text, p_nova text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
declare p public.perfis; r public.recuperacao_codigos;
        norm text := regexp_replace(coalesce(p_codigo, ''), '\D', '', 'g');
begin
  select * into p from public.perfis
   where lower(usuario) = lower(regexp_replace(btrim(coalesce(p_usuario, '')), '^@', ''));
  if not found then perform pg_sleep(0.4); return false; end if;
  select * into r from public.recuperacao_codigos where user_id = p.user_id and tipo = 'recuperar';
  if not found then perform pg_sleep(0.4); return false; end if;
  if r.bloqueado_ate is not null and r.bloqueado_ate > now() then return false; end if;
  if r.expira_em < now() or length(coalesce(p_nova, '')) < 6 then return false; end if;

  if encode(extensions.digest(norm, 'sha256'), 'hex') = r.codigo_hash then
    update auth.users set encrypted_password = crypt(p_nova, gen_salt('bf')), updated_at = now() where id = p.user_id;
    delete from public.recuperacao_codigos where user_id = p.user_id and tipo = 'recuperar';
    begin delete from auth.sessions where user_id = p.user_id; exception when others then null; end;
    return true;
  end if;

  update public.recuperacao_codigos
     set falhas = case when falhas + 1 >= 5 then 0 else falhas + 1 end,
         bloqueado_ate = case when falhas + 1 >= 5 then now() + interval '15 minutes' else null end
   where user_id = p.user_id and tipo = 'recuperar';
  return false;
end $$;

-- Tela de login: entrar (ou recuperar a senha) digitando o E-MAIL cadastrado.
-- Só vale para e-mail já CONFIRMADO e que pertença a uma única conta.
create function public.resolver_login(p_ident text) returns jsonb
language plpgsql security definer set search_path = public, auth as $$
declare v text := lower(btrim(coalesce(p_ident, ''))); n int; r record;
begin
  if v = '' or position('@' in v) = 0 then return jsonb_build_object('erro', 'invalido'); end if;
  select count(*) into n from public.perfis where lower(email_contato) = v and email_verificado;
  if n = 0 then perform pg_sleep(0.3); return jsonb_build_object('erro', 'nao_encontrado'); end if;
  if n > 1 then return jsonb_build_object('erro', 'ambiguo'); end if;
  select p.usuario, u.email into r
    from public.perfis p join auth.users u on u.id = p.user_id
   where lower(p.email_contato) = v and p.email_verificado;
  return jsonb_build_object('usuario', r.usuario, 'email', r.email);
end $$;

create function public.apagar_minha_conta() returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return 'sem_permissao'; end if;
  delete from auth.users where id = auth.uid();   -- apaga em cascata tudo da pessoa
  return 'ok';
end $$;

-- ---------------------------------------------------------------------
-- 6. CHAT (usado pelo chat flutuante do menu)
-- ---------------------------------------------------------------------
create function public.chat_conversa(p_usuario text, p_limite int default 200) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); alvo uuid := public._uid_de(p_usuario);
begin
  if me is null or alvo is null or not public._amigos(me, alvo) then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', m.id, 'texto', m.texto, 'criado_em', m.criado_em, 'de_mim', m.de = me) order by m.id)
    from (select * from public.chat_mensagens
          where (de = me and para = alvo) or (de = alvo and para = me)
          order by id desc limit greatest(1, least(coalesce(p_limite, 200), 500))) m), '[]'::jsonb);
end $$;

create function public.chat_resumo() returns jsonb
language sql stable security definer set search_path = public as $$
  with t as (
    select case when de = auth.uid() then para else de end as outro,
           id, (para = auth.uid() and lida_em is null) as nl
    from public.chat_mensagens where auth.uid() in (de, para)),
  r as (select outro, max(id) as ult, count(*) filter (where nl) as nao_lidas from t group by outro)
  select coalesce(jsonb_agg(jsonb_build_object('usuario', p.usuario, 'ultima_texto', m.texto, 'ultima_em', m.criado_em, 'nao_lidas', r.nao_lidas)), '[]'::jsonb)
  from r join public.chat_mensagens m on m.id = r.ult join public.perfis p on p.user_id = r.outro
$$;

create function public.chat_marcar_lidas(p_usuario text) returns text
language plpgsql security definer set search_path = public as $$
declare alvo uuid := public._uid_de(p_usuario);
begin
  update public.chat_mensagens set lida_em = now() where para = auth.uid() and de = alvo and lida_em is null;
  return 'ok';
end $$;

-- avisos claros do motivo quando não envia
create function public.chat_enviar(p_usuario text, p_texto text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); alvo uuid; t text := btrim(coalesce(p_texto, ''));
begin
  if me is null then return 'sem_sessao'; end if;
  if t = '' then return 'vazio'; end if;
  alvo := public._uid_de(p_usuario);
  if alvo is null then return 'nao_encontrado'; end if;
  if alvo = me then return 'proprio'; end if;
  if not public._amigos(me, alvo) then return 'nao_contato'; end if;
  insert into public.chat_mensagens (de, para, texto) values (me, alvo, left(t, 4000));
  return 'ok';
end $$;

-- PDF (versão antiga, mantida por compatibilidade): aceita o prefixo
-- "data:...;base64,", ignora quebras de linha, confere o cabeçalho %PDF sem
-- regex pesado e tem tempo próprio (PDFs grandes demoram).
create function public.chat_enviar_pdf(p_usuario text, p_nome text, p_base64 text) returns text
language plpgsql security definer set search_path = public, extensions set statement_timeout = '120s' as $$
declare me uuid := auth.uid(); alvo uuid; mid bigint; fid bigint; bytes bigint; nome text; b64 text;
begin
  if me is null then return 'sem_permissao'; end if;
  alvo := public._uid_de(p_usuario);
  if alvo is null then return 'nao_encontrado'; end if;
  if alvo = me or not public._amigos(me, alvo) then return 'sem_permissao'; end if;

  b64 := coalesce(p_base64, '');
  if left(b64, 5) = 'data:' then b64 := substr(b64, strpos(b64, ',') + 1); end if;
  b64 := translate(b64, E'\r\n\t ', '');
  if length(b64) < 8 then return 'arquivo_invalido'; end if;
  if length(translate(b64, 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=', '')) > 0 then
    return 'arquivo_invalido';
  end if;
  begin
    if position(decode('255044462d', 'hex') in decode(left(b64, 1400 - (1400 % 4)), 'base64')) = 0 then
      return 'arquivo_invalido';
    end if;
  exception when others then
    return 'arquivo_invalido';
  end;

  bytes := (length(b64) * 3) / 4;
  if bytes > 5 * 1024 * 1024 then return 'arquivo_grande'; end if;
  nome := left(regexp_replace(coalesce(nullif(btrim(p_nome), ''), 'arquivo.pdf'), '[\r\n\[\]]', ' ', 'g'), 120);

  -- o arquivo é gravado primeiro: a mensagem nasce já com o texto final (a tabela não aceita texto vazio)
  insert into public.chat_arquivos (de, para, nome, tamanho, base64, tipo)
    values (me, alvo, nome, bytes, b64, 'application/pdf') returning id into fid;
  insert into public.chat_mensagens (de, para, texto) values (me, alvo, '[pdf:' || fid || '] ' || nome) returning id into mid;
  update public.chat_arquivos set mensagem_id = mid where id = fid;
  return 'ok';
end $$;

-- PDF, imagem (PNG, JPG, GIF, WEBP) e TXT, até 5 MB. O tipo é
-- descoberto pelo conteúdo do arquivo (não só pelo nome).
create function public.chat_enviar_arquivo(p_usuario text, p_nome text, p_base64 text) returns text
language plpgsql security definer set search_path = public, extensions set statement_timeout = '120s' as $$
declare me uuid := auth.uid(); alvo uuid; mid bigint; fid bigint; bytes bigint;
        nome text; b64 text; cab bytea; mime text;
begin
  if me is null then return 'sem_sessao'; end if;
  alvo := public._uid_de(p_usuario);
  if alvo is null then return 'nao_encontrado'; end if;
  if alvo = me then return 'proprio'; end if;
  if not public._amigos(me, alvo) then return 'nao_contato'; end if;

  b64 := coalesce(p_base64, '');
  if left(b64, 5) = 'data:' then b64 := substr(b64, strpos(b64, ',') + 1); end if;
  b64 := translate(b64, E'\r\n\t ', '');
  if length(b64) < 8 then return 'arquivo_invalido'; end if;
  if length(translate(b64, 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=', '')) > 0 then
    return 'arquivo_invalido';
  end if;
  bytes := (length(b64) * 3) / 4;
  if bytes > 5 * 1024 * 1024 then return 'arquivo_grande'; end if;
  nome := left(regexp_replace(coalesce(nullif(btrim(p_nome), ''), 'arquivo'), '[\r\n\[\]]', ' ', 'g'), 120);

  begin
    cab := decode(left(b64, 1368), 'base64');
  exception when others then
    return 'arquivo_invalido';
  end;

  if position('\x25504446'::bytea in substr(cab, 1, 1024)) > 0 then mime := 'application/pdf';
  elsif substr(cab, 1, 8) = '\x89504e470d0a1a0a'::bytea then mime := 'image/png';
  elsif substr(cab, 1, 3) = '\xffd8ff'::bytea then mime := 'image/jpeg';
  elsif substr(cab, 1, 4) = '\x47494638'::bytea then mime := 'image/gif';
  elsif substr(cab, 1, 4) = '\x52494646'::bytea and substr(cab, 9, 4) = '\x57454250'::bytea then mime := 'image/webp';
  elsif nome ~* '\.txt$' and position('\x00'::bytea in cab) = 0 then mime := 'text/plain';
  else return 'arquivo_invalido';
  end if;

  -- o arquivo é gravado primeiro: a mensagem nasce já com o texto final (a tabela não aceita texto vazio)
  insert into public.chat_arquivos (de, para, nome, tamanho, base64, tipo)
    values (me, alvo, nome, bytes, b64, mime) returning id into fid;
  insert into public.chat_mensagens (de, para, texto) values (me, alvo, '[arq:' || fid || '] ' || nome) returning id into mid;
  update public.chat_arquivos set mensagem_id = mid where id = fid;
  return 'ok';
end $$;

create function public.chat_arquivo_obter(p_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('nome', nome, 'base64', base64, 'tipo', tipo)
  from public.chat_arquivos where id = p_id and auth.uid() in (de, para)
$$;

create function public.chat_apagar_mensagem(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
begin
  delete from public.chat_mensagens where id = p_id and de = auth.uid();   -- o arquivo vai junto
  if found then return 'ok'; end if;
  return 'nao_encontrado';
end $$;

create function public.chat_apagar_conversa(p_usuario text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); alvo uuid := public._uid_de(p_usuario);
begin
  if me is null or alvo is null then return 'nao_encontrado'; end if;
  delete from public.chat_mensagens where (de = me and para = alvo) or (de = alvo and para = me);
  return 'ok';
end $$;

-- Aviso do chat: chat_bytes x aviso_bytes (800 MB)
create function public.chat_uso() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare msg_b bigint; pdf_b bigint; pdf_raw bigint; n_msg bigint; n_pdf bigint; aviso bigint; limite bigint;
begin
  select coalesce(sum(octet_length(texto) + 64), 0), count(*) into msg_b, n_msg from public.chat_mensagens;
  select coalesce(sum(octet_length(base64)), 0), coalesce(sum(tamanho), 0), count(*) into pdf_raw, pdf_b, n_pdf from public.chat_arquivos;
  select valor into aviso  from public.fluxo_config where chave = 'aviso_bytes';
  select valor into limite from public.fluxo_config where chave = 'limite_bytes';
  return jsonb_build_object(
    'chat_bytes', msg_b + pdf_raw, 'mensagens', n_msg, 'pdfs', n_pdf, 'pdf_bytes', pdf_b,
    'banco_bytes', pg_database_size(current_database()),
    'aviso_bytes', coalesce(aviso, 800::bigint * 1024 * 1024),
    'limite_bytes', coalesce(limite, 4::bigint * 1024 * 1024 * 1024));
end $$;

-- p_modo: 'tudo' (mensagens + arquivos) ou 'pdfs' (só os arquivos); p_dias = 0 apaga tudo
create function public.chat_limpar(p_modo text, p_dias int) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); n int; corte timestamptz;
begin
  if me is null then return jsonb_build_object('erro', 'sem_permissao'); end if;
  corte := now() - make_interval(days => greatest(coalesce(p_dias, 0), 0));
  if p_modo = 'pdfs' then
    with ap as (select mensagem_id from public.chat_arquivos where me in (de, para) and criado_em < corte),
         del as (delete from public.chat_mensagens where id in (select mensagem_id from ap) returning 1)
    select count(*) into n from del;
  elsif p_modo = 'tudo' then
    with del as (delete from public.chat_mensagens where me in (de, para) and criado_em < corte returning 1)
    select count(*) into n from del;
  else
    return jsonb_build_object('erro', 'modo_invalido');
  end if;
  return jsonb_build_object('apagadas', coalesce(n, 0));
end $$;

-- ---------------------------------------------------------------------
-- 7. LIMPEZA (manual no perfil e automática aos 4 GB)
--    Nunca toca em: auth, perfis, contatos, escala_*, cal_eventos.
-- ---------------------------------------------------------------------
create function public.chamar_limpeza_manual(p_dias int default 90) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is null then return jsonb_build_object('erro', 'sem_permissao'); end if;
  with del as (
    delete from public.relatorio
    where user_id = auth.uid() and categoria in ('faa','same','prov') and status = 'concluido'
      and coalesce(concluido_em, data::timestamptz) < now() - make_interval(days => greatest(coalesce(p_dias, 90), 1))
    returning 1)
  select count(*) into n from del;
  return jsonb_build_object('apagadas', coalesce(n, 0));
end $$;

create function public.limpeza_automatica() returns jsonb
language plpgsql security definer set search_path = public as $$
declare banco bigint := pg_database_size(current_database()); limite bigint; d_rel int; d_chat int; n_rel int := 0; n_msg int := 0;
begin
  select valor into limite from public.fluxo_config where chave = 'limite_bytes';
  select valor into d_rel  from public.fluxo_config where chave = 'dias_relatorio';
  select valor into d_chat from public.fluxo_config where chave = 'dias_chat';
  if banco < coalesce(limite, 4::bigint * 1024 * 1024 * 1024) then
    return jsonb_build_object('acao', 'nenhuma', 'banco_bytes', banco);
  end if;

  with del as (
    delete from public.relatorio
    where categoria in ('faa','same','prov') and status = 'concluido'
      and coalesce(concluido_em, data::timestamptz) < now() - make_interval(days => coalesce(d_rel, 90))
    returning 1)
  select count(*) into n_rel from del;

  with del as (
    delete from public.chat_mensagens where criado_em < now() - make_interval(days => coalesce(d_chat, 30)) returning 1)
  select count(*) into n_msg from del;

  insert into public.limpeza_log (banco_bytes, relatorios, mensagens) values (banco, n_rel, n_msg);
  return jsonb_build_object('acao', 'limpou', 'relatorios', n_rel, 'mensagens', n_msg);
end $$;

-- todo dia às 03:00 (Brasília = 06:00 UTC)
do $$
begin
  create extension if not exists pg_cron;
  begin perform cron.unschedule('fluxo_limpeza'); exception when others then null; end;
  perform cron.schedule('fluxo_limpeza', '0 6 * * *', 'select public.limpeza_automatica()');
exception when others then
  raise notice 'pg_cron indisponível: ative em Database > Extensions e rode este bloco de novo.';
end $$;

-- ---------------------------------------------------------------------
-- 8. ESCALA
-- ---------------------------------------------------------------------
create function public._esc_agora(p_dono uuid, p_adiante int default 0)
returns table (linha_id bigint, semana smallint)
language sql stable security definer set search_path = public as $$
  with cfg as (
    select coalesce(c.vigente_numero, (select min(s.numero) from public.escala_semanas s where s.dono = p_dono)) as v,
           coalesce(c.vigente_segunda, public._segunda(public._hoje())) as seg
    from (select 1) x left join public.escala_config c on c.dono = p_dono),
  regs as (
    select l.id, l.numero,
           coalesce(l.usuario_id::text, 'c:' || lower(l.convidado)) as k,
           row_number() over (partition by coalesce(l.usuario_id::text, 'c:' || lower(l.convidado)) order by l.numero) - 1 as pos,
           count(*)     over (partition by coalesce(l.usuario_id::text, 'c:' || lower(l.convidado))) as n
    from public.escala_linhas l where l.dono = p_dono),
  base as (
    select r.k, coalesce(min(r.pos) filter (where r.numero >= cfg.v), 0) as idx0
    from regs r cross join cfg group by r.k)
  select r.id, r.numero
  from regs r join base b on b.k = r.k cross join cfg
  where r.pos = (((b.idx0 + ((public._segunda(public._hoje()) - cfg.seg) / 7) + p_adiante) % r.n) + r.n) % r.n
$$;

create function public.escala_donos() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('dono', p.usuario, 'usuario', p.usuario, 'nome', coalesce(nullif(p.nome,''), p.usuario))
                           order by coalesce(nullif(p.nome,''), p.usuario)), '[]'::jsonb)
  from (select distinct l.dono from public.escala_linhas l where l.usuario_id = auth.uid() and l.dono <> auth.uid()) d
  join public.perfis p on p.user_id = d.dono
$$;

create function public.escala_ver(p_dono text default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); v_dono uuid; v_agora bigint[]; r jsonb;
begin
  if me is null then return null; end if;
  if p_dono is null or btrim(p_dono) = '' then v_dono := me; else v_dono := public._uid_de(p_dono); end if;
  if v_dono is null then return null; end if;
  if v_dono <> me and not exists (select 1 from public.escala_linhas l where l.dono = v_dono and l.usuario_id = me) then
    return null;
  end if;
  v_agora := array(select linha_id from public._esc_agora(v_dono));

  select jsonb_build_object(
    'dono_usuario', pd.usuario,
    'dono_nome', coalesce(nullif(pd.nome, ''), pd.usuario),
    'editavel', v_dono = me,
    'semanas', coalesce((
      select jsonb_agg(jsonb_build_object(
        'numero', s.numero, 'nome', s.nome,
        'linhas', coalesce((
          select jsonb_agg(jsonb_build_object(
            'usuario', p.usuario, 'convidado', l.convidado,
            'nome', coalesce(nullif(p.nome, ''), p.usuario, l.convidado),
            'agora', l.id = any (v_agora), 'dias', l.dias) order by l.ordem, l.id)
          from public.escala_linhas l left join public.perfis p on p.user_id = l.usuario_id
          where l.dono = v_dono and l.numero = s.numero), '[]'::jsonb)) order by s.numero)
      from public.escala_semanas s where s.dono = v_dono), '[]'::jsonb))
  into r from public.perfis pd where pd.user_id = v_dono;
  return r;
end $$;

create function public.escala_salvar_semana(p_numero int, p_nome text, p_linhas jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); x jsonb; uid_l uuid; conv text; v_dias jsonb; i int := 0; d int;
begin
  if me is null then return 'sem_permissao'; end if;
  if p_numero is null or p_numero not between 1 and 4 then return 'semana_invalida'; end if;
  if jsonb_typeof(coalesce(p_linhas, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_linhas, '[]'::jsonb)) > 60 then
    return 'linhas_invalidas';
  end if;

  for x in select * from jsonb_array_elements(coalesce(p_linhas, '[]'::jsonb)) loop
    if nullif(x->>'convidado', '') is null then
      uid_l := public._uid_de(x->>'usuario');
      if uid_l is null then return 'nao_encontrado'; end if;
      if not public._amigos(me, uid_l) then return 'nao_contato'; end if;
    end if;
  end loop;

  insert into public.escala_semanas (dono, numero, nome, atualizado_em)
  values (me, p_numero, left(coalesce(nullif(btrim(p_nome), ''), 'Semana ' || p_numero), 40), now())
  on conflict (dono, numero) do update set nome = excluded.nome, atualizado_em = now();

  delete from public.escala_linhas where dono = me and numero = p_numero;

  for x in select * from jsonb_array_elements(coalesce(p_linhas, '[]'::jsonb)) loop
    conv := nullif(btrim(coalesce(x->>'convidado', '')), '');
    uid_l := case when conv is null then public._uid_de(x->>'usuario') else null end;
    v_dias := '[]'::jsonb;
    for d in 0..6 loop
      v_dias := v_dias || to_jsonb(left(coalesce(x->'dias'->>d, ''), 500));
    end loop;
    insert into public.escala_linhas (dono, numero, usuario_id, convidado, ordem, dias)
    values (me, p_numero, uid_l, left(conv, 40), i, v_dias)
    on conflict do nothing;
    i := i + 1;
  end loop;
  return 'ok';
end $$;

create function public.escala_definir_vigente(p_numero int) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return 'sem_permissao'; end if;
  if not exists (select 1 from public.escala_semanas where dono = auth.uid() and numero = p_numero) then return 'nao_encontrado'; end if;
  insert into public.escala_config (dono, vigente_numero, vigente_segunda)
  values (auth.uid(), p_numero, public._segunda(public._hoje()))
  on conflict (dono) do update set vigente_numero = excluded.vigente_numero, vigente_segunda = excluded.vigente_segunda;
  return 'ok';
end $$;

create function public.escala_apagar_semana(p_numero int) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return 'sem_permissao'; end if;
  delete from public.escala_semanas where dono = auth.uid() and numero = p_numero;
  update public.escala_config set vigente_numero = null, vigente_segunda = null where dono = auth.uid() and vigente_numero = p_numero;
  return 'ok';
end $$;

create function public.escala_hoje() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); res jsonb := '[]'::jsonb; d record; dow int := extract(isodow from public._hoje())::int - 1;
begin
  if me is null then return res; end if;
  for d in
    select x.dono from (
      select me as dono, 0 as o
      union select l.dono, 1 from public.escala_linhas l where l.usuario_id = me and l.dono <> me) x
    order by x.o
  loop
    res := res || coalesce((
      select jsonb_agg(jsonb_build_object(
        'usuario', coalesce(p.usuario, ''), 'nome', coalesce(nullif(p.nome, ''), p.usuario, l.convidado),
        'convidado', l.convidado is not null, 'tarefas', coalesce(l.dias->>dow, ''),
        'semana_numero', l.numero, 'semana_nome', s.nome,
        'dono_usuario', pd.usuario, 'dono_nome', coalesce(nullif(pd.nome, ''), pd.usuario),
        'minha_escala', d.dono = me, 'eu', l.usuario_id = me, 'troca', false)
        order by (l.usuario_id is distinct from me), l.ordem, l.id)
      from public._esc_agora(d.dono) a
      join public.escala_linhas l on l.id = a.linha_id
      join public.escala_semanas s on s.dono = l.dono and s.numero = l.numero
      join public.perfis pd on pd.user_id = l.dono
      left join public.perfis p on p.user_id = l.usuario_id), '[]'::jsonb);
  end loop;
  return res;
end $$;

create function public._troca_json(t public.escala_trocas, me uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', t.id, 'data', t.data, 'nota', t.nota,
    'dono_usuario', pd.usuario, 'dono_nome', coalesce(nullif(pd.nome,''), pd.usuario),
    'de_usuario', pa.usuario,   'de_nome',   coalesce(nullif(pa.nome,''), pa.usuario),
    'para_usuario', pb.usuario, 'para_nome', coalesce(nullif(pb.nome,''), pb.usuario),
    'eu_sou', case when t.de = me then 'de' when t.para = me then 'para' else null end,
    'usuario', case when t.de = me then pb.usuario else pa.usuario end,
    'nome',    case when t.de = me then coalesce(nullif(pb.nome,''), pb.usuario) else coalesce(nullif(pa.nome,''), pa.usuario) end)
  from public.perfis pd, public.perfis pa, public.perfis pb
  where pd.user_id = t.dono and pa.user_id = t.de and pb.user_id = t.para
$$;

create function public.escala_trocas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me uuid := auth.uid(); h date := public._hoje();
begin
  if me is null then return jsonb_build_object('recebidas','[]'::jsonb,'enviadas','[]'::jsonb,'aceitas','[]'::jsonb); end if;
  return jsonb_build_object(
    'recebidas', coalesce((select jsonb_agg(public._troca_json(t, me) order by t.data) from public.escala_trocas t
                           where t.para = me and t.status = 'pendente' and t.data >= h), '[]'::jsonb),
    'enviadas',  coalesce((select jsonb_agg(public._troca_json(t, me) order by t.data) from public.escala_trocas t
                           where t.de = me and t.status = 'pendente' and t.data >= h), '[]'::jsonb),
    'aceitas',   coalesce((select jsonb_agg(public._troca_json(t, me) order by t.data) from public.escala_trocas t
                           where me in (t.de, t.para) and t.status = 'aceita' and t.data >= h), '[]'::jsonb));
end $$;

create function public.escala_trocas_qtd() returns int
language sql stable security definer set search_path = public as $$
  select count(*)::int from public.escala_trocas where para = auth.uid() and status = 'pendente' and data >= public._hoje()
$$;

create function public.escala_trocas_periodo(p_ini date, p_fim date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(public._troca_json(t, auth.uid()) order by t.data), '[]'::jsonb)
  from public.escala_trocas t
  where t.status = 'aceita' and t.data between p_ini and p_fim and auth.uid() is not null
    and (t.dono = auth.uid() or auth.uid() in (t.de, t.para)
         or exists (select 1 from public.escala_linhas l where l.dono = t.dono and l.usuario_id = auth.uid()))
$$;

create function public.escala_troca_pedir(p_dono text, p_data date, p_usuario text, p_nota text default '') returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); v_dono uuid; outro uuid;
begin
  if me is null then return 'sem_permissao'; end if;
  v_dono := case when p_dono is null or btrim(p_dono) = '' then me else public._uid_de(p_dono) end;
  outro := public._uid_de(p_usuario);
  if v_dono is null or outro is null then return 'nao_encontrado'; end if;
  if outro = me then return 'proprio'; end if;
  if p_data is null or p_data < public._hoje() or p_data > public._hoje() + 120 then return 'data_invalida'; end if;
  if not public._amigos(me, outro) then return 'nao_contato'; end if;
  if not ((v_dono = me or exists (select 1 from public.escala_linhas where dono = v_dono and usuario_id = me))
      and (v_dono = outro or exists (select 1 from public.escala_linhas where dono = v_dono and usuario_id = outro))) then
    return 'sem_permissao';
  end if;
  if exists (select 1 from public.escala_trocas t where t.dono = v_dono and t.data = p_data and t.status = 'aceita'
             and (t.de in (me, outro) or t.para in (me, outro))) then return 'conflito'; end if;
  if exists (select 1 from public.escala_trocas t where t.dono = v_dono and t.data = p_data and t.status = 'pendente'
             and t.de = me and t.para = outro) then return 'ja_pendente'; end if;
  insert into public.escala_trocas (dono, data, de, para, nota) values (v_dono, p_data, me, outro, left(coalesce(p_nota, ''), 200));
  return 'ok';
end $$;

create function public.escala_troca_responder(p_id bigint, p_aceitar boolean) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); t public.escala_trocas;
begin
  if me is null then return 'sem_permissao'; end if;
  select * into t from public.escala_trocas where id = p_id and para = me and status = 'pendente';
  if not found then return 'nao_encontrado'; end if;
  if not p_aceitar then
    delete from public.escala_trocas where id = p_id;
    return 'recusada';
  end if;
  if exists (select 1 from public.escala_trocas x where x.id <> t.id and x.dono = t.dono and x.data = t.data and x.status = 'aceita'
             and (x.de in (t.de, t.para) or x.para in (t.de, t.para))) then return 'conflito'; end if;
  update public.escala_trocas set status = 'aceita', respondido_em = now() where id = p_id;
  delete from public.escala_trocas x where x.id <> t.id and x.dono = t.dono and x.data = t.data and x.status = 'pendente'
    and (x.de in (t.de, t.para) or x.para in (t.de, t.para));
  return 'ok';
end $$;

create function public.escala_troca_cancelar(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
begin
  delete from public.escala_trocas where id = p_id and auth.uid() in (de, para);
  return 'ok';
end $$;

-- ---------------------------------------------------------------------
-- 8b. ESCALA POR SETOR (tela Escala: abas Same, Barracão, ...)
--     Acesso só pelas funções abaixo (as tabelas ficam fechadas).
--     Vê/edita o setor: quem criou, quem está nele e os contatos de quem criou.
-- ---------------------------------------------------------------------
create table if not exists public.escala_setores (
  id bigserial primary key,
  nome text not null,
  criado_por uuid references auth.users(id) on delete set null,
  criado_em timestamptz not null default now()
);
create table if not exists public.escala_setor_pessoas (
  setor_id bigint not null references public.escala_setores(id) on delete cascade,
  usuario_id uuid not null references auth.users(id) on delete cascade,
  primary key (setor_id, usuario_id)
);
create table if not exists public.escala_turnos (
  setor_id bigint not null references public.escala_setores(id) on delete cascade,
  data date not null,
  usuario_id uuid not null references auth.users(id) on delete cascade,
  tipo text not null,
  primary key (setor_id, data, usuario_id)
);
create table if not exists public.escala_setor_convidados (
  id bigserial primary key,
  setor_id bigint not null references public.escala_setores(id) on delete cascade,
  nome text not null,
  criado_em timestamptz not null default now()
);
create unique index if not exists escala_conv_nome_uq on public.escala_setor_convidados (setor_id, lower(nome));
create table if not exists public.escala_turnos_conv (
  setor_id bigint not null references public.escala_setores(id) on delete cascade,
  data date not null,
  convidado_id bigint not null references public.escala_setor_convidados(id) on delete cascade,
  tipo text not null,
  primary key (convidado_id, data)
);
create index if not exists escala_turnos_conv_idx on public.escala_turnos_conv (setor_id, data);
alter table public.escala_setores add column if not exists criado_por uuid references auth.users(id) on delete set null;
alter table public.escala_setores add column if not exists criado_em timestamptz not null default now();

-- nome único POR CRIADOR (antes era único no banco todo)
drop index if exists public.escala_setores_nome_uq;
create unique index escala_setores_nome_uq on public.escala_setores
  (coalesce(criado_por, '00000000-0000-0000-0000-000000000000'::uuid), lower(nome));
create index if not exists escala_setor_pessoas_user_idx on public.escala_setor_pessoas (usuario_id);
create index if not exists escala_turnos_data_idx on public.escala_turnos (setor_id, data);
create index if not exists escala_turnos_user_idx on public.escala_turnos (usuario_id);

create function public._setor_acesso(p_setor bigint, u uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select u is not null and exists (
    select 1 from public.escala_setores s
    where s.id = p_setor
      and (s.criado_por = u
           or public._amigos(u, s.criado_por)
           or exists (select 1 from public.escala_setor_pessoas sp where sp.setor_id = s.id and sp.usuario_id = u)))
$$;

create function public.setores_listar() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.nome, 'meu', s.criado_por = auth.uid())
                            order by lower(s.nome)), '[]'::jsonb)
  from public.escala_setores s
  where auth.uid() is not null and public._setor_acesso(s.id, auth.uid())
$$;

create function public.setor_criar(p_nome text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); t text := btrim(coalesce(p_nome, ''));
begin
  if me is null or t = '' then return 'invalido'; end if;
  if (select count(*) from public.escala_setores where criado_por = me) >= 30 then return 'limite'; end if;
  insert into public.escala_setores (nome, criado_por) values (left(t, 40), me);
  return 'ok';
exception when unique_violation then
  return 'existe';
end $$;

-- só quem criou o setor pode apagar (apaga também pessoas e turnos dele)
create function public.setor_apagar(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return 'sem_permissao'; end if;
  delete from public.escala_setores where id = p_id and criado_por = auth.uid();
  if found then return 'ok'; end if;
  return 'sem_permissao';
end $$;

-- p_add = true coloca a pessoa no setor; false tira (e apaga os turnos dela nele)
create function public.setor_pessoa(p_setor bigint, p_usuario text, p_add boolean) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); u uuid;
begin
  if me is null then return 'sem_permissao'; end if;
  if not public._setor_acesso(p_setor, me) then return 'sem_permissao'; end if;
  u := public._uid_de(p_usuario);
  if u is null then return 'nao_encontrado'; end if;
  if p_add then
    if not public._amigos(me, u) then return 'nao_contato'; end if;
    if (select count(*) from public.escala_setor_pessoas where setor_id = p_setor) >= 60 then return 'limite'; end if;
    insert into public.escala_setor_pessoas (setor_id, usuario_id) values (p_setor, u) on conflict do nothing;
  else
    delete from public.escala_turnos where setor_id = p_setor and usuario_id = u;
    delete from public.escala_setor_pessoas where setor_id = p_setor and usuario_id = u;
  end if;
  return 'ok';
end $$;

-- p_tipo vazio apaga o turno do dia
create function public.setor_turno(p_setor bigint, p_data date, p_usuario text, p_tipo text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); u uuid; t text := btrim(coalesce(p_tipo, ''));
begin
  if me is null then return 'sem_permissao'; end if;
  if p_data is null then return 'data_invalida'; end if;
  if not public._setor_acesso(p_setor, me) then return 'sem_permissao'; end if;
  u := public._uid_de(p_usuario);
  if u is null then return 'nao_encontrado'; end if;
  if not exists (select 1 from public.escala_setor_pessoas where setor_id = p_setor and usuario_id = u) then
    return 'fora_do_setor';
  end if;
  if t = '' then
    delete from public.escala_turnos where setor_id = p_setor and data = p_data and usuario_id = u;
  else
    insert into public.escala_turnos (setor_id, data, usuario_id, tipo) values (p_setor, p_data, u, left(t, 60))
    on conflict (setor_id, data, usuario_id) do update set tipo = excluded.tipo;
  end if;
  return 'ok';
end $$;

-- pessoas (com conta e convidados) + turnos de um setor numa semana (p_ini = segunda-feira)
create function public.setor_semana(p_setor bigint, p_ini date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or p_ini is null or not public._setor_acesso(p_setor, auth.uid()) then
    return jsonb_build_object('pessoas', '[]'::jsonb, 'turnos', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'pessoas', coalesce((
      select jsonb_agg(x.j order by lower(x.n)) from (
        select coalesce(nullif(p.nome, ''), p.usuario) as n,
               jsonb_build_object('usuario', p.usuario, 'nome', coalesce(nullif(p.nome, ''), p.usuario), 'convidado', false) as j
          from public.escala_setor_pessoas sp join public.perfis p on p.user_id = sp.usuario_id
         where sp.setor_id = p_setor
        union all
        select c.nome, jsonb_build_object('cid', c.id, 'nome', c.nome, 'convidado', true)
          from public.escala_setor_convidados c where c.setor_id = p_setor) x), '[]'::jsonb),
    'turnos', coalesce((
      select jsonb_agg(y.j) from (
        select jsonb_build_object('data', t.data, 'usuario', p.usuario, 'tipo', t.tipo) as j
          from public.escala_turnos t join public.perfis p on p.user_id = t.usuario_id
         where t.setor_id = p_setor and t.data between p_ini and p_ini + 6
        union all
        select jsonb_build_object('data', tc.data, 'cid', tc.convidado_id, 'tipo', tc.tipo)
          from public.escala_turnos_conv tc
         where tc.setor_id = p_setor and tc.data between p_ini and p_ini + 6) y), '[]'::jsonb));
end $$;

-- convidado = pessoa sem conta no Fluxo, só um nome na escala do setor
create function public.setor_convidado_add(p_setor bigint, p_nome text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); t text := btrim(coalesce(p_nome, ''));
begin
  if me is null then return 'sem_permissao'; end if;
  if t = '' then return 'invalido'; end if;
  if not public._setor_acesso(p_setor, me) then return 'sem_permissao'; end if;
  if (select count(*) from public.escala_setor_convidados where setor_id = p_setor) >= 60 then return 'limite'; end if;
  insert into public.escala_setor_convidados (setor_id, nome) values (p_setor, left(t, 40));
  return 'ok';
exception when unique_violation then
  return 'existe';
end $$;

create function public.setor_convidado_rem(p_setor bigint, p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public._setor_acesso(p_setor, auth.uid()) then return 'sem_permissao'; end if;
  delete from public.escala_setor_convidados where id = p_id and setor_id = p_setor;   -- os turnos dele vão junto
  return 'ok';
end $$;

-- p_tipo vazio apaga o turno do dia do convidado
create function public.setor_turno_conv(p_setor bigint, p_data date, p_id bigint, p_tipo text) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); t text := btrim(coalesce(p_tipo, ''));
begin
  if me is null then return 'sem_permissao'; end if;
  if p_data is null then return 'data_invalida'; end if;
  if not public._setor_acesso(p_setor, me) then return 'sem_permissao'; end if;
  if not exists (select 1 from public.escala_setor_convidados where id = p_id and setor_id = p_setor) then
    return 'fora_do_setor';
  end if;
  if t = '' then
    delete from public.escala_turnos_conv where convidado_id = p_id and data = p_data;
  else
    insert into public.escala_turnos_conv (setor_id, data, convidado_id, tipo) values (p_setor, p_data, p_id, left(t, 60))
    on conflict (convidado_id, data) do update set tipo = excluded.tipo;
  end if;
  return 'ok';
end $$;

-- dashboard: turnos da semana dos setores que a pessoa pode ver (inclui convidados)
create function public.escala_semana_geral(p_ini date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(z.j order by z.d, z.s, z.n), '[]'::jsonb) from (
    select t.data as d, s.nome as s, coalesce(nullif(p.nome, ''), p.usuario) as n,
           jsonb_build_object('data', t.data, 'setor_id', s.id, 'setor', s.nome, 'usuario', p.usuario,
                              'nome', coalesce(nullif(p.nome, ''), p.usuario), 'tipo', t.tipo, 'eu', t.usuario_id = auth.uid()) as j
      from public.escala_turnos t
      join public.escala_setores s on s.id = t.setor_id
      join public.perfis p on p.user_id = t.usuario_id
     where auth.uid() is not null and p_ini is not null and t.data between p_ini and p_ini + 6
       and public._setor_acesso(s.id, auth.uid())
    union all
    select tc.data, s.nome, c.nome,
           jsonb_build_object('data', tc.data, 'setor_id', s.id, 'setor', s.nome, 'usuario', null,
                              'nome', c.nome, 'tipo', tc.tipo, 'eu', false, 'convidado', true)
      from public.escala_turnos_conv tc
      join public.escala_setor_convidados c on c.id = tc.convidado_id
      join public.escala_setores s on s.id = tc.setor_id
     where auth.uid() is not null and p_ini is not null and tc.data between p_ini and p_ini + 6
       and public._setor_acesso(s.id, auth.uid())) z
$$;

-- ---------------------------------------------------------------------
-- 8c. CICLO DE SEMANAS POR SETOR (Semana 1, 2, 3, 4 girando por pessoa)
--     Mesmo acesso do setor. O turno digitado numa data vale mais que o ciclo.
-- ---------------------------------------------------------------------
create table if not exists public.escala_setor_ciclo (
  setor_id bigint not null references public.escala_setores(id) on delete cascade,
  numero smallint not null check (numero between 1 and 4),
  chave text not null,            -- 'u:usuario' (pessoa com conta) ou 'c:id' (convidado)
  nome text not null,
  dias jsonb not null default '["","","","","","",""]'::jsonb,
  primary key (setor_id, numero, chave));
create table if not exists public.escala_setor_config (
  setor_id bigint primary key references public.escala_setores(id) on delete cascade,
  vigente_numero smallint, vigente_segunda date, semanas smallint check (semanas between 1 and 4));
alter table public.escala_setor_config add column if not exists semanas smallint check (semanas between 1 and 4);

create function public.setor_ciclo_ver(p_setor bigint) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public._setor_acesso(p_setor, auth.uid()) then
    return jsonb_build_object('vigente_numero', null, 'vigente_segunda', null, 'linhas', '[]'::jsonb);
  end if;
  return jsonb_build_object(
    'vigente_numero', (select vigente_numero from public.escala_setor_config where setor_id = p_setor),
    'vigente_segunda', (select vigente_segunda from public.escala_setor_config where setor_id = p_setor),
    'semanas', (select semanas from public.escala_setor_config where setor_id = p_setor),
    'linhas', coalesce((select jsonb_agg(jsonb_build_object('numero', numero, 'chave', chave, 'nome', nome, 'dias', dias) order by numero, lower(nome))
                        from public.escala_setor_ciclo where setor_id = p_setor), '[]'::jsonb));
end $$;

-- grava (ou troca) a linha de uma pessoa numa semana do ciclo; o nome vem do banco
create function public.setor_ciclo_linha(p_setor bigint, p_numero int, p_chave text, p_nome text, p_dias jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); d jsonb; u uuid; v_nome text; v_id bigint; v_key text;
begin
  if me is null or not public._setor_acesso(p_setor, me) then return 'sem_permissao'; end if;
  if p_numero is null or p_numero not between 1 and 4 then return 'invalido'; end if;
  if jsonb_typeof(coalesce(p_dias, '[]'::jsonb)) <> 'array' then return 'invalido'; end if;

  if p_chave ~ '^c:[0-9]+$' then
    v_id := substr(p_chave, 3)::bigint;
    select c.nome into v_nome from public.escala_setor_convidados c where c.id = v_id and c.setor_id = p_setor;
    v_key := 'c:' || v_id;
  elsif p_chave ~ '^u:.+' then
    u := public._uid_de(substr(p_chave, 3));
    if u is not null and exists (select 1 from public.escala_setor_pessoas where setor_id = p_setor and usuario_id = u) then
      v_nome := public._nome(u);
      select 'u:' || lower(p.usuario) into v_key from public.perfis p where p.user_id = u;
    end if;
  end if;
  if v_nome is null or v_key is null then return 'fora_do_setor'; end if;

  select coalesce(jsonb_agg(left(btrim(coalesce(x, '')), 600)), '[]'::jsonb) into d
    from (select jsonb_array_elements_text(p_dias) as x limit 7) q;
  while jsonb_array_length(d) < 7 loop d := d || '""'::jsonb; end loop;

  insert into public.escala_setor_ciclo (setor_id, numero, chave, nome, dias)
  values (p_setor, p_numero, v_key, left(v_nome, 60), d)
  on conflict (setor_id, numero, chave) do update set dias = excluded.dias, nome = excluded.nome;
  return 'ok';
end $$;

create function public.setor_ciclo_linha_rem(p_setor bigint, p_numero int, p_chave text) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public._setor_acesso(p_setor, auth.uid()) then return 'sem_permissao'; end if;
  delete from public.escala_setor_ciclo where setor_id = p_setor and numero = p_numero and chave = p_chave;
  return 'ok';
end $$;

create function public.setor_ciclo_limpar(p_setor bigint, p_numero int) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public._setor_acesso(p_setor, auth.uid()) then return 'sem_permissao'; end if;
  delete from public.escala_setor_ciclo where setor_id = p_setor and numero = p_numero;
  update public.escala_setor_config set vigente_numero = null, vigente_segunda = null where setor_id = p_setor and vigente_numero = p_numero;
  return 'ok';
end $$;

-- "a semana de hoje do calendário é a Semana N do ciclo"
create function public.setor_ciclo_vigente(p_setor bigint, p_numero int) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public._setor_acesso(p_setor, auth.uid()) then return 'sem_permissao'; end if;
  if not exists (select 1 from public.escala_setor_ciclo where setor_id = p_setor and numero = p_numero) then return 'nao_encontrado'; end if;
  insert into public.escala_setor_config (setor_id, vigente_numero, vigente_segunda)
  values (p_setor, p_numero, public._segunda(public._hoje()))
  on conflict (setor_id) do update set vigente_numero = excluded.vigente_numero, vigente_segunda = excluded.vigente_segunda;
  return 'ok';
end $$;

-- quantas semanas tem o ciclo deste setor (1 a 4). Não deixa diminuir se houver semana preenchida acima do novo número.
create function public.setor_ciclo_semanas(p_setor bigint, p_n int) returns text
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public._setor_acesso(p_setor, auth.uid()) then return 'sem_permissao'; end if;
  if p_n is null or p_n not between 1 and 4 then return 'invalido'; end if;
  if exists (select 1 from public.escala_setor_ciclo where setor_id = p_setor and numero > p_n) then return 'em_uso'; end if;
  insert into public.escala_setor_config as c (setor_id, semanas) values (p_setor, p_n)
  on conflict (setor_id) do update set semanas = excluded.semanas,
    vigente_segunda = case when c.vigente_numero > excluded.semanas then null else c.vigente_segunda end,
    vigente_numero  = case when c.vigente_numero > excluded.semanas then null else c.vigente_numero end;
  return 'ok';
end $$;

-- dashboard: turnos vindos do ciclo nos 7 dias a partir de p_ini (só setores que a pessoa pode ver)
create function public.escala_ciclo_geral(p_ini date) returns jsonb
language sql stable security definer set search_path = public as $$
  with dd as (select (p_ini + g)::date as d, public._segunda((p_ini + g)::date) as seg from generate_series(0, 6) g),
  cfg as (select s.id as setor_id, s.nome as setor,
            coalesce(c.vigente_numero, (select min(l.numero) from public.escala_setor_ciclo l where l.setor_id = s.id)) as v,
            coalesce(c.vigente_segunda, public._segunda(public._hoje())) as seg0
          from public.escala_setores s left join public.escala_setor_config c on c.setor_id = s.id
          where auth.uid() is not null and p_ini is not null and public._setor_acesso(s.id, auth.uid())),
  validas as (   -- ignora quem já saiu do setor
    select l.* from public.escala_setor_ciclo l
    where (l.chave like 'u:%' and exists (select 1 from public.escala_setor_pessoas sp join public.perfis p on p.user_id = sp.usuario_id
                                          where sp.setor_id = l.setor_id and 'u:' || lower(p.usuario) = l.chave))
       or (l.chave like 'c:%' and exists (select 1 from public.escala_setor_convidados c where c.setor_id = l.setor_id and 'c:' || c.id = l.chave))),
  regs as (select l.setor_id, l.numero, l.chave, l.nome, l.dias,
             row_number() over (partition by l.setor_id, l.chave order by l.numero) - 1 as pos,
             count(*) over (partition by l.setor_id, l.chave) as n
           from validas l where l.setor_id in (select setor_id from cfg)),
  base as (select r.setor_id, r.chave, coalesce(min(r.pos) filter (where r.numero >= cfg.v), 0) as idx0
           from regs r join cfg on cfg.setor_id = r.setor_id group by r.setor_id, r.chave),
  me as (select lower(usuario) as u from public.perfis where user_id = auth.uid())
  select coalesce(jsonb_agg(jsonb_build_object('data', x.d, 'setor_id', x.setor_id, 'setor', x.setor, 'nome', x.nome, 'tipo', x.tipo, 'eu', x.eu)
                            order by x.d, x.setor, x.nome), '[]'::jsonb)
  from (select dd.d, cfg.setor_id, cfg.setor, r.nome, r.dias->>(dd.d - dd.seg) as tipo,
               exists (select 1 from me where r.chave = 'u:' || me.u) as eu
        from dd cross join cfg
        join regs r on r.setor_id = cfg.setor_id
        join base b on b.setor_id = r.setor_id and b.chave = r.chave
        where r.pos = (((b.idx0 + ((dd.seg - cfg.seg0) / 7)) % r.n) + r.n) % r.n) x
  where length(btrim(coalesce(x.tipo, ''))) > 0
$$;


-- ---------------------------------------------------------------------
-- 9. CALENDÁRIO
-- ---------------------------------------------------------------------
create function public.cal_pessoas() returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('user_id', p.user_id, 'usuario', p.usuario, 'nome', p.nome, 'foto', p.foto, 'eu', p.user_id = auth.uid())
                            order by (p.user_id <> auth.uid()), coalesce(nullif(p.nome,''), p.usuario)), '[]'::jsonb)
  from public.perfis p
  where auth.uid() is not null and (p.user_id = auth.uid() or public._amigos(auth.uid(), p.user_id))
$$;

create function public.cal_eventos(p_ini date, p_fim date) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', e.id, 'dono_id', e.dono_id, 'meu', e.dono_id = auth.uid(), 'titulo', e.titulo, 'descricao', e.descricao,
    'inicio', e.inicio, 'fim', e.fim, 'hora_ini', e.hora_ini, 'hora_fim', e.hora_fim, 'cor', e.cor,
    'partilhado', e.partilhado, 'tipo', e.tipo) order by e.inicio, e.id), '[]'::jsonb)
  from (select * from public.cal_eventos
        where auth.uid() is not null and inicio <= p_fim and fim >= p_ini
          and (dono_id = auth.uid() or (partilhado and public._amigos(auth.uid(), dono_id)))
        order by inicio limit 2000) e
$$;

create function public.cal_evento_salvar(
  p_id bigint, p_titulo text, p_descricao text, p_inicio date, p_fim date,
  p_hora_ini text, p_hora_fim text, p_cor text, p_partilhado boolean, p_tipo text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); v_t text := btrim(coalesce(p_titulo, ''));
        v_hi text := nullif(btrim(coalesce(p_hora_ini, '')), '');
        v_hf text := nullif(btrim(coalesce(p_hora_fim, '')), '');
        v_fim date := coalesce(p_fim, p_inicio); v_id bigint;
        v_cor text := case when p_cor in ('azul','verde','roxo','laranja','rosa','cinza') then p_cor else 'azul' end;
        v_tipo text := case when p_tipo = 'folga' then 'folga' else 'evento' end;
begin
  if me is null then return jsonb_build_object('erro', 'sem_permissao'); end if;
  if v_t = '' or length(v_t) > 120 then return jsonb_build_object('erro', 'titulo'); end if;
  if length(coalesce(p_descricao, '')) > 2000 then return jsonb_build_object('erro', 'descricao'); end if;
  if p_inicio is null or v_fim < p_inicio or v_fim - p_inicio > 366 then return jsonb_build_object('erro', 'datas'); end if;
  if (v_hi is not null and v_hi !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') or (v_hf is not null and v_hf !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') then
    return jsonb_build_object('erro', 'hora');
  end if;

  if p_id is null then
    if (select count(*) from public.cal_eventos where dono_id = me) >= 3000 then return jsonb_build_object('erro', 'limite'); end if;
    insert into public.cal_eventos (dono_id, titulo, descricao, inicio, fim, hora_ini, hora_fim, cor, partilhado, tipo)
    values (me, v_t, coalesce(p_descricao, ''), p_inicio, v_fim, v_hi, v_hf, v_cor, coalesce(p_partilhado, false), v_tipo)
    returning id into v_id;
  else
    update public.cal_eventos e
       set titulo = v_t, descricao = coalesce(p_descricao, ''), inicio = p_inicio, fim = v_fim,
           hora_ini = v_hi, hora_fim = v_hf, cor = v_cor, partilhado = coalesce(p_partilhado, false), tipo = v_tipo
     where e.id = p_id and e.dono_id = me
    returning e.id into v_id;
    if v_id is null then return jsonb_build_object('erro', 'nao_encontrado'); end if;
  end if;
  return jsonb_build_object('ok', true, 'id', v_id);
end $$;

create function public.cal_evento_apagar(p_id bigint) returns text
language plpgsql security definer set search_path = public as $$
begin
  delete from public.cal_eventos where id = p_id and dono_id = auth.uid();
  if found then return 'ok'; end if;
  return 'nao_encontrado';
end $$;

-- ---------------------------------------------------------------------
-- 10. SEGURANÇA (RLS)
-- ---------------------------------------------------------------------
alter table public.fluxo_config           enable row level security;
alter table public.perfis                 enable row level security;
alter table public.recuperacao_codigos    enable row level security;
alter table public.contatos               enable row level security;
alter table public.relatorio              enable row level security;
alter table public.relatorio_comentarios  enable row level security;
alter table public.relatorio_anexos       enable row level security;
alter table public.listas                 enable row level security;
alter table public.chat_mensagens         enable row level security;
alter table public.chat_arquivos          enable row level security;
alter table public.escala_semanas         enable row level security;
alter table public.escala_linhas          enable row level security;
alter table public.escala_config          enable row level security;
alter table public.escala_trocas          enable row level security;
alter table public.escala_setores enable row level security;
alter table public.escala_setor_pessoas enable row level security;
alter table public.escala_turnos enable row level security;
alter table public.escala_setor_convidados enable row level security;
alter table public.escala_turnos_conv enable row level security;
alter table public.escala_setor_ciclo enable row level security;
alter table public.escala_setor_config enable row level security;
alter table public.cal_eventos            enable row level security;
alter table public.limpeza_log            enable row level security;

do $$
declare p record;
begin
  for p in select schemaname, tablename, policyname from pg_policies
           where schemaname = 'public' and tablename in ('perfis','relatorio','relatorio_comentarios','relatorio_anexos','listas','chat_mensagens')
  loop
    execute format('drop policy if exists %I on %I.%I', p.policyname, p.schemaname, p.tablename);
  end loop;
end $$;

create policy perfis_select on public.perfis for select to authenticated using (user_id = auth.uid());
create policy perfis_insert on public.perfis for insert to authenticated with check (user_id = auth.uid());
create policy perfis_update on public.perfis for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy rel_select on public.relatorio for select to authenticated using (public._amigos(auth.uid(), user_id));
create policy rel_insert on public.relatorio for insert to authenticated with check (user_id = auth.uid());
create policy rel_update on public.relatorio for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy rel_delete on public.relatorio for delete to authenticated using (user_id = auth.uid());

create policy relcom_select on public.relatorio_comentarios for select to authenticated
  using (exists (select 1 from public.relatorio r where r.id = relatorio_id));
create policy relcom_insert on public.relatorio_comentarios for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.relatorio r where r.id = relatorio_id));
create policy relcom_delete on public.relatorio_comentarios for delete to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.relatorio r where r.id = relatorio_id and r.user_id = auth.uid()));

create policy relanx_select on public.relatorio_anexos for select to authenticated
  using (exists (select 1 from public.relatorio r where r.id = relatorio_id));
create policy relanx_insert on public.relatorio_anexos for insert to authenticated
  with check (user_id = auth.uid() and exists (select 1 from public.relatorio r where r.id = relatorio_id));
create policy relanx_delete on public.relatorio_anexos for delete to authenticated
  using (user_id = auth.uid() or exists (select 1 from public.relatorio r where r.id = relatorio_id and r.user_id = auth.uid()));

create policy listas_all on public.listas for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- chat: leitura direta só para o tempo real (o resto vai pelas funções)
create policy chat_select on public.chat_mensagens for select to authenticated using (auth.uid() in (de, para));

revoke all on all tables    in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;

-- (email_verificado e recuperacao_codigos NÃO são acessíveis pelo app: só pelas funções)
grant select (user_id, usuario, nome, foto, email_contato, ano_nascimento, criado_em) on public.perfis to authenticated;
grant insert (user_id, usuario, nome, foto, email_contato, ano_nascimento)            on public.perfis to authenticated;
grant update (nome, foto, email_contato, ano_nascimento)                              on public.perfis to authenticated;

grant select, insert, update, delete on public.relatorio to authenticated;
grant select, insert, delete on public.relatorio_comentarios, public.relatorio_anexos to authenticated;
grant select, insert, update, delete on public.listas to authenticated;
grant select on public.chat_mensagens to authenticated;
grant usage, select on sequence public.relatorio_id_seq, public.relatorio_comentarios_id_seq, public.relatorio_anexos_id_seq to authenticated;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prokind = 'f'
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if left(f.proname, 1) <> '_' and f.proname not in ('limpeza_automatica', 'handle_new_user') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
  end loop;
end $$;
grant execute on function public._amigos(uuid, uuid) to authenticated;     -- usada pelas políticas
grant execute on function public.redefinir_senha(text, text, text) to anon, authenticated;
grant execute on function public.redefinir_senha_email(text, text, text) to anon, authenticated;  -- esqueci a senha (e-mail)
grant execute on function public.resolver_login(text) to anon, authenticated;                       -- entrar com e-mail

-- ---------------------------------------------------------------------
-- 11. TEMPO REAL DO CHAT
-- ---------------------------------------------------------------------
do $$
begin
  alter publication supabase_realtime add table public.chat_mensagens;
exception when duplicate_object then null;
          when undefined_object then null;
end $$;

-- Atualiza o cache da API do Supabase (para enxergar as funções novas)
notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------
-- Conferência (deve mostrar 0 linhas = nenhum contato duplicado):
-- ---------------------------------------------------------------------
select least(de, para) a, greatest(de, para) b, count(*) from public.contatos
group by 1, 2 having count(*) > 1;

-- FIM. Teste: crie 2 contas, peça/aceite o contato, abra o chat flutuante,
-- mande uma mensagem, um PDF, uma imagem e um TXT. Depois confirme o seu
-- e-mail (tela que aparece ao entrar) e teste "Esqueci a senha".

-- FIM. Na tela Escala: crie um setor (ex.: Same), adicione pessoas, preencha os turnos e use "Editar ciclo" para montar as Semanas 1-4.
