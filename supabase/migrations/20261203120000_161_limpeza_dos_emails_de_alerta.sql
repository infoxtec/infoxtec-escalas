-- Limpeza dos e-mails de alerta pela rotina (pendência do `seguranca` na decisão 142, prazo 31/12).
-- Antes, o texto sensível (aviso de ponto sem localização, código de recuperação) só era apagado quando outro e-mail
-- entrava na fila: sem e-mail novo, o primeiro nome e a hora ficavam guardados além de 1 h. Agora o vigia do motor
-- (a cada 5 minutos) limpa; e o envio do alerta fica mais leve: sem a limpeza no caminho e com a trava do token só quando
-- ele ainda não existe (arquiteto-dados, revisão da 160).

set lock_timeout = '5s';

-- só as linhas sensíveis ainda com texto (a última hora): a limpeza não lê a tabela inteira a cada 5 minutos
create index if not exists alertas_email_sensivel_pend_idx on interno.alertas_email (criado_em)
  where sensivel and texto not like '(conteúdo sensível removido%';

-- texto sensível com mais de 1 h e linhas com mais de 90 dias; devolve quantas linhas mudou
create or replace function interno.fn_alerta_email_limpar()
 returns integer
 language plpgsql
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
 set lock_timeout to '2s'
as $function$
declare v_n int; v_d int;
begin
  update alertas_email set texto = '(conteúdo sensível removido)'
   where sensivel and criado_em < now() - interval '1 hour' and texto not like '(conteúdo sensível removido%';
  get diagnostics v_n = row_count;
  delete from alertas_email where criado_em < now() - interval '90 days';
  get diagnostics v_d = row_count;
  return v_n + v_d;
end $function$;

-- envio do alerta: sem limpeza; a trava do token só para criar o token (dois criando ao mesmo tempo)
create or replace function interno.fn_alerta_email(p_assunto text, p_texto text, p_para text[] default null::text[], p_sensivel boolean default false)
 returns bigint
 language plpgsql
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_url text := nullif(trim(coalesce(fn_config('alerta_email_url'), '')), '');
  v_tok text;
  v_id  bigint;
begin
  insert into alertas_email (assunto, texto, para, sensivel)
  values (left(p_assunto, 150), left(p_texto, 4000), p_para, coalesce(p_sensivel, false)) returning id into v_id;
  if v_url is null then
    -- sem a Edge Function, nada sai: o conteúdo sensível não fica guardado
    if coalesce(p_sensivel, false) then
      update alertas_email set texto = '(conteúdo sensível removido)', erro = 'envio de e-mail não configurado' where id = v_id;
    end if;
    return v_id;
  end if;
  v_tok := fn_segredo('ALERTA_EMAIL_TOKEN');
  if v_tok is null then
    perform pg_advisory_xact_lock(hashtext('alerta_email_token'));
    v_tok := fn_segredo('ALERTA_EMAIL_TOKEN');
    if v_tok is null then
      v_tok := encode(extensions.gen_random_bytes(32), 'hex');
      perform fn_segredo_gravar('ALERTA_EMAIL_TOKEN', v_tok);
    end if;
  end if;
  perform net.http_post(
    url := v_url,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-alerta-token', v_tok),
    body := jsonb_build_object('id', v_id),
    timeout_milliseconds := 30000);
  return v_id;
end $function$;

-- vigia do motor (a cada 5 minutos): chama a limpeza
CREATE OR REPLACE FUNCTION interno.fn_vigiar_motor()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'interno', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v        motor_estado;
  v_limite int := coalesce(fn_config_int('motor_alerta_min'), 5);
  v_local  timestamp := now() at time zone fn_config('fuso');
  v_janela boolean;
  v_min    int;
  v_desde  text;
  v_texto  text;
  v_mb     int;
begin
  -- WhatsApp fora do ar: e-mail para a plataforma (migration 135); falha aqui não para o vigia do motor
  begin
    perform fn_vigiar_evolution();
  exception when others then
    raise warning 'vigia da evolution: %', sqlerrm;
  end;

  -- e-mails de alerta (migration 161): texto sensível sai em até 1 h e a fila guarda 90 dias, sem depender de
  -- outro e-mail entrar; falha aqui não para o vigia
  begin
    perform fn_alerta_email_limpar();
  exception when others then
    raise warning 'limpeza dos e-mails de alerta: %', sqlstate;
  end;

  -- token do webhook (decisão 98): troca, confere e limpa sozinho
  begin
    perform fn_webhook_token_manutencao();
  exception when others then
    raise warning 'token do webhook: %', sqlerrm;
    -- o suporte fica sabendo, no máximo uma vez por dia
    update motor_estado set token_alerta_em = current_date where id and token_alerta_em is distinct from current_date;
    if found then
      perform fn_avisar_tecnico('⚠️ *TOKEN DO WEBHOOK*' || E'\n\n'
        || 'A troca automática do token do webhook não conseguiu rodar: ' || left(sqlerrm, 150) || E'\n'
        || 'O WhatsApp segue com o token atual. Acione o suporte.');
    end if;
  end;

  select * into v from motor_estado where id;
  if not found then
    insert into motor_estado (id) values (true);
    return jsonb_build_object('situacao', 'iniciado');
  end if;

  v_min := floor(extract(epoch from now() - v.ultima_execucao_ok) / 60)::int;
  v_janela := v_local::time between fn_config('janela_envio_inicio')::time and fn_config('janela_envio_fim')::time;
  v_desde := to_char(v.ultima_execucao_ok at time zone fn_config('fuso'), 'DD/MM HH24:MI');

  -- tamanho do banco: um aviso por dia, dentro da janela
  v_mb := (pg_database_size(current_database()) / 1048576)::int;
  if v_janela and v_mb >= coalesce(fn_config_int('banco_alerta_mb'), 350)
     and v.banco_alerta_em is distinct from v_local::date then
    perform fn_avisar_tecnico(
      '⚠️ *BANCO DE DADOS PERTO DO LIMITE*' || E'\n\n'
      || 'O banco está com ' || v_mb || ' MB. O plano gratuito para de gravar em 500 MB.' || E'\n'
      || 'Acione o suporte para limpar ou arquivar dados.');
    update motor_estado set banco_alerta_em = v_local::date where id;
  end if;

  if v_min >= v_limite then
    if v.alerta_enviado_em is not null then
      return jsonb_build_object('situacao', 'parado', 'minutos', v_min, 'alerta', 'ja enviado');
    end if;
    if not v_janela then
      return jsonb_build_object('situacao', 'parado', 'minutos', v_min, 'alerta', 'aguardando janela de envio');
    end if;
    v_texto := '⚠️ *MOTOR DE ENVIO PARADO*' || E'\n\n'
      || 'Nenhuma execução concluída desde ' || v_desde || ' (' || v_min || ' min).' || E'\n'
      || 'Programações, lembretes e alertas não estão saindo. Acione o suporte.';
    perform fn_avisar_supervisores(v_texto);
    perform fn_avisar_tecnico(v_texto);
    update motor_estado set alerta_enviado_em = now(), atualizado_em = now() where id;
    return jsonb_build_object('situacao', 'parado', 'minutos', v_min, 'alerta', 'enviado');
  end if;

  if v.alerta_enviado_em is not null then
    if not v_janela then
      return jsonb_build_object('situacao', 'normalizado', 'alerta', 'aguardando janela de envio');
    end if;
    v_texto := '✅ *MOTOR DE ENVIO NORMALIZADO*' || E'\n\n'
      || 'Voltou a funcionar. Última execução: ' || v_desde || '.' || E'\n'
      || 'Confira no painel as programações do período parado.';
    perform fn_avisar_supervisores(v_texto);
    perform fn_avisar_tecnico(v_texto);
    update motor_estado set alerta_enviado_em = null, atualizado_em = now() where id;
    return jsonb_build_object('situacao', 'normalizado', 'alerta', 'enviado');
  end if;

  return jsonb_build_object('situacao', 'em dia', 'minutos', v_min);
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
