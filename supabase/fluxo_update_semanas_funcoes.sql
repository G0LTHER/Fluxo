-- =====================================================================
--  FLUXO — ATUALIZAÇÃO: nº de semanas por setor + funções (mais de um turno por pessoa no mesmo dia)
--  Rode UMA vez se você já rodou o fluxo-banco-completo.sql antes.
--  (Quem rodar o completo novo não precisa deste arquivo.)
-- =====================================================================
alter table public.escala_setor_config add column if not exists semanas smallint check (semanas between 1 and 4);
drop function if exists public.setor_ciclo_ver(bigint);
drop function if exists public.setor_ciclo_linha(bigint, int, text, text, jsonb);
drop function if exists public.setor_ciclo_semanas(bigint, int);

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

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('setor_ciclo_ver','setor_ciclo_linha','setor_ciclo_semanas')
  loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
notify pgrst, 'reload schema';
