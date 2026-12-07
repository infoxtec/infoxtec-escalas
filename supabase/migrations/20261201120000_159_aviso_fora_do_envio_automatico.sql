-- 159: aviso de programação fora do envio automático (pedido do responsável, 07/12; decisão 141).
-- O motor só envia entre janela_envio_inicio e janela_envio_fim (vw_acoes_pendentes). Programação criada ou liberada
-- fora desse horário fica parada até a janela abrir; quem programa é avisado no painel e orientado a fazer o envio
-- forçado (app_reenviar_escala, que não depende da janela). Esta função só informa a janela de agora.

create or replace function public.app_janela_envio()
returns jsonb
language plpgsql
stable
security definer
set search_path = interno, public, extensions, pg_temp
as $function$
declare
  v_fuso text;
  v_ini  time;
  v_fim  time;
  v_agora timestamp;
  v_prox timestamp;
begin
  perform app_exigir(array['admin', 'gestor']);
  v_fuso  := coalesce(nullif(fn_config('fuso'), ''), 'America/Bahia');
  v_ini   := coalesce(nullif(fn_config('janela_envio_inicio'), ''), '06:00')::time;
  v_fim   := coalesce(nullif(fn_config('janela_envio_fim'), ''), '21:00')::time;
  v_agora := now() at time zone v_fuso;
  -- a próxima abertura: hoje, se ainda não abriu; senão, amanhã
  v_prox  := case when v_agora::time < v_ini then v_agora::date + v_ini else v_agora::date + 1 + v_ini end;
  return jsonb_build_object(
    'dentro', v_agora::time >= v_ini and v_agora::time <= v_fim,
    'inicio', to_char(v_ini, 'HH24:MI'),
    'fim', to_char(v_fim, 'HH24:MI'),
    'proxima_abertura', to_char(v_prox, 'YYYY-MM-DD"T"HH24:MI'),
    'proxima_abertura_texto', case when v_prox::date = v_agora::date then 'hoje' else 'amanhã' end || ' às ' || to_char(v_ini, 'HH24:MI'));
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
