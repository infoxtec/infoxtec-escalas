-- 159: aviso de programação fora do envio automático (pedido do responsável, 07/12; decisão 141).
-- O motor só envia entre janela_envio_inicio e janela_envio_fim (vw_acoes_pendentes, migration 150) e só escala que
-- ainda não começou. Programação criada ou liberada fora desse horário fica parada até a janela abrir — ou nunca sai,
-- se começar antes disso. Quem programa é avisado no painel e orientado a fazer o envio forçado (app_reenviar_escala,
-- que não depende da janela). Estas funções só informam.

-- a regra, num lugar só e testável com horário fixo: mesma leitura e mesmas comparações do motor (sem padrão: sem a
-- janela configurada o motor não envia e aqui é "fora"). p_inicio: início da escala, na hora local
create or replace function interno.fn_janela_envio(p_agora timestamp, p_inicio timestamp default null)
returns jsonb
language plpgsql
stable
set search_path = interno, public, extensions, pg_temp
as $function$
declare
  v_ini    time := nullif(fn_config('janela_envio_inicio'), '')::time;
  v_fim    time := nullif(fn_config('janela_envio_fim'), '')::time;
  v_dentro boolean := coalesce(p_agora::time >= v_ini and p_agora::time <= v_fim, false);
  v_prox   timestamp;
begin
  -- próxima abertura (só fora da janela e com a janela válida): hoje, se ainda não abriu; senão, amanhã
  if not v_dentro and v_ini is not null and v_fim is not null and v_ini <= v_fim then
    v_prox := case when p_agora::time < v_ini then p_agora::date + v_ini else p_agora::date + 1 + v_ini end;
  end if;
  return jsonb_build_object(
    'dentro', v_dentro,
    'inicio', to_char(v_ini, 'HH24:MI'),
    'fim', to_char(v_fim, 'HH24:MI'),
    'proxima_abertura', to_char(v_prox, 'YYYY-MM-DD"T"HH24:MI'),
    'proxima_abertura_texto', case when v_prox is null then null
                                   else case when v_prox::date = p_agora::date then 'hoje' else 'amanhã' end
                                        || ' às ' || to_char(v_ini, 'HH24:MI') end,
    -- o motor só envia escala que ainda não começou: começar antes da abertura = a mensagem nunca sai sozinha
    'sai_antes_do_inicio', case when p_inicio is null or v_dentro then null
                                else v_prox is not null and v_prox < p_inicio end);
end $function$;

create or replace function public.app_janela_envio(p_inicio timestamp default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = interno, public, extensions, pg_temp
as $function$
begin
  perform app_exigir(array['admin', 'gestor']);
  return fn_janela_envio(now() at time zone coalesce(nullif(fn_config('fuso'), ''), 'America/Bahia'), p_inicio);
end $function$;

do $$
declare f record;
begin
  execute 'revoke execute on all functions in schema public from public, anon, authenticated, service_role';
  execute 'revoke execute on all functions in schema interno from public, anon, authenticated, service_role';
  for f in select p.oid::regprocedure as a from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'app\_%' loop
    execute format('grant execute on function %s to authenticated', f.a);
  end loop;
  for f in select p.oid::regprocedure as a from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname like 'ponto\_%' loop
    execute format('grant execute on function %s to anon, authenticated', f.a);
  end loop;
end $$;
