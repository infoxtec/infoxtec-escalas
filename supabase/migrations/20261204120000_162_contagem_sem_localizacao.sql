-- Contagem de marcações sem localização por funcionário (pendência sem prazo da decisão 142).
-- O painel mostra, na aba Hoje do Registro de Ponto, quantas marcações de app e WhatsApp cada funcionário fez sem a
-- localização do aparelho nos últimos dias (padrão 30), com a data e hora da última. Só admin e gestor: o perfil leitura
-- já não vê o selo "sem localização" na lista de marcações. A marcação vale; a contagem só ajuda o gestor a ver padrão
-- (aparelho com GPS desligado, área sem sinal) e não gera falta nem desconto (decisão 142).

set lock_timeout = '5s';

-- só as marcações sem coordenada (poucas): a contagem não lê a janela inteira de todas as contas a cada 30 s
create index if not exists ponto_marcacoes_sem_coord_idx on interno.ponto_marcacoes (conta_id, momento)
  where latitude is null and canal <> 'ura';

create or replace function public.app_ponto_sem_local(p_dias integer default 30)
 returns table(tecnico_id uuid, quantidade integer, ultima text)
 language plpgsql
 stable security definer
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_conta uuid;
  v_dias  int := least(greatest(coalesce(p_dias, 30), 1), 90);
begin
  perform app_exigir(array['admin','gestor']);
  v_conta := fn_conta_atual();
  return query
    select m.tecnico_id, count(*)::int,
           to_char(max(m.momento) at time zone e.fuso, 'DD/MM HH24:MI')
      from ponto_marcacoes m
      join tecnicos t on t.id = m.tecnico_id and t.conta_id = v_conta and t.ativo
      join empresas e on e.id = m.empresa_id
     where m.conta_id = v_conta
       and m.momento >= now() - make_interval(days => v_dias)
       and m.canal <> 'ura' and m.latitude is null
     group by m.tecnico_id, e.fuso;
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
