-- Suíte de regressão e carga do banco (decisão 51). Roda no CI, em banco vazio com todas as
-- migrations, e pode rodar na homologação: tudo acontece numa transação desfeita no fim (rollback),
-- com dados próprios (empresa, funcionários e local de teste). Qualquer falha interrompe com
-- "FALHA [Tn]: ...". Nunca rodar na produção.
--
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/regressao.sql
--
-- T1 permissões das funções          T6 conversa do ponto no WhatsApp (fn_ponto_wh)
-- T2 escala exige local               T7 jornada e avisos da CLT
-- T3 login do funcionário e app       T8 webhook recusa token inválido
-- T4 marcações imutáveis              T9 funções do painel (gestor)
-- T5 carga: 2.000 marcações, NSR e cadeia de hash íntegros     T88 MFA obrigatório para administrador
--                                                               T89 sábado de 4h; T90 régua de avisos depois do envio
--                                                               T91 recuperação das duas etapas entre empresas
-- T10 URA só em dia útil, das 08:00 às 20:00 (18:00 desde a 150), fora de feriado
-- T11 ajustes de ponto com justificativa (incluir, desconsiderar, papéis, imutável)
-- T12 fuso do motor: fila do WhatsApp na hora local, não em UTC nem no fuso da sessão
-- T13 habilidades exigidas pelo tipo de atividade (apto, nível abaixo, faltando)
-- T14 justificativa de ponto: pedido no WhatsApp e no app, aprovar, negar, abono, falta no espelho
-- T15 atestado no cofre: documento cifrado, só quem vê atestados vê e decide, limite legal, abono por dia
-- T16 validade do atestado: sem ponto e sem escala no afastamento; alta médica libera
-- T17 documento pelo WhatsApp: falta com foto ou PDF, arquivo só na etapa do documento, direto ao cofre
-- T18 registro do documento: número sequencial por empresa, QR de verificação, integridade e descarte
-- T19 E3: dias úteis, reincidência (só o fato), pedido parado, alerta aos supervisores e métrica
-- T20 alta antecipada registrada pelo gestor: só com "vê atestados", documento no cofre, libera o ponto
-- T21 véspera de feriado: o alerta da escala de amanhã não sai
-- T22 limpeza da estrutura: objetos sem chamador removidos; Checklist aponta tarefa obrigatória faltando
-- T23 feriado não exige escala; MFA obrigatório barra sessão sem o código (aal1) e libera com ele (aal2)
-- T24 motor: no máximo 5 escalas avisadas aos supervisores por execução; o resto na seguinte
-- T25 avisos aos supervisores só da empresa do técnico (função comum e motor)
-- T26 Checklist aponta supervisor ou técnico sem empresa; alerta de documentos aceita domingo (7)
-- T27 monitor_ping_url só aceita https://hc-ping.com/<uuid> ou vazio
-- T28 quem ativou e desativou a verificação em duas etapas fica registrado; o admin vê
-- T29 jornada de mais de 4 h e até 6 h sem intervalo gera aviso (CLT art. 71, §1º)
-- T30 palavra e número do ponto não são capturados enquanto o técnico explica uma recusa de escala
-- T31 painel gerencial: semanas acima de 44 h, sábado sem expediente abonado, escala por WhatsApp e URA
-- T32 dossiê de conformidade por local: documento vencido na data do serviço, vencendo, não cadastrado
-- T33 demonstração com dados fictícios: criar e apagar (supabase/demo) não deixam resto
-- T34 AFD do REP-P (versão de conferência): tamanhos do leiaute, CRC-16, hash encadeado, trailer e permissão
-- T35 espelho mensal congelado: emissão, registro sem lacuna, imutável, conferência pública sem dado pessoal
-- T36 assinatura do espelho pelo funcionário: só o próprio, só a versão vista, uma vez, hash amarrado; envio
-- T37 resumo do espelho: HE 50% e 100%, noturno reduzido, débito com tolerância, atestado e abono da empresa
-- T38 assinatura por HMAC com chave no Vault; folga compensatória tira o 100% do domingo trabalhado
-- T39 cofre de folhas assinadas: só RH abre a folha assinada e baixa a prova; cada abertura fica registrada
-- T40 escala / carga horária e times: bloqueio, aceite de risco, prioridade funcionário > time > empresa, equipe vira time
-- T41 limite de 2 h extras pela escala: aceite da empresa na Programação, substituição recusada, Alerta Crítico
-- T42 espelho pela escala: folga a 50%, DSR a 100%, débito pela jornada do dia, 12x36 com feriado compensado
-- T43 Indicadores pela escala: hora extra pela jornada do dia (folga e DSR inteiros, 12x36 acima do plantão)
-- T44 trava de envio da homologação: só a lista libera; instância conferida; mensagem sem destinatário recusada;
--     texto sem prévia de link (decisão 95)
-- T45 validação e fechamento da folha: pendência bloqueia, faltas pedem confirmação, registro de quem fechou, logotipo
-- T46 checagens do fechamento: duplicada, intervalo, pedido aberto não é falta, abono do atestado no espelho, prévia
-- T47 token do webhook trocado sozinho: janela com os dois, confirmação, limpeza, reversão em falha, espera de um dia
-- T48 intervalo não registrado bloqueia o fechamento (opção da empresa), abono libera, gestor não cria marcação,
--     retorno do intervalo no comprovante, só o administrador muda a opção
-- T49 hora extra com aprovação: Programação autoriza, pedido ao supervisor, botões Aprovar/Reprovar, fechamento

\set ON_ERROR_STOP on
begin;

-- Trava: não roda com tarefas ativas no pg_cron. A produção sempre tem; a homologação tem desde a decisão 94 e
-- precisa pausar o agendador antes (o T7 trava ponto_marcacoes até o rollback e seguraria as batidas dos testes).
do $$
declare n int := 0;
begin
  if to_regclass('cron.job') is not null then execute 'select count(*) from cron.job where active' into n; end if;
  if n > 0 then
    raise exception 'regressao.sql: banco com tarefas ativas no pg_cron (produção?). Na homologação, pause antes: select cron.alter_job(jobid, active := false) from cron.job; e religue depois com active := true.';
  end if;
end $$;

create temp table qa (k text primary key, v text) on commit drop;

-- MFA obrigatório para administrador (migration 149): os testes antigos usam sessões de admin sem aal2; o interruptor fica
-- desligado aqui e o T88 liga e mede (tudo é desfeito no rollback do fim)
update interno.config set valor = 'false' where chave = 'mfa_obrigatorio_admin';

create function pg_temp.ok(p_cond boolean, p_msg text) returns void language plpgsql as $$
begin
  if p_cond is not true then raise exception 'FALHA %', p_msg; end if;
end $$;

-- CPF válido a partir de 9 dígitos
create function pg_temp.cpf(p_base text) returns text language plpgsql as $$
declare d int[]; s int; i int; d1 int; d2 int;
begin
  d := array(select substr(p_base, g.x, 1)::int from generate_series(1, 9) g(x));
  s := 0; for i in 1..9 loop s := s + d[i] * (11 - i); end loop;
  d1 := 11 - s % 11; if d1 >= 10 then d1 := 0; end if;
  s := 0; for i in 1..9 loop s := s + d[i] * (12 - i); end loop; s := s + d1 * 2;
  d2 := 11 - s % 11; if d2 >= 10 then d2 := 0; end if;
  return p_base || d1 || d2;
end $$;

create function pg_temp.msg(p_tel text, p_id text, p_message jsonb, p_key jsonb default '{}') returns jsonb
language sql as $$
  select jsonb_build_object('key', jsonb_build_object('remoteJid', p_tel || '@s.whatsapp.net', 'id', p_id) || p_key,
                            'message', p_message)
$$;

-- Dados de teste ------------------------------------------------------------------------------------
do $$
declare v_emp uuid; v_loc uuid; i int; v_id uuid; v_base text;
begin
  -- sessão da conta 1 antes de qualquer dado: sem o default "conta 1" (F3d, 126), a linha nova recebe a conta da sessão
  insert into conta_membros (conta_id, email, nome, papel, ativo) values ('00000000-0000-0000-0000-000000000001', 'qa-admin@teste.local', 'QA', 'admin', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok(fn_cnpj_valido('11444777000161'), '[setup] CNPJ de teste');
  insert into empresas (cnpj, razao_social, nome_fantasia, fuso, empregadora, ativo)
  values ('11444777000161', 'QA Regressão Ltda', 'QA', 'America/Bahia', true, true) returning id into v_emp;
  insert into qa values ('emp', v_emp::text);

  insert into locais (nome, cliente, ativo, latitude, longitude, raio_m)
  values ('QA Obra', 'QA', true, -12.900000, -38.400000, 150) returning id into v_loc;
  insert into qa values ('loc', v_loc::text);

  -- 7 funcionários: 1 para os fluxos, 5 para a carga, 1 para a jornada
  for i in 1..7 loop
    v_base := lpad((800000000 + i * 7919 + (random() * 1000)::int)::text, 9, '0');
    insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
    values ('QA Funcionário ' || i, '5579' || lpad((90000000 + i * 101 + (random() * 50)::int)::text, 9, '0'),
            true, true, pg_temp.cpf(v_base), v_emp, true)
    returning id into v_id;
    insert into qa values ('tec' || i, v_id::text);
  end loop;

end $$;

-- T1 permissões ---------------------------------------------------------------------------------------
do $$
declare v text;
begin
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and has_function_privilege('service_role', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  perform pg_temp.ok(v is null, '[T1] service_role executa: ' || coalesce(v, ''));
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname not like 'app\_%' and p.proname not like 'ponto\_%'
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  perform pg_temp.ok(v is null, '[T1] authenticated executa função interna: ' || coalesce(v, ''));
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname not like 'ponto\_%'
     and has_function_privilege('anon', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  perform pg_temp.ok(v is null, '[T1] anon executa fora de ponto_*: ' || coalesce(v, ''));
  -- função nova nasce fechada (default privileges)
  execute 'create function public.fn_qa_nova() returns int language sql as ''select 1''';
  perform pg_temp.ok(not has_function_privilege('service_role', 'public.fn_qa_nova()', 'execute')
                     and not has_function_privilege('anon', 'public.fn_qa_nova()', 'execute'),
                     '[T1] função nova nasce com execute para service_role/anon');
  -- tabelas do ponto fechadas para escrita direta
  perform pg_temp.ok(not has_table_privilege('service_role', 'ponto_marcacoes', 'insert')
                     and not has_table_privilege('authenticated', 'ponto_marcacoes', 'select'),
                     '[T1] ponto_marcacoes aberta a papel da API');
  -- nenhuma tabela, view ou sequência do public alcançável por papel da API (migration 63)
  select string_agg(r.rolname || ':' || c.relname, ', ') into v
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    cross join (values ('anon'), ('authenticated'), ('service_role')) r(rolname)
   where n.nspname = 'public'
     and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e')
     and case when c.relkind in ('r','p','v','m','f')
                then has_table_privilege(r.rolname, c.oid, 'select,insert,update,delete,truncate,references,trigger')
                     or has_any_column_privilege(r.rolname, c.oid, 'select,insert,update,references')
              when c.relkind = 'S' then has_sequence_privilege(r.rolname, c.oid, 'usage,select,update')
              else false end;
  perform pg_temp.ok(v is null, '[T1] papel da API alcança tabela ou sequência: ' || coalesce(v, ''));
  -- tabela e sequência novas nascem fechadas
  execute 'create table public.qa_nova (id bigint generated always as identity primary key)';
  select string_agg(r.rolname, ', ') into v
    from (values ('anon'), ('authenticated'), ('service_role')) r(rolname)
   where has_table_privilege(r.rolname, 'public.qa_nova', 'select,insert,update,delete')
      or has_sequence_privilege(r.rolname, pg_get_serial_sequence('public.qa_nova', 'id'), 'usage,select,update');
  perform pg_temp.ok(v is null, '[T1] tabela nova nasce aberta para: ' || coalesce(v, ''));
end $$;

-- T55 esquema privado: a API só vê app_* e ponto_* (migration 115, backlog 074) ----------------------------------
do $$
declare v text;
begin
  select string_agg(c.relname, ', ') into v from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r', 'p', 'v', 'm', 'S', 'f')
     and c.relname not like 'qa\_%'
     and not exists (select 1 from pg_depend d where d.objid = c.oid and d.deptype = 'e');
  perform pg_temp.ok(v is null, '[T55] tabela, view ou sequência no public: ' || coalesce(v, ''));
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname !~ '^(app|ponto)_' and p.proname not like 'fn\_qa%'
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  perform pg_temp.ok(v is null, '[T55] função interna no public: ' || coalesce(v, ''));
  select string_agg(r, ', ') into v from unnest(array['anon', 'authenticated', 'service_role']) r
   where has_schema_privilege(r, 'interno', 'usage');
  perform pg_temp.ok(v is null, '[T55] papel da API com acesso ao esquema interno: ' || coalesce(v, ''));
  select string_agg(r, ', ') into v from unnest(array['anon', 'authenticated', 'service_role']) r
   where has_schema_privilege(r, 'public', 'create');
  perform pg_temp.ok(v is null, '[T55] papel da API cria objeto no public: ' || coalesce(v, ''));
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'interno' and p.proname ~ '^(app|ponto)_';
  perform pg_temp.ok(v is null, '[T55] app_* ou ponto_* no esquema interno (a API não alcança): ' || coalesce(v, ''));
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('public', 'interno') and p.proname not like 'fn\_qa%'
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')
     and p.proname <> all (array['fn_ponto_marcacoes_efetivas'])   -- incorporável (128): sql, sem definer, esquema escrito
     and not coalesce(array_to_string(p.proconfig, ',') like '%search_path=interno, public, extensions, pg_temp%', false);
  perform pg_temp.ok(v is null, '[T55] função sem o caminho interno, public, extensions, pg_temp: ' || coalesce(v, ''));
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_language l on l.oid = p.prolang
   where p.proname = any (array['fn_ponto_marcacoes_efetivas'])
     and (p.oid <> 'interno.fn_ponto_marcacoes_efetivas(uuid,timestamptz,timestamptz)'::regprocedure
          or p.prosecdef or p.proisstrict or l.lanname <> 'sql' or p.proconfig is not null);
  perform pg_temp.ok(v is null, '[T55] exceção do caminho que não é sql simples sem definer: ' || coalesce(v, ''));
end $$;

-- T56 régua do multiempresa (F0, docs/multiempresa-f0.md): o catálogo bate com a classificação; exigência desde a F1 --
do $$
declare
  v_fn_plataforma text[] := array['app_email', 'app_exigir', 'app_meu_acesso', 'app_backlog', 'app_salvar_backlog_item',
    'app_mover_backlog_item', 'app_checklist_saude', 'app_checklist_testar', 'app_estado_motor',
    'app_plataforma_contas', 'app_plataforma_criar_conta', 'app_plataforma_salvar_conta',
    'app_plataforma_testar_alerta', 'app_plataforma_alertas', 'app_plataforma_monitor', 'app_plataforma_salvar_monitor',
    'app_plataforma_canais', 'app_plataforma_salvar_canal'];
  v_tb_plataforma text[] := array['config', 'backlog_itens', 'motor_estado', 'saude_testes', 'ponto_geo', 'webhook_token_trocas',
    'plataforma_log', 'feriados', 'ponto_motivos', 'evolution_vigia', 'alertas_email', 'mfa_recuperacoes', 'saude_termos',
    'ponto_reinicios'];
  v text; n int; v_ok boolean;
begin
  -- a lista da plataforma precisa existir (função ou tabela renomeada/removida obriga a revisar a classificação)
  select string_agg(f, ', ') into v from unnest(v_fn_plataforma) f
   where not exists (select 1 from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and p.proname = f);
  perform pg_temp.ok(v is null, '[T56] função da plataforma sumiu do catálogo: ' || coalesce(v, ''));
  select string_agg(t, ', ') into v from unnest(v_tb_plataforma) t where to_regclass('interno.' || t) is null;
  perform pg_temp.ok(v is null, '[T56] tabela da plataforma sumiu do catálogo: ' || coalesce(v, ''));
  -- F1 (migration 116): toda tabela de cliente tem conta_id não nulo com chave para contas; a plataforma não tem
  select count(*), string_agg(c.relname, ', ' order by c.relname) into n, v
    from pg_class c join pg_namespace s on s.oid = c.relnamespace
   where s.nspname = 'interno' and c.relkind in ('r', 'p') and not c.relispartition
     and c.relname <> all (v_tb_plataforma || array['contas', 'conta_membros', 'plataforma_admins', 'conta_modulos'])
     and c.relname not like 'qa\_%'
     and not exists (select 1 from pg_attribute a join pg_constraint k on k.conrelid = a.attrelid and k.contype = 'f'
                      and k.confrelid = 'interno.contas'::regclass and k.conkey = array[a.attnum]
                     where a.attrelid = c.oid and a.attname = 'conta_id' and a.attnotnull and not a.attisdropped);
  perform pg_temp.ok(n = 0, '[T56] tabela de cliente sem conta_id (não nulo, chave para contas): ' || coalesce(v, ''));
  select string_agg(t, ', ') into v from unnest(v_tb_plataforma) t
   where exists (select 1 from pg_attribute a where a.attrelid = to_regclass('interno.' || t) and a.attname = 'conta_id');
  perform pg_temp.ok(v is null, '[T56] tabela da plataforma com conta_id: ' || coalesce(v, ''));
  perform pg_temp.ok(exists (select 1 from contas where id = '00000000-0000-0000-0000-000000000001' and ativa),
                     '[T56] conta 1 ausente');
  perform pg_temp.ok((select count(*) from plataforma_admins
                       where email in ('david.cerqueira@infoxtec.com.br', 'sergio.dorea@infoxtec.com.br')) = 2,
                     '[T56] admins da plataforma');
  perform pg_temp.ok((select count(*) from conta_modulos where conta_id = '00000000-0000-0000-0000-000000000001' and ativo) = 2,
                     '[T56] módulos da conta 1');
  -- F3d (126): nenhum default "conta 1"; a linha nova recebe a conta da sessão e, sem sessão, é recusada
  select string_agg(c.relname, ', ') into v from pg_attribute a join pg_class c on c.oid = a.attrelid
    join pg_namespace s on s.oid = c.relnamespace left join pg_attrdef d on d.adrelid = c.oid and d.adnum = a.attnum
   where s.nspname = 'interno' and a.attname = 'conta_id' and not a.attisdropped and c.relkind in ('r', 'p')
     and c.relname not in ('contas', 'conta_membros', 'conta_modulos')
     and coalesce(pg_get_expr(d.adbin, d.adrelid), '') <> 'fn_conta_padrao()';
  perform pg_temp.ok(v is null, '[T56] conta_id sem o default da sessão: ' || coalesce(v, ''));
  perform pg_temp.ok(not exists (select 1 from pg_trigger where tgname = 'tg_trava_conta_unica'), '[T56] trava da 117 ainda existe');
  perform pg_temp.ok((select bool_and(conta_id = '00000000-0000-0000-0000-000000000001') from tecnicos), '[T56] técnico fora da conta 1');
  -- as tabelas novas seguem a regra: RLS ligado, sem política e sem privilégio para os papéis da API
  select string_agg(c.relname, ', ') into v from pg_class c
   where c.oid in ('interno.contas'::regclass, 'interno.conta_membros'::regclass, 'interno.plataforma_admins'::regclass,
                   'interno.conta_modulos'::regclass)
     and (not c.relrowsecurity or exists (select 1 from pg_policy p where p.polrelid = c.oid)
          or exists (select 1 from unnest(array['anon', 'authenticated', 'service_role']) r
                      where has_table_privilege(r, c.oid, 'select, insert, update, delete')));
  perform pg_temp.ok(v is null, '[T56] tabela de conta exposta: ' || coalesce(v, ''));
  -- F3a (124): o cadastro único do painel saiu; papel e permissões do RH são da conta
  perform pg_temp.ok(to_regclass('interno.painel_usuarios') is null, '[T56] painel_usuarios ainda existe');
  v_ok := false;
  begin insert into conta_membros (conta_id, email, papel, ve_saude) values ('00000000-0000-0000-0000-000000000001', 'qa-t56@exemplo.com', 'leitura', true);
  exception when check_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T56] leitura com permissão do RH aceita');
end $$;

-- T44 trava de envio da homologação (migration 99, decisão 94) ----------------------------------------------
do $$
declare v_ok boolean; v_msg text;
  v_amb text := fn_config('ambiente'); v_inst text := fn_config('evolution_instancia');
  v_lista text := fn_config('telefones_homologacao');
  v_tec uuid := (select v::uuid from qa where k = 'tec1');
  v_tel text := (select telefone_e164 from tecnicos where id = (select v::uuid from qa where k = 'tec1'));
  v_teste boolean := (select perfil_teste from tecnicos where id = (select v::uuid from qa where k = 'tec1'));
begin
  -- roda antes do stub de fn_evo_post (T13) e devolve a configuração como estava
  update config set valor = 'homologacao' where chave = 'ambiente';
  insert into config (chave, valor) values ('telefones_homologacao', '5571900000044'), ('evolution_instancia', 'trilha-homologacao')
  on conflict (chave) do update set valor = excluded.valor;
  update tecnicos set perfil_teste = true, telefone_e164 = '5571988880044' where id = (select v::uuid from qa where k = 'tec1');
  perform pg_temp.ok(fn_pode_enviar('5571900000044'), '[T44] número liberado');
  perform pg_temp.ok(not fn_pode_enviar('5571988880044'), '[T44] técnico de teste com número real liberado');
  v_ok := false;
  begin perform fn_evo_post('/message/sendText/infoxtec', '{"number":"5571900000044","text":"x"}');
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm like '%instância configurada%'; end;
  perform pg_temp.ok(v_ok, '[T44] envio por outra instância: ' || coalesce(v_msg, 'sem erro')); v_msg := null;
  v_ok := false;
  begin perform fn_evo_post('/message/sendText/trilha-homologacao', '{"text":"x"}');
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm like '%sem destinatário%'; end;
  perform pg_temp.ok(v_ok, '[T44] mensagem sem destinatário: ' || coalesce(v_msg, 'sem erro')); v_msg := null;
  update config set valor = 'infoxtec' where chave = 'evolution_instancia';
  v_ok := false;
  begin perform fn_evo_post('/message/sendText/infoxtec', '{"number":"5571900000044","text":"x"}');
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm like '%só usa a instância trilha-homologacao%'; end;
  perform pg_temp.ok(v_ok, '[T44] homologação pela instância da produção: ' || coalesce(v_msg, 'sem erro')); v_msg := null;
  update config set valor = 'producao' where chave = 'ambiente';
  update config set valor = 'trilha-homologacao' where chave = 'evolution_instancia';
  v_ok := false;
  begin perform fn_evo_post('/message/sendText/trilha-homologacao', '{"number":"5571900000044","text":"x"}');
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm like '%não serve à produção%'; end;
  perform pg_temp.ok(v_ok, '[T44] produção pela instância da homologação: ' || coalesce(v_msg, 'sem erro')); v_msg := null;
  perform pg_temp.ok(fn_pode_enviar('5571988880044'), '[T44] produção libera qualquer número');
  -- texto sai sem prévia de link, salvo pedido explícito (migration 100, decisão 95): o envio de verdade não roda no CI
  perform pg_temp.ok((select prosrc ~ $re$p_path like '/message/sendText/%' and not \(v_body \? 'linkPreview'\)$re$
                             and prosrc ~ $re$jsonb_build_object\('linkPreview', false\)$re$ and prosrc ~ 'body +:= v_body'
                        from pg_proc where oid = 'fn_evo_post(text,jsonb)'::regprocedure), '[T44] texto com prévia de link');
  -- devolve o estado para os testes seguintes
  delete from config where chave in ('ambiente', 'evolution_instancia', 'telefones_homologacao');
  insert into config (chave, valor) select k, v from (values ('ambiente', v_amb), ('evolution_instancia', v_inst),
    ('telefones_homologacao', v_lista)) x(k, v) where v is not null;
  update tecnicos set telefone_e164 = v_tel, perfil_teste = v_teste where id = v_tec;
end $$;

-- T2 escala exige local ----------------------------------------------------------------------------------
do $$
declare v_tec uuid := (select v::uuid from qa where k = 'tec1'); v_ok boolean := false;
begin
  begin
    insert into escalas (tecnico_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
    values (v_tec, current_date + 2, '08:00', 'QA sem local', 'rascunho', 'qa');
  exception when others then v_ok := sqlerrm like '%local%';
  end;
  perform pg_temp.ok(v_ok, '[T2] escala sem local foi aceita');
end $$;

-- T3 login do funcionário e app do ponto --------------------------------------------------------------------
do $$
declare
  v_tec uuid := (select v::uuid from qa where k = 'tec1');
  v_cpf text := (select cpf from tecnicos where id = (select v::uuid from qa where k = 'tec1'));
  c jsonb; e jsonb; t1 text; t2 text; v_ok boolean := false;
begin
  c := app_ponto_gerar_codigo(v_tec);
  e := ponto_entrar(v_cpf, '000000');
  perform pg_temp.ok(e ? 'erro', '[T3] código errado entrou');
  e := ponto_entrar(v_cpf, c->>'codigo');
  t1 := e->>'token';
  perform pg_temp.ok(t1 is not null, '[T3] código do gestor não entrou: ' || e::text);
  e := ponto_entrar(v_cpf, c->>'codigo');
  perform pg_temp.ok(e ? 'erro', '[T3] código usado duas vezes');
  perform ponto_registrar_ciencia(t1, 'qa');
  perform pg_temp.ok((ponto_eu(t1, 'qa')->>'ciente')::boolean, '[T3] ciência não registrada');
  c := ponto_bater(t1, 'entrada', -12.900100, -38.400100, 10, 'qa');
  -- primeira marcação da empresa: antes dela, o tipo 2 (NSR 1) e o tipo 5 "I" de cada funcionário (decisão 139)
  perform pg_temp.ok((c->>'nsr')::int = 1 + (select count(*) from ponto_rep_registros r
                                                 where r.empresa_id = (select empresa_id from tecnicos where id = v_tec))
                     and (select tipo from ponto_rep_registros r where r.nsr = 1
                           and r.empresa_id = (select empresa_id from tecnicos where id = v_tec)) = 2
                     and (c->>'dentro_area')::boolean, '[T3] marcação pelo app: ' || c::text);
  perform pg_temp.ok((select count(*) from ponto_minhas_marcacoes(t1, 7)) = 1, '[T3] histórico do funcionário');
  -- sessão única: novo login derruba o anterior
  c := app_ponto_gerar_codigo(v_tec);
  t2 := ponto_entrar(v_cpf, c->>'codigo')->>'token';
  begin perform ponto_eu(t1, 'qa'); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok and t2 is not null, '[T3] sessão antiga continuou válida');
  -- token inválido não registra
  v_ok := false;
  begin perform ponto_bater('token-falso', 'saida', -12.9, -38.4, 10, 'qa'); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T3] token falso registrou ponto');
  insert into qa values ('token', t2);
end $$;

-- T4 marcações imutáveis ------------------------------------------------------------------------------
do $$
declare v_ok boolean;
begin
  v_ok := false;
  begin update ponto_marcacoes set tipo = 'saida' where empresa_id = (select v::uuid from qa where k = 'emp');
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T4] update em marcação passou');
  v_ok := false;
  begin delete from ponto_marcacoes where empresa_id = (select v::uuid from qa where k = 'emp');
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T4] delete em marcação passou');
  v_ok := false;
  begin
    insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, tipo, canal, latitude, longitude, hash_anterior, hash)
    select empresa_id, 999, id, cpf, 'entrada', 'app', -12.9, -38.4, 'x', 'y' from tecnicos where id = (select v::uuid from qa where k = 'tec1');
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T4] inserção fora da porta única passou');
end $$;

-- T5 carga: 2.000 marcações (5 funcionários × 400), NSR sem lacuna e cadeia íntegra ---------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  t0 timestamptz := clock_timestamp(); i int; j int; v_tec uuid; r jsonb; v_seg numeric; v_rep int;
  tipos text[] := array['entrada','saida_almoco','volta_almoco','saida'];
begin
  for i in 1..400 loop
    for j in 2..6 loop
      v_tec := (select v::uuid from qa where k = 'tec' || j);
      perform fn_ponto_registrar(v_tec, tipos[1 + (i % 4)], 'app'::text, (-12.9 + random() / 1000)::numeric,
                                 (-38.4 + random() / 1000)::numeric,
                                 (random() * 30)::int, jsonb_build_object('app_versao', 'qa'));
    end loop;
  end loop;
  v_seg := extract(epoch from clock_timestamp() - t0);
  perform pg_temp.ok((select count(*) from ponto_marcacoes where empresa_id = v_emp) = 2001, '[T5] total de marcações');
  -- NSR único de marcações e registros do REP (decisão 139): sem lacuna e sem repetição entre os dois
  perform pg_temp.ok((select max(nsr) = count(*) and min(nsr) = 1 and count(distinct nsr) = count(*)
                        from (select nsr from ponto_marcacoes where empresa_id = v_emp
                              union all select nsr from ponto_rep_registros where empresa_id = v_emp) x),
                     '[T5] NSR com lacuna');
  v_rep := (select count(*) from ponto_rep_registros where empresa_id = v_emp);
  perform pg_temp.ok((select ultimo from ponto_nsr where empresa_id = v_emp) = 2001 + v_rep, '[T5] ponto_nsr divergente');
  r := app_ponto_verificar(v_emp);
  perform pg_temp.ok((r->>'integra')::boolean and (r->>'marcacoes')::int = 2001 and (r->>'conferidas')::int = 2001 + v_rep,
                     '[T5] cadeia: ' || r::text);
  perform pg_temp.ok(v_seg < 120, '[T5] 2.000 marcações levaram ' || round(v_seg, 1) || ' s');
  raise notice 'T5 carga: 2.000 marcações em % s (% por segundo)', round(v_seg, 2), round(2000 / greatest(v_seg, 0.001));
  insert into qa values ('t5_seg', round(v_seg, 2)::text);
end $$;

-- T6 conversa do ponto no WhatsApp ------------------------------------------------------------------
do $$
declare
  v_tel text := (select telefone_e164 from tecnicos where id = (select v::uuid from qa where k = 'tec1'));
  r jsonb; i int; t0 timestamptz;
  loc jsonb := jsonb_build_object('degreesLatitude', -12.90012345, 'degreesLongitude', -38.40012345, 'accuracyInMeters', 8);
begin
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W1', '{"conversation":"bom dia"}'));
  perform pg_temp.ok(r is null, '[T6] texto comum capturado pelo ponto');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W2', '{"conversation":"Ponto"}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_menu', '[T6] menu: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W3', '{"conversation":"xpto"}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_menu_repetido', '[T6] inválido não voltou ao menu');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W4', '{"conversation":"sim"}'));
  perform pg_temp.ok(r is null, '[T6] resposta de escala capturada');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W5', '{"extendedTextMessage":{"text":"1","contextInfo":{"stanzaId":"X"}}}'));
  perform pg_temp.ok(r is null, '[T6] número citando a escala capturado');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W6', '{"buttonsResponseMessage":{"selectedButtonId":"ponto:saida_almoco"}}'));
  perform pg_temp.ok(r->>'tipo' = 'saida_almoco', '[T6] botão: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(jsonb_build_object('key', jsonb_build_object('remoteJid', v_tel || '@s.whatsapp.net', 'id', 'W7'),
         'contextInfo', jsonb_build_object('isForwarded', true), 'message', jsonb_build_object('locationMessage', loc)));
  perform pg_temp.ok(r->>'acao' = 'ponto_localizacao_encaminhada', '[T6] encaminhada aceita');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W8', jsonb_build_object('locationMessage', loc || '{"name":"Obra"}')));
  perform pg_temp.ok(r->>'acao' = 'ponto_localizacao_recusada', '[T6] lugar do mapa aceito');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W9', jsonb_build_object('locationMessage', loc)));
  perform pg_temp.ok(r->>'acao' = 'ponto_registrado', '[T6] localização atual: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W9', jsonb_build_object('locationMessage', loc)));
  perform pg_temp.ok(r ? 'ignorado', '[T6] mensagem repetida registrou de novo');
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'W10', '{"conversation":"volta"}'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W11', jsonb_build_object('locationMessage', loc)));
  perform pg_temp.ok(r->>'acao' = 'ponto_localizacao_repetida', '[T6] coordenada repetida aceita como fixa');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'W12', jsonb_build_object('liveLocationMessage', loc)));
  perform pg_temp.ok(r->>'acao' = 'ponto_registrado', '[T6] tempo real recusado');
  r := fn_ponto_wh(jsonb_build_object('key', jsonb_build_object('remoteJid', '123@g.us', 'senderPn', v_tel || '@s.whatsapp.net', 'id', 'W13'),
         'message', '{"conversation":"ponto"}'::jsonb));
  perform pg_temp.ok(r is null, '[T6] grupo capturado');
  r := fn_ponto_wh(jsonb_build_object('key', jsonb_build_object('remoteJid', v_tel || '@s.whatsapp.net'), 'message', '{"conversation":"ponto"}'::jsonb));
  perform pg_temp.ok(r is null, '[T6] mensagem sem id capturada');
  -- carga: 300 mensagens seguidas no fluxo
  t0 := clock_timestamp();
  for i in 1..300 loop
    perform fn_ponto_wh(pg_temp.msg(v_tel, 'C' || i, case i % 3 when 0 then '{"conversation":"ponto"}'::jsonb
                                                       when 1 then '{"conversation":"xyz"}'::jsonb
                                                       else '{"conversation":"0"}'::jsonb end));
  end loop;
  raise notice 'T6 carga: 300 mensagens em % s', round(extract(epoch from clock_timestamp() - t0), 2);
  insert into qa values ('t6_seg', round(extract(epoch from clock_timestamp() - t0), 2)::text);
end $$;

-- T7 jornada e avisos da CLT ---------------------------------------------------------------------------
do $$
declare
  v_tec uuid := (select v::uuid from qa where k = 'tec7');
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  d date := current_date - 3; j jsonb; v_av text[];
  v_almoco timestamptz := least(now(), greatest(now() - interval '25 minutes',
                          (now() at time zone 'America/Bahia')::date::timestamp at time zone 'America/Bahia' + interval '1 second'));
begin
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  select v_emp, 900000 + i, v_tec, (select cpf from tecnicos where id = v_tec), m, tp, 'app', -12.9, -38.4, 'qa', md5(random()::text)
    from (values (1, (d + time '08:00') at time zone 'America/Bahia', 'entrada'),
                 (2, (d + time '12:00') at time zone 'America/Bahia', 'saida_almoco'),
                 (3, (d + time '12:40') at time zone 'America/Bahia', 'volta_almoco'),
                 (4, (d + time '20:30') at time zone 'America/Bahia', 'saida'),
                 (5, (d + 1 + time '06:00') at time zone 'America/Bahia', 'entrada'),
                 -- saída para o almoço há 25 min, mas nunca antes da meia-noite local: o aviso prévio só
                 -- conta o almoço de hoje, e o CI pode rodar logo depois da meia-noite em Salvador
                 (6, v_almoco, 'saida_almoco')) v(i, m, tp);
  alter table ponto_marcacoes enable trigger user;
  j := fn_ponto_jornada_dia(v_tec, d);
  perform pg_temp.ok(j->'alertas' ? 'intervalo_curto' and j->'alertas' ? 'he_acima_limite'
                     and (j->>'trabalhado_min')::int = 710, '[T7] dia com intervalo curto e HE: ' || j::text);
  j := fn_ponto_jornada_dia(v_tec, d + 1);
  perform pg_temp.ok(j->'alertas' ? 'interjornada_curta', '[T7] interjornada: ' || j::text);
  perform pg_temp.ok(fn_ponto_aviso_previo(v_tec, 'volta_almoco')
                     like '%' || (extract(epoch from now() - v_almoco) / 60)::int || ' min%', '[T7] aviso antes da volta');
  perform pg_temp.ok(fn_ponto_aviso_previo(v_tec, 'entrada') is null, '[T7] aviso prévio fora da volta');
  v_av := fn_ponto_avisar(v_tec, 'saida');
  perform pg_temp.ok(v_av is not null, '[T7] avisos nulos');
end $$;

-- T8 webhook recusa token inválido --------------------------------------------------------------------
do $$
declare v_ok boolean := false;
begin
  begin perform fn_webhook_evolution('token-errado', '{"event":"messages.upsert","data":{}}');
  exception when others then v_ok := sqlerrm like '%token%'; end;
  perform pg_temp.ok(v_ok, '[T8] webhook aceitou token inválido');
  v_ok := false;
  begin perform fn_webhook_evolution('', '{}');
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T8] webhook aceitou token vazio');
end $$;

-- T9 funções do painel -----------------------------------------------------------------------------------
do $$
declare v_n int;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  select count(*) into v_n from app_ponto_hoje();
  perform pg_temp.ok(v_n >= 6, '[T9] app_ponto_hoje');
  select count(*) into v_n from app_ponto_acompanhamento(current_date - 5, current_date);
  perform pg_temp.ok(v_n >= 2000, '[T9] app_ponto_acompanhamento: ' || v_n);
  select count(*) into v_n from app_ponto_espelho(current_date - 5, current_date);
  perform pg_temp.ok(v_n >= 6, '[T9] app_ponto_espelho: ' || v_n);
  perform app_ponto_geo(current_date - 5, current_date);
  -- sem sessão do painel, nada passa
  perform set_config('request.jwt.claims', '', true);
  begin perform app_ponto_hoje(); perform pg_temp.ok(false, '[T9] painel sem sessão respondeu');
  exception when others then
    if sqlerrm like 'FALHA%' then raise; end if;
  end;
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);  -- volta à sessão da conta 1
end $$;

-- T10 URA só em dia útil, das 08:00 às 20:00, fora de feriado (migration 64) -----------------------
do $$
declare v text;
begin
  perform pg_temp.ok(fn_pascoa(2027) = date '2027-03-28', '[T10] Páscoa 2027');
  select string_agg(caso, ', ') into v from (values
    ('ter 10:00', '2026-10-13 10:00 America/Bahia', true),
    ('ter 07:59', '2026-10-13 07:59 America/Bahia', false),
    ('ter 20:01', '2026-10-13 20:01 America/Bahia', false),
    ('sábado', '2026-10-17 10:00 America/Bahia', false),
    ('domingo', '2026-10-18 10:00 America/Bahia', false),
    ('12/10', '2026-10-12 10:00 America/Bahia', false),
    ('Carnaval', '2027-02-09 10:00 America/Bahia', false),
    ('Sexta-feira Santa', '2027-03-26 10:00 America/Bahia', false),
    -- feriado estadual só vale com o lugar da programação (131); sem programação, só os nacionais
    ('2 de Julho sem lugar', '2026-07-02 10:00 America/Bahia', true)) c(caso, m, esperado)
   where fn_ligacao_permitida(m::timestamptz) is distinct from esperado;
  perform pg_temp.ok(v is null, '[T10] regra de ligação errada em: ' || coalesce(v, ''));
end $$;

-- T11 ajustes de ponto com justificativa (migration 65, decisão 52) ----------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_tec uuid; v_outro uuid := (select v::uuid from qa where k = 'tec7');
  d date := current_date - 10; j jsonb; v_dup uuid; v_inc uuid; v_ok boolean; v_n int; r record; x jsonb;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Ajuste Silva', '557999990808', true, true, pg_temp.cpf('808808801'), v_emp, true) returning id into v_tec;
  -- entrada repetida às 07:00 (erro), almoço completo, saída esquecida
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  select v_emp, 910000 + i, v_tec, (select cpf from tecnicos where id = v_tec), m, tp, 'app', -12.9, -38.4, 'qa', md5(random()::text)
    from (values (1, (d + time '07:00') at time zone 'America/Bahia', 'entrada'),
                 (2, (d + time '08:00') at time zone 'America/Bahia', 'entrada'),
                 (3, (d + time '12:00') at time zone 'America/Bahia', 'saida_almoco'),
                 (4, (d + time '13:00') at time zone 'America/Bahia', 'volta_almoco')) v(i, m, tp);
  alter table ponto_marcacoes enable trigger user;
  select id into v_dup from ponto_marcacoes where tecnico_id = v_tec and nsr = 910001;

  j := fn_ponto_jornada_dia(v_tec, d);
  perform pg_temp.ok(j->'alertas' ? 'incompleta' and j->>'entrada' = '07:00' and (j->>'ajustes')::int = 0,
                     '[T11] antes do ajuste: ' || j::text);

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  -- motivo curto ou longo, ação inválida, inclusão pelo gestor (decisão 89), marcação de outro funcionário: recusados
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', 'curto', p_marcacao => v_dup);
  exception when others then v_ok := sqlerrm like '%pelo menos 10%'; end;
  perform pg_temp.ok(v_ok, '[T11] aceitou motivo curto');
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', repeat('x', 501), p_marcacao => v_dup);
  exception when others then v_ok := sqlerrm like '%500%'; end;
  perform pg_temp.ok(v_ok, '[T11] aceitou motivo de 501 letras');
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'apagar', 'motivo suficiente aqui');
  exception when others then v_ok := sqlerrm like '%inválida%'; end;
  perform pg_temp.ok(v_ok, '[T11] aceitou ação inválida');
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'incluir', 'Esqueceu de bater a saída');   -- sem os parâmetros da inclusão desde a 104
  exception when others then v_ok := sqlerrm like '%não inclui marcação%'; end;
  perform pg_temp.ok(v_ok, '[T11] gestor incluiu marcação (decisão 89)');
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  values (v_emp, 910009, v_tec, (select cpf from tecnicos where id = v_tec), now() - interval '70 days', 'entrada', 'app', -12.9, -38.4, 'qa', md5(random()::text));
  alter table ponto_marcacoes enable trigger user;
  v_ok := false;
  -- mês sem espelho emitido: desconsiderar (contra o funcionário) segue limitado a 62 dias (migration 105)
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', 'motivo suficiente aqui', p_marcacao => (select id from ponto_marcacoes where nsr = 910009 and tecnico_id = v_tec));
  exception when others then v_ok := sqlerrm like '%62 dias%'; end;
  perform pg_temp.ok(v_ok, '[T11] desconsiderou marcação de 70 dias atrás em mês sem espelho');
  v_ok := false;
  begin perform app_ponto_ajustar(v_outro, 'desconsiderar', 'motivo suficiente aqui', p_marcacao => v_dup);
  exception when others then v_ok := sqlerrm like '%não encontrada%'; end;
  perform pg_temp.ok(v_ok, '[T11] desconsiderou marcação de outro funcionário');

  -- a saída esquecida entra como na aprovação do pedido do funcionário (hora local da empresa); a entrada
  -- repetida é desconsiderada pelo gestor
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor)
  values (v_emp, v_tec, 'incluir', (d + time '17:00') at time zone 'America/Bahia', 'saida', 'Pedido do funcionário aprovado', 'qa-admin@teste.local');
  x := app_ponto_ajustar(v_tec, 'desconsiderar', 'Entrada batida em duplicidade', p_marcacao => v_dup);
  perform pg_temp.ok((x->>'avisado')::boolean and x->>'hora' = '07:00', '[T11] desconsiderar avisa o funcionário: ' || x::text);
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', 'De novo a mesma marcação', p_marcacao => v_dup);
  exception when others then v_ok := sqlerrm like '%já foi desconsiderada%'; end;
  perform pg_temp.ok(v_ok, '[T11] desconsiderou duas vezes');

  j := fn_ponto_jornada_dia(v_tec, d);
  perform pg_temp.ok(not j->'alertas' ? 'incompleta' and j->>'entrada' = '08:00' and j->>'saida' = '17:00'
                     and (j->>'trabalhado_min')::int = 480 and (j->>'ajustes')::int = 2, '[T11] depois do ajuste: ' || j::text);
  perform pg_temp.ok((select count(*) from ponto_marcacoes where tecnico_id = v_tec) = 5, '[T11] marcação original sumiu');
  select * into r from app_ponto_espelho(d, d, v_tec);
  perform pg_temp.ok(r.ajustes = 2 and r.trabalhado_min = 480, '[T11] espelho: ' || coalesce(r.ajustes, -1));

  -- inclusão errada se desfaz desconsiderando a inclusão; a certa entra em seguida
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor)
  values (v_emp, v_tec, 'incluir', (d - 1 + time '09:00') at time zone 'America/Bahia', 'entrada', 'Pedido: trabalhou sem celular', 'qa-admin@teste.local')
  returning id into v_inc;
  select count(*) into v_n from app_ponto_espelho(d - 1, d - 1, v_tec) e where e.entrada = '09:00';
  perform pg_temp.ok(v_n = 1, '[T11] dia só com ajuste fora do espelho');
  x := app_ponto_ajustar(v_tec, 'desconsiderar', 'Hora digitada errada', p_ajuste => v_inc);
  perform pg_temp.ok(not (x->>'avisado')::boolean, '[T11] segundo aviso em menos de 5 min');
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor)
  values (v_emp, v_tec, 'incluir', (d - 1 + time '08:00') at time zone 'America/Bahia', 'entrada', 'Pedido: hora certa', 'qa-admin@teste.local');
  select * into r from app_ponto_espelho(d - 1, d - 1, v_tec);
  perform pg_temp.ok(r.entrada = '08:00' and r.ajustes = 3, '[T11] inclusão desfeita: ' || coalesce(r.entrada, '-'));
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', 'De novo a mesma inclusão', p_ajuste => v_inc);
  exception when others then v_ok := sqlerrm like '%já foi desconsiderada%'; end;
  perform pg_temp.ok(v_ok, '[T11] desconsiderou a inclusão duas vezes');
  -- índice único segura o alvo mesmo sem passar pela função (dois cliques ao mesmo tempo)
  v_ok := false;
  begin
    insert into ponto_ajustes (empresa_id, tecnico_id, marcacao_id, acao, motivo, autor)
    values (v_emp, v_tec, v_dup, 'desconsiderar', 'concorrente simultâneo', 'qa');
  exception when unique_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T11] índice único do desconsiderar');

  -- lista do gestor com motivo e autor
  select count(*) into v_n from app_ponto_ajustes(d - 1, d, v_tec) a where a.motivo is not null and a.autor = 'qa-admin@teste.local';
  perform pg_temp.ok(v_n = 5, '[T11] lista de ajustes do admin: ' || v_n);
  select count(*) into v_n from app_ponto_ajustes(d - 1, d, v_tec) a where a.desconsiderado or a.desfaz_inclusao;
  perform pg_temp.ok(v_n = 2, '[T11] inclusão desfeita na lista: ' || v_n);

  -- papel leitura: não lança, vê a lista sem motivo nem autor (decisão 52 A)
  insert into conta_membros (conta_id, email, nome, papel, ativo) values ('00000000-0000-0000-0000-000000000001', 'qa-leitura@teste.local', 'QA Leitura', 'leitura', true);
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', 'motivo suficiente aqui', p_marcacao => v_dup);
  exception when others then v_ok := sqlerrm like '%Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T11] leitura lançou ajuste');
  select count(*) into v_n from app_ponto_ajustes(d - 1, d, v_tec) a where a.motivo is null and a.autor is null;
  perform pg_temp.ok(v_n = 5, '[T11] leitura viu motivo ou autor');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);

  -- ajuste é imutável, como a marcação
  v_ok := false;
  begin update ponto_ajustes set motivo = 'trocado depois do fato' where tecnico_id = v_tec;
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T11] ajuste foi alterado');
end $$;

-- T12 fuso do motor (Bahia × UTC) ------------------------------------------------------------------------
-- A fila do WhatsApp (vw_acoes_pendentes) compara a escala, gravada em hora local, com now() no fuso da
-- config. Escala daqui a 2 h (hora local) está em UTC 1 h no passado: se o motor comparasse em UTC, ou no
-- fuso da sessão, ela sumiria da fila. A sessão vai para Tóquio de propósito.
do $$
declare
  v_tec uuid := (select v::uuid from qa where k = 'tec2');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_local timestamp := now() at time zone 'America/Bahia';
  v_fut uuid; v_pas uuid; v_acao text; v_n int;
begin
  perform set_config('timezone', 'Asia/Tokyo', true);
  update config set valor = 'America/Bahia' where chave = 'fuso';
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, (v_local + interval '2 hours')::date, (v_local + interval '2 hours')::time(0), 'QA fuso futuro', 'agendada', 'qa')
  returning id into v_fut;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, (v_local - interval '1 hour')::date, (v_local - interval '1 hour')::time(0), 'QA fuso passado', 'agendada', 'qa')
  returning id into v_pas;

  if v_local::time >= time '23:59' then
    raise notice 'T12: 23:59 local, janela de envio não cobre o minuto; casos da janela pulados';
  else
    update config set valor = '00:00' where chave = 'janela_envio_inicio';
    update config set valor = '23:59' where chave = 'janela_envio_fim';
    select acao into v_acao from vw_acoes_pendentes where escala_id = v_fut;
    perform pg_temp.ok(v_acao = 'enviar_primeira', '[T12] escala daqui a 2 h (hora local) fora da fila: ' || coalesce(v_acao, 'ausente'));
    select count(*) into v_n from vw_acoes_pendentes where escala_id = v_pas;
    perform pg_temp.ok(v_n = 0, '[T12] escala de 1 h atrás (hora local) na fila');
    -- janela de envio também na hora local: fora dela, ninguém na fila
    update config set valor = case when v_local::time < time '12:00' then '13:00' else '01:00' end where chave = 'janela_envio_inicio';
    update config set valor = case when v_local::time < time '12:00' then '14:00' else '02:00' end where chave = 'janela_envio_fim';
    select count(*) into v_n from vw_acoes_pendentes where escala_id = v_fut;
    perform pg_temp.ok(v_n = 0, '[T12] fila ignorou a janela de envio');
  end if;
  -- o fuso da config manda: no Acre (UTC-5, 2 h atrás da Bahia) a escala de 1 h atrás da Bahia ainda não começou
  update config set valor = 'America/Rio_Branco' where chave = 'fuso';
  update config set valor = '00:00' where chave = 'janela_envio_inicio';
  update config set valor = '23:59' where chave = 'janela_envio_fim';
  if (now() at time zone 'America/Rio_Branco')::time < time '23:59' then
    select count(*) into v_n from vw_acoes_pendentes where escala_id = v_pas;
    perform pg_temp.ok(v_n = 1, '[T12] fuso da config não foi usado');
  end if;
  update config set valor = 'America/Bahia' where chave = 'fuso';
  perform set_config('timezone', 'UTC', true);
end $$;

-- T13 habilidades exigidas pelo tipo de atividade ---------------------------------------------------------
do $$
declare
  v_h uuid; v_tipo uuid; j jsonb; x jsonb;
  t1 uuid := (select v::uuid from qa where k = 'tec1');
  t2 uuid := (select v::uuid from qa where k = 'tec2');
  t3 uuid := (select v::uuid from qa where k = 'tec3');
begin
  insert into habilidades (nome, categoria) values ('QA Solda ' || gen_random_uuid(), 'tecnica') returning id into v_h;
  insert into tipos_atividade (nome) values ('QA Manutenção ' || gen_random_uuid()) returning id into v_tipo;
  insert into tipo_atividade_requisitos (tipo_id, habilidade_id, nivel_minimo) values (v_tipo, v_h, 'intermediario');
  insert into tecnico_habilidades (tecnico_id, habilidade_id, nivel) values (t1, v_h, 'avancado'), (t2, v_h, 'basico');

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  j := app_aptidao(v_tipo);
  select e into x from jsonb_array_elements(j) e where e->>'tecnico_id' = t1::text;
  perform pg_temp.ok((x->>'apto')::boolean and jsonb_array_length(x->'faltando') = 0, '[T13] avançado não está apto: ' || coalesce(x::text, '-'));
  select e into x from jsonb_array_elements(j) e where e->>'tecnico_id' = t2::text;
  perform pg_temp.ok(not (x->>'apto')::boolean and x->>'faltando' like '%nível abaixo%', '[T13] básico passou como intermediário: ' || coalesce(x::text, '-'));
  select e into x from jsonb_array_elements(j) e where e->>'tecnico_id' = t3::text;
  perform pg_temp.ok(not (x->>'apto')::boolean and jsonb_array_length(x->'faltando') = 1
                     and x->>'faltando' not like '%nível abaixo%', '[T13] sem a habilidade passou: ' || coalesce(x::text, '-'));
  -- técnico inativo não aparece como opção
  update tecnicos set ativo = false where id = t3;
  perform pg_temp.ok(not exists (select 1 from jsonb_array_elements(app_aptidao(v_tipo)) e where e->>'tecnico_id' = t3::text),
                     '[T13] técnico inativo na lista de aptos');
  update tecnicos set ativo = true where id = t3;
end $$;

-- T14 justificativa de ponto (migration 66, decisões 55 a 58) ----------------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_hoje date := (now() at time zone 'America/Bahia')::date;
  d1 date := v_hoje - 5; d2 date := v_hoje - 3; d3 date := v_hoje - 2;
  v_tec uuid; v_tel text := '557999990909'; r jsonb; j jsonb; v_ok boolean; v_id uuid; v_ab uuid; v_n int; x record;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Justifica Souza', v_tel, true, true, pg_temp.cpf('909909901'), v_emp, true) returning id into v_tec;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, d1, '08:00', 'QA falta', 'notificada', 'qa'), (v_tec, v_loc, d3, '08:00', 'QA atraso', 'notificada', 'qa');
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  values (v_emp, 920001, v_tec, (select cpf from tecnicos where id = v_tec), (d3 + time '08:40') at time zone 'America/Bahia',
          'entrada', 'app', -12.9, -38.4, 'qa', md5(random()::text));
  alter table ponto_marcacoes enable trigger user;

  -- falta: dia com escala, já passado, sem marcação
  j := fn_ponto_jornada_dia(v_tec, d1);
  perform pg_temp.ok(j->'alertas' ? 'falta', '[T14] falta não apareceu: ' || coalesce(j::text, 'null'));
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  select count(*) into v_n from app_ponto_espelho(d1, d1, v_tec) e where 'falta' = any(e.alertas);
  perform pg_temp.ok(v_n = 1, '[T14] falta fora do espelho');

  -- abono direto do gestor, repetido recusado, estorno devolve a falta
  r := app_ponto_abonar(v_tec, d1, 'Falta justificada com documento entregue ao RH');
  v_ab := (r->>'id')::uuid;
  perform pg_temp.ok(fn_ponto_jornada_dia(v_tec, d1)->'alertas' ? 'falta_abonada', '[T14] abono não cobriu a falta');
  v_ok := false;
  begin perform app_ponto_abonar(v_tec, d1, 'Falta justificada com documento entregue ao RH');
  exception when others then v_ok := sqlerrm like '%já foi lançado%'; end;
  perform pg_temp.ok(v_ok, '[T14] abono repetido aceito');
  perform app_ponto_estornar_abono(v_ab, 'Abono lançado no dia errado');
  perform pg_temp.ok(fn_ponto_jornada_dia(v_tec, d1)->'alertas' ? 'falta', '[T14] estorno não devolveu a falta');
  v_ok := false;
  begin perform app_ponto_estornar_abono(v_ab, 'Abono lançado no dia errado');
  exception when others then v_ok := sqlerrm like '%já foi estornado%'; end;
  perform pg_temp.ok(v_ok, '[T14] estorno repetido aceito');
  v_ok := false;
  begin update ponto_abonos set motivo = 'trocado depois do fato' where id = v_ab;
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T14] abono foi alterado');

  -- pedido pelo WhatsApp: ajuste -> 4 Ponto -> 1 Esqueci -> dia -> 4 Saída -> 17h05
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'J1', '{"conversation":"Ajuste"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_menu', '[T14] menu: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'J2', '{"conversation":"2"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_menu', '[T14] família: ' || coalesce(r::text, 'null'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'J3', '{"conversation":"ajuste"}'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'J4', '{"conversation":"4"}'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'J5', '{"conversation":"1"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_pediu_dia', '[T14] motivo: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'J6', '{"conversation":"amanhã"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_dia_repetido', '[T14] dia inválido aceito');
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'J7', jsonb_build_object('conversation', to_char(d2, 'DD/MM'))));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'J8', '{"conversation":"4"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_pediu_hora', '[T14] marcação: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'J9', '{"conversation":"17h05"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_registrado', '[T14] pedido pelo WhatsApp: ' || coalesce(r::text, 'null'));
  select * into x from ponto_justificativas where tecnico_id = v_tec and canal = 'whatsapp';
  perform pg_temp.ok(x.status = 'pendente' and x.motivo = 'esqueci_marcar' and x.data = d2 and x.tipo_marcacao = 'saida'
                     and x.hora = time '17:05', '[T14] pedido gravado errado');
  -- fora da conversa, número volta a ser das escalas
  perform pg_temp.ok(fn_ponto_wh(pg_temp.msg(v_tel, 'J10', '{"conversation":"1"}')) is null, '[T14] conversa não terminou');

  -- aprovar: marcação incluída por ajuste ligado ao pedido; decidir de novo é recusado
  r := app_ponto_decidir(x.id, true);
  perform pg_temp.ok(exists (select 1 from ponto_ajustes where justificativa_id = x.id and acao = 'incluir' and tipo = 'saida'),
                     '[T14] aprovação sem ajuste');
  perform pg_temp.ok(fn_ponto_jornada_dia(v_tec, d2)->>'saida' = '17:05', '[T14] saída fora do espelho');
  v_ok := false;
  begin perform app_ponto_decidir(x.id, false, 'motivo qualquer longo');
  exception when others then v_ok := sqlerrm like '%já foi decidido%'; end;
  perform pg_temp.ok(v_ok, '[T14] pedido decidido duas vezes');

  -- atraso de 40 min: pedido pelo app (função comum), aprovado vira abono
  perform pg_temp.ok(fn_ponto_jornada_dia(v_tec, d3)->'alertas' ? 'atraso', '[T14] atraso não apareceu');
  r := fn_ponto_justificativa_criar(v_tec, 'atraso_saida', d3, null, null, '08:00', '08:40', 'Ônibus quebrou na BR', 'app');
  v_ok := false;
  begin perform fn_ponto_justificativa_criar(v_tec, 'atraso_saida', d3, null, null, '08:00', '08:40', null, 'app');
  exception when others then v_ok := sqlerrm like '%pedido igual%'; end;
  perform pg_temp.ok(v_ok, '[T14] pedido repetido aceito');
  perform app_ponto_decidir((r->>'id')::uuid, true);
  perform pg_temp.ok(fn_ponto_jornada_dia(v_tec, d3)->'alertas' ? 'atraso_abonado', '[T14] atraso não abonado: '
                     || (fn_ponto_jornada_dia(v_tec, d3))::text);

  -- negar exige motivo; dia futuro e sessão inválida recusados
  r := fn_ponto_justificativa_criar(v_tec, 'falha_registro', d1, 'entrada', '08:00', null, null, null, 'app');
  v_ok := false;
  begin perform app_ponto_decidir((r->>'id')::uuid, false, 'curto');
  exception when others then v_ok := sqlerrm like '%pelo menos 10%'; end;
  perform pg_temp.ok(v_ok, '[T14] negativa sem motivo aceita');
  perform app_ponto_decidir((r->>'id')::uuid, false, 'Não há registro do funcionário na obra nesse dia');
  perform pg_temp.ok((select status from ponto_justificativas where id = (r->>'id')::uuid) = 'negada', '[T14] negativa não gravou');
  v_ok := false;
  begin perform fn_ponto_justificativa_criar(v_tec, 'esqueci_marcar', v_hoje + 1, 'entrada', '08:00', null, null, null, 'app');
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T14] pedido para o futuro aceito');
  v_ok := false;
  begin perform ponto_justificar('token-invalido', 'esqueci_marcar', d2, 'entrada', '08:00');
  exception when others then v_ok := sqlerrm like '%Sessão%'; end;
  perform pg_temp.ok(v_ok, '[T14] app sem sessão aceito');

  -- leitura: vê os pedidos sem observação nem resposta, e não decide
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  select count(*) into v_n from app_ponto_justificativas(d1, v_hoje, v_tec) a where a.observacao is null and a.resposta is null;
  perform pg_temp.ok(v_n = 3, '[T14] leitura viu observação ou resposta: ' || v_n);
  v_ok := false;
  begin perform app_ponto_abonar(v_tec, d1, 'Falta justificada com documento entregue');
  exception when others then v_ok := sqlerrm like '%Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T14] leitura abonou');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T15 atestado no cofre (migration 68, decisão 56) -------------------------------------------------------
do $$
declare
  v_tok  text := (select v from qa where k = 'token');
  v_tec  uuid := (select v::uuid from qa where k = 'tec1');
  v_hoje date := (now() at time zone 'America/Bahia')::date;
  d date := v_hoje - 8;
  v_jpg  bytea := '\xffd8ffe000104a46494600010100000100010000ffd9'::bytea;
  r jsonb; v_id uuid; v_anexo uuid; v_ok boolean; x record; v_n int;
begin
  -- documento obrigatório e conferido pelos primeiros bytes
  v_ok := false;
  begin perform ponto_justificar_atestado(v_tok, 'atestado', d, d + 1);
  exception when others then v_ok := sqlerrm like '%Falta o documento%'; end;
  perform pg_temp.ok(v_ok, '[T15] atestado sem documento aceito');
  v_ok := false;
  begin perform ponto_justificar_atestado(v_tok, 'atestado', d, d + 1, null, encode(v_jpg, 'base64'), 'application/pdf');
  exception when others then v_ok := sqlerrm like '%foto (JPG ou PNG) ou PDF%'; end;
  perform pg_temp.ok(v_ok, '[T15] tipo falso aceito');
  r := ponto_justificar_atestado(v_tok, 'atestado', d, d + 1, 'Fui ao posto de saúde', encode(v_jpg, 'base64'), 'image/jpeg');
  select * into x from ponto_justificativas where numero = (r->>'numero')::bigint;
  v_id := x.id;
  perform pg_temp.ok(x.status = 'pendente' and x.data_fim = d + 1 and x.canal = 'app', '[T15] pedido de atestado gravado errado');
  select id into v_anexo from ponto_justificativa_anexos where justificativa_id = v_id;
  perform pg_temp.ok((select conteudo from ponto_justificativa_anexos where id = v_anexo) <> v_jpg
                     and position(v_jpg in (select conteudo from ponto_justificativa_anexos where id = v_anexo)) = 0,
                     '[T15] documento guardado sem cifrar');

  -- admin sem "vê atestados": vê só que existe, não decide, não abre o documento
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  select * into x from app_ponto_justificativas(d, d, v_tec) a where a.id = v_id;
  perform pg_temp.ok(x.restrito and not x.pode_decidir and x.motivo_nome = 'Justificativa de saúde' and x.motivo = 'saude'
                     and x.observacao is null, '[T15] saúde aberta para quem não vê atestados: ' || x.motivo);
  v_ok := false;
  begin perform app_ponto_decidir(v_id, true); exception when others then v_ok := sqlerrm like '%atestados%'; end;
  perform pg_temp.ok(v_ok, '[T15] decidiu saúde sem permissão');
  v_ok := false;
  begin perform app_ponto_anexo_ver(v_anexo); exception when others then v_ok := sqlerrm like '%atestados%'; end;
  perform pg_temp.ok(v_ok, '[T15] abriu documento sem permissão');

  -- com a permissão: abre (registrado), decide, abono de cada dia
  perform app_definir_ve_saude('qa-admin@teste.local', true);
  r := app_ponto_anexo_ver(v_anexo);
  perform pg_temp.ok(decode(r->>'conteudo', 'base64') = v_jpg and r->>'tipo' = 'image/jpeg', '[T15] documento não voltou igual');
  perform pg_temp.ok((select count(*) from ponto_anexo_acessos where anexo_id = v_anexo) = 1, '[T15] acesso não registrado');
  select * into x from app_ponto_justificativas(d, d, v_tec) a where a.id = v_id;
  perform pg_temp.ok(not x.restrito and x.pode_decidir and x.anexos = 1 and x.motivo_nome = 'Atestado médico', '[T15] visão de quem vê atestados');
  perform app_ponto_decidir(v_id, true);
  perform pg_temp.ok((select count(*) from ponto_abonos where justificativa_id = v_id and inicio is null) = 2, '[T15] abono dos 2 dias');

  -- limite legal alerta e não bloqueia: doação de sangue duas vezes em 12 meses
  r := ponto_justificar_falta(v_tok, 'doacao_sangue', d - 20, null, null, null, null, encode(v_jpg, 'base64'), 'image/jpeg');
  perform pg_temp.ok(r->>'alerta' is null, '[T15] alerta na primeira doação');
  r := ponto_justificar_falta(v_tok, 'doacao_sangue', d - 10, null, null, null, null, encode(v_jpg, 'base64'), 'image/jpeg');
  perform pg_temp.ok(r->>'alerta' like 'A lei garante 1 dias a cada 12 meses%', '[T15] limite não alertou: ' || coalesce(r->>'alerta', 'nulo'));

  -- leitura: nunca vê saúde nem ganha a permissão
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  select count(*) into v_n from app_ponto_justificativas(d - 20, d, v_tec) a where a.motivo_nome = 'Justificativa de saúde' and a.restrito;
  perform pg_temp.ok(v_n >= 1, '[T15] leitura viu motivo de saúde');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_definir_ve_saude('qa-leitura@teste.local', true); exception when others then v_ok := sqlerrm like '%admin ou gestor%'; end;
  perform pg_temp.ok(v_ok, '[T15] leitura ganhou ver atestados');
  -- descarte controlado: o documento sai, a marca e o histórico de acesso ficam
  perform app_definir_ve_saude('qa-admin@teste.local', true);
  perform app_ponto_anexo_descartar(v_anexo, 'Enviado por engano pelo funcionário');
  perform pg_temp.ok(not exists (select 1 from ponto_justificativa_anexos where id = v_anexo)
                     and exists (select 1 from ponto_anexos_descartados where anexo_id = v_anexo)
                     and (select count(*) from ponto_anexo_acessos where anexo_id = v_anexo) = 1, '[T15] descarte');
  perform pg_temp.ok((select count(*) from app_ve_saude_historico() h where h.email = 'qa-admin@teste.local') >= 2, '[T15] histórico da permissão');
  perform app_definir_ve_saude('qa-admin@teste.local', false);

  -- foto pelo WhatsApp: recusada (documento só pelo app)
  r := fn_ponto_wh(pg_temp.msg((select telefone_e164 from tecnicos where id = v_tec), 'F1',
                               '{"imageMessage":{"caption":"atestado","mimetype":"image/jpeg"}}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_midia_recusada', '[T15] foto pelo WhatsApp: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg((select telefone_e164 from tecnicos where id = v_tec), 'F2',
                               '{"ephemeralMessage":{"message":{"imageMessage":{"caption":"x"}}}}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_midia_recusada', '[T15] foto em mensagem temporária: ' || coalesce(r::text, 'null'));
  -- família sem a permissão: não decide (documento só para quem vê atestados e documentos)
  r := ponto_justificar_falta(v_tok, 'casamento', d - 30, d - 28, null, null, null, encode(v_jpg, 'base64'), 'image/jpeg');
  select * into x from app_ponto_justificativas(d - 30, d - 30, v_tec) a where a.numero = (r->>'numero')::bigint;
  perform pg_temp.ok(x.restrito and not x.pode_decidir and x.motivo = 'casamento', '[T15] família sem permissão decidível');
  v_ok := false;
  begin perform app_ponto_decidir(x.id, true); exception when others then v_ok := sqlerrm like '%documentos%'; end;
  perform pg_temp.ok(v_ok, '[T15] decidiu família sem permissão');
end $$;

-- T16 validade do atestado bloqueia ponto e escala; alta médica libera (migration 69, decisão 60) -------
do $$
declare
  v_emp  uuid := (select v::uuid from qa where k = 'emp');
  v_loc  uuid := (select v::uuid from qa where k = 'loc');
  v_hoje date := (now() at time zone 'America/Bahia')::date;
  v_jpg  bytea := '\xffd8ffe000104a46494600010100000100010000ffd9'::bytea;
  v_tec uuid; v_cpf text := pg_temp.cpf('161616101'); v_tok text; r jsonb; ra jsonb; v_ok boolean; c jsonb;
  v_esc uuid; v_janela boolean := (now() at time zone 'America/Bahia')::time < time '23:59';
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Afastado Lima', '557999991616', true, true, v_cpf, v_emp, true) returning id into v_tec;
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  c := app_ponto_gerar_codigo(v_tec);
  v_tok := ponto_entrar(v_cpf, c->>'codigo')->>'token';
  perform ponto_registrar_ciencia(v_tok, 'qa');
  -- escala marcada antes do atestado, dentro do período
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_hoje + 2, '08:00', 'QA escala antes do atestado', 'agendada', 'qa') returning id into v_esc;

  -- validade obrigatória; o caminho genérico não aceita atestado
  v_ok := false;
  begin perform ponto_justificar_atestado(v_tok, 'atestado', v_hoje - 1, null, null, encode(v_jpg, 'base64'), 'image/jpeg');
  exception when others then v_ok := sqlerrm like '%até quando vale%'; end;
  perform pg_temp.ok(v_ok, '[T16] atestado sem validade aceito');
  v_ok := false;
  begin perform ponto_justificar_falta(v_tok, 'atestado', v_hoje - 1, v_hoje + 2, null, null, null, encode(v_jpg, 'base64'), 'image/jpeg');
  exception when others then v_ok := sqlerrm like '%envio próprio%'; end;
  perform pg_temp.ok(v_ok, '[T16] atestado pelo caminho genérico');
  r := ponto_justificar_atestado(v_tok, 'atestado', v_hoje - 1, v_hoje + 2, null, encode(v_jpg, 'base64'), 'image/jpeg');
  perform pg_temp.ok(ponto_eu(v_tok, 'qa')->>'afastado_ate' = to_char(v_hoje + 2, 'DD/MM/YYYY'), '[T16] app não sabe do afastamento');

  -- sem ponto, sem escala nova e o motor não envia a escala antiga
  v_ok := false;
  begin perform ponto_bater(v_tok, 'entrada', -12.900100, -38.400100, 10, 'qa');
  exception when others then v_ok := sqlerrm like '%afastado até%' and sqlerrm like '%liberação médica em mãos%gestor%'; end;
  perform pg_temp.ok(v_ok, '[T16] afastado bateu ponto');
  v_ok := false;
  begin
    insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
    values (v_tec, v_loc, v_hoje + 1, '08:00', 'QA afastado', 'agendada', 'qa');
  exception when others then v_ok := sqlerrm like '%afastado%'; end;
  perform pg_temp.ok(v_ok, '[T16] afastado recebeu escala');
  if v_janela then
    update config set valor = '00:00' where chave = 'janela_envio_inicio';
    update config set valor = '23:59' where chave = 'janela_envio_fim';
    perform pg_temp.ok(not exists (select 1 from vw_acoes_pendentes where escala_id = v_esc), '[T16] motor enviaria escala do afastado');
  end if;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_hoje + 3, '08:00', 'QA depois do afastamento', 'agendada', 'qa');

  -- alta médica hoje libera ponto, escala e motor
  ra := ponto_justificar_atestado(v_tok, 'alta_medica', v_hoje, null, null, encode(v_jpg, 'base64'), 'image/jpeg');
  perform pg_temp.ok(ponto_eu(v_tok, 'qa')->>'afastado_ate' is null, '[T16] alta não liberou');
  c := ponto_bater(v_tok, 'entrada', -12.900100, -38.400100, 10, 'qa');
  perform pg_temp.ok(c ? 'nsr', '[T16] liberado não bateu ponto');
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_hoje + 1, '08:00', 'QA liberado', 'agendada', 'qa');
  if v_janela then
    perform pg_temp.ok(exists (select 1 from vw_acoes_pendentes where escala_id = v_esc), '[T16] motor não voltou a enviar');
  end if;

  -- aprovar: o atestado abona só até a véspera da alta; a alta não abona
  perform app_definir_ve_saude('qa-admin@teste.local', true);
  perform app_ponto_decidir((select id from ponto_justificativas where numero = (r->>'numero')::bigint), true);
  perform pg_temp.ok((select array_agg(a.data order by a.data) from ponto_abonos a join ponto_justificativas j on j.id = a.justificativa_id
                       where j.numero = (r->>'numero')::bigint) = array[v_hoje - 1], '[T16] abono depois da alta');
  perform app_ponto_decidir((select id from ponto_justificativas where numero = (ra->>'numero')::bigint), true);
  perform pg_temp.ok(not exists (select 1 from ponto_abonos a join ponto_justificativas j on j.id = a.justificativa_id
                                  where j.numero = (ra->>'numero')::bigint), '[T16] alta gerou abono');

  -- atestado novo depois da alta volta a bloquear; negado, libera
  r := ponto_justificar_atestado(v_tok, 'atestado', v_hoje, v_hoje + 1, null, encode(v_jpg, 'base64'), 'image/jpeg');
  perform pg_temp.ok(ponto_eu(v_tok, 'qa')->>'afastado_ate' is not null, '[T16] alta antiga anulou atestado novo');
  perform app_ponto_decidir((select id from ponto_justificativas where numero = (r->>'numero')::bigint), false, 'Documento ilegível, envie de novo');
  perform pg_temp.ok(ponto_eu(v_tok, 'qa')->>'afastado_ate' is null, '[T16] atestado negado continuou bloqueando');
  perform app_definir_ve_saude('qa-admin@teste.local', false);
end $$;

-- T17 documento pelo WhatsApp (migration 70, E2b) ----------------------------------------------------
do $$
declare
  v_emp  uuid := (select v::uuid from qa where k = 'emp');
  v_hoje date := (now() at time zone 'America/Bahia')::date;
  v_jpg  bytea := '\xffd8ffe000104a46494600010100000100010000ffd9'::bytea;
  v_tel  text := '557999991717';
  v_tec  uuid; r jsonb; x record; n int := 0;
  img    jsonb := '{"imageMessage":{"mimetype":"image/jpeg","fileLength":{"low":1000,"high":0,"unsigned":true}}}';
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Documento Reis', v_tel, true, true, pg_temp.cpf('171717101'), v_emp, true) returning id into v_tec;

  -- fora do pedido, arquivo continua recusado
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K0', img));
  perform pg_temp.ok(r->>'acao' = 'ponto_midia_recusada', '[T17] arquivo fora do pedido: ' || coalesce(r::text, 'null'));

  -- ajuste -> 1 Saúde -> opção inválida -> 1 Atestado -> primeiro dia -> válido até -> documento
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K1', '{"conversation":"ajuste"}'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K2', '{"conversation":"1"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_menu' and r->>'grupo' = 'saude', '[T17] menu saúde: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K3', '{"conversation":"99"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_menu_repetido', '[T17] opção inexistente aceita');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K4', '{"conversation":"1"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_pediu_dia', '[T17] motivo: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K5', jsonb_build_object('conversation', to_char(v_hoje - 1, 'DD/MM'))));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_pediu_fim', '[T17] dia: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K6', jsonb_build_object('conversation', to_char(v_hoje + 60, 'DD/MM'))));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_fim_repetido', '[T17] validade longe demais aceita');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K7', jsonb_build_object('conversation', to_char(v_hoje + 1, 'DD/MM'))));
  perform pg_temp.ok(r->>'acao' = 'ajuste_pediu_documento', '[T17] validade: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K8', '{"conversation":"já mando"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_aguardando_documento', '[T17] texto na etapa do documento');

  -- formato, tipo e tamanho conferidos antes de baixar
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K9', '{"videoMessage":{"mimetype":"video/mp4"}}'));
  perform pg_temp.ok(r->>'motivo' = 'formato', '[T17] vídeo aceito: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K10', '{"viewOnceMessageV2":{"message":{"imageMessage":{"mimetype":"image/jpeg"}}}}'));
  perform pg_temp.ok(r->>'motivo' = 'formato', '[T17] visualização única aceita: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K11', '{"documentMessage":{"mimetype":"application/msword","fileLength":"1000"}}'));
  perform pg_temp.ok(r->>'motivo' = 'tipo', '[T17] Word aceito');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K12', '{"documentMessage":{"mimetype":"application/pdf","fileLength":"9000000"}}'));
  perform pg_temp.ok(r->>'motivo' = 'tamanho', '[T17] PDF de 9 MB aceito');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K12b', '{"imageMessage":{"mimetype":"image/jpeg"}}'));
  perform pg_temp.ok(r->>'motivo' = 'tamanho', '[T17] arquivo sem tamanho aceito');

  -- download falhou: libera para reenviar; conteúdo falso: recusado e a etapa continua
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K13', img));
  perform pg_temp.ok(r->>'acao' = 'ponto_baixar_midia' and r->>'midia_id' = 'K13' and r->>'tecnico' = v_tec::text,
                     '[T17] baixar: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K13', img));
  perform pg_temp.ok(r ? 'ignorado', '[T17] arquivo repetido baixado de novo');
  r := fn_ponto_midia_falhou(v_tec, 'K13');
  perform pg_temp.ok(r->>'acao' = 'ponto_documento_falhou', '[T17] falha no download: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K14', img));
  r := fn_ponto_midia_receber(v_tec, 'K14', encode('%PDF-1.4 x'::bytea, 'base64'), 'image/jpeg');
  perform pg_temp.ok(r->>'motivo' = 'conteudo', '[T17] PDF disfarçado de foto aceito: ' || coalesce(r::text, 'null'));
  perform pg_temp.ok((select etapa from ponto_conversas where tecnico_id = v_tec and expira_em > now()) = 'aj_documento',
                     '[T17] etapa do documento fechou depois de arquivo inválido');

  -- arquivo certo: pedido pelo WhatsApp, cifrado no cofre, afastamento valendo
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K15', img));
  perform pg_temp.ok(fn_ponto_midia_receber(v_tec, 'K13', encode(v_jpg, 'base64'), 'image/jpeg') ? 'ignorado',
                     '[T17] arquivo de outra mensagem aceito');
  r := fn_ponto_midia_receber(v_tec, 'K15', encode(v_jpg, 'base64'), 'image/jpeg');
  perform pg_temp.ok(r->>'acao' = 'ajuste_registrado', '[T17] pedido: ' || coalesce(r::text, 'null'));
  select * into x from ponto_justificativas where numero = (r->>'numero')::bigint;
  perform pg_temp.ok(x.motivo = 'atestado' and x.canal = 'whatsapp' and x.data = v_hoje - 1 and x.data_fim = v_hoje + 1,
                     '[T17] pedido gravado errado');
  perform pg_temp.ok((select count(*) from ponto_justificativa_anexos a where a.justificativa_id = x.id
                       and position(v_jpg in a.conteudo) = 0) = 1, '[T17] documento fora do cofre');
  perform pg_temp.ok(fn_ponto_afastado_ate(v_tec, v_hoje) = v_hoje + 1, '[T17] atestado pelo WhatsApp não afastou');
  perform pg_temp.ok(not exists (select 1 from ponto_conversas where tecnico_id = v_tec and expira_em > now()), '[T17] conversa ficou aberta');
  perform pg_temp.ok(fn_ponto_midia_receber(v_tec, 'K15', encode(v_jpg, 'base64'), 'image/jpeg') ? 'ignorado', '[T17] pedido duplicado');

  -- Família: falecimento, último dia "mesmo"; Saúde por horário: declaração de comparecimento
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K20', '{"conversation":"ajuste"}'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K21', '{"conversation":"2"}'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K22', '{"conversation":"1"}'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K23', '{"conversation":"ontem"}'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K24', '{"conversation":"Mesmo"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_pediu_documento', '[T17] família: ' || coalesce(r::text, 'null'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K25', '{"documentWithCaptionMessage":{"message":{"documentMessage":{"mimetype":"application/pdf","fileLength":2000}}}}'));
  r := fn_ponto_midia_receber(v_tec, 'K25', encode('%PDF-1.4 certidao'::bytea, 'base64'), 'application/pdf');
  select * into x from ponto_justificativas where numero = (r->>'numero')::bigint;
  perform pg_temp.ok(x.motivo = 'falecimento' and x.data = v_hoje - 1 and x.data_fim = v_hoje - 1, '[T17] falecimento: ' || coalesce(r::text, 'null'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K30', '{"conversation":"ajuste"}'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K31', '{"conversation":"1"}'));
  perform fn_ponto_wh(pg_temp.msg(v_tel, 'K32', '{"conversation":"2"}'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K33', jsonb_build_object('conversation', to_char(v_hoje - 2, 'DD/MM'))));
  perform pg_temp.ok(r->>'acao' = 'ajuste_falta_pediu_periodo', '[T17] comparecimento sem horário: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K34', '{"conversation":"8h às 10h"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_pediu_documento', '[T17] horário: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K35', '{"conversation":"0"}'));
  perform pg_temp.ok(r->>'acao' = 'ajuste_cancelado', '[T17] cancelar na etapa do documento');
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'K36', img));
  perform pg_temp.ok(r->>'acao' = 'ponto_midia_recusada', '[T17] arquivo aceito depois de cancelar');
end $$;

-- T18 registro do documento e QR de verificação (migration 71, decisão 62) ----------------------------
do $$
declare
  v_emp  uuid := (select v::uuid from qa where k = 'emp');
  v_tec  uuid := (select id from tecnicos where telefone_e164 = '557999991717');
  v_anexo uuid; v_cod text; r jsonb; v_ok boolean; v_n int; v_max bigint; v_min bigint; x record;
begin
  -- todo documento do cofre tem registro; na empresa, a numeração não tem lacuna nem repetição
  perform pg_temp.ok(not exists (select 1 from ponto_justificativa_anexos a
                                  where not exists (select 1 from ponto_documento_registros d where d.anexo_id = a.id)),
                     '[T18] documento sem registro');
  select count(*), min(registro), max(registro) into v_n, v_min, v_max from ponto_documento_registros where empresa_id = v_emp;
  perform pg_temp.ok(v_n > 0 and v_min = 1 and v_max = v_n, '[T18] numeração com lacuna: ' || v_n || ' de ' || v_min || ' a ' || v_max);
  perform pg_temp.ok((select ultimo from ponto_documento_sequencia where empresa_id = v_emp) = v_max, '[T18] contador fora do último registro');
  perform pg_temp.ok(not exists (select 1 from ponto_documento_registros where codigo !~ '^[A-Z2-7]{16}$'), '[T18] código fora do formato');

  select a.id, d.codigo into v_anexo, v_cod
    from ponto_justificativa_anexos a join ponto_justificativas j on j.id = a.justificativa_id
    join ponto_documento_registros d on d.anexo_id = a.id
   where j.tecnico_id = v_tec and j.motivo = 'atestado';

  -- cofre: timbre com registro, recebimento e integridade
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform app_definir_ve_saude('qa-admin@teste.local', true);
  r := app_ponto_anexo_ver(v_anexo);
  perform pg_temp.ok(r->>'registro' ~ '^\d{6}$' and r->>'codigo' = v_cod and (r->>'integro')::boolean and r->>'canal' = 'WhatsApp'
                     and r->>'recebido_em' ~ '^\d{2}/\d{2}/\d{4} \d{2}:\d{2}:\d{2}$', '[T18] timbre: ' || (r - 'conteudo')::text);

  -- QR: confere com código digitado de qualquer jeito; não mostra o documento
  r := app_ponto_verificar_documento(lower(substr(v_cod, 1, 8)) || '-' || substr(v_cod, 9));
  perform pg_temp.ok((r->>'encontrado')::boolean and (r->>'integro')::boolean and r->>'motivo' = 'Atestado médico'
                     and not r ? 'conteudo', '[T18] verificação: ' || coalesce(r::text, 'null'));
  perform app_definir_ve_saude('qa-admin@teste.local', false);
  r := app_ponto_verificar_documento(v_cod);
  perform pg_temp.ok(r->>'motivo' = 'Justificativa de saúde', '[T18] motivo de saúde aberto na verificação');
  r := app_ponto_verificar_documento('AAAAAAAAAAAAAAAA');
  perform pg_temp.ok(not (r->>'encontrado')::boolean, '[T18] código inventado encontrado');
  perform pg_temp.ok((select count(*) from ponto_documento_verificacoes where email = 'qa-admin@teste.local') >= 3, '[T18] verificação sem registro');

  -- registro imutável; o documento descartado continua com o registro
  v_ok := false;
  begin update ponto_documento_registros set registro = 999 where anexo_id = v_anexo;
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T18] registro foi alterado');
  v_ok := false;
  begin update ponto_documento_sequencia set ultimo = ultimo + 5 where empresa_id = v_emp;
  exception when others then v_ok := sqlerrm like '%de um em um%'; end;
  perform pg_temp.ok(v_ok, '[T18] contador pulou números');
  perform app_definir_ve_saude('qa-admin@teste.local', true);
  perform app_ponto_anexo_descartar(v_anexo, 'Documento enviado por engano no teste');
  r := app_ponto_verificar_documento(v_cod);
  perform pg_temp.ok((r->>'descartado')::boolean and r->>'integro' is null, '[T18] descarte: ' || coalesce(r::text, 'null'));
  perform app_definir_ve_saude('qa-admin@teste.local', false);
end $$;

-- T19 reincidência, pedido parado e métrica (migration 72, E3) ----------------------------------------
do $$
declare
  v_tec  uuid := (select id from tecnicos where telefone_e164 = '557999991717');
  v_hoje date := (now() at time zone 'America/Bahia')::date;
  v_id   uuid; x record; m jsonb; v_n int;
  v_janela boolean := extract(isodow from now() at time zone 'America/Bahia') between 1 and 5
                      and (now() at time zone 'America/Bahia')::time between time '08:00' and time '18:00'
                      and not exists (select 1 from feriados f where f.data = (now() at time zone 'America/Bahia')::date);
begin
  -- 04/01/2030 é sexta; 08/01 vira feriado só neste teste: até a quarta, 09/01, sobram 2 dias úteis (07 e 09)
  insert into feriados (data, nome, abrangencia) values ('2030-01-08', 'QA', 'nacional') on conflict do nothing;
  perform pg_temp.ok(fn_dias_uteis('2030-01-04', '2030-01-09') = 2, '[T19] dias úteis: ' || fn_dias_uteis('2030-01-04', '2030-01-09'));
  perform pg_temp.ok(fn_dias_uteis('2030-01-09', '2030-01-04') = 0, '[T19] intervalo invertido');

  -- reincidência só de Ponto: atestado e falecimento (T17) não contam; dois pedidos de Ponto contam 2
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  select * into x from app_ponto_justificativas(v_hoje - 3, v_hoje, v_tec) a where a.motivo = 'falecimento';
  perform pg_temp.ok(x.ponto_30d is null and x.dias_uteis_espera is not null, '[T19] falta legal contada como reincidência');
  perform fn_ponto_justificativa_criar(v_tec, 'esqueci_marcar', v_hoje - 1, 'entrada', time '08:00', null, null, null, 'app');
  perform fn_ponto_justificativa_criar(v_tec, 'esqueci_marcar', v_hoje - 2, 'entrada', time '08:00', null, null, null, 'app');
  select max(a.ponto_30d) into v_n from app_ponto_justificativas(v_hoje - 3, v_hoje, v_tec) a where a.grupo = 'ponto';
  perform pg_temp.ok(v_n = 2, '[T19] reincidência de Ponto: ' || coalesce(v_n::text, 'null'));

  -- pedido parado: o falecimento passa a ter 10 dias
  v_id := x.id;
  alter table ponto_justificativas disable trigger user;
  update ponto_justificativas set created_at = now() - interval '10 days' where id = v_id;
  alter table ponto_justificativas enable trigger user;
  select * into x from app_ponto_justificativas(v_hoje - 3, v_hoje, v_tec) a where a.id = v_id;
  perform pg_temp.ok(x.dias_uteis_espera > 2, '[T19] pedido de 10 dias não aparece parado: ' || coalesce(x.dias_uteis_espera::text, 'null'));
  m := app_ponto_justificativas_metricas(v_hoje - 30, v_hoje);
  perform pg_temp.ok((m->>'parados')::int >= 1 and m ? 'no_prazo' and m ? 'inclusoes_manuais', '[T19] métrica: ' || m::text);

  -- alerta: um por empresa por dia útil, dentro do horário; o cron do ponto chama sem quebrar o lembrete
  delete from alertas_enviados where tipo like 'ponto_parados_%';
  v_n := fn_ponto_alerta_pedidos_parados();
  if v_janela then
    perform pg_temp.ok(v_n >= 1, '[T19] alerta de pedido parado não saiu');
    perform pg_temp.ok(fn_ponto_alerta_pedidos_parados() = 0, '[T19] alerta repetido no mesmo dia');
  else
    perform pg_temp.ok(v_n = 0, '[T19] alerta fora do dia útil ou do horário');
    raise notice 'T19: fora de dia útil ou do horário; envio do alerta não conferido';
  end if;
  perform fn_ponto_lembrete_almoco();
end $$;

-- T20 alta pelo gestor (migration 74, decisão 64) -------------------------------------------------------
do $$
declare
  v_tec  uuid := (select id from tecnicos where telefone_e164 = '557999991717');
  v_hoje date := (now() at time zone 'America/Bahia')::date;
  v_jpg  bytea := '\xffd8ffe000104a46494600010100000100010000ffd9'::bytea;
  r jsonb; x record; v_ok boolean;
begin
  -- o funcionário do T17 está afastado (atestado de ontem até amanhã)
  perform pg_temp.ok(fn_ponto_afastado_ate(v_tec, v_hoje) = v_hoje + 1, '[T20] funcionário do T17 não está afastado');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_registrar_alta(v_tec, v_hoje, encode(v_jpg, 'base64'), 'image/jpeg');
  exception when others then v_ok := sqlerrm like '%ver atestados%'; end;
  perform pg_temp.ok(v_ok, '[T20] alta registrada sem "vê atestados"');

  perform app_definir_ve_saude('qa-admin@teste.local', true);
  select * into x from app_ponto_afastados() a where a.tecnico_id = v_tec;
  perform pg_temp.ok(x.afastado_ate = v_hoje + 1 and x.pode_registrar_alta, '[T20] lista de afastados');
  v_ok := false;
  begin perform app_ponto_registrar_alta(v_tec, v_hoje, null, null);
  exception when others then v_ok := sqlerrm like '%liberação médica%'; end;
  perform pg_temp.ok(v_ok, '[T20] alta sem documento aceita');

  r := app_ponto_registrar_alta(v_tec, v_hoje, encode(v_jpg, 'base64'), 'image/jpeg', 'Liberação entregue ao gestor');
  select * into x from ponto_justificativas where numero = (r->>'numero')::bigint;
  perform pg_temp.ok(x.motivo = 'alta_medica' and x.canal = 'painel' and x.status = 'aprovada' and x.data = v_hoje,
                     '[T20] alta gravada errado: ' || r::text);
  perform pg_temp.ok(exists (select 1 from ponto_justificativa_anexos a join ponto_documento_registros d on d.anexo_id = a.id
                              where a.justificativa_id = x.id), '[T20] liberação fora do cofre');
  perform pg_temp.ok(fn_ponto_afastado_ate(v_tec, v_hoje) is null and r->>'afastado_ate' is null, '[T20] alta não liberou');
  perform pg_temp.ok(not exists (select 1 from app_ponto_afastados() a where a.tecnico_id = v_tec), '[T20] continua na lista de afastados');
  v_ok := false;
  begin perform app_ponto_registrar_alta(v_tec, v_hoje, encode(v_jpg, 'base64'), 'image/jpeg');
  exception when others then v_ok := sqlerrm like '%não está afastado%'; end;
  perform pg_temp.ok(v_ok, '[T20] alta repetida aceita');
  perform app_definir_ve_saude('qa-admin@teste.local', false);
end $$;

-- T21 alerta da escala de amanhã na véspera de feriado (migration 75, decisão 65) --------------------------
-- o envio é stub nesta transação: entre 0h e 2h locais o aviso sai de verdade, e o CI não tem a Evolution
create or replace function fn_wa_texto(p_telefone text, p_texto text) returns bigint language sql as $$ select 0::bigint $$;
do $$
declare v_amanha date := (now() at time zone fn_config('fuso'))::date + 1;
begin
  insert into feriados (data, nome, abrangencia) values (v_amanha, 'QA feriado', 'nacional') on conflict do nothing;
  delete from alertas_enviados where tipo in ('aviso', 'prazo') and data_ref = v_amanha;
  update config set valor = '00:00' where chave = 'alerta_escala_aviso';
  update config set valor = '23:59' where chave = 'alerta_escala_prazo';
  update config set valor = '1,2,3,4,5,6,7' where chave = 'alerta_dias_semana';
  perform fn_alerta_prazo_escala();
  perform pg_temp.ok(not exists (select 1 from alertas_enviados where tipo in ('aviso', 'prazo') and data_ref = v_amanha),
                     '[T21] alerta da escala saiu na véspera de feriado');
  -- sem o feriado, o mesmo horário gera o registro do aviso
  delete from feriados where data = v_amanha and nome = 'QA feriado';
  if not exists (select 1 from feriados where data = v_amanha) then
    perform fn_alerta_prazo_escala();
    perform pg_temp.ok(exists (select 1 from alertas_enviados where tipo = 'aviso' and data_ref = v_amanha),
                       '[T21] sem feriado, o aviso não foi registrado');
  end if;
end $$;

-- T22 limpeza da estrutura (migration 76, decisão 66) -----------------------------------------------------
do $$
declare r jsonb; x jsonb;
begin
  perform pg_temp.ok(to_regprocedure('app_config()') is null and to_regprocedure('app_documentos_expirados()') is null
                     and to_regprocedure('app_salvar_tecnico_habilidade(jsonb)') is null
                     and to_regprocedure('app_ponto_marcacoes(date,date,uuid)') is null
                     and to_regprocedure('fn_set_ator(text)') is null and to_regclass('vw_resumo_dia') is null,
                     '[T22] objeto sem chamador continua no banco');
  perform pg_temp.ok(to_regclass('vw_documentos_expirados') is not null, '[T22] view da consulta de retenção removida');
  -- banco sem a tarefa limpeza-logs: o Checklist aponta a falta (só onde o pg_cron existe)
  if to_regclass('cron.job') is not null and not exists (select 1 from cron.job where jobname = 'limpeza-logs') then
    update config set valor = 'producao' where chave = 'ambiente';
    -- o Checklist é só da plataforma (migration 145): qa-admin vira da plataforma só aqui
    insert into plataforma_admins (email) values ('qa-admin@teste.local') on conflict do nothing;
    perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
    r := app_checklist_saude();
    delete from plataforma_admins where email = 'qa-admin@teste.local';
    select e into x from jsonb_array_elements(r->'itens') e where e->>'item' = 'Tarefas agendadas (cron)';
    perform pg_temp.ok(x->>'estado' = 'falha' and x->>'detalhe' like '%limpeza-logs%', '[T22] Checklist sem a tarefa faltando: ' || coalesce(x::text, 'null'));
  else
    raise notice 'T22: sem pg_cron ou com limpeza-logs agendada; item do Checklist não conferido';
  end if;
end $$;

-- T23 feriado no painel e MFA (migration 77, decisões 65 e 67) ---------------------------------------------
do $$
declare v_dia date := '2030-01-08'; r jsonb; v_ok boolean;
begin
  update config set valor = '1,2,3,4,5' where chave = 'alerta_dias_semana';
  insert into feriados (data, nome, abrangencia) values (v_dia, 'QA feriado', 'nacional') on conflict do nothing;
  r := fn_pendencias_escala(v_dia);
  perform pg_temp.ok(not (r->>'exige_escala')::boolean and r->>'feriado' is not null and r ? 'afastados', '[T23] feriado exigindo escala: ' || r::text);
  perform pg_temp.ok((fn_pendencias_escala('2030-01-09')->>'exige_escala')::boolean, '[T23] dia útil sem exigir escala');

  -- MFA: desligado não muda nada; ligado exige aal2
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal1"}', true);
  perform app_exigir(array['admin']);
  update config set valor = 'true' where chave = 'mfa_obrigatorio';
  v_ok := false;
  begin perform app_exigir(array['admin']);
  exception when others then v_ok := sqlerrm like '%autenticador%'; end;
  perform pg_temp.ok(v_ok, '[T23] MFA obrigatório aceitou sessão sem o código');
  perform pg_temp.ok((app_meu_acesso()->>'mfa_obrigatorio')::boolean, '[T23] painel não sabe que o MFA é obrigatório');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(app_exigir(array['admin']) = 'qa-admin@teste.local', '[T23] sessão com o código barrada');
  perform pg_temp.ok(app_pode_gerir_documentos(), '[T23] documentos barrados com o código');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal1"}', true);
  perform pg_temp.ok(not app_pode_gerir_documentos(), '[T23] documentos (Storage) liberados sem o código');
  update config set valor = 'false' where chave = 'mfa_obrigatorio';
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T24 teto dos avisos aos supervisores (migration 78) -----------------------------------------------------
-- 8 escalas esgotaram as tentativas ao mesmo tempo: a 1ª execução do motor avisa só 5 (o teto), a 2ª o resto.
-- O envio de verdade (fn_evo_post) vira um stub nesta transação, que é desfeita no fim.
create or replace function fn_evo_post(p_path text, p_body jsonb) returns bigint language sql as $$ select 0::bigint $$;
do $$
declare
  v_tec uuid := (select v::uuid from qa where k = 'tec2');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_ids uuid[] := '{}'; v_id uuid; v_n int;
begin
  if (now() at time zone 'America/Bahia')::time >= time '23:59' then
    raise notice 'T24: 23:59 local, janela de envio não cobre o minuto; teste pulado';
    return;
  end if;
  update config set valor = 'America/Bahia' where chave = 'fuso';
  update config set valor = '00:00' where chave = 'janela_envio_inicio';
  update config set valor = '23:59' where chave = 'janela_envio_fim';
  update config set valor = '5' where chave = 'supervisor_avisos_por_execucao';
  for i in 0..7 loop
    insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
    values (v_tec, v_loc, date '2031-03-03' + i, time '09:00', 'QA teto supervisor', 'notificada', 'qa')
    returning id into v_id;
    insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em)
    values (v_id, 'lembrete', fn_config_int('max_tentativas'), 'texto_evolution', 'falha', now() - interval '2 hours');
    v_ids := v_ids || v_id;
  end loop;
  -- na homologação pode haver escala antiga esperando aviso: fora da conta (a transação é desfeita)
  update escalas set supervisor_avisado_em = now() where supervisor_avisado_em is null and not (id = any(v_ids));
  perform fn_dispatcher_whatsapp();
  select count(*) into v_n from escalas where id = any(v_ids) and supervisor_avisado_em is not null;
  perform pg_temp.ok(v_n = 5, '[T24] 1ª execução avisou ' || v_n || ' escalas (teto 5)');
  perform fn_dispatcher_whatsapp();
  select count(*) into v_n from escalas where id = any(v_ids) and supervisor_avisado_em is not null;
  perform pg_temp.ok(v_n = 8, '[T24] 2ª execução deixou escala sem aviso: ' || v_n || ' de 8');
end $$;

-- T25 avisos aos supervisores só da empresa do técnico (migration 79, decisão 69) ---------------------------
-- Só o supervisor da empresa do técnico recebe; de outra empresa ou sem empresa, não (migration 112, decisão 107).
-- Vale para a função comum (recusa, detalhe, URA) e para a fase 3 do motor. Envio por stub, desfeito no fim.
create or replace function fn_wa_texto(p_telefone text, p_texto text) returns bigint language sql as $$
  insert into qa values ('wa:' || p_telefone, '1') on conflict do nothing; select 0::bigint $$;
create or replace function fn_evo_post(p_path text, p_body jsonb) returns bigint language sql as $$
  insert into qa values ('evo:' || coalesce(p_body->>'number', ''), '1') on conflict do nothing; select 0::bigint $$;
do $$
declare
  v_emp  uuid := (select v::uuid from qa where k = 'emp');
  v_tec  uuid := (select v::uuid from qa where k = 'tec2');
  v_loc  uuid := (select v::uuid from qa where k = 'loc');
  v_emp2 uuid; v_id uuid; v_n int;
begin
  insert into empresas (cnpj, razao_social, nome_fantasia, fuso, empregadora, ativo)
  values ('11222333000181', 'QA Outra Ltda', 'QA2', 'America/Bahia', true, true) returning id into v_emp2;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, is_supervisor) values
    ('QA Sup A',    '5579999990001', true, true, pg_temp.cpf('700000001'), v_emp,  true, true),
    ('QA Sup B',    '5579999990002', true, true, pg_temp.cpf('700000002'), v_emp2, true, true),
    ('QA Sup Todas','5579999990003', true, true, pg_temp.cpf('700000003'), null,   true, true);

  perform fn_avisar_supervisores('QA aviso', v_tec);
  perform pg_temp.ok(exists (select 1 from qa where k = 'wa:5579999990001'), '[T25] supervisor da empresa não recebeu');
  perform pg_temp.ok(not exists (select 1 from qa where k = 'wa:5579999990003'), '[T25] supervisor sem empresa recebeu aviso de outra empresa');
  perform pg_temp.ok(not exists (select 1 from qa where k = 'wa:5579999990002'), '[T25] supervisor de outra empresa recebeu');
  -- alerta de sistema (sem técnico nem empresa) continua para todos
  perform fn_avisar_supervisores('QA sistema');
  perform pg_temp.ok(exists (select 1 from qa where k = 'wa:5579999990002'), '[T25] alerta de sistema não chegou a todos');

  if (now() at time zone 'America/Bahia')::time >= time '23:59' then
    raise notice 'T25: 23:59 local, fase 3 do motor não conferida';
    return;
  end if;
  update config set valor = '00:00' where chave = 'janela_envio_inicio';
  update config set valor = '23:59' where chave = 'janela_envio_fim';
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-04-01', time '09:00', 'QA empresa supervisor', 'notificada', 'qa') returning id into v_id;
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em)
  values (v_id, 'lembrete', fn_config_int('max_tentativas'), 'texto_evolution', 'falha', now() - interval '2 hours');
  update escalas set supervisor_avisado_em = now() where supervisor_avisado_em is null and id <> v_id;
  perform fn_dispatcher_whatsapp();
  select count(*) into v_n from escalas where id = v_id and supervisor_avisado_em is not null;
  perform pg_temp.ok(v_n = 1, '[T25] motor não avisou a escala');
  perform pg_temp.ok(exists (select 1 from qa where k = 'evo:5579999990001'), '[T25] motor: supervisor da empresa não recebeu');
  perform pg_temp.ok(not exists (select 1 from qa where k = 'evo:5579999990002'), '[T25] motor: supervisor de outra empresa recebeu');
  perform pg_temp.ok(not exists (select 1 from qa where k = 'evo:5579999990003'), '[T25] motor: supervisor sem empresa recebeu');
end $$;

-- T25b alertas agrupados por empresa: escala de amanhã e documentos a vencer, sem nome de outra empresa
create or replace function fn_wa_texto(p_telefone text, p_texto text) returns bigint language sql as $$
  insert into qa values ('txt:' || p_telefone, p_texto) on conflict (k) do update set v = qa.v || ' | ' || excluded.v;
  select 0::bigint $$;
do $$
declare
  v_emp  uuid := (select v::uuid from qa where k = 'emp');
  v_emp2 uuid := (select id from empresas where cnpj = '11222333000181');
  v_fuso text := fn_config('fuso');
  v_agora timestamp := now() at time zone fn_config('fuso');
  v_tipo uuid; v_a uuid; v_b uuid; v_txt text;
begin
  if v_agora::time not between time '00:02' and time '21:50' then
    raise notice 'T25b: fora da janela do teste (00:02 a 21:50 local); alertas por empresa não conferidos';
    return;
  end if;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste) values
    ('QA Tecnico Alfa', '5579999990011', true, true, pg_temp.cpf('700000011'), v_emp,  false) returning id into v_a;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste) values
    ('QA Tecnico Beta', '5579999990012', true, true, pg_temp.cpf('700000012'), v_emp2, false) returning id into v_b;

  -- documentos vencidos dos dois (domingo = 7, aceito desde a migration 80)
  begin
    insert into tipos_documento (nome) values ('QA NR-35') returning id into v_tipo;
    insert into tecnico_documentos (tecnico_id, tipo_documento_id, validade) values
      (v_a, v_tipo, v_agora::date - 1), (v_b, v_tipo, v_agora::date - 1);
    update config set valor = extract(isodow from v_agora)::text where chave = 'alerta_certificacoes_dow';
    update config set valor = to_char(v_agora - interval '1 minute', 'HH24:MI') where chave = 'alerta_certificacoes_hora';
    delete from alertas_enviados where tipo = 'certificacoes' and data_ref = v_agora::date;
    perform fn_alerta_certificacoes();
    v_txt := (select v from qa where k = 'txt:5579999990002');
    perform pg_temp.ok(v_txt like '%QA Tecnico Beta%', '[T25b] documentos: supervisor B não recebeu o técnico dele');
    perform pg_temp.ok(v_txt not like '%QA Tecnico Alfa%', '[T25b] documentos: supervisor B recebeu técnico de outra empresa');
    v_txt := (select v from qa where k = 'txt:5579999990001');
    perform pg_temp.ok(v_txt like '%QA Tecnico Alfa%' and v_txt not like '%QA Tecnico Beta%', '[T25b] documentos: supervisor A errado');
  end;

  -- escala de amanhã: os dois sem escala
  if exists (select 1 from feriados where data = v_agora::date + 1) then
    raise notice 'T25b: amanhã é feriado; alerta da escala não conferido';
    return;
  end if;
  delete from qa where k like 'txt:%';
  update config set valor = '1,2,3,4,5,6,7' where chave = 'alerta_dias_semana';
  update config set valor = to_char(v_agora - interval '1 minute', 'HH24:MI') where chave = 'alerta_escala_aviso';
  update config set valor = '23:59' where chave = 'alerta_escala_prazo';
  delete from alertas_enviados where tipo in ('aviso', 'prazo') and data_ref = v_agora::date + 1;
  perform fn_alerta_prazo_escala();
  v_txt := (select v from qa where k = 'txt:5579999990002');
  perform pg_temp.ok(v_txt like '%QA Tecnico Beta%', '[T25b] escala: supervisor B não recebeu o técnico dele');
  perform pg_temp.ok(v_txt not like '%QA Tecnico Alfa%', '[T25b] escala: supervisor B recebeu técnico de outra empresa');
  v_txt := (select v from qa where k = 'txt:5579999990003');
  perform pg_temp.ok(coalesce(v_txt, '') not like '%QA Tecnico Alfa%' and coalesce(v_txt, '') not like '%QA Tecnico Beta%',
                     '[T25b] escala: supervisor sem empresa recebeu técnico de empresa (migration 112)');
end $$;

-- T26 Checklist aponta cadastro sem empresa; alerta de documentos aceita domingo (migration 80) ------------
do $$
declare r jsonb; x jsonb; v_ok boolean;
begin
  -- o T25 deixou duas empresas ativas e um supervisor sem empresa (de teste, mas recebe avisos): é falha
  -- admin de conta que não é da plataforma não vê o Checklist (auditoria de 01/11, item 1; migration 145)
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_checklist_saude(); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T26] Checklist só da plataforma');
  insert into plataforma_admins (email) values ('qa-admin@teste.local') on conflict do nothing;
  r := app_checklist_saude();
  delete from plataforma_admins where email = 'qa-admin@teste.local';
  select e into x from jsonb_array_elements(r->'itens') e where e->>'item' = 'Supervisores e técnicos sem empresa';
  perform pg_temp.ok(x->>'estado' = 'falha' and x->>'grupo' = 'Erros em tabelas', '[T26] Checklist sem o cadastro sem empresa: ' || coalesce(x::text, 'null'));

  update config set valor = '7' where chave = 'alerta_certificacoes_dow';
  update config set valor = '0' where chave = 'alerta_certificacoes_dow';
  v_ok := false;
  begin update config set valor = '8' where chave = 'alerta_certificacoes_dow';
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T26] alerta de documentos aceitou dia 8');
  v_ok := false;
  begin update config set valor = '07' where chave = 'alerta_certificacoes_dow';
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T26] alerta de documentos aceitou 07 (nunca dispararia)');
  update config set valor = '1' where chave = 'alerta_certificacoes_dow';
end $$;

-- T27 monitor_ping_url só aceita o ping do healthchecks.io (migration 81) --------------------------------
do $$
declare v_ok boolean;
begin
  update config set valor = 'https://hc-ping.com/0f0e0d0c-0b0a-4908-8706-050403020100' where chave = 'monitor_ping_url';
  update config set valor = '' where chave = 'monitor_ping_url';
  v_ok := false;
  begin update config set valor = 'https://exemplo.com/coleta' where chave = 'monitor_ping_url';
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T27] monitor_ping_url aceitou endereço fora do healthchecks.io');
end $$;

-- T28 registro da verificação em duas etapas (migration 82, backlog 097) ---------------------------------
-- Cadastro abandonado não conta; confirmar = ativou; remover o fator confirmado = desativou. Admin vê.
do $$
declare v_user uuid := gen_random_uuid(); v_fator uuid := gen_random_uuid(); v_n int; r jsonb;
begin
  insert into auth.users (id, email) values (v_user, 'qa-mfa@teste.local');
  -- a tela lista só usuários da conta (F2b, migration 118): os dois entram no painel (o espelho põe na conta 1)
  insert into conta_membros (conta_id, email, nome, papel) values ('00000000-0000-0000-0000-000000000001', 'qa-mfa@teste.local', 'QA MFA', 'leitura'),
                                                         ('00000000-0000-0000-0000-000000000001', 'qa-mfa2@teste.local', 'QA MFA 2', 'leitura');
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_fator, v_user, 'QA', 'totp', 'unverified', now(), now());
  select count(*) into v_n from painel_mfa_log where email = 'qa-mfa@teste.local';
  perform pg_temp.ok(v_n = 0, '[T28] cadastro não confirmado registrado');
  update auth.mfa_factors set status = 'verified', updated_at = now() where id = v_fator;
  -- um segundo usuário ativo: a lista tem mais de uma linha
  insert into auth.users (id, email) values (gen_random_uuid(), 'qa-mfa2@teste.local');
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  select gen_random_uuid(), id, 'QA2', 'totp', 'verified', now(), now() from auth.users where email = 'qa-mfa2@teste.local';
  perform pg_temp.ok(exists (select 1 from painel_mfa_log where email = 'qa-mfa@teste.local' and acao = 'ativou'), '[T28] ativação não registrada');

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  r := app_usuarios_mfa();
  perform pg_temp.ok(r->'ativos' @> '[{"email":"qa-mfa@teste.local"}]', '[T28] admin não vê a verificação ativa');

  delete from auth.mfa_factors where id = v_fator;
  perform pg_temp.ok(exists (select 1 from painel_mfa_log where email = 'qa-mfa@teste.local' and acao = 'desativou'), '[T28] desativação não registrada');
  r := app_usuarios_mfa();
  perform pg_temp.ok(not (r->'ativos' @> '[{"email":"qa-mfa@teste.local"}]')
                     and r->'historico' @> '[{"email":"qa-mfa@teste.local","acao":"desativou"}]', '[T28] tela não reflete a desativação');
end $$;

-- T29 jornada de mais de 4 h sem intervalo gera aviso (migration 83, CLT art. 71, §1º) ---------------------
do $$
declare
  v_tec uuid;
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  d date := current_date - 20; j jsonb;
begin
  -- funcionário e datas só deste teste: sem marcação nem ajuste de outro teste no mesmo dia
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Intervalo', '557999990929', true, true, pg_temp.cpf('929929901'), v_emp, true) returning id into v_tec;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  select v_emp, 929000 + i, v_tec, (select cpf from tecnicos where id = v_tec), m, tp, 'app', -12.9, -38.4, 'qa', md5(random()::text)
    from (values (1, (d + time '08:00') at time zone 'America/Bahia', 'entrada'),
                 (2, (d + time '13:00') at time zone 'America/Bahia', 'saida'),       -- 5 h sem intervalo
                 (3, (d + 1 + time '08:00') at time zone 'America/Bahia', 'entrada'),
                 (4, (d + 1 + time '12:00') at time zone 'America/Bahia', 'saida'),   -- 4 h: não exige
                 (5, (d + 2 + time '08:00') at time zone 'America/Bahia', 'entrada'),
                 (6, (d + 2 + time '10:00') at time zone 'America/Bahia', 'saida_almoco'),
                 (7, (d + 2 + time '10:10') at time zone 'America/Bahia', 'volta_almoco'),
                 (8, (d + 2 + time '13:10') at time zone 'America/Bahia', 'saida'),    -- 5 h com 10 min: curto
                 (9, (d + 3 + time '08:00') at time zone 'America/Bahia', 'entrada'),
                 (10, (d + 3 + time '12:01') at time zone 'America/Bahia', 'saida')    -- 4 h 01 sem intervalo
         ) v(i, m, tp);
  alter table ponto_marcacoes enable trigger user;
  j := fn_ponto_jornada_dia(v_tec, d);
  perform pg_temp.ok(j->'alertas' ? 'sem_intervalo', '[T29] 5 h sem intervalo sem aviso: ' || j::text);
  j := fn_ponto_jornada_dia(v_tec, d + 1);
  perform pg_temp.ok(not (j->'alertas' ? 'sem_intervalo'), '[T29] 4 h sem intervalo com aviso: ' || j::text);
  j := fn_ponto_jornada_dia(v_tec, d + 2);
  perform pg_temp.ok(j->'alertas' ? 'intervalo_curto', '[T29] 5 h com 10 min de intervalo sem aviso: ' || j::text);
  j := fn_ponto_jornada_dia(v_tec, d + 3);
  perform pg_temp.ok(j->'alertas' ? 'sem_intervalo', '[T29] 4 h 01 sem intervalo sem aviso: ' || j::text);
end $$;

-- T30 palavra do ponto não é interceptada enquanto o técnico explica uma recusa (migration 84) -----------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_tec uuid; v_esc uuid; v_tel text := '5579999993030'; r jsonb;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Recusa Ponto', v_tel, true, true, pg_temp.cpf('303030301'), v_emp, true) returning id into v_tec;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, current_date + 2, time '09:00', 'QA recusa', 'notificada', 'qa') returning id into v_esc;

  -- menu do ponto aberto; o técnico recusa a escala pelo botão: a recusa fecha a conversa do ponto
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'P1', '{"conversation":"ponto"}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_menu', '[T30] menu: ' || coalesce(r::text, 'null'));
  r := fn_wh_mensagem(pg_temp.msg(v_tel, 'P2', jsonb_build_object('buttonsResponseMessage', jsonb_build_object('selectedButtonId', 'prob:' || v_esc))));
  perform pg_temp.ok(r->>'acao' = 'recusada', '[T30] recusa: ' || coalesce(r::text, 'null'));
  perform pg_temp.ok(not exists (select 1 from ponto_conversas where tecnico_id = v_tec and expira_em > now()), '[T30] conversa do ponto seguiu aberta');

  -- antes do motivo: "almoço" é a resposta do técnico e "1" é o motivo, não a Entrada
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'P3', '{"conversation":"almoço"}'));
  perform pg_temp.ok(r is null, '[T30] resposta à recusa virou ponto: ' || coalesce(r::text, 'null'));
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'P4', '{"conversation":"1"}'));
  perform pg_temp.ok(r is null, '[T30] motivo virou ponto: ' || coalesce(r::text, 'null'));
  r := fn_wh_mensagem(pg_temp.msg(v_tel, 'P4', '{"conversation":"1"}'));
  perform pg_temp.ok(r->>'acao' = 'motivo_recusa', '[T30] motivo não registrado: ' || coalesce(r::text, 'null'));
  -- o botão do ponto vale sempre
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'P5', '{"buttonsResponseMessage":{"selectedButtonId":"ponto:entrada"}}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_pediu_localizacao', '[T30] botão do ponto barrado: ' || coalesce(r::text, 'null'));
  update ponto_conversas set expira_em = now() where tecnico_id = v_tec;
  -- motivo dado (detalhe é opcional): o atalho do ponto volta a valer
  r := fn_ponto_wh(pg_temp.msg(v_tel, 'P6', '{"conversation":"entrada"}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_pediu_localizacao', '[T30] atalho do ponto barrado depois do motivo: ' || coalesce(r::text, 'null'));
end $$;

-- T31 painel gerencial de aderência (migration 85, backlog 099) --------------------------------------------
-- Duas semanas inteiras de um funcionário: a 1ª com 8 h de segunda a sexta e sábado sem expediente
-- (abonado: dentro do esperado), a 2ª com 9 h de segunda a sábado (54 h: acima de 44 h). Uma escala
-- resolvida pelo WhatsApp e outra pela URA. Os outros funcionários do ponto saem da conta (desfeito no fim).
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_seg date := date_trunc('week', current_date - 21)::date;
  v_tec uuid; v_e1 uuid; v_e2 uuid; r jsonb; v_ok boolean;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Gerencial', '5579999993131', true, true, pg_temp.cpf('313131301'), v_emp, false, v_seg - 30) returning id into v_tec;
  update tecnicos set ativo = false where id <> v_tec and cpf is not null and empresa_id is not null and ativo;
  delete from feriados where data between v_seg and v_seg + 13;

  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  select v_emp, 931000 + row_number() over (), v_tec, (select cpf from tecnicos where id = v_tec),
         (dia + h) at time zone 'America/Bahia', tp, 'app', -12.9, -38.4, 'qa', md5(random()::text)
    from (select v_seg + n as dia, n from generate_series(0, 12) n
           where n not in (5, 6) or n = 12) d                       -- semana 1: seg a sex; semana 2: seg a sáb
    cross join lateral (values (time '08:00', 'entrada'), (time '12:00', 'saida_almoco'), (time '13:00', 'volta_almoco'),
                               (case when d.n >= 7 then time '18:00' else time '17:00' end, 'saida')) m(h, tp);
  alter table ponto_marcacoes enable trigger user;

  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_seg + 1, time '08:00', 'QA gerencial 1', 'confirmada', 'qa') returning id into v_e1;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_seg + 2, time '08:00', 'QA gerencial 2', 'confirmada', 'qa') returning id into v_e2;
  insert into notificacoes (escala_id, status_envio, enviada_em) values (v_e1, 'lida', now()), (v_e2, 'lida', now());
  insert into respostas (escala_id, wa_message_id, tipo) values (v_e1, 'QA-G1', 'confirmacao');
  insert into ligacoes (escala_id, tecnico_id, telefone, status, digito, atendida_em) values (v_e2, v_tec, '5579999993131', 'atendida', '1', now());
  insert into respostas (escala_id, tipo, texto_livre) values (v_e2, 'confirmacao', 'Confirmado por telefone (digitou 1)');

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  r := app_painel_gerencial(v_seg, v_seg + 13);
  perform pg_temp.ok((r->'ponto'->>'semanas')::int = 2, '[T31] semanas inteiras: ' || (r->'ponto')::text);
  perform pg_temp.ok((r->'ponto'->>'semanas_acima_44h')::int = 1, '[T31] semana de 54 h não acusada: ' || (r->'ponto')::text);
  perform pg_temp.ok((r->'ponto'->>'semanas_abaixo_esperado')::int = 0, '[T31] sábado sem expediente não foi abonado: ' || (r->'ponto')::text);
  perform pg_temp.ok((r->'ponto'->>'marcacoes')::int = 44, '[T31] marcações: ' || (r->'ponto')::text);
  perform pg_temp.ok((r->'escala'->>'respondidas_whatsapp')::int >= 1 and (r->'escala'->>'precisaram_ura')::int >= 1
                     and (r->'escala'->>'ligacoes_atendidas')::int >= 1, '[T31] escala: ' || (r->'escala')::text);
  perform pg_temp.ok((r->'ponto'->>'minutos_hora_extra')::int = 600, '[T31] hora extra (5 × 1 h + sábado 5 h): ' || (r->'ponto')::text);
  perform pg_temp.ok((r->'ponto'->>'saldo_min')::int = 600, '[T31] saldo: ' || (r->'ponto')::text);
  perform pg_temp.ok(r::text not like '%QA Gerencial%', '[T31] nome de funcionário no painel');
  -- sem o abono do sábado, a 1ª semana fica 4 h abaixo do esperado
  update config set valor = 'false' where chave = 'ponto_sabado_sem_expediente_abona';
  r := app_painel_gerencial(v_seg, v_seg + 13);
  perform pg_temp.ok((r->'ponto'->>'semanas_abaixo_esperado')::int = 1, '[T31] sábado não abonado não contou: ' || (r->'ponto')::text);
  update config set valor = 'true' where chave = 'ponto_sabado_sem_expediente_abona';
  -- o papel leitura vê o mesmo painel; período acima de 62 dias é recusado
  insert into conta_membros (conta_id, email, nome, papel, ativo) values ('00000000-0000-0000-0000-000000000001', 'qa-leitura@teste.local', 'QA leitura', 'leitura', true) on conflict do nothing;
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok(app_painel_gerencial(v_seg, v_seg + 13) is not null, '[T31] leitura barrado');
  v_ok := false;
  begin perform app_painel_gerencial(v_seg, v_seg + 63);
  exception when others then v_ok := sqlerrm like '%62 dias%'; end;
  perform pg_temp.ok(v_ok, '[T31] período de 64 dias aceito');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T32 dossiê de conformidade por local (migration 86, backlog 100) -----------------------------------------
-- A atividade exige dois documentos. O 1º técnico tem um vencido na data do serviço (não apto); o 2º tem um
-- válido e um que vence em até 30 dias (apto, com aviso); o 3º, sem atividade na escala, fica pendente.
-- Escala cancelada e de outro local ficam de fora.
do $$
declare
  v_dia date := current_date + 10;
  v_loc uuid; v_ta uuid; v_d1 uuid; v_d2 uuid; v_t1 uuid; v_t2 uuid; v_t3 uuid; v_t4 uuid; v_loc2 uuid; r jsonb; v_ok boolean;
begin
  insert into tipos_atividade (nome) values ('QA Dossiê altura') returning id into v_ta;
  insert into tipos_documento (nome, ordem) values ('QA T32 NR-35', 1) returning id into v_d1;
  insert into tipos_documento (nome, ordem) values ('QA T32 ASO', 2) returning id into v_d2;
  insert into tipo_atividade_documentos (tipo_id, tipo_documento_id) values (v_ta, v_d1), (v_ta, v_d2);
  insert into locais (nome, cliente, cidade) values ('QA Dossiê local', 'QA', 'Aracaju') returning id into v_loc;
  insert into locais (nome, cliente, cidade) values ('QA Dossiê outro local', 'QA', 'Aracaju') returning id into v_loc2;

  insert into tecnicos (nome, telefone_e164, ativo, opt_in) values ('QA Dossiê Um', '5579999993201', true, true) returning id into v_t1;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in) values ('QA Dossiê Dois', '5579999993202', true, true) returning id into v_t2;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in) values ('QA Dossiê Três', '5579999993203', true, true) returning id into v_t3;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in) values ('QA Dossiê Quatro', '5579999993204', true, true) returning id into v_t4;
  insert into tecnico_documentos (tecnico_id, tipo_documento_id, validade) values
    (v_t1, v_d1, v_dia - 1), (v_t1, v_d2, v_dia + 400),
    (v_t2, v_d1, v_dia + 400), (v_t2, v_d2, v_dia + 20);

  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por, tipo_atividade_id) values
    (v_t1, v_loc, v_dia, time '07:00', 'QA dossiê', 'agendada', 'qa', v_ta),
    (v_t2, v_loc, v_dia, time '08:00', 'QA dossiê', 'confirmada', 'qa', v_ta),
    (v_t3, v_loc, v_dia, time '09:00', 'QA dossiê', 'cancelada', 'qa', v_ta),
    (v_t3, v_loc2, v_dia, time '09:00', 'QA dossiê', 'agendada', 'qa', v_ta),
    (v_t4, v_loc, v_dia, time '10:00', 'QA dossiê', 'agendada', 'qa', null);

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  r := app_dossie_local(v_loc, v_dia);
  perform pg_temp.ok(not (r->'tecnicos')::text like '%QA Dossiê Três%', '[T32] escala cancelada ou de outro local entrou: ' || r::text);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r->'tecnicos') t
                              where t->>'tecnico' = 'QA Dossiê Um' and not (t->>'apto')::boolean
                                and t->'documentos' @> '[{"documento":"QA T32 NR-35","situacao":"vencido"}]'
                                and t->'documentos' @> '[{"documento":"QA T32 ASO","situacao":"valido"}]'),
                     '[T32] vencido na data do serviço não barrou: ' || r::text);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r->'tecnicos') t
                              where t->>'tecnico' = 'QA Dossiê Dois' and (t->>'apto')::boolean
                                and t->'documentos' @> '[{"documento":"QA T32 ASO","situacao":"vencendo"}]'),
                     '[T32] documento vencendo: ' || r::text);
  -- escala sem tipo de atividade: exigência desconhecida, nunca apto
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r->'tecnicos') t
                              where t->>'tecnico' = 'QA Dossiê Quatro' and not (t->>'apto')::boolean and (t->>'sem_atividade')::boolean),
                     '[T32] escala sem atividade saiu apta: ' || r::text);
  perform pg_temp.ok(exists (select 1 from dossie_geracoes g where g.id = (r->>'registro')::bigint
                              and g.email = 'qa-admin@teste.local' and g.local_id = v_loc and g.tecnicos = 3),
                     '[T32] geração não registrada');
  -- sem documento cadastrado o técnico não está apto
  delete from tecnico_documentos where tecnico_id = v_t2 and tipo_documento_id = v_d1;
  r := app_dossie_local(v_loc, v_dia);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r->'tecnicos') t
                              where t->>'tecnico' = 'QA Dossiê Dois' and not (t->>'apto')::boolean
                                and t->'documentos' @> '[{"documento":"QA T32 NR-35","situacao":"nao_cadastrado"}]'),
                     '[T32] documento não cadastrado: ' || r::text);
  -- o papel leitura gera o dossiê; sem sessão do painel é barrado
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok(app_dossie_local(v_loc, v_dia) is not null, '[T32] leitura barrado');
  perform set_config('request.jwt.claims', '', true);
  v_ok := false;
  begin perform app_dossie_local(v_loc, v_dia); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T32] dossiê sem sessão');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);  -- volta à sessão da conta 1
end $$;

-- T33 demonstração com dados fictícios (supabase/demo, backlog 101) -----------------------------------------
-- O mesmo SQL do ./scripts/demo-homologacao.sh: cria, confere, apaga e confere que não sobrou nada.
-- a demonstração pode estar montada na homologação: apaga antes (o rollback do fim a devolve)
update config set valor = 'homologacao' where chave = 'ambiente';
\ir ../demo/apagar.sql
create temp view t33_contagem as
  select (select count(*) from tecnicos) as tec, (select count(*) from locais) as loc, (select count(*) from escalas) as esc,
         (select count(*) from empresas) as emp, (select count(*) from tipos_documento) as tdoc, (select count(*) from tipos_atividade) as tati,
         (select count(*) from tecnico_documentos) as tdocs, (select count(*) from tipo_atividade_documentos) as tad,
         (select count(*) from notificacoes) as notif, (select count(*) from respostas) as resp, (select count(*) from ligacoes) as lig,
         (select count(*) from escala_eventos) as ev;
create temp table t33_antes on commit drop as select * from t33_contagem;
\ir ../demo/criar.sql
do $$
declare v_emp uuid := (select id from empresas where cnpj = '99999999000191');
begin
  perform pg_temp.ok(v_emp is not null, '[T33] empresa da demonstração');
  perform pg_temp.ok((select count(*) from tecnicos where empresa_id = v_emp) = 10, '[T33] 10 técnicos');
  perform pg_temp.ok((select count(*) from locais where cliente_empresa_id = v_emp) = 5, '[T33] 5 locais');
  perform pg_temp.ok((select count(*) from escalas e join tecnicos t on t.id = e.tecnico_id where t.empresa_id = v_emp) >= 45, '[T33] uma semana de escalas');
  perform pg_temp.ok(not exists (select 1 from tecnicos where empresa_id = v_emp and telefone_e164 not like '550090000%'), '[T33] telefone fora do DDD 00');
  perform pg_temp.ok(not exists (select 1 from tecnicos where empresa_id = v_emp and cpf is not null), '[T33] técnico da demonstração com CPF');
end $$;
\ir ../demo/apagar.sql
do $$
begin
  perform pg_temp.ok(not exists (select 1 from empresas where cnpj = '99999999000191'), '[T33] empresa ficou');
  perform pg_temp.ok((select row(a.*) = row(c.*) from t33_antes a, t33_contagem c), '[T33] apagar deixou resto: '
                     || (select row_to_json(a)::text || ' depois ' || row_to_json(c)::text from t33_antes a, t33_contagem c));
end $$;
\ir ../demo/apagar.sql

-- T34 AFD do REP-P, versão de conferência (migration 87, backlog 085) ---------------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  r jsonb; r2 jsonb; l text[]; l2 text[]; i int; v_ok boolean; v_n int;
begin
  perform pg_temp.ok(fn_afd_crc16(convert_to('123456789', 'LATIN1')) = '2189', '[T34] CRC-16/KERMIT de referência');
  perform pg_temp.ok(fn_afd_a('Ação ✓', 7) = 'Ação   ', '[T34] campo alfanumérico fora da ISO 8859-1: ' || fn_afd_a('Ação ✓', 7));
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  r := app_ponto_afd(v_emp, current_date - 40, current_date - 1);
  perform pg_temp.ok(right(r->>'conteudo', 2) = E'\r\n', '[T34] última linha sem CR LF');
  l := string_to_array(left(r->>'conteudo', -2), E'\r\n');
  v_n := array_length(l, 1);
  -- desde a 157 o arquivo tem também os tipos 2 e 5 (decisão 139; leiaute deles conferido no T95)
  perform pg_temp.ok((r->>'marcacoes')::int >= 1 and v_n = (r->>'registros')::int + 2, '[T34] linhas: ' || v_n || ' para ' || (r->>'registros'));
  perform pg_temp.ok(length(l[1]) = 302 and left(l[1], 10) = '0000000001'
                     and right(l[1], 4) = fn_afd_crc16(convert_to(left(l[1], 298), 'LATIN1')), '[T34] cabeçalho fora do leiaute (tamanho ' || length(l[1]) || ')');
  for i in 2 .. v_n - 1 loop
    perform pg_temp.ok(substr(l[i], 10, 1) in ('2', '5') or length(l[i]) = 137 and substr(l[i], 10, 1) = '7', '[T34] marcação fora do leiaute: NSR ' || left(l[i], 9) || ', tamanho ' || length(l[i]));
    if i > 2 then
      perform pg_temp.ok(left(l[i], 9) > left(l[i - 1], 9), '[T34] NSR fora de ordem');
    end if;
  end loop;
  -- o hash do 2º registro é o SHA-256 dos campos 1 a 7 dele mais o hash do 1º (quando são consecutivos)
  if v_n > 3 and left(l[3], 9)::bigint = left(l[2], 9)::bigint + 1 and substr(l[2], 10, 1) = '7' and substr(l[3], 10, 1) = '7' then
    perform pg_temp.ok(right(l[3], 64) = encode(sha256(convert_to(left(l[3], 73) || right(l[2], 64), 'LATIN1')), 'hex'), '[T34] hash não encadeado');
  end if;
  perform pg_temp.ok(length(l[v_n]) = 64 and left(l[v_n], 9) = '999999999' and right(l[v_n], 1) = '9'
                     and substr(l[v_n], 55, 9)::int = (r->>'marcacoes')::int, '[T34] trailer fora do leiaute (tamanho ' || length(l[v_n]) || ')');
  perform pg_temp.ok(r->>'nome' ~ '^AFD[0-9]{17}[0-9]{14}REP_P_CONFERENCIA\.txt$' and (r->>'conferencia')::boolean, '[T34] nome: ' || (r->>'nome'));
  -- o encadeamento vem de antes do período: o último registro do período mais curto tem a mesma linha (e o mesmo
  -- hash) no período longo; procura pelo NSR, porque o arquivo vai por NSR e a massa não tem NSR em ordem de data
  r2 := app_ponto_afd(v_emp, current_date - 10, current_date - 1);
  l2 := string_to_array(left(r2->>'conteudo', -2), E'\r\n');
  if array_length(l2, 1) > 2 then
    v_ok := false;
    for i in 2 .. v_n - 1 loop
      if left(l[i], 9) = left(l2[array_length(l2, 1) - 1], 9) then
        v_ok := l[i] = l2[array_length(l2, 1) - 1];
      end if;
    end loop;
    perform pg_temp.ok(v_ok, '[T34] hash depende do início do período');
  end if;
  perform pg_temp.ok(exists (select 1 from ponto_afd_geracoes where empresa_id = v_emp and sha256 = r->>'sha256'), '[T34] geração não registrada');
  -- data futura recusada; o papel leitura não gera (o arquivo tem o CPF de todos)
  v_ok := false;
  begin perform app_ponto_afd(v_emp, current_date, current_date + 1); exception when others then v_ok := sqlerrm like '%Período inválido%'; end;
  perform pg_temp.ok(v_ok, '[T34] período futuro aceito');
  insert into conta_membros (conta_id, email, nome, papel, ativo) values ('00000000-0000-0000-0000-000000000001', 'qa-gestor-afd@teste.local', 'QA gestor', 'gestor', true) on conflict do nothing;
  perform set_config('request.jwt.claims', '{"email":"qa-gestor-afd@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_afd(v_emp, current_date - 1, current_date - 1); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T34] gestor gerou o AFD');
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_afd(v_emp, current_date - 1, current_date - 1); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T34] leitura gerou o AFD');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T35 espelho de ponto mensal com registro e QR (migration 88, decisão 82) -----------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_tec uuid; r jsonb; v jsonb; v_cod text; v_reg bigint; v_ok boolean;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Espelho Mensal', '5579999993535', true, true, pg_temp.cpf('353535301'), v_emp, false, v_mes - 60) returning id into v_tec;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 935000 + k, v_tec, (select cpf from tecnicos where id = v_tec), ((v_mes + 2) + h) at time zone 'America/Bahia',
         tp, 'ura', 'qa', md5(random()::text)
    from (values (1, time '08:00', 'entrada'), (2, time '12:00', 'saida_almoco'), (3, time '13:00', 'volta_almoco'),
                 (4, time '17:00', 'saida')) x(k, h, tp);
  alter table ponto_marcacoes enable trigger user;

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  r := app_ponto_emitir_espelhos(v_mes, v_tec, true);
  perform pg_temp.ok((r->>'emitidos')::int = 1, '[T35] emissão: ' || r::text);
  select codigo, registro into v_cod, v_reg from ponto_espelhos where tecnico_id = v_tec;
  perform pg_temp.ok((select (conteudo->'totais'->>'trabalhado_min')::int from ponto_espelhos where tecnico_id = v_tec) = 480,
                     '[T35] total do mês');
  perform pg_temp.ok((select conteudo->'trabalhador'->>'nome' from ponto_espelhos where tecnico_id = v_tec) = 'QA Espelho Mensal',
                     '[T35] trabalhador no espelho');
  -- reemitir sem mudança não cria versão; mudança no ponto cria a versão 2 e substitui a 1
  r := app_ponto_emitir_espelhos(v_mes, v_tec, true);
  perform pg_temp.ok((r->>'sem_mudanca')::int = 1, '[T35] reemissão igual: ' || r::text);
  -- o dia incluído vem inteiro: marcação incompleta barra o fechamento (decisão 96)
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor)
  values (v_emp, v_tec, 'incluir', ((v_mes + 3) + time '08:00') at time zone 'America/Bahia', 'entrada', 'Esqueceu de marcar', 'qa-admin@teste.local'),
         (v_emp, v_tec, 'incluir', ((v_mes + 3) + time '12:00') at time zone 'America/Bahia', 'saida', 'Esqueceu de marcar', 'qa-admin@teste.local');
  -- desconsiderada não tem momento próprio: precisa aparecer no espelho com a hora da marcação (Art. 84, V)
  insert into ponto_ajustes (empresa_id, tecnico_id, marcacao_id, acao, motivo, autor)
  values (v_emp, v_tec, (select id from ponto_marcacoes where tecnico_id = v_tec and nsr = 935002), 'desconsiderar',
          'Marcou a saída do almoço por engano', 'qa-admin@teste.local'),
         (v_emp, v_tec, (select id from ponto_marcacoes where tecnico_id = v_tec and nsr = 935003), 'desconsiderar',
          'Marcou a volta do almoço por engano', 'qa-admin@teste.local');
  r := app_ponto_emitir_espelhos(v_mes, v_tec, true);
  perform pg_temp.ok((r->>'emitidos')::int = 1 and (select count(*) from ponto_espelhos where tecnico_id = v_tec) = 2
                     and (select registro from ponto_espelhos where tecnico_id = v_tec and versao = 2) = v_reg + 1,
                     '[T35] nova versão com registro seguinte: ' || r::text);
  perform pg_temp.ok((ponto_verificar_espelho(v_cod)->>'substituido')::boolean, '[T35] versão antiga não aparece substituída');
  perform pg_temp.ok((select conteudo->'ajustes' @> '[{"acao":"desconsiderar","hora":"12:00","tipo":"saida_almoco"}]'::jsonb
                        from ponto_espelhos where tecnico_id = v_tec and versao = 2), '[T35] marcação desconsiderada fora do espelho');
  -- versão substituída não é assinada
  v_ok := false;
  begin update ponto_espelhos set assinado_em = now(), assinatura_png = 'x', assinatura_sha256 = 'x' where tecnico_id = v_tec and versao = 1;
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T35] versão substituída assinada');
  -- conteúdo emitido não muda nem é apagado
  v_ok := false;
  begin update ponto_espelhos set conteudo = '{}' where tecnico_id = v_tec and versao = 2; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T35] conteúdo do espelho alterado');
  v_ok := false;
  begin delete from ponto_espelhos where tecnico_id = v_tec; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T35] espelho apagado');
  -- conferência pública: só para anon, sem nome nem CPF; mês aberto não emite
  select codigo into v_cod from ponto_espelhos where tecnico_id = v_tec and versao = 2;
  perform set_config('request.jwt.claims', '', true);
  v := ponto_verificar_espelho(lower(v_cod));
  perform pg_temp.ok((v->>'encontrado')::boolean and (v->>'integro')::boolean and (v->>'registro')::bigint = v_reg + 1,
                     '[T35] conferência: ' || (v - 'sha256')::text);
  perform pg_temp.ok(v::text not like '%QA Espelho Mensal%' and v::text not like '%' || (select cpf from tecnicos where id = v_tec) || '%',
                     '[T35] dado pessoal na conferência pública');
  perform pg_temp.ok(not (ponto_verificar_espelho('AAAAAAAAAAAAAAAA')->>'encontrado')::boolean, '[T35] código inexistente');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_emitir_espelhos(current_date, v_tec); exception when others then v_ok := sqlerrm like '%mês já encerrado%'; end;
  perform pg_temp.ok(v_ok, '[T35] mês em aberto emitido');
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_emitir_espelhos(v_mes, v_tec, true); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T35] leitura emitiu espelho');
  perform pg_temp.ok((select count(*) from app_ponto_espelhos(v_mes) e where e.tecnico_id = v_tec) = 1, '[T35] lista mostra só a versão atual');
  -- assinado não é substituído nem reemitido; a assinatura é gravada uma vez só
  update ponto_espelhos set assinado_em = now(), assinatura_png = 'x', assinatura_sha256 = 'x' where tecnico_id = v_tec and versao = 2;
  v_ok := false;
  begin update ponto_espelhos set substituido_em = now() where tecnico_id = v_tec and versao = 2; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T35] espelho assinado substituído');
  v_ok := false;
  begin update ponto_espelhos set assinatura_png = 'y' where tecnico_id = v_tec and versao = 2; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T35] assinatura regravada');
  -- a conferência é aberta ao anon; a emissão não
  perform pg_temp.ok(has_function_privilege('anon', 'ponto_verificar_espelho(text)', 'execute')
                     and not has_function_privilege('anon', 'app_ponto_emitir_espelhos(date,uuid,boolean)', 'execute')
                     and not has_function_privilege('anon', 'app_ponto_espelhos(date)', 'execute'), '[T35] permissões do anon');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);  -- volta à sessão da conta 1
end $$;

-- T36 assinatura do espelho pelo funcionário e envio pelo WhatsApp (migration 89, decisão 82) -----------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_png text := 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  v_tec uuid; v_tec2 uuid; v_cpf text := pg_temp.cpf('363636301'); v_tok text; c jsonb; r jsonb; v_id uuid; v_sha text;
  v_cod text; v_ok boolean; v_n int;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Assina Espelho', '5579999993636', true, true, v_cpf, v_emp, false, v_mes - 60) returning id into v_tec;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Recebe Espelho', '5579999993637', true, true, pg_temp.cpf('363636302'), v_emp, false, v_mes - 60) returning id into v_tec2;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 936000 + k, x.t, (select cpf from tecnicos where id = x.t), ((v_mes + 5) + h) at time zone 'America/Bahia',
         tp, 'ura', 'qa', md5(random()::text)
    from (values (1, v_tec, time '08:00', 'entrada'), (2, v_tec2, time '08:05', 'entrada'),
                 (3, v_tec, time '12:00', 'saida'), (4, v_tec2, time '12:05', 'saida')) x(k, t, h, tp);
  alter table ponto_marcacoes enable trigger user;

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform app_ponto_emitir_espelhos(v_mes, v_tec, true);
  perform app_ponto_emitir_espelhos(v_mes, v_tec2, true);
  c := app_ponto_gerar_codigo(v_tec);
  v_tok := ponto_entrar(v_cpf, c->>'codigo')->>'token';

  r := ponto_meus_espelhos(v_tok);
  perform pg_temp.ok(jsonb_array_length(r) = 1, '[T36] meus espelhos: ' || r::text);
  v_id := (r->0->>'id')::uuid;
  r := ponto_meu_espelho(v_tok, v_id);
  v_sha := r->>'sha256';
  perform pg_temp.ok(r->'conteudo'->'trabalhador'->>'nome' = 'QA Assina Espelho' and r->>'codigo' is not null, '[T36] espelho do funcionário');
  -- o espelho de outro funcionário não abre
  v_ok := false;
  begin perform ponto_meu_espelho(v_tok, (select id from ponto_espelhos where tecnico_id = v_tec2)); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T36] abriu espelho de outro funcionário');
  v_ok := false;
  begin perform ponto_assinar_espelho(v_tok, (select id from ponto_espelhos where tecnico_id = v_tec2),
                                      (select sha256 from ponto_espelhos where tecnico_id = v_tec2), v_png, true);
  exception when others then v_ok := sqlerrm like '%não encontrado%'; end;
  perform pg_temp.ok(v_ok, '[T36] assinou espelho de outro funcionário');
  -- data URL de PNG com bytes que não são PNG: recusado
  v_ok := false;
  begin perform ponto_assinar_espelho(v_tok, v_id, v_sha, 'data:image/png;base64,QUJDREVGR0g=', true); exception when others then v_ok := sqlerrm like '%inválida%'; end;
  perform pg_temp.ok(v_ok, '[T36] PNG falso aceito');
  -- sem ciência, desenho inválido ou versão diferente da vista: recusado
  v_ok := false;
  begin perform ponto_assinar_espelho(v_tok, v_id, v_sha, v_png, false); exception when others then v_ok := sqlerrm like '%Confirme%'; end;
  perform pg_temp.ok(v_ok, '[T36] assinou sem ciência');
  v_ok := false;
  begin perform ponto_assinar_espelho(v_tok, v_id, v_sha, 'javascript:alert(1)', true); exception when others then v_ok := sqlerrm like '%inválida%'; end;
  perform pg_temp.ok(v_ok, '[T36] assinatura que não é PNG aceita');
  v_ok := false;
  begin perform ponto_assinar_espelho(v_tok, v_id, repeat('0', 64), v_png, true); exception when others then v_ok := sqlerrm like '%mudou%'; end;
  perform pg_temp.ok(v_ok, '[T36] assinou versão diferente da vista');
  -- assina; a segunda vez é recusada; a conferência pública confirma a assinatura amarrada à versão
  r := ponto_assinar_espelho(v_tok, v_id, v_sha, v_png, true);
  perform pg_temp.ok(r->>'assinado_em' is not null, '[T36] assinatura');
  v_ok := false;
  begin perform ponto_assinar_espelho(v_tok, v_id, v_sha, v_png, true); exception when others then v_ok := sqlerrm like '%já foi assinado%'; end;
  perform pg_temp.ok(v_ok, '[T36] assinou duas vezes');
  select codigo into v_cod from ponto_espelhos where id = v_id;
  r := ponto_verificar_espelho(v_cod);
  perform pg_temp.ok((r->>'assinatura_integra')::boolean and r->>'assinado_em' is not null, '[T36] conferência da assinatura: ' || (r - 'sha256')::text);
  perform pg_temp.ok(r::text not like '%iVBOR%', '[T36] imagem da assinatura na conferência pública');
  -- assinado não é reemitido; o envio só considera os pendentes
  r := app_ponto_emitir_espelhos(v_mes, v_tec, true);
  perform pg_temp.ok((r->>'ja_assinados')::int = 1, '[T36] assinado reemitido: ' || r::text);
  -- desligado não recebe o link; sem WhatsApp liberado não fica marcado como enviado
  update tecnicos set ativo = false, desligado_em = current_date where id = v_tec2;
  r := app_ponto_enviar_espelhos(v_mes, (select id from ponto_espelhos where tecnico_id = v_tec2));
  perform pg_temp.ok((r->>'desligados')::int = 1 and (r->>'enviados')::int = 0, '[T36] envio a desligado: ' || r::text);
  update tecnicos set ativo = true, desligado_em = null, opt_in = false where id = v_tec2;
  r := app_ponto_enviar_espelhos(v_mes, (select id from ponto_espelhos where tecnico_id = v_tec2));
  perform pg_temp.ok((r->>'sem_whatsapp')::int = 1 and (select enviado_em from ponto_espelhos where tecnico_id = v_tec2) is null,
                     '[T36] envio sem opt-in: ' || r::text);
  select count(*) into v_n from ponto_espelhos where competencia = v_mes and substituido_em is null and assinado_em is null and enviado_em is null;
  r := app_ponto_enviar_espelhos(v_mes);
  perform pg_temp.ok((r->>'enviados')::int + (r->>'sem_whatsapp')::int + (r->>'falhas')::int + (r->>'desligados')::int = v_n,
                     '[T36] envio: ' || r::text || ' de ' || v_n);
  perform pg_temp.ok((select enviado_em from ponto_espelhos where id = v_id) is null, '[T36] envio de espelho já assinado');
  -- as funções do app gravam o uso da sessão: não podem ser stable (PostgREST roda stable só leitura)
  perform pg_temp.ok(not exists (select 1 from pg_proc where proname like 'ponto\_%' and provolatile <> 'v'
                                   and pg_get_functiondef(oid) ilike '%fn_ponto_sessao(p_token)%'), '[T36] função de sessão marcada stable');
  -- a folha assinada só abre para quem tem o cofre de RH (migration 92, decisão 86); o leitura nunca
  v_ok := false;
  begin perform app_ponto_espelho_ver(v_id); exception when others then v_ok := sqlerrm like '%cofre%'; end;
  perform pg_temp.ok(v_ok, '[T39] admin sem o cofre de RH abriu a folha assinada');
  perform app_definir_rh_folhas('qa-admin@teste.local', true);
  perform pg_temp.ok((select count(*) from painel_rh_folhas_log where email = 'qa-admin@teste.local' and valor) = 1, '[T39] histórico da permissão');
  v_ok := false;
  begin perform app_definir_rh_folhas('qa-leitura@teste.local', true); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T39] permissão do cofre dada a usuário leitura');
  perform pg_temp.ok(app_ponto_espelho_ver(v_id)->>'assinatura_png' = v_png, '[T36] RH vê a assinatura');
  perform pg_temp.ok((select count(*) from app_ponto_cofre_folhas(v_mes, v_tec)) = 1, '[T39] cofre lista a folha assinada');
  r := app_ponto_espelho_prova(v_id);
  perform pg_temp.ok(r->>'sha256_conteudo' = r->>'sha256_conteudo_recalculado' and (r->'assinatura'->>'hmac_confere')::boolean,
                     '[T39] prova da folha: ' || (r - 'conteudo_texto' - 'assinatura')::text);
  perform pg_temp.ok((select count(*) from ponto_espelho_acessos where espelho_id = v_id and email = 'qa-admin@teste.local') = 2,
                     '[T39] aberturas registradas');
  perform pg_temp.ok(not has_function_privilege('anon', 'app_ponto_espelho_prova(uuid)', 'execute'), '[T39] anon baixa a prova');
  v_ok := false;
  begin update ponto_espelho_acessos set email = 'x' where espelho_id = v_id; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T39] registro de abertura alterado');
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_espelho_prova(v_id); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T39] leitura baixou a prova');
  v_ok := false;
  begin perform app_definir_rh_folhas('qa-leitura@teste.local', true); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T39] leitura deu a permissão do cofre');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform app_definir_rh_folhas('qa-admin@teste.local', false);
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_espelho_ver(v_id); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T36] leitura viu o espelho');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T37 resumo de pagamento do espelho (migration 90, decisão 83) ------------------------------------------------
-- Setembro de 2026: ter 01 com 2 h extras, qua 02 das 17h às 23h (1 h noturna), qui 03 com atestado, sex 04 com
-- 2 h abonadas pela empresa, dom 06 trabalhado, seg 07 feriado, ter 08 sem registro.
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_tec uuid; v_tec2 uuid; v_j uuid; c jsonb; d jsonb; n int := 937000;
begin
  insert into feriados (data, nome, abrangencia) values ('2026-09-07', 'Independência do Brasil', 'nacional') on conflict do nothing;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Resumo Espelho', '5579999993737', true, true, pg_temp.cpf('373737301'), v_emp, false, '2026-08-01') returning id into v_tec;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Resumo Vazio', '5579999993738', true, true, pg_temp.cpf('373737302'), v_emp, false, '2026-08-01') returning id into v_tec2;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, n + row_number() over (), v_tec, (select cpf from tecnicos where id = v_tec),
         (x.dia + x.h) at time zone 'America/Bahia', x.tipo, 'ura', 'qa', md5(random()::text)
    from (values (date '2026-09-01', time '08:00', 'entrada'), ('2026-09-01', '12:00', 'saida_almoco'),
                 ('2026-09-01', '13:00', 'volta_almoco'), ('2026-09-01', '19:00', 'saida'),
                 ('2026-09-02', '17:00', 'entrada'), ('2026-09-02', '23:00', 'saida'),
                 ('2026-09-04', '10:00', 'entrada'), ('2026-09-04', '12:00', 'saida_almoco'),
                 ('2026-09-04', '13:00', 'volta_almoco'), ('2026-09-04', '17:00', 'saida'),
                 ('2026-09-06', '08:00', 'entrada'), ('2026-09-06', '12:00', 'saida')) x(dia, h, tipo);
  alter table ponto_marcacoes enable trigger user;
  insert into ponto_justificativas (empresa_id, tecnico_id, motivo, data, canal, status)
  values (v_emp, v_tec, 'atestado', '2026-09-03', 'app', 'aprovada') returning id into v_j;
  insert into ponto_abonos (empresa_id, tecnico_id, data, justificativa_id, motivo, autor)
  values (v_emp, v_tec, '2026-09-03', v_j, 'Atestado médico apresentado', 'qa');
  insert into ponto_abonos (empresa_id, tecnico_id, data, inicio, fim, motivo, autor)
  values (v_emp, v_tec, '2026-09-04', '08:00', '10:00', 'Liberado pela empresa de manhã', 'qa');

  c := fn_ponto_espelho_conteudo(v_tec, '2026-09-01');
  perform pg_temp.ok((c->'resumo'->'a_pagar'->>'he50_min')::int = 120, '[T37] HE 50%: ' || (c->'resumo'->'a_pagar')::text);
  perform pg_temp.ok((c->'resumo'->'a_pagar'->>'he100_min')::int = 240, '[T37] HE 100% do domingo');
  perform pg_temp.ok((c->'resumo'->'a_pagar'->>'noturno_reduzidas_min')::int = 69
                     and (c->'resumo'->'informativo'->>'noturno_relogio_min')::int = 60, '[T37] hora noturna reduzida');
  perform pg_temp.ok((c->'resumo'->'a_pagar'->>'intervalo_nao_concedido_min')::int = 15, '[T37] intervalo não concedido');
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = '2026-09-02';
  perform pg_temp.ok((d->>'debito_min')::int = 111, '[T37] débito com a hora noturna reduzida: ' || d::text);
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = '2026-09-03';
  perform pg_temp.ok((d->>'debito_min')::int = 0 and d->>'abono' is not null, '[T37] atestado descontado');
  perform pg_temp.ok(c::text not ilike '%atestado%', '[T37] motivo de saúde no espelho');
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = '2026-09-04';
  perform pg_temp.ok((d->>'debito_min')::int = 0 and (c->'resumo'->'informativo'->>'abonado_empresa_min')::int = 120,
                     '[T37] abono da empresa');
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = '2026-09-07';
  perform pg_temp.ok(d->>'feriado' is not null and (d->>'debito_min')::int = 0, '[T37] feriado');
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = '2026-09-08';
  perform pg_temp.ok((d->>'debito_min')::int = (c->'jornada'->>'dia_util_min')::int, '[T37] dia útil sem registro');
  perform pg_temp.ok((c->'resumo'->'informativo'->>'dias_abonados_justificados')::int = 1 and jsonb_array_length(c->'avisos') = 8,
                     '[T37] informativo e avisos');
  -- funcionário sem nenhum registro no mês: espelho vazio (o emissor pula)
  c := fn_ponto_espelho_conteudo(v_tec2, '2026-09-01');
  perform pg_temp.ok(jsonb_array_length(c->'dias') = 0, '[T37] mês sem registro gerou dias: ' || (c->'dias')::text);
  -- quem nunca marcou ponto, mas tem abono no mês: aparece, sem débito (o ponto ainda não foi implantado para ele)
  insert into ponto_abonos (empresa_id, tecnico_id, data, inicio, fim, motivo, autor)
  values (v_emp, v_tec2, '2026-09-10', '08:00', '09:00', 'Liberado pela empresa de manhã', 'qa');
  c := fn_ponto_espelho_conteudo(v_tec2, '2026-09-01');
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(c->'dias') x where x->>'data' = '2026-09-10')
                     and (c->'resumo'->'a_descontar'->>'debito_min')::int = 0,
                     '[T37] débito antes da primeira marcação: ' || (c->'resumo'->'a_descontar')::text);
end $$;

-- T38 HMAC da assinatura e folga compensatória (migration 91, decisão 84) -------------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_dom date; v_folga date; v_tec uuid; v_tec2 uuid; v_ok boolean; r jsonb; c jsonb; d jsonb;
  v_ts timestamptz := now();
begin
  -- HMAC: depende da chave; não é o SHA-256 simples dos mesmos dados; a impressão da chave tem 8 hexadecimais
  perform pg_temp.ok(exists (select 1 from vault.secrets where name = 'ESPELHO_ASSINATURA'), '[T38] chave do HMAC no Vault');
  perform pg_temp.ok(fn_ponto_assinatura_hash('abc', 'png', v_ts, '{"ip":"1.2.3.4"}')
                     <> encode(sha256(convert_to('abc|png|' || to_char(v_ts at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
                                                 || '|1.2.3.4|', 'UTF8')), 'hex')
                     and length(fn_ponto_assinatura_hash('abc', 'png', v_ts, '{}')) = 64
                     and fn_ponto_assinatura_chave() ~ '^[0-9a-f]{8}$', '[T38] hash da assinatura sem chave');

  -- domingo recente com um dia útil de folga já passado, na mesma semana e nos últimos 7 dias
  select s, f into v_dom, v_folga
    from (select (current_date - extract(isodow from current_date)::int - k)::date as s from (values (0), (7)) x(k)) dom
    cross join lateral (select min(g)::date as f from generate_series(dom.s + 1, dom.s + 5, interval '1 day') g
                         where g::date between current_date - 7 and current_date - 1
                           and not exists (select 1 from feriados fe where fe.data = g::date and fe.abrangencia <> 'facultativo')) fo
   where fo.f is not null order by s desc limit 1;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Folga Compensatória', '5579999993838', true, false, pg_temp.cpf('383838301'), v_emp, false, v_dom - 60) returning id into v_tec;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Folga Trabalhada', '5579999993839', true, false, pg_temp.cpf('383838302'), v_emp, false, v_dom - 60) returning id into v_tec2;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 938000 + k, x.t, (select cpf from tecnicos where id = x.t), (x.dia + x.h) at time zone 'America/Bahia',
         x.tipo, 'ura', 'qa', md5(random()::text)
    from (values (1, v_tec, v_dom, time '08:00', 'entrada'), (2, v_tec, v_dom, time '12:00', 'saida'),
                 (3, v_tec2, v_dom, time '08:00', 'entrada'), (4, v_tec2, v_dom, time '12:00', 'saida'),
                 (5, v_tec2, v_folga, time '08:00', 'entrada'), (6, v_tec2, v_folga, time '17:00', 'saida')) x(k, t, dia, h, tipo);
  alter table ponto_marcacoes enable trigger user;

  -- recusas: dia útil como trabalhado, fora da semana, sábado, domingo sem trabalho, dia de folga trabalhado
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec, v_folga, v_folga); exception when others then v_ok := sqlerrm ~ 'domingo ou feriado|Não há trabalho'; end;
  perform pg_temp.ok(v_ok, '[T38] folga de dia útil trabalhado');
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec, v_dom + 10, v_dom); exception when others then v_ok := sqlerrm ~ 'mesma semana|7 dias|domingo ou feriado'; end;
  perform pg_temp.ok(v_ok, '[T38] folga fora da semana');
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec, v_dom + 6, v_dom); exception when others then v_ok := sqlerrm ~ 'Sábado|domingo ou feriado'; end;
  perform pg_temp.ok(v_ok, '[T38] folga em sábado sem expediente');
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec, v_folga, v_dom - 7); exception when others then v_ok := sqlerrm like '%Não há trabalho%'; end;
  perform pg_temp.ok(v_ok, '[T38] folga de domingo não trabalhado');
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec2, v_folga, v_dom); exception when others then v_ok := sqlerrm like '%não foi folga%'; end;
  perform pg_temp.ok(v_ok, '[T38] folga em dia trabalhado');
  -- só admin e gestor; anon nem executa
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec, v_folga, v_dom); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T38] leitura lançou folga');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok(not has_function_privilege('anon', 'app_ponto_folga_compensatoria(uuid,date,date)', 'execute'), '[T38] anon executa a folga');

  r := app_ponto_folga_compensatoria(v_tec, v_folga, v_dom);
  perform pg_temp.ok(r->>'id' is not null, '[T38] folga lançada');
  v_ok := false;
  begin perform app_ponto_folga_compensatoria(v_tec, v_folga, v_dom); exception when others then v_ok := sqlerrm like '%já tem folga%'; end;
  perform pg_temp.ok(v_ok, '[T38] duas folgas para o mesmo domingo');

  -- o domingo compensado não sai a 100%; a folga não gera débito nem conta como liberalidade
  c := fn_ponto_espelho_conteudo(v_tec, date_trunc('month', v_dom)::date);
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_dom, 'YYYY-MM-DD');
  perform pg_temp.ok((d->>'he100_min')::int = 0 and (d->>'he50_min')::int = 0 and d->>'compensado_em' is not null,
                     '[T38] domingo compensado: ' || coalesce(d::text, 'sem linha'));
  c := fn_ponto_espelho_conteudo(v_tec, date_trunc('month', v_folga)::date);
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_folga, 'YYYY-MM-DD');
  perform pg_temp.ok((d->>'debito_min')::int = 0 and d->>'folga_de' is not null
                     and (c->'resumo'->'informativo'->>'abonado_empresa_min')::int = 0
                     and (c->'resumo'->'informativo'->>'folgas_compensatorias')::int = 1, '[T38] dia de folga: ' || coalesce(d::text, 'sem linha'));
  -- se o funcionário trabalhou no dia da folga, o domingo volta a sair a 100%
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  values (v_emp, 938010, v_tec, (select cpf from tecnicos where id = v_tec), (v_folga + time '09:00') at time zone 'America/Bahia', 'entrada', 'ura', 'qa', md5(random()::text)),
         (v_emp, 938011, v_tec, (select cpf from tecnicos where id = v_tec), (v_folga + time '13:00') at time zone 'America/Bahia', 'saida', 'ura', 'qa', md5(random()::text));
  alter table ponto_marcacoes enable trigger user;
  c := fn_ponto_espelho_conteudo(v_tec, date_trunc('month', v_dom)::date);
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_dom, 'YYYY-MM-DD');
  perform pg_temp.ok((d->>'he100_min')::int = 240 and d->>'compensado_em' is null, '[T38] folga trabalhada manteve compensação: ' || d::text);
end $$;

-- T40 escala / carga horária e times (migration 94, decisão 88) ------------------------------------------------
do $$
declare
  v_emp  uuid := (select v::uuid from qa where k = 'emp');
  v_inativo uuid := (select v::uuid from qa where k = 'tec3');  -- desativado no T31
  v_seg  date := current_date + (8 - extract(isodow from current_date)::int);  -- próxima segunda
  v_t1 uuid; v_t2 uuid; v_t3 uuid; v_outra uuid; v_c1 uuid; v_c2 uuid; v_c3 uuid; v_tm uuid; v_ok boolean; r jsonb;
begin
  -- funcionários ativos só deste teste (os da carga inicial foram desativados por testes anteriores)
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Escala Um', '5579999994041', true, true, pg_temp.cpf('404040401'), v_emp, true) returning id into v_t1;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Escala Dois', '5579999994042', true, true, pg_temp.cpf('404040402'), v_emp, true) returning id into v_t2;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Escala Três', '5579999994043', true, true, pg_temp.cpf('404040403'), v_emp, true) returning id into v_t3;
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  -- sem escala: jornada padrão (8 h de segunda a sexta, sábado meio período, domingo 0)
  perform pg_temp.ok(fn_carga_minutos_dia(v_t1, v_seg) = coalesce(nullif(fn_config('jornada_min'), '')::int, 480)
                     and fn_carga_minutos_dia(v_t1, v_seg + 6) = 0, '[T40] jornada padrão sem escala');
  -- bloqueios da CLT
  r := fn_carga_validar('{"tipo":"semanal","minutos":[480,480,480,480,480,480,480],"intervalo_min":60}');
  perform pg_temp.ok(r->'bloqueios' @> '[{"codigo":"sem_dsr"}]' and r->'bloqueios' @> '[{"codigo":"semana_acima_44h"}]', '[T40] 7 dias sem folga: ' || r::text);
  r := fn_carga_validar('{"tipo":"revezamento","minutos":[540,360,360,360,360,0,0],"intervalo_min":60}');
  perform pg_temp.ok(r->'bloqueios' @> '[{"codigo":"turno_acima_8h"}]', '[T40] turno acima de 8 h');
  r := fn_carga_validar('{"tipo":"semanal","minutos":[300,300,300,300,300,0,0],"intervalo_min":0}');
  perform pg_temp.ok(r->'bloqueios' @> '[{"codigo":"intervalo_menor_15"}]', '[T40] 5 h sem intervalo');
  r := fn_carga_validar('{"tipo":"semanal","minutos":[480,480,480,480,480,240,0],"intervalo_min":60}');
  perform pg_temp.ok(jsonb_array_length(r->'bloqueios') = 0 and jsonb_array_length(r->'riscos') = 0, '[T40] 44 h 6x1 sem risco: ' || r::text);
  v_ok := false;
  begin perform app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA ilegal', 'tipo', 'semanal',
                   'minutos', jsonb_build_array(660,660,660,660,0,0,0), 'intervalo_min', 60), '{"aceito":true}');
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] escala ilegal salva mesmo com aceite');
  -- risco: só com aceite, que fica imutável e com hash
  v_ok := false;
  begin perform app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 5x2', 'tipo', 'semanal',
                   'minutos', jsonb_build_array(528,528,528,528,528,0,0), 'intervalo_min', 60));
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] escala com risco salva sem aceite');
  v_ok := false;
  begin perform app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 5x2', 'tipo', 'semanal',
                   'minutos', jsonb_build_array(528,528,528,528,528,0,0), 'intervalo_min', 45), '{"aceito":true,"riscos":["dia_acima_8h"]}');
  exception when others then v_ok := sqlerrm like '%riscos da escala mudaram%'; end;
  perform pg_temp.ok(v_ok, '[T40] aceite de riscos diferentes dos mostrados');
  r := app_carga_validar(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 5x2', 'tipo', 'semanal',
         'minutos', jsonb_build_array(528,528,528,528,528,0,0), 'intervalo_min', 60), 'ACT QA');
  perform pg_temp.ok(r->>'termo' like 'Termo interno de aceite de risco%QA Regressão Ltda, CNPJ 11444777000161, empregadora, por meio de%representante da empregadora%ACT QA%não é mostrado a ele nem assinado por ele%',
                     '[T40] termo da empregadora montado pelo banco: ' || coalesce(r->>'termo', 'nulo'));
  perform pg_temp.ok(not exists (select 1 from pg_proc where proname like 'ponto\_%'
                                    and (pg_get_functiondef(oid) ilike '%carga_aceites%' or pg_get_functiondef(oid) ilike '%fn_carga_termo%')),
                     '[T40] termo exposto ao funcionário (API do ponto)');
  v_c1 := app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 5x2', 'tipo', 'semanal',
            'minutos', jsonb_build_array(528,528,528,528,528,0,0), 'intervalo_min', 60), '{"aceito":true,"instrumento":"ACT QA","riscos":["dia_acima_8h"]}');
  perform pg_temp.ok((select sha256 = encode(sha256(convert_to(texto, 'UTF8')), 'hex') and texto like '%ACT QA%' and email = 'qa-admin@teste.local'
                        from carga_aceites where carga_id = v_c1), '[T40] aceite com texto e hash');
  v_ok := false;
  begin update carga_aceites set texto = 'x' where carga_id = v_c1; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] aceite alterado');
  v_ok := false;
  begin update cargas_horarias set intervalo_min = 30 where id = v_c1; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] escala salva alterada');
  v_c2 := app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 12x36', 'tipo', '12x36', 'plantao_min', 720, 'intervalo_min', 60, 'entrada', '07:00'), '{"aceito":true,"riscos":["12x36"]}');
  v_c3 := app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 40h', 'tipo', 'semanal',
            'minutos', jsonb_build_array(480,480,480,480,480,0,0), 'intervalo_min', 60));
  perform pg_temp.ok(not exists (select 1 from carga_aceites where carga_id = v_c3), '[T40] escala sem risco não pede aceite');
  -- a escala só se aplica à própria empregadora
  v_outra := (select id from empresas where cnpj = '11222333000181');  -- criada no T25
  perform pg_temp.ok(v_outra is not null, '[T40] outra empregadora');
  v_ok := false;
  begin perform app_atribuir_carga(v_c1, 'empresa', v_outra, current_date); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] escala aplicada a outra empregadora');
  v_ok := false;
  begin perform app_atribuir_carga(v_c1, 'empresa', v_emp, current_date - 1); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] atribuição com início no passado');
  -- equipe vira time; o time pertence à empresa
  update tecnicos set equipe = ' QA Time ' where id = v_t2;
  select time_id into v_tm from tecnicos where id = v_t2;
  perform pg_temp.ok(v_tm is not null and (select nome from times where id = v_tm) = 'QA Time', '[T40] equipe virou time');
  perform app_time_definir_membros(v_tm, array[v_t2, v_t3]);
  perform pg_temp.ok((select count(*) from tecnicos where time_id = v_tm) = 2, '[T40] membros do time');
  insert into times (empresa_id, nome, ativo) values (v_emp, 'QA Inativo', false);
  v_ok := false;
  begin update tecnicos set equipe = 'qa inativo' where id = v_t1; exception when others then v_ok := sqlerrm like '%inativo%'; end;
  perform pg_temp.ok(v_ok, '[T40] funcionário posto em time inativo');
  -- prioridade: funcionário > time > empresa
  perform app_atribuir_carga(v_c3, 'empresa', v_emp, v_seg);
  perform app_atribuir_carga(v_c1, 'time', v_tm, v_seg);
  perform app_atribuir_carga(v_c2, 'tecnico', v_t3, v_seg);  -- a 12x36 é de cada funcionário (migration 97)
  perform pg_temp.ok(fn_carga_minutos_dia(v_t1, v_seg) = 480 and fn_carga_minutos_dia(v_t1, v_seg + 5) = 0, '[T40] empresa: 40 h');
  perform pg_temp.ok(fn_carga_minutos_dia(v_t2, v_seg) = 528, '[T40] time: 5x2');
  perform pg_temp.ok(fn_carga_minutos_dia(v_t3, v_seg) = 720 and fn_carga_minutos_dia(v_t3, v_seg + 1) = 0
                     and fn_carga_minutos_dia(v_t3, v_seg + 2) = 720, '[T40] funcionário: 12x36');
  v_ok := false;
  begin perform app_atribuir_carga(v_c1, 'tecnico', v_inativo, v_seg); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok or (select not ativo from tecnicos where id = v_inativo) is not true, '[T40] escala atribuída a funcionário inativo');
  v_ok := false;
  begin update carga_atribuicoes set inicio = inicio - 30 where tecnico_id = v_t3; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] início da atribuição alterado');
  perform pg_temp.ok((select alvo from carga_atribuicoes where id = fn_carga_atribuicao(v_t3, v_seg)) = 'tecnico'
                     and (select alvo from carga_atribuicoes where id = fn_carga_atribuicao(v_t2, v_seg)) = 'time', '[T40] origem da escala');
  -- nova atribuição encerra a anterior na véspera; a vigência padrão é de um ano
  perform app_atribuir_carga(v_c1, 'empresa', v_emp, v_seg + 7);
  perform pg_temp.ok((select fim from carga_atribuicoes where empresa_id = v_emp and alvo = 'empresa' and carga_id = v_c3) = v_seg + 6
                     and (select fim from carga_atribuicoes where empresa_id = v_emp and alvo = 'empresa' and carga_id = v_c1)
                         = (v_seg + 7 + interval '1 year' - interval '1 day')::date, '[T40] vigência');
  v_ok := false;
  begin perform app_carga_ativar(v_c1, false); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] escala atribuída inativada');
  perform pg_temp.ok(not has_function_privilege('anon', 'app_salvar_carga(jsonb,jsonb)', 'execute'), '[T40] anon salva escala');
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok((select count(*) from app_cargas(v_emp)) = 3
                     and not exists (select 1 from app_cargas(v_emp) where aceite_texto is not null or aceite_nome is not null or criado_por is not null)
                     and exists (select 1 from app_cargas(v_emp) where aceite_em is not null), '[T40] leitura vê as escalas, sem autor nem termo');
  v_ok := false;
  begin perform app_atribuir_carga(v_c3, 'tecnico', v_t1, v_seg); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T40] leitura atribuiu escala');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T41 limite de 2 h extras no dia pela escala e Alerta Crítico (migration 96, decisão 90) ---------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_sab date := current_date + (13 - extract(isodow from current_date)::int) % 7 + 7;  -- sábado da semana que vem
  v_seg date := current_date + (8 - extract(isodow from current_date)::int);        -- próxima segunda
  v_t uuid; v_t2 uuid; l record; x record; r jsonb; v_ok boolean; v_id uuid; a jsonb; v_d date; v_exc int;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  -- fora do perfil de teste e com admissão antiga, para entrar no Alerta Crítico do mês
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Limite Um', '5579999994141', true, false, pg_temp.cpf('414141401'), v_emp, false, current_date - 90) returning id into v_t;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA Limite Dois', '5579999994142', true, true, pg_temp.cpf('414141402'), v_emp, true) returning id into v_t2;
  -- sábado: a jornada do dia vem da escala da empresa (o T40 deixou uma 5x2: sábado de folga) ou da padrão (4 h);
  -- em qualquer caso, uma Programação de 8 h passa do limite (jornada do dia + 2 h)
  select * into l from app_programacao_limite(array[v_t], v_sab, '08:00', null, 'servico_inadiavel', 'Parada de linha do cliente, reparo só no sábado, sem outro técnico.');
  v_exc := l.excedente_min;
  perform pg_temp.ok(l.contratual_min = fn_carga_minutos_dia(v_t, v_sab) and l.contratual_min <= 240 and l.previsto_min = 480
                     and v_exc = 480 - (l.contratual_min + 120) and v_exc > 0
                     and l.termo like 'Termo interno de aceite de risco: Programação%representante da empregadora%não é mostrado a ele nem assinado por ele%',
                     '[T41] limite do sábado: ' || row_to_json(l)::text);
  -- segunda: 8 h cabem na jornada; não pede aceite
  select * into l from app_programacao_limite(array[v_t], v_seg, '08:00');
  perform pg_temp.ok(l.excedente_min = 0 and l.termo is null, '[T41] dia útil sem excesso');
  v_ok := false;
  begin perform app_criar_escalas(array[v_t], v_loc, v_sab, '08:00', 'QA limite', 480, 'normal', false, null, true);
  exception when others then v_ok := sqlerrm like '%passa do limite de 2 horas extras%'; end;
  perform pg_temp.ok(v_ok, '[T41] Programação acima do limite sem aceite');
  a := jsonb_build_object('aceito', true, 'motivo', 'servico_inadiavel', 'justificativa', 'curta demais', 'vistos', jsonb_build_object(v_t::text, v_exc));
  v_ok := false;
  begin perform app_criar_escalas(array[v_t], v_loc, v_sab, '08:00', 'QA limite', 480, 'normal', false, null, true, a);
  exception when others then v_ok := sqlerrm like '%pelo menos 40%'; end;
  perform pg_temp.ok(v_ok, '[T41] justificativa curta');
  a := jsonb_build_object('aceito', true, 'motivo', 'servico_inadiavel',
         'justificativa', 'Parada de linha do cliente, o reparo só pode ser feito no sábado e não há outro técnico.',
         'vistos', jsonb_build_object(v_t::text, v_exc - 1));
  v_ok := false;
  begin perform app_criar_escalas(array[v_t], v_loc, v_sab, '08:00', 'QA limite', 480, 'normal', false, null, true, a);
  exception when others then v_ok := sqlerrm like '%mudou desde a tela%'; end;
  perform pg_temp.ok(v_ok, '[T41] excesso diferente do mostrado');
  a := jsonb_set(a, '{vistos}', jsonb_build_object(v_t::text, v_exc));
  select * into x from app_criar_escalas(array[v_t], v_loc, v_sab, '08:00', 'QA limite', 480, 'normal', false, null, false, a);
  perform pg_temp.ok(x.resultado = 'criada', '[T41] criada com aceite: ' || x.resultado);
  perform pg_temp.ok((select count(*) = 1 and bool_and(sha256 = encode(sha256(convert_to(texto, 'UTF8')), 'hex'))
                             and bool_and(email = 'qa-admin@teste.local' and excedente_min = v_exc and motivo = 'servico_inadiavel')
                        from programacao_aceites where escala_id = x.escala_id), '[T41] aceite gravado com hash');
  v_ok := false;
  begin update programacao_aceites set justificativa = 'trocada' where escala_id = x.escala_id; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T41] aceite alterado');
  -- Programação de teste acima do limite: pede o aceite, mas não gera termo e continua removível
  select * into x from app_criar_escalas(array[v_t2], v_loc, v_sab, '08:00', 'QA limite teste', 480, 'normal', false, null, true,
                                         jsonb_set(a, '{vistos}', jsonb_build_object(v_t2::text, (fn_programacao_limite(v_t2, v_sab, '08:00')->>'excedente_min')::int)));
  perform pg_temp.ok(x.resultado = 'criada' and not exists (select 1 from programacao_aceites where escala_id = x.escala_id), '[T41] teste sem termo');
  perform app_remover_escala(x.escala_id);
  perform pg_temp.ok(not exists (select 1 from escalas where id = x.escala_id and status not in ('cancelada')), '[T41] Programação de teste removida');
  -- segunda: duas Programações (08:00 e 14:00) passam do limite; mudar a data para sábado também pede aceite
  select * into x from app_criar_escalas(array[v_t2], v_loc, v_seg, '08:00', 'QA limite seg', 480, 'normal', false, null, true);
  v_id := x.escala_id;
  select * into l from app_programacao_limite(array[v_t2], v_seg, '14:00');
  perform pg_temp.ok(l.excedente_min > 0, '[T41] duas programações no mesmo dia');
  v_ok := false;
  begin perform app_editar_escala(jsonb_build_object('id', v_id, 'data_servico', v_sab));
  exception when others then v_ok := sqlerrm like '%passa do limite%'; end;
  perform pg_temp.ok(v_ok, '[T41] edição para sábado sem aceite');
  -- substituir técnico de uma recusada: o novo técnico passaria do limite no sábado
  update escalas set status = 'recusada' where tecnico_id = v_t and data_servico = v_sab;
  v_ok := false;
  begin perform app_substituir_tecnico((select id from escalas where tecnico_id = v_t and data_servico = v_sab limit 1), v_t2);
  exception when others then v_ok := sqlerrm like '%passaria do limite%'; end;
  perform pg_temp.ok(v_ok, '[T41] substituição acima do limite');
  -- ponto: sábado com 7 h trabalhadas passa do limite (4 h + 2 h) pela escala; he_min segue na jornada padrão
  v_d := current_date - ((extract(isodow from current_date)::int + 1) % 7) - 7;  -- sábado retrasado
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, latitude, longitude, hash_anterior, hash)
  select v_emp, 941000 + i, v_t, (select cpf from tecnicos where id = v_t), m, tp, 'app', -12.9, -38.4, 'qa', md5(random()::text)
    from (values (1, (v_d + time '07:00') at time zone 'America/Bahia', 'entrada'),
                 (2, (v_d + time '11:00') at time zone 'America/Bahia', 'saida_almoco'),
                 (3, (v_d + time '12:00') at time zone 'America/Bahia', 'volta_almoco'),
                 (4, (v_d + time '15:00') at time zone 'America/Bahia', 'saida')) v(i, m, tp);
  alter table ponto_marcacoes enable trigger user;
  r := fn_ponto_jornada_dia(v_t, v_d);
  perform pg_temp.ok(extract(isodow from v_d) = 6 and (r->>'contratual_min')::int = 240 and (r->>'he_escala_min')::int = 180
                     and r->'alertas' ? 'he_acima_limite', '[T41] ponto do sábado acima do limite: ' || r::text);
  r := app_carga_excedida(v_d);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(r->'funcionarios') f where f->>'tecnico_id' = v_t::text and (f->>'dias_acima')::int = 1),
                     '[T41] Alerta Crítico do mês: ' || left(r::text, 300));
  -- papel leitura: vê o alerta sem os aceites; não vê os termos nem consulta o limite
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  r := app_carga_excedida(v_d);
  perform pg_temp.ok(r->>'aceites_mes' is null, '[T41] leitura viu os aceites');
  v_ok := false;
  begin perform app_programacao_aceites(v_sab, v_sab); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T41] leitura abriu os termos');
  perform pg_temp.ok(not has_function_privilege('anon', 'app_programacao_limite(uuid[],date,time,uuid,text,text)', 'execute'), '[T41] anon consulta o limite');
  v_ok := false;
  begin perform app_programacao_limite(array[v_t], v_sab, '08:00'); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T41] leitura consultou o limite');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T42 espelho de ponto pela escala (migration 97, decisão 91) ------------------------------------------------
-- mês fechado sem feriado (o feriado vira hora extra e muda as contas do T42 e do T43): a partir de 2 meses atrás,
-- volta mês a mês até achar um (agosto ou março, no máximo um ano antes)
create or replace function pg_temp.mes_sem_feriado(p_empresa uuid) returns date language plpgsql as $f$
declare m date := (date_trunc('month', current_date) - interval '2 months')::date;
begin
  for i in 1..12 loop
    exit when not exists (select 1 from generate_series(m, (m + interval '1 month' - interval '1 day')::date, interval '1 day') d
                           where interno.fn_feriado_da_empresa(d::date, p_empresa) is not null);
    m := (m - interval '1 month')::date;
  end loop;
  return m;
end $f$;
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := pg_temp.mes_sem_feriado((select v::uuid from qa where k = 'emp'));  -- mês fechado, antes das escalas do T40
  v_sab date; v_seg date; v_t uuid; v_t2 uuid; c5 uuid; c12 uuid; c jsonb; d jsonb; v_ok boolean; v_id uuid; n int := 942000;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  -- DSR: precisa cair numa folga; sem informar, vai para o domingo
  v_ok := false;
  begin perform app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA DSR errado', 'tipo', 'semanal',
                   'minutos', jsonb_build_array(480,480,480,480,480,0,0), 'intervalo_min', 60, 'dsr_dia', 3));
  exception when others then v_ok := sqlerrm like '%descanso semanal%'; end;
  perform pg_temp.ok(v_ok, '[T42] DSR em dia de trabalho');
  v_id := app_salvar_carga(jsonb_build_object('empresa_id', v_emp, 'nome', 'QA 5x2 DSR', 'tipo', 'semanal',
            'minutos', jsonb_build_array(480,480,480,480,480,0,0), 'intervalo_min', 60));
  perform pg_temp.ok((select dsr_dia from cargas_horarias where id = v_id) = 7, '[T42] DSR padrão no domingo');
  perform pg_temp.ok((select dsr_dia from app_cargas(v_emp) where id = v_id) = 7, '[T42] DSR na lista');
  -- escalas atribuídas no passado (só o teste faz isso; a função exige início de hoje em diante)
  insert into cargas_horarias (empresa_id, nome, tipo, minutos, intervalo_min, semanal_min, riscos, criado_por, dsr_dia)
  values (v_emp, 'QA T42 5x2', 'semanal', array[480,480,480,480,480,0,0], 60, 2400, '[]', 'qa', 7) returning id into c5;
  insert into cargas_horarias (empresa_id, nome, tipo, plantao_min, intervalo_min, semanal_min, riscos, criado_por)
  values (v_emp, 'QA T42 12x36', '12x36', 720, 60, 2520, '[]', 'qa') returning id into c12;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Espelho 5x2', '5579999994241', true, false, pg_temp.cpf('424242401'), v_emp, false, v_mes - 30) returning id into v_t;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Espelho 12x36', '5579999994242', true, false, pg_temp.cpf('424242402'), v_emp, false, v_mes - 30) returning id into v_t2;
  insert into carga_atribuicoes (carga_id, empresa_id, alvo, tecnico_id, inicio, fim, criado_por)
  values (c5, v_emp, 'tecnico', v_t, v_mes, v_mes + 60, 'qa'), (c12, v_emp, 'tecnico', v_t2, v_mes, v_mes + 60, 'qa');
  v_seg := v_mes + (8 - extract(isodow from v_mes)::int) % 7;   -- primeira segunda do mês
  v_sab := v_seg + 5;
  -- 5x2: segunda 8 h (normal), terça 6 h (2 h de débito), sábado 4 h (folga: 50%), domingo 3 h (DSR: 100%)
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, n + row_number() over (), v_t, (select cpf from tecnicos where id = v_t),
         (x.dia + x.h) at time zone 'America/Bahia', x.tipo, 'ura', 'qa', md5(random()::text)
    from (values (v_seg, time '08:00', 'entrada'), (v_seg, '12:00', 'saida_almoco'), (v_seg, '13:00', 'volta_almoco'), (v_seg, '17:00', 'saida'),
                 (v_seg + 1, '08:00', 'entrada'), (v_seg + 1, '12:00', 'saida_almoco'), (v_seg + 1, '13:00', 'volta_almoco'), (v_seg + 1, '15:00', 'saida'),
                 (v_sab, '08:00', 'entrada'), (v_sab, '12:00', 'saida'),
                 (v_sab + 1, '08:00', 'entrada'), (v_sab + 1, '11:00', 'saida')) x(dia, h, tipo);
  -- 12x36: plantão no primeiro dia do mês (07:00 às 19:00, 1 h de intervalo = 11 h) e um plantão de 13 h no 3º dia
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, n + 100 + row_number() over (), v_t2, (select cpf from tecnicos where id = v_t2),
         (x.dia + x.h) at time zone 'America/Bahia', x.tipo, 'ura', 'qa', md5(random()::text)
    from (values (v_mes, time '07:00', 'entrada'), (v_mes, '12:00', 'saida_almoco'), (v_mes, '13:00', 'volta_almoco'), (v_mes, '19:00', 'saida'),
                 (v_mes + 2, '06:00', 'entrada'), (v_mes + 2, '12:00', 'saida_almoco'), (v_mes + 2, '13:00', 'volta_almoco'), (v_mes + 2, '20:00', 'saida')) x(dia, h, tipo);
  alter table ponto_marcacoes enable trigger user;
  c := fn_ponto_espelho_conteudo(v_t, v_mes);
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_seg + 1, 'YYYY-MM-DD');
  perform pg_temp.ok((d->>'debito_min')::int = 120 and (d->>'jornada_dia_min')::int = 480, '[T42] débito pela jornada do dia: ' || coalesce(d::text, '-'));
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_sab, 'YYYY-MM-DD');
  perform pg_temp.ok(d->>'repouso' = 'folga' and (d->>'he50_min')::int = 240 and (d->>'he100_min')::int = 0, '[T42] folga da escala a 50%: ' || coalesce(d::text, '-'));
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_sab + 1, 'YYYY-MM-DD');
  perform pg_temp.ok(d->>'repouso' = 'dsr' and (d->>'he100_min')::int = 180, '[T42] DSR a 100%: ' || coalesce(d::text, '-'));
  perform pg_temp.ok(c->'jornada'->'escalas'->0->>'escala' = 'QA T42 5x2', '[T42] escala no cabeçalho: ' || (c->'jornada')::text);
  c := fn_ponto_espelho_conteudo(v_t2, v_mes);
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_mes + 2, 'YYYY-MM-DD');
  perform pg_temp.ok((d->>'jornada_dia_min')::int = 720 and (d->>'he100_min')::int = 0 and d->>'repouso' is null,
                     '[T42] 12x36 sem 100% no plantão: ' || coalesce(d::text, '-'));
  select x into d from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_mes + 1, 'YYYY-MM-DD');
  perform pg_temp.ok(d is null or (d->>'debito_min')::int = 0, '[T42] folga da 12x36 sem débito: ' || coalesce(d::text, '-'));
  -- 12x36 só a um funcionário e com plantão que termina no mesmo dia (revisão do seguranca)
  v_ok := false;
  begin perform app_atribuir_carga(c12, 'empresa', v_emp, current_date + 1); exception when others then v_ok := sqlerrm like '%cada funcionário%'; end;
  perform pg_temp.ok(v_ok, '[T42] 12x36 atribuída à empresa');
  v_ok := false;
  begin perform app_atribuir_carga(c12, 'tecnico', v_t2, current_date + 70); exception when others then v_ok := sqlerrm like '%vira a noite%'; end;
  perform pg_temp.ok(v_ok, '[T42] 12x36 sem entrada (plantão que pode virar a noite)');
end $$;

-- T43 Indicadores pela escala (migration 98, decisão 93) ----------------------------------------------------
do $$
declare
  v_mes date := pg_temp.mes_sem_feriado((select v::uuid from qa where k = 'emp'));  -- o mesmo mês do T42
  v_ids uuid[] := array(select id from tecnicos where nome in ('QA Espelho 5x2', 'QA Espelho 12x36'));
  a jsonb; b jsonb;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok(cardinality(v_ids) = 2, '[T43] funcionários do T42');
  -- hora extra dos DOIS, dia a dia, pelos mesmos caminhos do painel. O total global (b - a) é poluído
  -- pelos demais perfis de teste que a suíte deixa com a marca ligada; medir a diferença dobra o valor.
  -- 5x2: sábado de folga 4 h + domingo (DSR) 3 h = 420; 12x36: plantão de 11 h sem extra, plantão de 13 h = 60
  perform pg_temp.ok(
    (select coalesce(sum(greatest(coalesce((d.j->>'trabalhado_min')::int, 0)
                                  - coalesce((d.c->>'minutos')::int, 0), 0)), 0)
       from unnest(v_ids) v,
            lateral (select interno.fn_ponto_jornada_dia(v, g::date) as j,
                            interno.fn_carga_dia(v, g::date) as c
                       from generate_series(v_mes, v_mes + 20, interval '1 day') g) d) = 480,
    '[T43] hora extra pela escala dos dois: ' || (select coalesce(sum(greatest(coalesce((d.j->>'trabalhado_min')::int, 0)
                                  - coalesce((d.c->>'minutos')::int, 0), 0)), 0)
       from unnest(v_ids) v,
            lateral (select interno.fn_ponto_jornada_dia(v, g::date) as j,
                            interno.fn_carga_dia(v, g::date) as c
                       from generate_series(v_mes, v_mes + 20, interval '1 day') g) d));
  -- o painel inteiro segue servindo às asserções de jornada (a marca volta a false no fim)
  update tecnicos set perfil_teste = true where id = any(v_ids);
  a := app_painel_gerencial(v_mes, v_mes + 20)->'ponto';
  update tecnicos set perfil_teste = false where id = any(v_ids);
  b := app_painel_gerencial(v_mes, v_mes + 20)->'ponto';
  perform pg_temp.ok((b->>'semanas_acima_44h')::int = (a->>'semanas_acima_44h')::int,
                     '[T43] semanas acima de 44 h: ' || (b->>'semanas_acima_44h') || ' contra ' || (a->>'semanas_acima_44h'));
  perform pg_temp.ok((b->'jornada'->>'pela_escala')::boolean and (b->'jornada'->>'escalas')::int >= 2,
                     '[T43] jornada pela escala: ' || (b->'jornada')::text);
end $$;

-- T45 validação e fechamento da folha (migration 101, decisão 96) ------------------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_tec uuid; v_j uuid; p jsonb; r jsonb; v jsonb;
begin
  update empresas set logo = 'infoxtec' where id = v_emp;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Fecha Folha', '5579999994545', true, true, pg_temp.cpf('454545401'), v_emp, false, v_mes - 60) returning id into v_tec;
  -- dia 3 completo; dia 5 só com a entrada (incompleta); os outros dias da escala ficam sem registro
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 945000 + k, v_tec, (select cpf from tecnicos where id = v_tec), ((v_mes + d) + h) at time zone 'America/Bahia',
         tp, 'ura', 'qa', md5(random()::text)
    from (values (1, 2, time '08:00', 'entrada'), (2, 2, time '12:00', 'saida'), (3, 4, time '08:00', 'entrada')) x(k, d, h, tp);
  alter table ponto_marcacoes enable trigger user;
  insert into ponto_justificativas (empresa_id, tecnico_id, motivo, data, tipo_marcacao, hora, canal)
  values (v_emp, v_tec, 'esqueci_marcar', v_mes + 4, 'saida', '12:00', 'app') returning id into v_j;

  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  perform pg_temp.ok(p @> '[{"tipo":"pedido_pendente","bloqueia":true}]' and p @> '[{"tipo":"marcacao_incompleta","bloqueia":true}]'
                     and p @> '[{"tipo":"sem_registro","bloqueia":false}]', '[T45] pendências: ' || p::text);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  v := app_ponto_validar_folha(v_mes);
  perform pg_temp.ok((select (f->>'bloqueios')::int = 2 and (f->>'sem_registro')::int > 0 and (f->>'com_ponto')::boolean
                        from jsonb_array_elements(v->'funcionarios') f where f->>'tecnico_id' = v_tec::text), '[T45] painel de validação');
  -- pendência que bloqueia: não fecha nem emite
  r := app_ponto_fechar_folha(v_mes, v_tec, true);
  perform pg_temp.ok(r->>'situacao' = 'pendente', '[T45] fechou com pendência: ' || r::text);
  r := app_ponto_emitir_espelhos(v_mes, v_tec, true);
  perform pg_temp.ok((r->>'com_pendencia')::int = 1 and (r->>'emitidos')::int = 0, '[T45] emitiu com pendência: ' || r::text);

  -- o pedido é decidido e a saída entra: sobram só as faltas, que pedem confirmação
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor)
  values (v_emp, v_tec, 'incluir', ((v_mes + 4) + time '12:00') at time zone 'America/Bahia', 'saida', 'Pedido aprovado', 'qa-admin@teste.local');
  update ponto_justificativas set status = 'aprovada', decidido_por = 'qa-admin@teste.local', decidido_em = now() where id = v_j;
  -- a emissão direta também não desconta falta sem confirmação
  r := app_ponto_emitir_espelhos(v_mes, v_tec);
  perform pg_temp.ok((r->>'a_confirmar')::int = 1 and (r->>'emitidos')::int = 0, '[T45] emitiu falta sem confirmação: ' || r::text);
  r := app_ponto_fechar_folha(v_mes, v_tec, false);
  perform pg_temp.ok(r->>'situacao' = 'confirmar' and jsonb_array_length(r->'ocorrencias') > 0, '[T45] faltas sem confirmação: ' || r::text);
  r := app_ponto_fechar_folha(v_mes, v_tec, true);
  perform pg_temp.ok(r->>'situacao' = 'fechado', '[T45] fechamento: ' || r::text);
  perform pg_temp.ok((select jsonb_array_length(ocorrencias_confirmadas) > 0 and fechado_por = 'qa-admin@teste.local'
                        from ponto_folha_fechamentos where tecnico_id = v_tec), '[T45] registro do fechamento');
  perform pg_temp.ok((select conteudo->'empregador'->>'logo' from ponto_espelhos where tecnico_id = v_tec and substituido_em is null) = 'infoxtec',
                     '[T45] logotipo no espelho');
  -- fechar de novo sem mudança não duplica o registro; o registro não se altera
  r := app_ponto_fechar_folha(v_mes, v_tec, true);
  perform pg_temp.ok(r->>'situacao' = 'sem_mudanca' and (select count(*) from ponto_folha_fechamentos where tecnico_id = v_tec) = 1,
                     '[T45] refechamento: ' || r::text);
  begin
    update ponto_folha_fechamentos set fechado_por = 'x' where tecnico_id = v_tec;
    raise exception 'FALHA [T45] registro do fechamento alterado';
  exception when others then
    if sqlerrm like 'FALHA%' then raise; end if;
  end;
  -- o papel leitura vê a validação, mas não fecha
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok((select f->'fechado'->>'fechado_por' is null and (f->'fechado'->>'ocorrencias_confirmadas')::int > 0
                        from jsonb_array_elements(app_ponto_validar_folha(v_mes)->'funcionarios') f where f->>'tecnico_id' = v_tec::text),
                     '[T45] leitura vê quem fechou');
  begin
    perform app_ponto_fechar_folha(v_mes, v_tec, true);
    raise exception 'FALHA [T45] leitura fechou a folha';
  exception when others then
    if sqlerrm like 'FALHA%' then raise; end if;
  end;
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T46 checagens do fechamento (migration 102, decisão 97) ------------------------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_tec uuid; v_j uuid; p jsonb; r jsonb; v_ok boolean; v_dia date;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Checagens Folha', '5579999994646', true, true, pg_temp.cpf('464646401'), v_emp, false, v_mes - 60) returning id into v_tec;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 946000 + k, v_tec, (select cpf from tecnicos where id = v_tec), ((v_mes + d) + h) at time zone 'America/Bahia',
         tp, 'ura', 'qa', md5(random()::text)
    from (values -- dia 2: entrada duplicada (1 min depois)
                 (1, 1, time '08:00', 'entrada'), (2, 1, time '08:01', 'entrada'), (3, 1, time '12:00', 'saida'),
                 -- dia 3: intervalo de 20 min numa jornada de 8 h
                 (4, 2, time '08:00', 'entrada'), (5, 2, time '12:00', 'saida_almoco'), (6, 2, time '12:20', 'volta_almoco'),
                 (7, 2, time '16:20', 'saida')) x(k, d, h, tp);
  alter table ponto_marcacoes enable trigger user;
  -- dia 5: atestado aprovado (abono pelo pedido); dia 7: pedido aberto, não é falta injustificada
  insert into ponto_justificativas (empresa_id, tecnico_id, motivo, data, canal, status, decidido_por, decidido_em)
  values (v_emp, v_tec, 'atestado', v_mes + 4, 'app', 'pendente', null, null) returning id into v_j;
  insert into ponto_abonos (empresa_id, tecnico_id, data, justificativa_id, motivo, autor)
  values (v_emp, v_tec, v_mes + 4, v_j, 'Atestado médico (pedido aprovado)', 'qa-admin@teste.local');
  update ponto_justificativas set status = 'aprovada', decidido_por = 'qa-admin@teste.local', decidido_em = now() where id = v_j;
  -- o pedido aberto vai num dia devido do mês (o primeiro que hoje sai como falta injustificada)
  select min((x->>'data')::date) into v_dia from jsonb_array_elements(fn_ponto_folha_pendencias(v_tec, v_mes)) x
   where x->>'tipo' = 'sem_registro' and (x->>'data')::date > v_mes + 4;
  insert into ponto_justificativas (empresa_id, tecnico_id, motivo, data, canal)
  values (v_emp, v_tec, 'comparecimento', v_dia, 'app');

  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  perform pg_temp.ok(p @> jsonb_build_array(jsonb_build_object('tipo', 'marcacao_duplicada', 'data', v_mes + 1, 'bloqueia', true)),
                     '[T46] duplicada: ' || p::text);
  perform pg_temp.ok(p @> jsonb_build_array(jsonb_build_object('tipo', 'intervalo_curto', 'data', v_mes + 2, 'nivel', 'confirmar')),
                     '[T46] intervalo abaixo do mínimo');
  perform pg_temp.ok(not p @> jsonb_build_array(jsonb_build_object('tipo', 'sem_registro', 'data', v_mes + 4)), '[T46] dia do atestado como falta');
  perform pg_temp.ok(not p @> jsonb_build_array(jsonb_build_object('tipo', 'sem_registro', 'data', v_dia))
                     and p @> jsonb_build_array(jsonb_build_object('tipo', 'pedido_pendente', 'data', v_dia)),
                     '[T46] dia com pedido aberto como falta injustificada');
  perform pg_temp.ok((select count(*) from jsonb_array_elements(p) x where x->>'tipo' = 'pedido_pendente') = 1, '[T46] pedido repetido');
  -- o papel leitura vê a validação com o pedido em aberto, mas não o motivo (código de saúde é dado sensível)
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  perform pg_temp.ok((select count(*) from jsonb_array_elements(app_ponto_validar_folha(v_mes)->'funcionarios') f,
                             jsonb_array_elements(f->'pendencias') x
                       where f->>'tecnico_id' = v_tec::text and x->>'tipo' = 'pedido_pendente' and not x ? 'motivo') = 1,
                     '[T46] motivo do pedido na validação');

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  -- a prévia diz de onde vem o abono, sem o motivo de saúde
  r := app_ponto_previa_folha(v_mes, v_tec);
  perform pg_temp.ok((select d->>'abono_motivo' from jsonb_array_elements(r->'conteudo'->'dias') d where (d->>'data')::date = v_mes + 4) = 'Atestado',
                     '[T46] abono do atestado na prévia');
  -- duplicada bloqueia; o gestor desconsidera a segunda entrada e sobra o que confirmar
  r := app_ponto_fechar_folha(v_mes, v_tec, true);
  perform pg_temp.ok(r->>'situacao' = 'pendente', '[T46] fechou com duplicada');
  insert into ponto_ajustes (empresa_id, tecnico_id, marcacao_id, acao, motivo, autor)
  values (v_emp, v_tec, (select id from ponto_marcacoes where tecnico_id = v_tec and nsr = 946002), 'desconsiderar', 'Entrada em dobro', 'qa-admin@teste.local');
  update ponto_justificativas set status = 'negada', decidido_por = 'qa-admin@teste.local', decidido_em = now()
   where tecnico_id = v_tec and status = 'pendente';
  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  perform pg_temp.ok(not p @> '[{"bloqueia":true}]' and p @> jsonb_build_array(jsonb_build_object('tipo', 'sem_registro', 'data', v_dia)),
                     '[T46] depois dos ajustes: ' || p::text);
  r := app_ponto_fechar_folha(v_mes, v_tec, false);
  perform pg_temp.ok(r->>'situacao' = 'confirmar', '[T46] fechou sem confirmar: ' || r::text);
  -- confirmou menos ocorrências do que há agora (apareceu uma depois da validação): volta para conferir
  r := app_ponto_fechar_folha(v_mes, v_tec, true, jsonb_array_length(r->'ocorrencias') - 1);
  perform pg_temp.ok(r->>'situacao' = 'confirmar', '[T46] fechou com ocorrência não vista: ' || r::text);
  r := app_ponto_fechar_folha(v_mes, v_tec, true, jsonb_array_length(r->'ocorrencias'));
  perform pg_temp.ok(r->>'situacao' = 'fechado'
                     and (select ocorrencias_confirmadas @> '[{"tipo":"intervalo_curto"}]' from ponto_folha_fechamentos where tecnico_id = v_tec),
                     '[T46] fechamento com as ocorrências: ' || r::text);
  perform pg_temp.ok((select d->>'abono_motivo' from ponto_espelhos e, jsonb_array_elements(e.conteudo->'dias') d
                       where e.tecnico_id = v_tec and e.substituido_em is null and (d->>'data')::date = v_mes + 4) = 'Atestado',
                     '[T46] abono do atestado no espelho');
  -- o papel leitura não abre a prévia (o espelho tem o CPF)
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_previa_folha(v_mes, v_tec); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T46] leitura abriu a prévia');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T47 troca automática do token do webhook (migration 103, decisão 98) -----------------------------------
do $$
declare r jsonb; v_a text := 'token-antigo-qa-0000'; v_n text; v_ok boolean;
begin
  insert into config (chave, valor) values ('evolution_instancia', 'infoxtec'), ('webhook_url', 'https://exemplo.invalid/webhook')
  on conflict (chave) do update set valor = excluded.valor;
  perform fn_segredo_gravar('WEBHOOK_TOKEN', v_a);
  delete from webhook_token_trocas;
  delete from net._http_response where id = 0;   -- o stub de fn_evo_post devolve o pedido 0

  -- primeira passada: troca (é a T09), o novo vale e o anterior segue aceito na janela
  r := fn_webhook_token_manutencao();
  v_n := fn_segredo('WEBHOOK_TOKEN');
  perform pg_temp.ok(r->>'situacao' = 'iniciada' and v_n <> v_a and length(v_n) = 64, '[T47] primeira troca: ' || r::text);
  perform pg_temp.ok(fn_webhook_token_ok(v_n) and fn_webhook_token_ok(v_a) and not fn_webhook_token_ok('outro') and not fn_webhook_token_ok(''),
                     '[T47] tokens aceitos na janela');
  perform pg_temp.ok(fn_webhook_token_manutencao()->>'situacao' = 'aguardando resposta', '[T47] sem resposta da Evolution');
  -- com a troca pendente, o anterior segue aceito mesmo depois dos 15 minutos; e não começa outra troca
  update webhook_token_trocas set anterior_ate = now() - interval '1 minute';
  perform pg_temp.ok(fn_webhook_token_ok(v_a), '[T47] anterior recusado com troca pendente');
  perform pg_temp.ok(fn_webhook_token_trocar('manual')->>'situacao' = 'troca em andamento', '[T47] segunda troca simultânea');
  v_ok := false;
  begin insert into webhook_token_trocas (motivo, anterior_ate) values ('manual', now()); exception when unique_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T47] duas trocas abertas');
  v_ok := false;
  begin perform fn_segredo_gravar('EVOLUTION_API_KEY', 'x'); exception when others then v_ok := sqlerrm like '%não permitido%'; end;
  perform pg_temp.ok(v_ok, '[T47] fn_segredo_gravar gravou outro segredo');
  -- a Evolution aceitou: confirma e apaga a resposta (ela repete o token)
  insert into net._http_response (id, status_code, content, created) values (0, 201, '{"webhook":{"headers":{}}}', now());
  r := fn_webhook_token_manutencao();   -- em comando separado: a conferência abaixo precisa enxergar o que ela apagou
  perform pg_temp.ok(r->>'situacao' = 'confirmada' and not exists (select 1 from net._http_response where id = 0),
                     '[T47] confirmação: ' || r::text);
  -- passou a janela: o anterior sai do Vault e deixa de valer
  update webhook_token_trocas set anterior_ate = now() - interval '1 minute';
  r := fn_webhook_token_manutencao();
  perform pg_temp.ok(r->>'situacao' = 'em dia' and fn_segredo('WEBHOOK_TOKEN_ANTERIOR') is null and not fn_webhook_token_ok(v_a),
                     '[T47] fim da janela: ' || r::text);
  v_ok := false;
  begin perform fn_webhook_evolution(v_a, '{}'); exception when others then v_ok := sqlerrm like '%token invalido%'; end;
  perform pg_temp.ok(v_ok, '[T47] webhook aceitou o token antigo');

  -- troca vencida que falha: volta ao token que valia, reaponta e não tenta de novo no mesmo dia
  update webhook_token_trocas set confirmada_em = now() - interval '100 days';
  perform pg_temp.ok(fn_webhook_token_manutencao()->>'situacao' = 'iniciada', '[T47] troca agendada');
  insert into net._http_response (id, status_code, content, created) values (0, 500, 'erro', now());
  r := fn_webhook_token_manutencao();
  perform pg_temp.ok(r->>'situacao' = 'falhou' and fn_segredo('WEBHOOK_TOKEN') = v_n
                     and exists (select 1 from webhook_token_trocas where motivo = 'reversao' and confirmada_em is null),
                     '[T47] reversão: ' || r::text);
  insert into net._http_response (id, status_code, content, created) values (0, 201, '{}', now());
  perform pg_temp.ok(fn_webhook_token_manutencao()->>'situacao' = 'confirmada', '[T47] reversão confirmada');
  perform pg_temp.ok(fn_webhook_token_manutencao()->>'situacao' like 'aguardando um dia%', '[T47] nova troca logo depois da falha');
  -- a volta também falhou: os dois seguem aceitos e nada novo começa até o suporte resolver
  update webhook_token_trocas set falhou_em = now() - interval '2 days' where falhou_em is not null;
  update webhook_token_trocas set falhou_em = now() - interval '2 days', anterior_ate = now() + interval '7 days', falha = 'teste'
   where motivo = 'reversao';
  perform pg_temp.ok(fn_webhook_token_manutencao()->>'situacao' = 'aguardando suporte', '[T47] troca nova com a volta falhada');
  -- nada disso é executável pela API
  perform pg_temp.ok(not has_function_privilege('authenticated', 'fn_webhook_token_manutencao()', 'execute')
                     and not has_function_privilege('anon', 'fn_segredo_gravar(text,text)', 'execute')
                     and not has_function_privilege('service_role', 'fn_webhook_token_trocar(text)', 'execute'), '[T47] permissões');
end $$;

-- T48 inconsistências do ponto, parte 1 (migration 104, decisão 100) ------------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_tec uuid; p jsonb; r jsonb; v_ok boolean; v_av text[];
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Intervalo', '5579999994848', true, true, pg_temp.cpf('484848401'), v_emp, false, v_mes - 60) returning id into v_tec;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 948000 + k, v_tec, (select cpf from tecnicos where id = v_tec), ((v_mes + d) + h) at time zone 'America/Bahia',
         tp, 'ura', 'qa', md5(random()::text)
    from (values -- dia 2: 9 h seguidas, sem intervalo
                 (1, 1, time '08:00', 'entrada'), (2, 1, time '17:00', 'saida'),
                 -- dia 3: 4 h, dois registros bastam
                 (3, 2, time '08:00', 'entrada'), (4, 2, time '12:00', 'saida'),
                 -- dia 4: 5 h sem os 15 min
                 (5, 3, time '08:00', 'entrada'), (6, 3, time '13:00', 'saida')) x(k, d, h, tp);
  alter table ponto_marcacoes enable trigger user;

  -- empresa sem a exigência: segue "confirmar", como antes
  update empresas set exige_registro_intervalo = false where id = v_emp;
  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  perform pg_temp.ok(p @> jsonb_build_array(jsonb_build_object('tipo', 'sem_intervalo', 'data', v_mes + 1, 'nivel', 'confirmar'))
                     and not p @> '[{"bloqueia":true}]', '[T48] sem a exigência: ' || p::text);
  -- com a exigência: acima de 4 h sem o par bloqueia; até 4 h não aponta nada
  update empresas set exige_registro_intervalo = true where id = v_emp;
  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  perform pg_temp.ok(p @> jsonb_build_array(jsonb_build_object('tipo', 'intervalo_nao_registrado', 'data', v_mes + 1, 'bloqueia', true))
                     and p @> jsonb_build_array(jsonb_build_object('tipo', 'intervalo_nao_registrado', 'data', v_mes + 3, 'bloqueia', true))
                     and not exists (select 1 from jsonb_array_elements(p) x where (x->>'data')::date = v_mes + 2
                                       and x->>'tipo' in ('intervalo_nao_registrado', 'sem_intervalo')),
                     '[T48] com a exigência: ' || p::text);
  r := app_ponto_fechar_folha(v_mes, v_tec, true);
  perform pg_temp.ok(r->>'situacao' = 'pendente', '[T48] fechou com intervalo não registrado: ' || r::text);
  -- o abono do gestor no dia libera (vira ocorrência a confirmar), sem criar marcação
  insert into ponto_abonos (empresa_id, tecnico_id, data, inicio, fim, motivo, autor) values
    (v_emp, v_tec, v_mes + 1, '12:00', '13:00', 'Intervalo abonado pelo gestor', 'qa-admin@teste.local'),
    (v_emp, v_tec, v_mes + 3, '10:00', '10:15', 'Intervalo abonado pelo gestor', 'qa-admin@teste.local');
  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  perform pg_temp.ok(not p @> '[{"tipo":"intervalo_nao_registrado"}]'
                     and p @> jsonb_build_array(jsonb_build_object('tipo', 'sem_intervalo', 'data', v_mes + 1, 'nivel', 'confirmar'))
                     and (select count(*) from ponto_marcacoes where tecnico_id = v_tec) = 6,
                     '[T48] abono do intervalo: ' || p::text);

  -- o gestor nunca cria marcação: não há mais a assinatura com a inclusão, e "incluir" é recusado
  perform pg_temp.ok(not exists (select 1 from pg_proc where proname = 'app_ponto_ajustar' and pronargs = 8), '[T48] assinatura antiga');
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'incluir', 'Marcação esquecida pelo gestor');
  exception when others then v_ok := sqlerrm like '%não inclui marcação%'; end;
  perform pg_temp.ok(v_ok, '[T48] gestor incluiu marcação');

  -- comprovante da saída para o intervalo: "retorno a partir de" (só em dia com jornada acima de 4 h)
  if fn_carga_minutos_dia(v_tec, (now() at time zone 'America/Bahia')::date) > 240 then
    alter table ponto_marcacoes disable trigger user;
    insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
    values (v_emp, 948010, v_tec, (select cpf from tecnicos where id = v_tec), now() - interval '1 minute', 'saida_almoco', 'ura', 'qa', 'qa');
    alter table ponto_marcacoes enable trigger user;
    v_av := fn_ponto_avisar(v_tec, 'saida_almoco');
    perform pg_temp.ok(array_to_string(v_av, ' ') like '%Retorno a partir de%', '[T48] retorno no comprovante: ' || coalesce(array_to_string(v_av, ' '), '-'));
    perform pg_temp.ok(fn_ponto_aviso_previo(v_tec, 'volta_almoco') like '%registrada normalmente%', '[T48] aviso da volta informativo');
  end if;

  -- só o administrador muda a exigência
  insert into conta_membros (conta_id, email, nome, papel, ativo) values ('00000000-0000-0000-0000-000000000001', 'qa-gestor@teste.local', 'QA Gestor', 'gestor', true)
  on conflict (conta_id, email) do update set papel = 'gestor', ativo = true;
  perform set_config('request.jwt.claims', '{"email":"qa-gestor@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin
    perform app_salvar_empresa(jsonb_build_object('id', v_emp, 'cnpj', '11444777000161', 'razao_social', 'QA Regressão Ltda',
                                                  'empregadora', true, 'exige_registro_intervalo', false));
  exception when others then v_ok := sqlerrm like '%administrador%'; end;
  perform pg_temp.ok(v_ok, '[T48] gestor mudou a exigência');
  -- o gestor salva o cadastro sem mexer na opção (painel antigo não manda o campo)
  perform app_salvar_empresa(jsonb_build_object('id', v_emp, 'cnpj', '11444777000161', 'razao_social', 'QA Regressão Ltda', 'empregadora', true));
  perform pg_temp.ok((select exige_registro_intervalo from empresas where id = v_emp), '[T48] cadastro sem o campo perdeu a opção');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform app_salvar_empresa(jsonb_build_object('id', v_emp, 'cnpj', '11444777000161', 'razao_social', 'QA Regressão Ltda',
                                                'empregadora', true, 'exige_registro_intervalo', false));
  perform pg_temp.ok(not (select exige_registro_intervalo from empresas where id = v_emp), '[T48] administrador mudou a exigência');
  perform pg_temp.ok(not has_function_privilege('authenticated', 'fn_ponto_aviso_intervalo_pendente()', 'execute'), '[T48] permissões');

  -- migration 105: abono vale enquanto o espelho do mês não foi assinado (não mais 62 dias)
  v_ok := false;
  begin perform app_ponto_abonar(v_tec, current_date - 70, 'Abono de mês antigo sem espelho assinado'); raise exception 'aceito';
  exception when others then v_ok := sqlerrm = 'aceito'; end;
  perform pg_temp.ok(v_ok, '[T48] recusou abono de 70 dias atrás em mês sem espelho assinado');
  p := fn_ponto_folha_pendencias(v_tec, v_mes);
  r := app_ponto_fechar_folha(v_mes, v_tec, true, (select count(*)::int from jsonb_array_elements(p) x where not (x->>'bloqueia')::boolean));
  perform pg_temp.ok(r->>'situacao' = 'fechado', '[T48] fechamento para a assinatura: ' || r::text);
  -- espelho emitido e não assinado: abono entra e avisa que o espelho ficou desatualizado (desfeito em seguida)
  v_ok := false;
  begin
    r := app_ponto_abonar(v_tec, v_mes + 5, 'Abono depois da emissão do espelho');
    v_ok := (r->>'espelho_desatualizado')::boolean;
    raise exception 'desfaz';
  exception when others then null; end;
  perform pg_temp.ok(v_ok, '[T48] abono em mês com espelho emitido sem aviso de desatualizado');
  update ponto_espelhos set assinado_em = now(), assinatura_png = 'x', assinatura_sha256 = 'x' where tecnico_id = v_tec and substituido_em is null;
  v_ok := false;
  begin perform app_ponto_abonar(v_tec, v_mes + 5, 'Abono depois da assinatura do espelho');
  exception when others then v_ok := sqlerrm like '%assinado%'; end;
  perform pg_temp.ok(v_ok, '[T48] abonou mês com espelho assinado');
  v_ok := false;
  begin perform app_ponto_estornar_abono((select id from ponto_abonos where tecnico_id = v_tec and data = v_mes + 1 limit 1), 'Estorno depois da assinatura');
  exception when others then v_ok := sqlerrm like '%assinado%'; end;
  perform pg_temp.ok(v_ok, '[T48] estornou abono de mês com espelho assinado');
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec, 'desconsiderar', 'Depois da assinatura do espelho', p_marcacao => (select id from ponto_marcacoes where nsr = 948001));
  exception when others then v_ok := sqlerrm like '%assinado%'; end;
  perform pg_temp.ok(v_ok, '[T48] desconsiderou marcação de mês com espelho assinado');
end $$;

-- T49 hora extra com aprovação do gestor (migration 106, decisão 100 parte 2) ---------------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_agora timestamp := now() at time zone 'America/Bahia';
  v_a uuid; v_b uuid; v_sup uuid; v_h uuid; v_t text; r jsonb; p jsonb; v_ok boolean;
begin
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA HE Pedido', '5579999994901', true, true, pg_temp.cpf('494949401'), v_emp, false, current_date - 90) returning id into v_a;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA HE Programada', '5579999994902', true, true, pg_temp.cpf('494949402'), v_emp, false, current_date - 90) returning id into v_b;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, empresa_id, perfil_teste, is_supervisor)
  values ('QA Supervisor HE', '5579999994909', true, true, v_emp, false, true) returning id into v_sup;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  values (v_emp, 949001, v_a, (select cpf from tecnicos where id = v_a), now() - interval '2 minutes', 'inicio_he', 'ura', 'qa', 'qa1');
  alter table ponto_marcacoes enable trigger user;

  -- sem Programação: pedido ao supervisor; a marcação já vale
  v_t := fn_ponto_he_inicio(v_a);
  select id into v_h from ponto_he_autorizacoes where tecnico_id = v_a;
  perform pg_temp.ok(v_t like '%enviado ao gestor%' and (select status from ponto_he_autorizacoes where id = v_h) = 'pendente',
                     '[T49] pedido de HE: ' || coalesce(v_t, '-'));
  perform pg_temp.ok(fn_ponto_he_inicio(v_a) is null, '[T49] pedido em dobro para a mesma marcação');
  p := fn_ponto_folha_pendencias(v_a, date_trunc('month', current_date)::date);
  perform pg_temp.ok(p @> '[{"tipo":"he_pendente","bloqueia":true}]', '[T49] HE pendente no fechamento: ' || p::text);

  -- só supervisor decide pelo botão; a decisão vale uma vez
  r := fn_ponto_he_resposta(pg_temp.msg('5579999994902', 'HE0', jsonb_build_object('buttonsResponseMessage',
         jsonb_build_object('selectedButtonId', 'he:ok:' || v_h))));
  perform pg_temp.ok(r->>'ignorado' like '%supervisor%' and (select status from ponto_he_autorizacoes where id = v_h) = 'pendente',
                     '[T49] funcionário aprovou HE: ' || coalesce(r::text, '-'));
  r := fn_ponto_he_resposta(pg_temp.msg('5579999994909', 'HE1', jsonb_build_object('buttonsResponseMessage',
         jsonb_build_object('selectedButtonId', 'he:ok:' || v_h))));
  perform pg_temp.ok(r->>'acao' = 'he_aprovada' and (select status || canal_decisao from ponto_he_autorizacoes where id = v_h) = 'aprovadawhatsapp',
                     '[T49] aprovação pelo botão: ' || coalesce(r::text, '-'));
  r := fn_ponto_he_resposta(pg_temp.msg('5579999994909', 'HE2', jsonb_build_object('buttonsResponseMessage',
         jsonb_build_object('selectedButtonId', 'he:nao:' || v_h))));
  perform pg_temp.ok(r->>'acao' = 'he_ja_decidida' and (select status from ponto_he_autorizacoes where id = v_h) = 'aprovada',
                     '[T49] segunda decisão: ' || coalesce(r::text, '-'));
  perform pg_temp.ok(fn_ponto_he_resposta(pg_temp.msg('5579999994909', 'HE3', '{"conversation":"ok"}')) is null, '[T49] texto comum interceptado');
  -- supervisor de outra empresa e botão montado fora do formato não decidem
  insert into empresas (cnpj, razao_social, empregadora, ativo) values ('11222333000181', 'QA Outra Empresa', true, true)
  on conflict (conta_id, cnpj) do nothing;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, empresa_id, perfil_teste, is_supervisor)
  values ('QA Supervisor Outra', '5579999994908', true, true, (select id from empresas where cnpj = '11222333000181'), false, true);
  perform fn_ponto_he_inicio(v_a);   -- sem marcação nova: nada muda
  perform pg_temp.ok(fn_ponto_he_resposta(pg_temp.msg('5579999994908', 'HE4', jsonb_build_object('buttonsResponseMessage',
                       jsonb_build_object('selectedButtonId', 'he:nao:' || v_h))))->>'ignorado' like '%outra empresa%',
                     '[T49] supervisor de outra empresa decidiu');
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, perfil_teste, is_supervisor)
  values ('QA Supervisor Sem Empresa', '5579999994907', true, true, false, true);
  perform pg_temp.ok(fn_ponto_he_resposta(pg_temp.msg('5579999994907', 'HE5', jsonb_build_object('buttonsResponseMessage',
                       jsonb_build_object('selectedButtonId', 'he:nao:' || v_h))))->>'ignorado' like '%outra empresa%',
                     '[T49] supervisor sem empresa decidiu (migration 112)');
  perform pg_temp.ok(fn_ponto_he_resposta(pg_temp.msg('5579999994909', 'HE5', jsonb_build_object('buttonsResponseMessage',
                       jsonb_build_object('selectedButtonId', 'he:ok:' || repeat('-', 36))))) is null, '[T49] botão fora do formato');
  v_ok := false;
  begin update ponto_he_autorizacoes set status = 'reprovada' where id = v_h; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T49] decisão alterada');
  v_ok := false;
  begin delete from ponto_he_autorizacoes where id = v_h; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T49] autorização apagada');

  -- reprovada pelo painel: a marcação fica; no fechamento sai para confirmar
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  values (v_emp, 949002, v_a, (select cpf from tecnicos where id = v_a), now() - interval '1 minute', 'inicio_he', 'ura', 'qa', 'qa2');
  alter table ponto_marcacoes enable trigger user;
  perform fn_ponto_he_inicio(v_a);
  select id into v_h from ponto_he_autorizacoes where tecnico_id = v_a and status = 'pendente';
  perform set_config('request.jwt.claims', '{"email":"qa-leitura@teste.local","role":"authenticated"}', true);
  v_ok := false;
  begin perform app_ponto_he_decidir(v_h, false); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T49] leitura decidiu HE');
  perform pg_temp.ok(not (app_ponto_he_autorizacoes(current_date - 1, current_date)->0 ? 'decidido_por')
                     or app_ponto_he_autorizacoes(current_date - 1, current_date)->0->>'decidido_por' is null, '[T49] leitura vê quem decidiu');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  r := app_ponto_he_decidir(v_h, false);
  p := fn_ponto_folha_pendencias(v_a, date_trunc('month', current_date)::date);
  perform pg_temp.ok(r->>'situacao' = 'reprovada' and p @> '[{"tipo":"he_reprovada","nivel":"confirmar"}]'
                     and not p @> '[{"tipo":"he_pendente"}]' and (select count(*) from ponto_marcacoes where tecnico_id = v_a) = 2,
                     '[T49] reprovada pelo painel: ' || p::text);

  -- Programação do dia cobrindo o horário: autorizada sem pedido (só fora da virada do dia, para não falhar à meia-noite)
  if v_agora::time between time '01:00' and time '22:00' then
    insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, hora_fim_prevista, descricao_tarefa, status, criado_por)
    values (v_b, v_loc, v_agora::date, (v_agora - interval '1 hour')::time(0), (v_agora + interval '1 hour')::time(0), 'QA HE programada', 'agendada', 'qa');
    alter table ponto_marcacoes disable trigger user;
    insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
    values (v_emp, 949003, v_b, (select cpf from tecnicos where id = v_b), now() - interval '1 minute', 'inicio_he', 'ura', 'qa', 'qa3');
    alter table ponto_marcacoes enable trigger user;
    v_t := fn_ponto_he_inicio(v_b);
    perform pg_temp.ok(v_t like '%autorizada pela Programação%'
                       and (select status || origem from ponto_he_autorizacoes where tecnico_id = v_b) = 'aprovadaprogramada',
                       '[T49] HE programada: ' || coalesce(v_t, '-'));
  end if;
  perform pg_temp.ok(not has_function_privilege('anon', 'fn_ponto_he_resposta(jsonb)', 'execute')
                     and not has_function_privilege('authenticated', 'fn_ponto_he_decidir(uuid,boolean,text,text)', 'execute'), '[T49] permissões');
end $$;

-- T50 espelho com o art. 84 completo e PDF assinado guardado e entregue (migration 107, decisão 104) -------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_png text := 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  v_cpf text := pg_temp.cpf('505050501');
  v_pdf bytea := convert_to('%PDF-1.4 teste', 'UTF8') || decode(repeat('00', 1200), 'hex');
  v_tec uuid; v_tec2 uuid; v_tok text; v_tok2 text; c jsonb; r jsonb; v_id uuid; v_ok boolean;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  -- sem chamada de rede no teste: o pedido do PDF só registra
  update config set valor = '' where chave = 'espelho_pdf_url';
  -- CEI/CAEPF/CNO: só dígitos, 12 a 14
  v_ok := false;
  begin perform app_salvar_empresa((select to_jsonb(e) from empresas e where id = v_emp) || '{"cei_caepf_cno":"12345"}');
  exception when others then v_ok := sqlerrm like '%CEI, CAEPF ou CNO inválido%'; end;
  perform pg_temp.ok(v_ok, '[T50] CEI inválido aceito');
  perform app_salvar_empresa((select to_jsonb(e) from empresas e where id = v_emp) || '{"cei_caepf_cno":"12.345.67890/12"}');
  perform pg_temp.ok((select cei_caepf_cno from empresas where id = v_emp) = '123456789012', '[T50] CEI gravado só com dígitos');

  insert into tecnicos (nome, telefone_e164, funcao, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Espelho PDF', '5579999995050', 'Técnico de campo', true, true, v_cpf, v_emp, false, v_mes - 60) returning id into v_tec;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Outro PDF', '5579999995051', true, true, pg_temp.cpf('505050502'), v_emp, false, v_mes - 60) returning id into v_tec2;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 950000 + k, v_tec, v_cpf, ((v_mes + 6) + h) at time zone 'America/Bahia', tp, 'ura', 'qa', md5(random()::text)
    from (values (1, time '14:00', 'entrada'), (2, time '23:30', 'saida')) x(k, h, tp);
  alter table ponto_marcacoes enable trigger user;

  -- conteúdo do art. 84: título, CEI, cargo, duração com a hora noturna reduzida, pré-assinalação conforme a empresa
  perform app_ponto_emitir_espelhos(v_mes, v_tec, true);
  select id, conteudo into v_id, c from ponto_espelhos where tecnico_id = v_tec and substituido_em is null;
  perform pg_temp.ok(c->>'documento' like 'Espelho de Ponto Eletrônico%' and c->'empregador'->>'cei_caepf_cno' = '123456789012'
                     and c->'trabalhador'->>'funcao' = 'Técnico de campo', '[T50] cabeçalho do art. 84: ' || (c - 'dias' - 'resumo' - 'avisos')::text);
  perform pg_temp.ok((c->'jornada'->>'pre_assinalado')::boolean = not (select exige_registro_intervalo from empresas where id = v_emp),
                     '[T50] pré-assinalação');
  r := (select x from jsonb_array_elements(c->'dias') x where x->>'data' = to_char(v_mes + 6, 'YYYY-MM-DD'));
  perform pg_temp.ok((r->>'duracao_min')::int > (r->>'trabalhado_min')::int, '[T50] duração com hora noturna reduzida: ' || coalesce(r::text, '-'));

  -- assinar pede o PDF; sem PDF, o app responde "gerando"
  v_tok := ponto_entrar(v_cpf, app_ponto_gerar_codigo(v_tec)->>'codigo')->>'token';
  r := ponto_assinar_espelho(v_tok, v_id, (select sha256 from ponto_espelhos where id = v_id), v_png, true);
  perform pg_temp.ok(r->>'pdf' = 'gerando' and (select pedidos from ponto_espelho_pdfs where espelho_id = v_id) = 1, '[T50] pedido do PDF: ' || r::text);
  perform pg_temp.ok(not (ponto_meu_espelho_pdf(v_tok, v_id)->>'pronto')::boolean, '[T50] PDF pronto antes de gerar');

  -- a Edge Function só entra com o token do Vault; só PDF; grava uma vez e não muda
  perform fn_segredo_gravar('ESPELHO_PDF_TOKEN', 'qa-token-pdf');
  v_ok := false;
  begin perform fn_ponto_espelho_pdf_dados('errado', v_id); exception when others then v_ok := sqlerrm like '%token%'; end;
  perform pg_temp.ok(v_ok, '[T50] dados com token errado');
  perform pg_temp.ok(fn_ponto_espelho_pdf_dados('qa-token-pdf', v_id)->>'assinatura_png' = v_png, '[T50] dados para o PDF');
  perform pg_temp.ok(fn_ponto_espelho_pdf_dados('qa-token-pdf', (select id from ponto_espelhos where tecnico_id = v_tec2 limit 1)) is null,
                     '[T50] dados de espelho não assinado');
  v_ok := false;
  begin perform fn_ponto_espelho_pdf_gravar('qa-token-pdf', v_id, convert_to(repeat('x', 2000), 'UTF8'));
  exception when others then v_ok := sqlerrm like '%não é um PDF%'; end;
  perform pg_temp.ok(v_ok, '[T50] arquivo que não é PDF aceito');
  r := fn_ponto_espelho_pdf_gravar('qa-token-pdf', v_id, v_pdf);
  perform pg_temp.ok((r->>'gravado')::boolean and r->>'sha256' = encode(sha256(v_pdf), 'hex'), '[T50] PDF gravado: ' || r::text);
  perform pg_temp.ok(fn_ponto_espelho_pdf_gravar('qa-token-pdf', v_id, v_pdf || '\x00'::bytea)->>'motivo' = 'ja_gerado', '[T50] PDF trocado');
  v_ok := false;
  begin update ponto_espelho_pdfs set pdf = v_pdf || '\x00'::bytea where espelho_id = v_id; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T50] PDF alterado');
  v_ok := false;
  begin delete from ponto_espelho_pdfs where espelho_id = v_id; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T50] PDF apagado');
  v_ok := false;
  begin truncate ponto_espelho_pdfs; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T50] PDFs apagados por truncate');
  perform pg_temp.ok((select enviar from ponto_espelho_pdfs where espelho_id = v_id), '[T50] pedido da assinatura marcado para entregar');
  perform pg_temp.ok(fn_ponto_espelho_pdf_varrer() = 0, '[T50] varredura sem pendência');

  -- cópia do funcionário (só a dele), do RH (com a permissão, registrada) e o hash na conferência pública
  r := ponto_meu_espelho_pdf(v_tok, v_id);
  perform pg_temp.ok((r->>'pronto')::boolean and decode(r->>'pdf', 'base64') = v_pdf and r->>'nome' like 'espelho-de-ponto-%.pdf', '[T50] cópia no app');
  v_tok2 := ponto_entrar(pg_temp.cpf('505050502'), app_ponto_gerar_codigo(v_tec2)->>'codigo')->>'token';
  v_ok := false;
  begin perform ponto_meu_espelho_pdf(v_tok2, v_id); exception when others then v_ok := sqlerrm like '%não encontrado%'; end;
  perform pg_temp.ok(v_ok, '[T50] PDF de outro funcionário');
  update conta_membros set rh_folhas = false where email = 'qa-admin@teste.local';
  v_ok := false;
  begin perform app_ponto_espelho_pdf(v_id); exception when others then v_ok := sqlerrm like '%cofre de folhas%'; end;
  perform pg_temp.ok(v_ok, '[T50] PDF sem a permissão do RH');
  update conta_membros set rh_folhas = true where email = 'qa-admin@teste.local';
  r := app_ponto_espelho_pdf(v_id);
  perform pg_temp.ok((r->>'pronto')::boolean and exists (select 1 from ponto_espelho_acessos where espelho_id = v_id and acao = 'pdf'),
                     '[T50] PDF no cofre do RH');
  perform pg_temp.ok(ponto_verificar_espelho((select codigo from ponto_espelhos where id = v_id))->>'pdf_sha256' = encode(sha256(v_pdf), 'hex'),
                     '[T50] hash do PDF na conferência pública');
  perform pg_temp.ok(not has_function_privilege('anon', 'fn_ponto_espelho_pdf_gravar(text,uuid,bytea)', 'execute')
                     and not has_function_privilege('authenticated', 'fn_ponto_espelho_pdf_dados(text,uuid)', 'execute')
                     and not has_function_privilege('anon', 'app_ponto_espelho_pdf(uuid)', 'execute')
                     and has_function_privilege('anon', 'ponto_meu_espelho_pdf(text,uuid)', 'execute'), '[T50] permissões');
end $$;

-- T51 comprovante do art. 79 em 48 horas e pedido com o tipo trocado barrado (migration 110, decisão 105) ----------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_cpf text := pg_temp.cpf('515151501');
  v_tec uuid; v_tok text; r jsonb; v_ok boolean; d date := current_date - 2;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Comprovante', '5579999995151', true, true, v_cpf, v_emp, false, current_date - 90) returning id into v_tec;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash) values
    (v_emp, 951001, v_tec, v_cpf, now() - interval '1 hour', 'entrada', 'ura', 'qa', repeat('a', 64)),
    (v_emp, 951002, v_tec, v_cpf, now() - interval '3 days', 'saida', 'ura', 'qa', repeat('b', 64)),
    (v_emp, 951003, v_tec, v_cpf, (d + time '12:00') at time zone 'America/Bahia', 'saida_almoco', 'ura', 'qa', repeat('c', 64));
  alter table ponto_marcacoes enable trigger user;
  v_tok := ponto_entrar(v_cpf, app_ponto_gerar_codigo(v_tec)->>'codigo')->>'token';

  r := ponto_meus_comprovantes(v_tok);
  perform pg_temp.ok(r @> '[{"nsr":951001}]' and not r @> '[{"nsr":951002}]', '[T51] só as últimas 48 horas: ' || r::text);
  perform pg_temp.ok(jsonb_array_length(ponto_meus_comprovantes(v_tok, 951001)) = 1, '[T51] filtro por NSR');
  r := (select x from jsonb_array_elements(r) x where (x->>'nsr')::int = 951001);
  perform pg_temp.ok(r->>'titulo' = 'Comprovante de Registro de Ponto do Trabalhador' and r->>'cpf' = v_cpf
                     and r->>'sha256' = repeat('a', 64) and r->>'hora' ~ '^\d{2}:\d{2}:\d{2}$' and r->>'cnpj' is not null,
                     '[T51] campos do art. 79: ' || r::text);

  -- saída do almoço já marcada no dia: pedir outra é recusado com a dica; a volta passa
  v_ok := false;
  begin perform fn_ponto_justificativa_criar(v_tec, 'esqueci_marcar', d, 'saida_almoco', '12:05', null, null, 'teste', 'app');
  exception when others then v_ok := sqlerrm like 'Você já tem%12:00%volta%'; end;
  perform pg_temp.ok(v_ok, '[T51] saída do almoço repetida aceita');
  perform fn_ponto_justificativa_criar(v_tec, 'esqueci_marcar', d, 'volta_almoco', '13:00', null, null, 'teste', 'app');
  v_ok := false;
  begin perform fn_ponto_justificativa_criar(v_tec, 'esqueci_marcar', d, 'volta_almoco', '13:10', null, null, 'teste', 'app');
  exception when others then v_ok := sqlerrm like 'Você já tem%13:00%'; end;
  perform pg_temp.ok(v_ok, '[T51] volta repetida com pedido pendente aceita');
end $$;

-- T52 o mês fecha 10 dias depois da emissão sem assinatura (migration 111, decisão 106) ---------------------------
do $$
declare
  v_emp uuid := (select v::uuid from qa where k = 'emp');
  v_mes date := date_trunc('month', current_date - interval '1 month')::date;
  v_png text := 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';
  v_cpf text := pg_temp.cpf('525252501');
  v_tec uuid; v_tok text; v_ok boolean; v_msg text;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  update config set valor = '' where chave = 'espelho_pdf_url';
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, admissao)
  values ('QA Prazo Espelho', '5579999995252', true, true, v_cpf, v_emp, false, v_mes - 60) returning id into v_tec;
  alter table ponto_marcacoes disable trigger user;
  insert into ponto_marcacoes (empresa_id, nsr, tecnico_id, cpf, momento, tipo, canal, hash_anterior, hash)
  select v_emp, 952000 + k, v_tec, v_cpf, ((v_mes + 6) + h) at time zone 'America/Bahia', tp, 'ura', 'qa', md5(random()::text)
    from (values (1, time '08:00', 'entrada'), (2, time '12:00', 'saida')) x(k, h, tp);
  alter table ponto_marcacoes enable trigger user;
  perform app_ponto_emitir_espelhos(v_mes, v_tec, true);
  -- dentro do prazo o abono passa
  perform app_ponto_abonar(v_tec, v_mes + 7, 'Abono dentro do prazo');
  -- emitido há 11 dias, sem assinatura: o mês está fechado
  alter table ponto_espelhos disable trigger user;
  update ponto_espelhos set emitido_em = now() - interval '11 days' where tecnico_id = v_tec and substituido_em is null;
  alter table ponto_espelhos enable trigger user;
  v_ok := false;
  begin perform app_ponto_abonar(v_tec, v_mes + 8, 'Abono fora do prazo');
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm like '%está fechado%passaram 10 dias%'; end;
  perform pg_temp.ok(v_ok, '[T52] abono depois do prazo: ' || coalesce(v_msg, 'aceito'));
  -- a assinatura continua possível (ciência)
  v_tok := ponto_entrar(v_cpf, app_ponto_gerar_codigo(v_tec)->>'codigo')->>'token';
  perform ponto_assinar_espelho(v_tok, e.id, e.sha256, v_png, true) from ponto_espelhos e where e.tecnico_id = v_tec and e.substituido_em is null;
  perform pg_temp.ok((select assinado_em from ponto_espelhos where tecnico_id = v_tec and substituido_em is null) is not null,
                     '[T52] assinatura depois do prazo');
  perform pg_temp.ok(fn_ponto_espelho_prazo_dias() = 10, '[T52] prazo padrão');
end $$;

-- T53 pedido de código avisa CPF não encontrado e WhatsApp não autorizado, até 3 vezes por IP (migration 113) -------
do $$
declare
  v_r jsonb; v_cpf text := pg_temp.cpf('535353501');
begin
  perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.53"}', true);
  v_r := ponto_pedir_codigo('123');
  perform pg_temp.ok(v_r->>'ok' = 'false' and v_r->>'mensagem' like 'CPF inválido%', '[T53] CPF inválido avisado: ' || v_r::text);
  v_r := ponto_pedir_codigo(v_cpf);
  perform pg_temp.ok(v_r->>'ok' = 'false' and v_r->>'mensagem' like 'CPF não encontrado%', '[T53] CPF não encontrado: ' || v_r::text);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf) values ('QA Sem Opt-in', '5579999995353', true, false, v_cpf);
  v_r := ponto_pedir_codigo(v_cpf);
  perform pg_temp.ok(v_r->>'mensagem' like '%ainda não foi autorizado%', '[T53] WhatsApp não autorizado: ' || v_r::text);
  perform ponto_pedir_codigo(pg_temp.cpf('535353502'));
  -- 4º aviso do mesmo IP na hora: volta a resposta única
  v_r := ponto_pedir_codigo(pg_temp.cpf('535353503'));
  perform pg_temp.ok(v_r->>'ok' = 'true' and v_r->>'mensagem' like 'Se o CPF estiver cadastrado%', '[T53] teto de avisos por IP: ' || v_r::text);
  -- teto geral de avisos na hora: volta a resposta única para qualquer IP
  perform set_config('request.headers', '{"cf-connecting-ip":"2001:db8:53::1"}', true);
  insert into config (chave, valor) values ('ponto_max_avisos_hora', '3')
    on conflict (chave) do update set valor = excluded.valor;
  v_r := ponto_pedir_codigo(pg_temp.cpf('535353505'));
  perform pg_temp.ok(v_r->>'ok' = 'true', '[T53] teto geral de avisos: ' || v_r::text);
  -- sem IP: resposta única
  perform set_config('request.headers', '{}', true);
  v_r := ponto_pedir_codigo(pg_temp.cpf('535353504'));
  perform pg_temp.ok(v_r->>'ok' = 'true', '[T53] sem IP, resposta única');
end $$;

-- T54 "Recebi o código do meu gestor" avisa CPF inválido e não encontrado, com o mesmo freio (migration 114) --------
do $$
declare v_r jsonb;
begin
  perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.54"}', true);
  delete from config where chave = 'ponto_max_avisos_hora';
  v_r := ponto_entrar('123', '123456');
  perform pg_temp.ok(v_r->>'erro' like 'CPF inválido%', '[T54] CPF inválido: ' || v_r::text);
  v_r := ponto_entrar(pg_temp.cpf('545454501'), '123456');
  perform pg_temp.ok(v_r->>'erro' like 'CPF não encontrado%', '[T54] CPF não encontrado: ' || v_r::text);
  perform ponto_entrar(pg_temp.cpf('545454502'), '123456');
  perform ponto_entrar(pg_temp.cpf('545454503'), '123456');
  v_r := ponto_entrar(pg_temp.cpf('545454504'), '123456');
  perform pg_temp.ok(v_r->>'erro' like 'Não foi possível entrar%', '[T54] teto de avisos por IP: ' || v_r::text);
  -- CPF ativo com código errado: resposta genérica (não revela nada); e a cota é a mesma do pedido de código
  perform set_config('request.headers', '{"cf-connecting-ip":"203.0.113.55"}', true);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf) values ('QA Entrar', '5579999995454', true, true, pg_temp.cpf('545454505'));
  v_r := ponto_entrar(pg_temp.cpf('545454505'), '000000');
  perform pg_temp.ok(v_r->>'erro' like 'Não foi possível entrar%', '[T54] CPF ativo, código errado: ' || v_r::text);
  perform ponto_pedir_codigo(pg_temp.cpf('545454506'));
  perform ponto_pedir_codigo(pg_temp.cpf('545454507'));
  perform ponto_pedir_codigo(pg_temp.cpf('545454508'));
  v_r := ponto_entrar(pg_temp.cpf('545454509'), '123456');
  perform pg_temp.ok(v_r->>'erro' like 'Não foi possível entrar%', '[T54] cota compartilhada com o pedido de código: ' || v_r::text);
end $$;

-- T57 multiempresa F2a: conta da sessão (asserções) e vazamento A × B gerado do catálogo (relatório) ----------------
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := gen_random_uuid();
  v_c uuid := gen_random_uuid();
  v_ok boolean; v_msg text; v_r jsonb;
begin
  insert into contas (id, nome) values (v_b, 'QA Conta B'), (v_c, 'QA Conta C');
  -- F3d (126): a trava da 117 saiu; conta de cliente aceita membro
  -- usuário só da conta B
  insert into conta_membros (conta_id, email, nome, papel) values (v_b, 'qa-b@teste.local', 'QA B', 'admin');
  -- usuário nas contas 1 e B
  insert into conta_membros (conta_id, email, nome, papel) values (v_a, 'qa-ab@teste.local', 'QA AB', 'gestor');
  insert into conta_membros (conta_id, email, papel) values (v_b, 'qa-ab@teste.local', 'leitura');
  perform set_config('request.headers', '{}', true);

  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(fn_conta_atual() = v_a, '[T57] usuário da conta 1 cai na conta 1');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(fn_conta_atual() = v_b, '[T57] usuário da conta B cai na conta B');
  perform pg_temp.ok(app_exigir(array['admin']) = 'qa-b@teste.local', '[T57] admin da conta B passa no app_exigir');
  v_r := app_meu_acesso();
  perform pg_temp.ok(jsonb_array_length(v_r->'contas') = 1 and v_r->'contas'->0->>'id' = v_b::text, '[T57] contas do usuário: ' || v_r::text);
  -- conta desativada: sem conta, sem acesso
  update contas set ativa = false where id = v_b;
  v_ok := false;
  begin perform app_exigir(array['admin']); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok and fn_conta_atual() is null, '[T57] conta desativada nega');
  update contas set ativa = true where id = v_b;
  -- pedir conta de que não é membro
  perform set_config('request.headers', json_build_object('x-conta', v_c)::text, true);
  v_ok := false;
  begin perform fn_conta_atual(); exception when others then v_msg := sqlerrm; v_ok := sqlerrm = 'Sem acesso a esta conta.'; end;
  perform pg_temp.ok(v_ok, '[T57] conta de que não é membro: ' || coalesce(v_msg, 'aceita'));
  perform set_config('request.headers', '{"x-conta":"nao-e-uuid"}', true);
  v_ok := false;
  begin perform fn_conta_atual(); exception when others then v_ok := sqlerrm = 'Conta inválida.'; end;
  perform pg_temp.ok(v_ok, '[T57] cabeçalho inválido');
  -- usuário de duas contas: sem cabeçalho pede escolha; com cabeçalho, o papel é o daquela conta
  perform set_config('request.jwt.claims', '{"email":"qa-ab@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{}', true);
  v_ok := false;
  begin perform fn_conta_atual(); exception when others then v_ok := sqlerrm = 'Escolha a conta para continuar.'; end;
  perform pg_temp.ok(v_ok, '[T57] duas contas sem escolha');
  perform set_config('request.headers', json_build_object('x-conta', v_a)::text, true);
  perform pg_temp.ok(app_exigir(array['gestor']) is not null, '[T57] gestor na conta 1');
  perform set_config('request.headers', json_build_object('x-conta', v_b)::text, true);
  v_ok := false;
  begin perform app_exigir(array['admin', 'gestor']); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T57] só leitura na conta B');
  insert into qa values ('conta_b', v_b::text);
  perform set_config('request.headers', '{}', true);
end $$;

-- relatório: o admin da conta B chama toda app_* com argumentos da conta A (cada chamada desfeita). Vaza quem devolve
-- identificador ou nome da conta A, ou muda dado dela. Vira exigência quando as famílias da F2 estiverem reescritas.
-- Sequências (nextval) não voltam no rollback: na homologação a numeração pode pular, sem efeito.
-- Retrato do dado da conta A: muda se alguma chamada da conta B escrever nela
create function pg_temp.t57_estado(v_a uuid) returns text language sql as $f$
  select md5(concat_ws('|',
    (select string_agg(t::text, ',' order by t.id) from interno.tecnicos t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.empresas t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.locais t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.escalas t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.documentos t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.email) from interno.conta_membros t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.ponto_justificativas t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.ponto_ajustes t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.times t where conta_id = v_a),
    (select count(*)::text from interno.ponto_marcacoes where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.ponto_abonos t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.ponto_espelhos t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.ponto_he_autorizacoes t where conta_id = v_a),
    (select string_agg(t.id::text, ',' order by t.id) from interno.ponto_justificativa_anexos t where conta_id = v_a),
    (select string_agg(t::text, ',' order by t.id) from interno.ponto_codigos t where conta_id = v_a),
    (select count(*)::text from interno.ponto_folha_fechamentos where conta_id = v_a),
    (select count(*)::text from interno.ponto_espelho_acessos where conta_id = v_a),
    (select count(*)::text from interno.ponto_anexo_acessos where conta_id = v_a)))
$f$;
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  f record; a record;
  v_args text[]; v_val text; v_tab text; v_res text; v_hash text; v_antes text; v_feito boolean; v_mudou boolean;
  v_marcas text[];
  v_le text[] := '{}'; v_escreve text[] := '{}'; v_recusa int := 0; v_limpa int := 0;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{}', true);
  v_marcas := array(
    select id::text from tecnicos where conta_id = v_a union all select nome from tecnicos where conta_id = v_a and length(nome) > 5
    union all select id::text from empresas where conta_id = v_a union all select id::text from locais where conta_id = v_a
    union all select nome from locais where conta_id = v_a and length(nome) > 5 union all select id::text from escalas where conta_id = v_a
    union all select cpf from tecnicos where conta_id = v_a and cpf is not null
    union all select cnpj from empresas where conta_id = v_a and cnpj is not null
    union all select id::text from ponto_marcacoes where conta_id = v_a union all select id::text from ponto_espelhos where conta_id = v_a
    union all select id::text from ponto_justificativas where conta_id = v_a union all select id::text from ponto_abonos where conta_id = v_a
    union all select id::text from ponto_he_autorizacoes where conta_id = v_a);
  v_antes := pg_temp.t57_estado(v_a);
  for f in select p.oid, p.proname, p.proargnames, p.proargtypes::oid[] as tipos
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname like 'app\_%'
              and p.proname not in ('app_exigir', 'app_email', 'app_meu_acesso')
            order by p.proname loop
    v_args := '{}';
    for a in select x.nome, x.tipo from unnest(f.proargnames, f.tipos) as x(nome, tipo) loop
      v_tab := case
        when a.nome in ('p_tecnico', 'p_alvo_id') or a.nome = 'p_tecnicos' then 'tecnicos'
        when a.nome = 'p_local' then 'locais'   when a.nome = 'p_empresa' then 'empresas'
        when a.nome = 'p_escala' then 'escalas' when a.nome = 'p_documento' then 'documentos'
        when a.nome = 'p_time' then 'times'     when a.nome = 'p_habilidade' then 'habilidades'
        when a.nome = 'p_carga' then 'cargas_horarias' when a.nome = 'p_tipo' then 'tipos_atividade'
        when a.nome = 'p_marcacao' then 'ponto_marcacoes' when a.nome = 'p_justificativa' then 'ponto_justificativas'
        when a.nome = 'p_ajuste' then 'ponto_ajustes' when a.nome = 'p_abono' then 'ponto_abonos'
        when a.nome = 'p_espelho' then 'ponto_espelhos' when a.nome = 'p_anexo' then 'ponto_justificativa_anexos'
        when a.nome = 'p_id' then case
          when f.proname = 'app_ponto_decidir' then 'ponto_justificativas'
          when f.proname = 'app_ponto_he_decidir' then 'ponto_he_autorizacoes'
          when f.proname ~ '^app_ponto_espelho' then 'ponto_espelhos'
          when f.proname ~ 'tecnico' then 'tecnicos' when f.proname ~ 'local' then 'locais'
          when f.proname ~ 'empresa' then 'empresas' when f.proname ~ 'escala' then 'escalas'
          when f.proname ~ 'documento' then 'documentos' when f.proname ~ 'time' then 'times'
          when f.proname ~ 'habilidade' then 'habilidades' when f.proname ~ 'carga' then 'cargas_horarias'
          when f.proname ~ 'tipo' then 'tipos_atividade' else 'tecnicos' end
        end;
      if v_tab is not null then
        -- no ponto, o funcionário da conta A com mais marcações (o de menor id pode não ter ponto)
        if v_tab = 'tecnicos' and f.proname ~ '^app_ponto_' then
          select m.tecnico_id::text into v_val from ponto_marcacoes m where m.conta_id = v_a group by 1 order by count(*) desc limit 1;
        else
          execute format('select id::text from interno.%I where conta_id = $1 order by id limit 1', v_tab) into v_val using v_a;
        end if;
        if a.tipo = 'uuid[]'::regtype and v_val is not null then v_val := '{' || v_val || '}'; end if;
      else
        v_val := case
          when a.tipo = 'date'::regtype then case
            -- período dentro dos tetos (62 dias no ponto) e competência fechada com espelho, para a recusa ser pela conta
            when a.nome in ('p_ate', 'p_fim') then current_date::text
            when a.nome in ('p_mes', 'p_competencia') then case when f.proname ~ '^app_ponto_'
              then (select competencia::text from ponto_espelhos where conta_id = v_a order by competencia desc limit 1)
              else date_trunc('month', current_date)::date::text end
            when a.nome in ('p_de', 'p_inicio') then (current_date - 40)::text
            else current_date::text end
          when a.tipo = 'time'::regtype then case when a.nome = 'p_fim' then '17:00' else '08:00' end
          when a.tipo = 'boolean'::regtype then 'false'
          when a.tipo in ('integer'::regtype, 'bigint'::regtype, 'numeric'::regtype) then '1'
          when a.tipo = 'jsonb'::regtype then '{}'
          when a.tipo = 'text[]'::regtype then '{}'
          when a.tipo = 'text'::regtype then case
            when a.nome = 'p_email' then 'qa-admin@teste.local' when a.nome = 'p_papel' then 'leitura'
            else 'QA T57 texto de teste suficiente' end
          end;
      end if;
      v_args := v_args || format('%I => %s', a.nome,
        case when v_val is null then format('null::%s', format_type(a.tipo, null))
             else format('%L::%s', v_val, format_type(a.tipo, null)) end);
    end loop;
    v_res := null; v_feito := false; v_mudou := false;
    begin
      execute format('select (%s(%s))::text', f.proname, array_to_string(v_args, ', ')) into v_res;
      v_feito := true;
      v_hash := pg_temp.t57_estado(v_a);
      v_mudou := v_hash <> v_antes;
      raise exception 'qa_desfaz_t57';
    exception when others then
      if sqlerrm <> 'qa_desfaz_t57' then v_feito := false; end if;
    end;
    if not v_feito then
      v_recusa := v_recusa + 1;
    elsif v_mudou then
      v_escreve := v_escreve || f.proname::text;
    elsif v_res is not null and exists (select 1 from unnest(v_marcas) m where strpos(v_res, m) > 0) then
      v_le := v_le || f.proname::text;
    else
      v_limpa := v_limpa + 1;
    end if;
  end loop;
  raise notice '[T57] vazamento por escrita (%): %', cardinality(v_escreve), array_to_string(v_escreve, ', ');
  raise notice '[T57] vazamento por leitura (%): %', cardinality(v_le), array_to_string(v_le, ', ');
  raise notice '[T57] recusaram: %, sem dado da conta A: % (relatório; vira exigência ao fim da F2)', v_recusa, v_limpa;
  -- exigência (docs/multiempresa-f2.md): desde a F2e nenhuma app_* vaza, e função nova de qualquer família entra coberta
  perform pg_temp.ok(cardinality(v_escreve || v_le) = 0,
    '[T57] vazamento entre contas: ' || array_to_string(v_escreve || v_le, ', '));
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform set_config('request.headers', '{}', true);
end $$;

-- T58 multiempresa F2b: a conta B cadastra e vê só o que é dela; a conta 1 não vê a B (migration 118) ---------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_emp_a uuid := (select v::uuid from qa where k = 'emp');
  v_emp uuid; v_tec uuid; v_hab uuid; v_ok boolean; v_msg text; v_nome_hab text;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_emp := app_salvar_empresa(jsonb_build_object('cnpj', '58058058000176', 'razao_social', 'QA Empresa B'));
  perform pg_temp.ok((select conta_id from empresas where id = v_emp) = v_b, '[T58] empresa nasce na conta B');
  v_tec := app_salvar_tecnico(jsonb_build_object('nome', 'QA Técnico B', 'funcao', 'Técnico', 'telefone_e164', '5571900005801',
                                                 'empresa_id', v_emp));
  perform pg_temp.ok((select conta_id from tecnicos where id = v_tec) = v_b, '[T58] técnico nasce na conta B');
  -- equipe preenchida cria o time na conta da empresa (gatilho fn_tecnico_time)
  perform app_salvar_tecnico(jsonb_build_object('id', v_tec, 'nome', 'QA Técnico B', 'funcao', 'Técnico',
                                                'telefone_e164', '5571900005801', 'empresa_id', v_emp, 'equipe', 'QA Time B'));
  perform pg_temp.ok((select x.conta_id from times x join tecnicos t on t.time_id = x.id where t.id = v_tec) = v_b
                     and exists (select 1 from app_times() where nome = 'QA Time B'), '[T58] time da equipe nasce na conta B');
  -- habilidade com o mesmo nome de uma da conta 1: unicidade por conta
  insert into habilidades (conta_id, nome) values ('00000000-0000-0000-0000-000000000001', 'QA Habilidade T58');
  v_hab := app_salvar_habilidade(jsonb_build_object('nome', 'QA Habilidade T58'));
  perform pg_temp.ok((select conta_id from habilidades where id = v_hab) = v_b, '[T58] mesmo nome em outra conta');
  perform pg_temp.ok((select count(*) from app_tecnicos()) = 1 and (select count(*) from app_empresas()) = 1,
                     '[T58] conta B vê só os próprios cadastros');
  -- técnico da conta B numa empresa da conta 1: recusado
  v_ok := false;
  begin perform app_salvar_tecnico(jsonb_build_object('nome', 'QA X', 'funcao', 'Técnico', 'telefone_e164', '5571900005802',
                                                      'empresa_id', v_emp_a));
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm = 'Empresa não encontrada.'; end;
  perform pg_temp.ok(v_ok, '[T58] empresa de outra conta: ' || coalesce(v_msg, 'aceita'));
  -- usuário por conta: T64 (migration 124)
  -- a conta 1 não vê a B
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not exists (select 1 from app_tecnicos() where id = v_tec)
                     and not exists (select 1 from app_empresas() where id = v_emp), '[T58] conta 1 não vê a conta B');
  v_ok := false;
  begin perform app_salvar_habilidade(jsonb_build_object('id', v_hab, 'nome', 'QA invadida'));
  exception when others then v_ok := sqlerrm = 'Habilidade não encontrada.'; end;
  perform pg_temp.ok(v_ok, '[T58] conta 1 não altera habilidade da B');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T59 multiempresa F2c: programação da conta B herda a conta e fica isolada (migration 119) ----------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tec_a uuid := (select v::uuid from qa where k = 'tec1');
  v_tec uuid; v_loc uuid; v_esc uuid; v_ok boolean; v_msg text;
  -- quarta-feira da semana que vem: dia útil sempre (com "hoje + 3" o teste falhava quando caía no domingo)
  v_dia date := current_date + ((3 - extract(dow from current_date)::int + 7) % 7) + 7;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  select id into v_tec from tecnicos where conta_id = v_b and nome = 'QA Técnico B';
  v_loc := app_salvar_local(jsonb_build_object('nome', 'QA Local B'));
  select escala_id into v_esc from app_criar_escalas(array[v_tec], v_loc, v_dia, '09:00', 'QA tarefa B', 240, 'normal', false);
  perform pg_temp.ok(v_esc is not null and (select conta_id from escalas where id = v_esc) = v_b, '[T59] escala nasce na conta B');
  perform pg_temp.ok(not exists (select 1 from escala_eventos where escala_id = v_esc and conta_id <> v_b),
                     '[T59] eventos da escala herdam a conta B');
  perform pg_temp.ok((select count(*) from app_escalas(v_dia, v_dia)) = 1, '[T59] conta B vê só a própria programação');
  perform pg_temp.ok((select jsonb_array_length(app_pendencias(v_dia)->'sem_escala')) = 0
                     and (app_pendencias(v_dia)->>'total_tecnicos')::int = 1, '[T59] pendências só da conta B');
  -- técnico da conta 1 numa programação da B: recusado
  v_ok := false;
  begin perform app_criar_escalas(array[v_tec_a], v_loc, v_dia, '10:00', 'QA invasão', 240, 'normal', false);
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm = 'Técnico não encontrado.'; end;
  perform pg_temp.ok(v_ok, '[T59] técnico de outra conta: ' || coalesce(v_msg, 'aceito'));
  -- termo da carga cita razão social e CNPJ: empresa de outra conta recusada
  v_ok := false;
  begin perform app_carga_validar(jsonb_build_object('empresa_id', (select v::uuid from qa where k = 'emp'), 'nome', 'QA',
                                                     'tipo', 'semanal', 'minutos', jsonb_build_array(480,480,480,480,480,0,0)));
  exception when others then v_ok := sqlerrm = 'Empresa não encontrada.'; end;
  perform pg_temp.ok(v_ok, '[T59] termo de carga com empresa de outra conta');
  -- a conta 1 não vê nem remove a programação da B
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not exists (select 1 from app_escalas(v_dia, v_dia) where id = v_esc), '[T59] conta 1 não vê a B');
  v_ok := false;
  begin perform app_remover_escala(v_esc); exception when others then v_ok := sqlerrm = 'Programação não encontrada.'; end;
  perform pg_temp.ok(v_ok, '[T59] conta 1 não remove programação da B');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T60 multiempresa F2d: documentos e Storage por conta (migration 120) ---------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tec_a uuid := (select v::uuid from qa where k = 'tec1');
  v_tec uuid; v_doc uuid; v_ok boolean; v_msg text;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  select id into v_tec from tecnicos where conta_id = v_b and nome = 'QA Técnico B';
  v_doc := app_registrar_documento(jsonb_build_object('tecnico_id', v_tec, 'caminho', v_tec || '/qa.pdf', 'nome_arquivo', 'qa.pdf'));
  perform pg_temp.ok((select conta_id from documentos where id = v_doc) = v_b, '[T60] documento nasce na conta B');
  perform pg_temp.ok(app_pode_gerir_documento(v_tec || '/qa.pdf') and not app_pode_gerir_documento(v_tec_a || '/x.pdf'),
                     '[T60] Storage: só arquivo de técnico da conta');
  v_ok := false;
  begin perform app_registrar_documento(jsonb_build_object('tecnico_id', v_tec, 'caminho', v_tec_a || '/x.pdf'));
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm = 'Caminho do arquivo inválido.'; end;
  perform pg_temp.ok(v_ok, '[T60] registro apontando para pasta de outro técnico: ' || coalesce(v_msg, 'aceito'));
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not app_pode_gerir_documento(v_tec || '/qa.pdf')
                     and app_documentos(v_tec) = '[]'::jsonb, '[T60] conta 1 não vê documento nem arquivo da B');
  v_ok := false;
  begin perform app_excluir_documento(v_doc); exception when others then v_ok := sqlerrm = 'Documento não encontrado.'; end;
  perform pg_temp.ok(v_ok, '[T60] conta 1 não apaga documento da B');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T61 multiempresa F2e: ponto do painel por conta (migration 121) --------------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tec_a uuid := (select v::uuid from qa where k = 'tec1');
  v_emp_a uuid := (select v::uuid from qa where k = 'emp');
  v_jus_a uuid := (select id from ponto_justificativas where conta_id <> (select v::uuid from qa where k = 'conta_b') limit 1);
  v_tec uuid; v_ok boolean; v_msg text; v_loc_b uuid; v_emp_b uuid; r jsonb;
begin
  select id, empresa_id into v_tec, v_emp_b from tecnicos where conta_id = v_b and nome = 'QA Técnico B';
  update tecnicos set cpf = pg_temp.cpf('580580581'), opt_in = false where id = v_tec;
  -- marcação da conta B em cima da obra da conta A: o local de referência é o da B (o local entra no hash)
  insert into locais (nome, ativo, latitude, longitude, raio_m, conta_id)
  values ('QA Local B com área', true, -12.950000, -38.450000, 150, v_b) returning id into v_loc_b;
  perform set_config('request.jwt.claims', '', true);   -- o app do ponto não tem sessão do painel
  r := fn_ponto_registrar(v_tec, 'entrada', 'app', -12.900000, -38.400000, 10, '{}');
  perform pg_temp.ok((select local_id = v_loc_b and not dentro_area and conta_id = v_b from ponto_marcacoes where id = (r->>'marcacao_id')::uuid)
                     and r->>'local' = 'QA Local B com área', '[T61] marcação da B: local e conta da B, fora da área da obra da A');
  perform pg_temp.ok((select conta_id from ponto_nsr where empresa_id = v_emp_b) = v_b, '[T61] NSR da empresa B herda a conta B');
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform app_ponto_gerar_codigo(v_tec);
  perform pg_temp.ok((select bool_and(conta_id = v_b) from ponto_codigos where tecnico_id = v_tec), '[T61] código do ponto herda a conta B');
  perform pg_temp.ok((select count(*) from app_ponto_hoje()) = 1
                     and (select count(*) from app_ponto_acompanhamento(current_date - 5, current_date)) = 1
                     and not exists (select 1 from app_ponto_espelho(current_date - 5, current_date) e where e.tecnico_id <> v_tec),
                     '[T61] conta B vê só o próprio ponto');
  v_ok := false;
  begin perform app_ponto_ajustar(v_tec_a, 'desconsiderar', 'motivo suficiente aqui', p_marcacao => (select id from ponto_marcacoes where tecnico_id = v_tec_a limit 1));
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm = 'Funcionário não encontrado.'; end;
  perform pg_temp.ok(v_ok, '[T61] ajuste em funcionário de outra conta: ' || coalesce(v_msg, 'aceito'));
  v_ok := false;
  begin perform app_ponto_verificar(v_emp_a); exception when others then v_ok := sqlerrm = 'Empresa não encontrada.'; end;
  perform pg_temp.ok(v_ok, '[T61] cadeia de NSR de empresa de outra conta');
  v_ok := false;
  begin perform app_ponto_afd(v_emp_a, current_date - 5, current_date);
  exception when others then v_ok := sqlerrm = 'Empresa empregadora não encontrada.'; end;
  perform pg_temp.ok(v_ok, '[T61] AFD de empresa de outra conta');
  perform pg_temp.ok((app_ponto_verificar(v_emp_b)->>'integra')::boolean, '[T61] cadeia de NSR da empresa B íntegra');
  perform pg_temp.ok(v_jus_a is not null, '[T61] há pedido da conta A para o teste');
  v_ok := false;
  begin perform app_ponto_decidir(v_jus_a, false, 'Negativa de teste da conta B');
  exception when others then v_ok := sqlerrm = 'Pedido não encontrado.'; end;
  perform pg_temp.ok(v_ok, '[T61] pedido de outra conta');
  -- a conta 1 não vê nem gera código para o funcionário da B
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not exists (select 1 from app_ponto_hoje() h where h.tecnico_id = v_tec), '[T61] conta 1 não vê o ponto da B');
  v_ok := false;
  begin perform app_ponto_gerar_codigo(v_tec); exception when others then v_ok := sqlerrm = 'Técnico não encontrado.'; end;
  perform pg_temp.ok(v_ok, '[T61] conta 1 não gera código para funcionário da B');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T62 multiempresa F2f-1: motor por conta (migration 122) -------------------------------------------------------------------
create or replace function fn_wa_texto(p_telefone text, p_texto text) returns bigint language sql as $$
  insert into qa values ('w62:' || p_telefone, p_texto) on conflict (k) do update set v = qa.v || ' | ' || excluded.v;
  select 0::bigint $$;
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_emp_b uuid := (select empresa_id from tecnicos where conta_id = (select v::uuid from qa where k = 'conta_b') and nome = 'QA Técnico B');
  v_tec uuid; v_n int; v_ok boolean;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, perfil_teste, is_supervisor, empresa_id, conta_id) values
    ('QA Sup Conta B', '5571900006201', true, true, true, true, v_emp_b, v_b),
    ('QA Sup Conta B sem empresa', '5571900006202', true, true, true, true, null, v_b);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, perfil_teste, conta_id)
  values ('QA Func B sem empresa', '5571900006203', true, true, true, v_b) returning id into v_tec;
  -- funcionário sem empresa: só supervisores da mesma conta
  v_n := fn_avisar_supervisores('QA T62 aviso', v_tec);
  perform pg_temp.ok(v_n = 2 and exists (select 1 from qa where k = 'w62:5571900006201')
                     and exists (select 1 from qa where k = 'w62:5571900006202')
                     and not exists (select 1 from qa q join tecnicos t on 'w62:' || t.telefone_e164 = q.k where t.conta_id = v_a),
                     '[T62] aviso de funcionário sem empresa só na conta dele: ' || v_n);
  -- por conta, sem empresa nem funcionário: só a conta pedida
  v_n := fn_avisar_supervisores('QA T62 conta', null, null, v_b);
  perform pg_temp.ok(v_n = 2, '[T62] aviso por conta: ' || v_n);
  -- registro de alertas: a conta vem do funcionário no tipo; o mesmo aviso do dia existe em cada conta
  insert into alertas_enviados (tipo, data_ref, enviado) values ('ponto_almoco_' || v_tec, current_date, true);
  perform pg_temp.ok((select conta_id from alertas_enviados where tipo = 'ponto_almoco_' || v_tec) = v_b, '[T62] alerta herda a conta do funcionário');
  insert into alertas_enviados (conta_id, tipo, data_ref, enviado) values (v_b, 'qa_t62', current_date, true), (v_a, 'qa_t62', current_date, true);
  perform pg_temp.ok((select count(*) from alertas_enviados where tipo = 'qa_t62') = 2, '[T62] aviso do dia por conta');
  -- empresa no tipo: a conta vem da empresa
  insert into alertas_enviados (tipo, data_ref, enviado) values ('ponto_parados_' || v_emp_b, current_date, true);
  perform pg_temp.ok((select conta_id from alertas_enviados where tipo = 'ponto_parados_' || v_emp_b) = v_b, '[T62] alerta herda a conta da empresa');
  -- alerta da plataforma (teto do app do ponto) só à operadora: supervisor real (sem perfil de teste) da conta B não recebe
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, perfil_teste, is_supervisor, empresa_id, conta_id)
  values ('QA Sup Conta B real', '5571900006204', true, true, false, true, v_emp_b, v_b);
  delete from qa where k like 'evo:%';
  perform fn_ponto_alerta_teto('qa62');
  perform pg_temp.ok(not exists (select 1 from qa where k = 'evo:5571900006204'), '[T62] teto do ponto não vai a cliente');
  -- papel na conta para Edge Functions
  perform pg_temp.ok(fn_papel_na_conta_de('qa-b@teste.local') = 'admin' and fn_papel_na_conta_de('ninguem@teste.local') is null
                     and fn_papel_na_conta_de('qa-b@teste.local', v_b::text) = 'admin',
                     '[T62] papel na conta pelo e-mail do token');
  v_ok := false;
  begin perform fn_papel_na_conta_de('qa-b@teste.local', v_a::text); exception when others then v_ok := sqlerrm = 'Sem acesso a esta conta.'; end;
  perform pg_temp.ok(v_ok, '[T62] papel em conta de que não é membro');
  -- não mexe na sessão: quem chama continua com a própria identidade
  perform pg_temp.ok(auth.jwt() ->> 'email' = 'qa-admin@teste.local', '[T62] papel por e-mail não troca a sessão: ' || coalesce(auth.jwt() ->> 'email', 'nula'));
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
  perform set_config('request.headers', '{}', true);
end $$;

-- T63 multiempresa F2f-2a: o banco recusa referência entre contas, mesmo sem passar pelas funções (migration 123) ----
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_loc_a uuid := (select v::uuid from qa where k = 'loc');
  v_tec_b uuid := (select id from tecnicos where conta_id = (select v::uuid from qa where k = 'conta_b') and nome = 'QA Técnico B');
  v_ok boolean := false; v_n int;
begin
  -- sem sessão (como o cron): quem recusa é a chave composta; com sessão, a herança recusa antes (T66)
  perform set_config('request.jwt.claims', '', true);
  -- escala da conta B (herda do técnico) com local da conta A: a chave composta recusa
  begin
    insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
    values (v_tec_b, v_loc_a, current_date + 5, time '09:00', 'QA T63', 'rascunho', 'qa');
  exception when foreign_key_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T63] escala da conta B com local da conta A recusada pelo banco');
  -- catálogo: toda chave entre tabelas de conta inclui a conta (exceto o catálogo de motivos do ponto)
  select count(*) into v_n
    from pg_constraint c join pg_class cl on cl.oid = c.conrelid join pg_class pc on pc.oid = c.confrelid
   where c.contype = 'f' and cl.relnamespace = 'interno'::regnamespace and pc.relname not in ('contas', 'ponto_motivos')
     and exists (select 1 from pg_attribute a where a.attrelid = c.conrelid and a.attname = 'conta_id')
     and exists (select 1 from pg_attribute a where a.attrelid = c.confrelid and a.attname = 'conta_id')
     and not exists (select 1 from pg_attribute a where a.attrelid = c.conrelid and a.attnum = any(c.conkey) and a.attname = 'conta_id');
  perform pg_temp.ok(v_n = 0, '[T63] chave entre tabelas de conta sem a conta: ' || v_n);
  -- exclusão com set null zera só a coluna, nunca a conta
  select count(*) into v_n from pg_constraint c
   where c.contype = 'f' and c.connamespace = 'interno'::regnamespace and c.confdeltype = 'n'
     and c.conname like '%\_conta\_fkey' and (c.confdelsetcols is null or array_length(c.confdelsetcols, 1) <> 1);
  perform pg_temp.ok(v_n = 0, '[T63] set null que zeraria a conta: ' || v_n);
  -- acompanhamento do ponto com plano novo a cada chamada
  perform pg_temp.ok(exists (select 1 from pg_proc where proname = 'app_ponto_acompanhamento'
                                    and 'plan_cache_mode=force_custom_plan' = any(proconfig)),
                     '[T63] acompanhamento sem plan_cache_mode');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated"}', true);
end $$;

-- T64 multiempresa F3a: usuário do painel por conta (migration 124) ---------------------------------------------------
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_r jsonb; v_ok boolean; v_msg text;
begin
  update conta_membros set ve_saude = true, rh_folhas = true where conta_id = v_a and email = 'qa-ab@teste.local';
  perform set_config('request.jwt.claims', '{"email":"qa-ab@teste.local","role":"authenticated","aal":"aal2"}', true);
  -- sem escolha: lista para escolher, sem papel e sem permissão
  perform set_config('request.headers', '{}', true);
  v_r := app_meu_acesso();
  perform pg_temp.ok(v_r->>'papel' is null and v_r->>'conta' is null and jsonb_array_length(v_r->'contas') = 2
                     and not (v_r->>'ve_saude')::boolean, '[T64] duas contas sem escolha: ' || v_r::text);
  perform set_config('request.headers', json_build_object('x-conta', v_a)::text, true);
  v_r := app_meu_acesso();
  perform pg_temp.ok(v_r->>'papel' = 'gestor' and v_r->>'conta' = v_a::text and (v_r->>'ve_saude')::boolean
                     and (v_r->>'rh_folhas')::boolean and v_r->>'nome' = 'QA AB', '[T64] acesso na conta 1: ' || v_r::text);
  perform set_config('request.headers', json_build_object('x-conta', v_b)::text, true);
  v_r := app_meu_acesso();
  perform pg_temp.ok(v_r->>'papel' = 'leitura' and not (v_r->>'ve_saude')::boolean and not (v_r->>'rh_folhas')::boolean
                     and not fn_ve_saude('qa-ab@teste.local') and fn_papel('qa-ab@teste.local') = 'leitura',
                     '[T64] a permissão do RH da conta 1 não vale na B: ' || v_r::text);

  -- o admin da conta B cadastra e lista só na B
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{}', true);
  perform app_salvar_usuario('QA-Novo@Teste.local ', 'QA Novo', 'gestor', true);
  perform pg_temp.ok(exists (select 1 from conta_membros where conta_id = v_b and email = 'qa-novo@teste.local'
                               and papel = 'gestor' and criado_por = 'qa-b@teste.local')
                     and not exists (select 1 from conta_membros where conta_id = v_a and email = 'qa-novo@teste.local'),
                     '[T64] usuário novo só na conta B');
  perform pg_temp.ok((select array_agg(email order by email) from app_usuarios())
                     = array['qa-ab@teste.local', 'qa-b@teste.local', 'qa-novo@teste.local'], '[T64] lista só da conta B');
  -- mudar o papel na B não mexe na conta 1; leitura perde as permissões do RH
  perform app_salvar_usuario('qa-ab@teste.local', 'QA AB', 'gestor', true);
  perform app_definir_ve_saude('qa-ab@teste.local', true);
  perform app_salvar_usuario('qa-ab@teste.local', 'QA AB', 'leitura', true);
  perform pg_temp.ok((select not ve_saude from conta_membros where conta_id = v_b and email = 'qa-ab@teste.local')
                     and (select papel = 'gestor' and ve_saude and rh_folhas from conta_membros
                           where conta_id = v_a and email = 'qa-ab@teste.local'), '[T64] papel e RH separados por conta');
  -- último administrador da conta
  v_ok := false;
  begin perform app_salvar_usuario('qa-b@teste.local', 'QA B', 'gestor', true);
  exception when others then v_msg := sqlerrm; v_ok := sqlerrm like 'Este é o único administrador%'; end;
  perform pg_temp.ok(v_ok, '[T64] último admin da conta B: ' || coalesce(v_msg, 'aceito'));
  v_ok := false;
  begin perform app_salvar_usuario('sem-arroba', 'X', 'leitura', true);
  exception when others then v_ok := sqlerrm = 'Informe um e-mail válido.'; end;
  perform pg_temp.ok(v_ok, '[T64] e-mail inválido');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T65 multiempresa F3c: contas criadas e mantidas só pela plataforma (migration 125) --------------------------------
do $$
declare
  v_id uuid; v_r jsonb; v_ok boolean; v_msg text;
begin
  -- admin de conta que não é da plataforma
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_contas(); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok and not (app_meu_acesso()->>'plataforma')::boolean, '[T65] admin de conta não administra contas');
  -- da plataforma, mas sem duas etapas
  insert into plataforma_admins (email) values ('qa-admin@teste.local');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal1"}', true);
  v_ok := false;
  begin perform app_plataforma_contas(); exception when others then v_ok := sqlerrm like 'Ative e confirme%'; end;
  perform pg_temp.ok(v_ok, '[T65] plataforma exige duas etapas');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok((app_meu_acesso()->>'plataforma')::boolean, '[T65] acesso indica a plataforma');
  -- criar
  v_id := app_plataforma_criar_conta('  QA Cliente Novo ', 'Dono@Cliente.local', 'Dono', array['ponto']);
  perform pg_temp.ok(exists (select 1 from contas where id = v_id and nome = 'QA Cliente Novo' and ativa)
                     and (select array_agg(modulo) from conta_modulos where conta_id = v_id and ativo) = array['ponto']
                     and exists (select 1 from conta_membros where conta_id = v_id and email = 'dono@cliente.local'
                                   and papel = 'admin' and criado_por = 'qa-admin@teste.local')
                     and exists (select 1 from plataforma_log where conta_alvo = v_id and acao = 'criar_conta'),
                     '[T65] conta criada com módulo, administrador e registro');
  v_ok := false;
  begin perform app_plataforma_criar_conta('qa cliente novo', 'x@y.local', null, array['escala']);
  exception when others then v_ok := sqlerrm like 'Já existe uma conta com este nome, com outro administrador%'; end;
  perform pg_temp.ok(v_ok, '[T65] nome repetido');
  v_ok := false;
  begin insert into contas (nome) values (' qa CLIENTE novo ');   -- direto no banco, sem a função (corrida)
  exception when unique_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T65] índice único do nome');
  v_ok := false;
  begin perform app_plataforma_criar_conta('QA Outra', 'x@y.local', null, array['folha']);
  exception when others then v_ok := sqlerrm like 'Escolha os módulos%'; end;
  perform pg_temp.ok(v_ok, '[T65] módulo desconhecido');
  -- alterar: nome, módulos e desativar; a operadora não desliga
  perform app_plataforma_salvar_conta(v_id, 'QA Cliente Renomeado', false, array['escala', 'ponto']);
  perform pg_temp.ok(exists (select 1 from contas where id = v_id and nome = 'QA Cliente Renomeado' and not ativa)
                     and (select count(*) from conta_modulos where conta_id = v_id and ativo) = 2,
                     '[T65] conta alterada');
  v_ok := false;
  begin perform app_plataforma_salvar_conta('00000000-0000-0000-0000-000000000001', 'Infoxtec', false, array['escala', 'ponto']);
  exception when others then v_ok := sqlerrm like 'A conta da operadora%'; end;
  perform pg_temp.ok(v_ok, '[T65] operadora não desativa');
  v_r := app_plataforma_contas();
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(v_r) e where e->>'id' = v_id::text
                               and e->'admins' = '["dono@cliente.local"]'::jsonb and not (e->>'ativa')::boolean),
                     '[T65] lista das contas: ' || left(v_r::text, 200));
  -- conta desativada: o administrador dela fica sem acesso
  perform set_config('request.jwt.claims', '{"email":"dono@cliente.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_exigir(array['admin']); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T65] conta desativada sem acesso');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T66 multiempresa F3d: fim do default "conta 1"; sem sessão, só os caminhos da operadora gravam (migration 126) ------
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_user uuid := gen_random_uuid(); v_fator uuid := gen_random_uuid();
  v_id bigint; v_ok boolean; v_msg text; v_emp uuid;
begin
  -- na sessão da conta B, a linha nova nasce na B
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  insert into empresas (cnpj, razao_social) values ('66066066000192', 'QA F3d B') returning id into v_emp;
  perform pg_temp.ok((select conta_id from empresas where id = v_emp) = v_b, '[T66] linha nova na conta da sessão');
  -- sessão da conta B gravando sobre funcionário da conta A: o banco recusa (herança com a sessão)
  v_ok := false;
  begin insert into ponto_acessos (tipo, ip, tecnico_id) values ('entrar_ok', '10.6.6.7', (select v::uuid from qa where k = 'tec1'));
  exception when others then v_ok := sqlerrm = 'Origem de outra conta.'; end;
  perform pg_temp.ok(v_ok, '[T66] origem de outra conta recusada');
  -- membro de duas contas sem escolher: em tabela filha a conta vem da origem
  perform set_config('request.jwt.claims', '{"email":"qa-ab@teste.local","role":"authenticated","aal":"aal2"}', true);
  insert into ponto_acessos (tipo, ip, tecnico_id) values ('entrar_ok', '10.6.6.8', (select v::uuid from qa where k = 'tec1'));
  perform pg_temp.ok((select conta_id from ponto_acessos where ip = '10.6.6.8') = v_a, '[T66] duas contas sem escolha herda da origem');
  -- sem sessão: tabela de cliente recusa
  perform set_config('request.jwt.claims', '', true);
  v_ok := false;
  begin insert into empresas (cnpj, razao_social) values ('66066066000273', 'QA sem sessão');
  exception when not_null_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T66] sem sessão não cai na conta 1');
  -- sem sessão: canal e cota da operadora
  insert into webhook_eventos (evento, payload) values ('qa.t66', '{}') returning id into v_id;
  perform pg_temp.ok((select conta_id from webhook_eventos where id = v_id) = v_a, '[T66] webhook na operadora');
  insert into ponto_acessos (tipo, ip) values ('pedir_codigo', '10.6.6.6');
  perform pg_temp.ok((select conta_id from ponto_acessos where ip = '10.6.6.6') = v_a, '[T66] tentativa sem funcionário na operadora');
  insert into alertas_enviados (tipo, data_ref, enviado_em, enviado, detalhe)
  values ('ponto_teto_qa_t66', current_date, now(), true, '{}');
  perform pg_temp.ok((select conta_id from alertas_enviados where tipo = 'ponto_teto_qa_t66') = v_a, '[T66] teto na operadora');
  v_ok := false;
  begin insert into alertas_enviados (tipo, data_ref, enviado_em, enviado, detalhe) values ('qa_t66_sem_dono', current_date, now(), true, '{}');
  exception when not_null_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T66] alerta sem dono recusado');
  -- duas etapas: um registro por conta do usuário
  insert into conta_membros (conta_id, email, papel) values (v_a, 'qa-t66@teste.local', 'gestor'), (v_b, 'qa-t66@teste.local', 'leitura');
  insert into auth.users (id, email) values (v_user, 'qa-t66@teste.local');
  insert into auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
  values (v_fator, v_user, 'QA', 'totp', 'unverified', now(), now());
  update auth.mfa_factors set status = 'verified', updated_at = now() where id = v_fator;
  perform pg_temp.ok((select count(distinct conta_id) from painel_mfa_log where email = 'qa-t66@teste.local' and acao = 'ativou') = 2,
                     '[T66] duas etapas registradas nas duas contas');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T67 convite por e-mail pelo painel (migration 127) ----------------------------------------------------------------------
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_id bigint; v_ok boolean; v_msg text;
begin
  insert into conta_membros (conta_id, email, papel) values (v_b, 'qa-convidado@teste.local', 'gestor');
  -- não membro
  v_ok := false;
  begin perform fn_convite_autorizar('qa-b@teste.local', 'aal2', v_b, 'ninguem@teste.local');
  exception when others then v_ok := sqlerrm like 'Cadastre o usuário%'; end;
  perform pg_temp.ok(v_ok, '[T67] convite de quem não é membro');
  -- leitura da conta B não convida; admin de outra conta também não
  v_ok := false;
  begin perform fn_convite_autorizar('qa-ab@teste.local', 'aal2', v_b, 'qa-convidado@teste.local');
  exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T67] não admin da conta não convida');
  -- plataforma (qa-admin, desde o T65) sem duas etapas
  v_ok := false;
  begin perform fn_convite_autorizar('qa-admin@teste.local', 'aal1', v_b, 'qa-convidado@teste.local');
  exception when others then v_ok := sqlerrm like 'Ative e confirme%'; end;
  perform pg_temp.ok(v_ok, '[T67] plataforma exige duas etapas');
  -- admin da conta B convida; o mesmo e-mail logo depois é recusado
  v_id := fn_convite_autorizar('QA-B@teste.local', 'aal1', v_b, 'QA-Convidado@teste.local');
  perform pg_temp.ok((select conta_id = v_b and email = 'qa-convidado@teste.local' and resultado = 'pendente' from convites where id = v_id),
                     '[T67] convite registrado na conta B');
  v_ok := false;
  begin perform fn_convite_autorizar('qa-b@teste.local', 'aal1', v_b, 'qa-convidado@teste.local');
  exception when others then v_ok := sqlerrm like 'Convite já enviado há pouco%'; end;
  perform pg_temp.ok(v_ok, '[T67] reenvio imediato recusado');
  perform fn_convite_resultado(v_id, 'enviado');
  perform fn_convite_resultado(v_id, 'falhou');   -- só fecha uma vez
  perform pg_temp.ok((select resultado from convites where id = v_id) = 'enviado', '[T67] resultado gravado uma vez');
  -- a lista é da conta da sessão
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok((select count(*) from app_convites() where email = 'qa-convidado@teste.local' and resultado = 'enviado') = 1,
                     '[T67] lista de convites da conta B');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not exists (select 1 from app_convites() where email = 'qa-convidado@teste.local'), '[T67] conta 1 não vê convites da B');
end $$;

-- T68 desempenho do espelho: a jornada é calculada uma vez por dia (CTE materializada), não uma por coluna (128) --
do $$
declare v text; v_linhas int;
begin
  -- toda CTE que chama a jornada do dia precisa ser materializada (sem isso: até 21 chamadas por dia, 14 s por mês)
  select string_agg(p.proname, ', ') into v from pg_proc p
   where p.proname in ('app_ponto_espelho', 'fn_ponto_espelho_conteudo', 'app_carga_excedida')
     and p.prosrc !~ 'as materialized \(';
  perform pg_temp.ok(v is null, '[T68] CTE da jornada sem materialized: ' || coalesce(v, ''));
  -- a função das marcações é incorporável: sql, sem caminho fixo
  perform pg_temp.ok((select proconfig is null from pg_proc where proname = 'fn_ponto_marcacoes_efetivas'), '[T68] marcações efetivas com search_path');
  select count(*) into v_linhas from app_ponto_espelho(current_date - 20, current_date, (select q.v::uuid from qa q where q.k = 'tec2'));
  perform pg_temp.ok(v_linhas > 0, '[T68] espelho vazio');
end $$;

-- T69 multiempresa F6: CPF e CNPJ únicos por conta; o código escolhe o cadastro no login (migration 129) ------------
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tec_a uuid := (select id from tecnicos where conta_id = '00000000-0000-0000-0000-000000000001' and ativo
                     and cpf is not null and empresa_id is not null order by created_at limit 1);
  v_cpf text; v_cnpj text; v_emp_b uuid; v_tec_b uuid; v_cod text; r jsonb; v_ok boolean; v_n int;
begin
  select cpf into v_cpf from tecnicos where id = v_tec_a;
  select e.cnpj into v_cnpj from empresas e join tecnicos t on t.empresa_id = e.id where t.id = v_tec_a;
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  -- a conta B cadastra a mesma empresa e o mesmo funcionário da conta 1 (outro telefone)
  v_emp_b := app_salvar_empresa(jsonb_build_object('cnpj', v_cnpj, 'razao_social', 'QA Empresa repetida na B', 'empregadora', true));
  v_tec_b := app_salvar_tecnico(jsonb_build_object('nome', 'QA Mesmo CPF na B', 'funcao', 'Técnico',
                                                   'telefone_e164', '5571900006901', 'cpf', v_cpf, 'empresa_id', v_emp_b));
  perform pg_temp.ok((select conta_id from tecnicos where id = v_tec_b) = v_b and (select conta_id from empresas where id = v_emp_b) = v_b,
                     '[T69] mesmo CPF e CNPJ em outra conta');
  -- na mesma conta continua recusado, sem dizer de qual conta
  v_ok := false;
  begin perform app_salvar_tecnico(jsonb_build_object('nome', 'QA Repetido', 'funcao', 'Técnico', 'telefone_e164', '5571900006902',
                                                      'cpf', v_cpf, 'empresa_id', v_emp_b));
  exception when others then v_ok := sqlerrm like 'Já existe um técnico com este CPF%'; end;
  perform pg_temp.ok(v_ok, '[T69] CPF repetido na mesma conta');
  v_ok := false;
  begin perform app_salvar_empresa(jsonb_build_object('cnpj', v_cnpj, 'razao_social', 'QA de novo'));
  exception when others then v_ok := sqlerrm = 'Já existe uma empresa com este CNPJ.'; end;
  perform pg_temp.ok(v_ok, '[T69] CNPJ repetido na mesma conta');
  -- login: o código do gestor da conta B leva ao cadastro da B, mesmo com o CPF também na conta 1
  update tecnicos set opt_in = false where id = v_tec_b;   -- sem WhatsApp: o código é o do gestor
  v_cod := app_ponto_gerar_codigo(v_tec_b)->>'codigo';
  perform set_config('request.jwt.claims', '', true);
  r := ponto_entrar(v_cpf, v_cod);
  perform pg_temp.ok(r ? 'token' and (select tecnico_id from ponto_sessoes where token_hash = fn_sha256(r->>'token')) = v_tec_b,
                     '[T69] login com o código da conta B entrou na B: ' || (r - 'token')::text);
  -- código de WhatsApp do cadastro da conta 1 entra no cadastro da conta 1 (o caminho do funcionário)
  insert into ponto_codigos (id, tecnico_id, codigo_hash, origem, expira_em)
  values ('69690000-0000-0000-0000-000000000001', v_tec_a, fn_sha256('69690000-0000-0000-0000-000000000001:246813'), 'whatsapp', now() + interval '5 minutes');
  r := ponto_entrar(v_cpf, '246813');
  perform pg_temp.ok(r ? 'token' and (select tecnico_id from ponto_sessoes where token_hash = fn_sha256(r->>'token')) = v_tec_a,
                     '[T69] código do WhatsApp da conta 1 entrou na conta 1: ' || (r - 'token')::text);
  -- código errado conta erro nos dois cadastros
  select count(*) into v_n from ponto_acessos where tipo = 'entrar_erro' and tecnico_id in (v_tec_a, v_tec_b);
  r := ponto_entrar(v_cpf, '000000');
  perform pg_temp.ok(r ? 'erro' and (select count(*) from ponto_acessos where tipo = 'entrar_erro' and tecnico_id in (v_tec_a, v_tec_b))
                       = v_n + 2, '[T69] erro registrado nos dois cadastros');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T70 URA: falas curtas aprovadas em 29/10, com o primeiro nome (migration 130) --------------------------------------
do $$
declare
  v_tec uuid := (select v::uuid from qa where k = 'tec2');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_esc uuid; v_lig uuid; x text; v_nome text;
begin
  select split_part(nome, ' ', 1) into v_nome from tecnicos where id = v_tec;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, current_date + 3, time '08:00', 'QA T70', 'notificada', 'qa') returning id into v_esc;
  insert into ligacoes (escala_id, tecnico_id, telefone, status) values (v_esc, v_tec, '5579999997070', 'discando') returning id into v_lig;
  insert into qa values ('t70_cfg', coalesce(fn_config('voz_url'), ''));
  x := fn_voz_twiml(v_lig);
  perform pg_temp.ok(x is null or (x like '%Oi, ' || v_nome || '! Aqui é da Infoxtec. Sua programação é %, às 8 horas, em %'
                                   and x like '%Para confirmar, digite 1. Se não puder ir, digite 2.%'
                                   and x not like '%feira%'), '[T70] abertura: ' || coalesce(left(x, 300), 'nula (sem voz_url no teste)'));
  -- não digitou: fala nova, e nada de "amanhã" fixo nas falas de resposta
  x := fn_voz_resposta(v_lig, '');
  perform pg_temp.ok(x like '%Não recebi sua resposta. O supervisor vai falar com você. Até mais!%', '[T70] sem resposta: ' || x);
  x := fn_voz_resposta(v_lig, '1');
  perform pg_temp.ok(x like '%Confirmado, ' || v_nome || '! Obrigado e bom trabalho.%' and x not like '%amanhã%', '[T70] confirmou: ' || x);
  x := fn_voz_resposta(v_lig, '2');
  perform pg_temp.ok(x like '%Essa programação já estava respondida. Obrigado, ' || v_nome || '!%', '[T70] já respondida: ' || x);
end $$;

-- T71 multiempresa F4: feriado por estado e município (migration 131) ---------------------------------------------------
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tec uuid := (select v::uuid from qa where k = 'tec2');
  v_loc uuid; v_esc uuid; v_ok boolean;
begin
  -- nacional vale em qualquer lugar; estadual só na UF; municipal só no município (sem acento e caixa)
  perform pg_temp.ok(fn_feriado(date '2026-12-25', 'SP', 'Campinas') is not null, '[T71] Natal em Campinas');
  perform pg_temp.ok(fn_feriado(date '2026-07-02', 'BA', 'Feira de Santana') is not null, '[T71] 2 de Julho na Bahia');
  perform pg_temp.ok(fn_feriado(date '2026-07-02', 'SP', 'Campinas') is null, '[T71] 2 de Julho fora da Bahia');
  perform pg_temp.ok(fn_feriado(date '2026-06-24', 'BA', 'SALVADOR ') is not null, '[T71] São João em Salvador');
  perform pg_temp.ok(fn_feriado(date '2026-06-24', 'BA', 'Feira de Santana') is null, '[T71] São João de Salvador fora de Salvador');
  perform pg_temp.ok(fn_feriado(date '2026-02-16', 'SP', 'Campinas') is not null and fn_feriado(date '2026-02-16', 'SP', 'Campinas', false) is null,
                     '[T71] ponto facultativo só quando pedido');
  -- sede da conta: a conta 1 é Salvador; a conta B, sem sede, só tem os nacionais
  perform pg_temp.ok(fn_feriado_da_conta(date '2026-06-24', v_a) is not null and fn_feriado_da_conta(date '2026-06-24', v_b) is null,
                     '[T71] sede da conta');
  -- funcionário: o lugar da empresa dele
  perform pg_temp.ok(fn_feriado_do_tecnico(date '2026-06-24', v_tec) is not null, '[T71] funcionário de empresa em Salvador');
  -- funcionário de empresa em outra cidade: o São João de Salvador não vale (com a regra antiga, valia)
  declare v_emp_sp uuid; v_tec_sp uuid;
  begin
    insert into empresas (cnpj, razao_social, cidade, uf, empregadora) values ('71717171000184', 'QA Empresa Campinas', 'Campinas', 'SP', true)
    returning id into v_emp_sp;
    insert into tecnicos (nome, telefone_e164, empresa_id) values ('QA Técnico Campinas', '5519900007101', v_emp_sp) returning id into v_tec_sp;
    perform pg_temp.ok(fn_feriado_do_tecnico(date '2026-06-24', v_tec_sp) is null and fn_feriado_do_tecnico(date '2026-12-25', v_tec_sp) is not null,
                       '[T71] funcionário de Campinas sem o São João de Salvador');
  end;
  -- programação: o local com cidade manda; local em São Paulo não tem o São João de Salvador
  insert into locais (nome, ativo, cidade, uf) values ('QA Local SP', true, 'São Paulo', 'SP') returning id into v_loc;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2026-06-24', time '09:00', 'QA T71', 'rascunho', 'qa') returning id into v_esc;
  perform pg_temp.ok(fn_feriado_da_escala(date '2026-06-24', v_esc) is null and fn_feriado_da_escala(date '2026-12-25', v_esc) is not null,
                     '[T71] programação em São Paulo');
  perform pg_temp.ok(fn_ligacao_permitida(timestamptz '2026-06-24 10:00 America/Bahia', v_esc), '[T71] ligação liberada no São João fora de Salvador');
  -- cadastro: municipal precisa de UF e município
  v_ok := false;
  begin insert into feriados (data, nome, abrangencia) values (date '2026-08-15', 'QA municipal sem lugar', 'municipal');
  exception when check_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T71] feriado municipal sem lugar');
end $$;

-- T72 multiempresa F4b: lugar no painel (migration 132) ---------------------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_loc uuid; v_fer bigint; v_conta uuid; v_ok boolean; v_r jsonb;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  -- local sem UF na conta 1 (sede Salvador/BA): cidade e UF da sede
  v_loc := app_salvar_local(jsonb_build_object('nome', 'QA Local T72'));
  perform pg_temp.ok((select cidade = 'Salvador' and uf = 'BA' from locais where id = v_loc), '[T72] local com o lugar da sede');
  v_loc := app_salvar_local(jsonb_build_object('nome', 'QA Local T72 SP', 'cidade', 'Campinas', 'uf', 'sp'));
  perform pg_temp.ok((select uf = 'SP' from locais where id = v_loc), '[T72] UF informada');
  v_loc := app_salvar_local(jsonb_build_object('nome', 'QA Local T72 fora', 'cidade', 'São Paulo'));
  perform pg_temp.ok((select uf is null from locais where id = v_loc), '[T72] cidade fora da sede não herda a UF da sede');
  v_ok := false;
  begin perform app_salvar_local(jsonb_build_object('nome', 'QA UF ruim', 'uf', 'Bahia'));
  exception when others then v_ok := sqlerrm like 'UF inválida%'; end;
  perform pg_temp.ok(v_ok, '[T72] UF inválida no local');
  -- conta com sede pela plataforma (qa-admin é da plataforma desde o T65)
  v_conta := app_plataforma_criar_conta('QA Conta Recife', 'dono-recife@teste.local', 'Dono', array['ponto'], 'pe', 'Recife');
  perform pg_temp.ok((select uf = 'PE' and municipio = 'Recife' from contas where id = v_conta), '[T72] sede na criação');
  perform app_plataforma_salvar_conta(v_conta, 'QA Conta Recife', true, array['ponto'], 'PE', 'Olinda');
  perform pg_temp.ok((select municipio = 'Olinda' from contas where id = v_conta)
                     and exists (select 1 from jsonb_array_elements(app_plataforma_contas()) e where e->>'id' = v_conta::text and e->>'municipio' = 'Olinda'),
                     '[T72] sede alterada e listada');
  v_ok := false;
  -- painel anterior (sem UF e município) mantém a sede
  perform app_plataforma_salvar_conta(v_conta, 'QA Conta Recife', true, array['ponto']);
  perform pg_temp.ok((select uf = 'PE' and municipio = 'Olinda' from contas where id = v_conta), '[T72] salvar sem sede mantém a sede');
  begin perform app_plataforma_salvar_conta(v_conta, 'QA Conta Recife', true, array['ponto'], '', 'Olinda');
  exception when others then v_ok := sqlerrm like 'Informe a UF%'; end;
  perform pg_temp.ok(v_ok, '[T72] município sem UF');
  -- feriado municipal de Olinda: vale em Olinda, não em Salvador
  v_fer := app_plataforma_salvar_feriado(jsonb_build_object('data', '2026-03-12', 'nome', 'QA Aniversário de Olinda',
                                                            'abrangencia', 'municipal', 'uf', 'PE', 'municipio', 'Olinda'));
  perform pg_temp.ok(fn_feriado_da_conta(date '2026-03-12', v_conta) = 'QA Aniversário de Olinda'
                     and fn_feriado_da_conta(date '2026-03-12', '00000000-0000-0000-0000-000000000001') is null, '[T72] feriado municipal cadastrado');
  v_ok := false;
  begin perform app_plataforma_salvar_feriado(jsonb_build_object('data', '2026-03-12', 'nome', 'QA de novo',
                                                                 'abrangencia', 'municipal', 'uf', 'PE', 'municipio', 'olinda '));
  exception when others then v_ok := sqlerrm like 'Já existe feriado%'; end;
  perform pg_temp.ok(v_ok, '[T72] feriado repetido no mesmo lugar');
  v_ok := false;
  begin perform app_plataforma_salvar_feriado(jsonb_build_object('data', '2026-03-13', 'nome', 'QA sem município', 'abrangencia', 'municipal', 'uf', 'PE'));
  exception when others then v_ok := sqlerrm like 'Estadual precisa da UF%'; end;
  perform pg_temp.ok(v_ok, '[T72] municipal sem município');
  v_r := app_plataforma_feriados(2026);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(v_r) e where (e->>'id')::bigint = v_fer), '[T72] lista do ano');
  v_ok := false;
  begin perform app_plataforma_remover_feriado((select id from feriados where abrangencia = 'nacional' limit 1));
  exception when others then v_ok := sqlerrm like 'Feriado não encontrado%'; end;
  perform pg_temp.ok(v_ok, '[T72] nacional não se remove');
  perform app_plataforma_remover_feriado(v_fer);
  perform pg_temp.ok(not exists (select 1 from feriados where id = v_fer), '[T72] feriado removido');
  -- quem não é da plataforma não mexe nos feriados
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_feriados(2026); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T72] admin de conta não vê o cadastro de feriados');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T73 pacote de cadastro: CNPJ alfanumérico e CEP (migration 133) -----------------------------------------------------
do $$
declare
  v_emp uuid; v_loc uuid; v_ok boolean;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(fn_cnpj_valido('12ABC34501DE35') and not fn_cnpj_valido('12ABC34501DE36')
                     and fn_cnpj_valido('11222333000181') and not fn_cnpj_valido('12abc34501de35'), '[T73] CNPJ alfanumérico');
  v_emp := app_salvar_empresa(jsonb_build_object('cnpj', '12.abc.345/01de-35', 'razao_social', 'QA Alfanumérica', 'cep', '40015-970'));
  perform pg_temp.ok((select cnpj = '12ABC34501DE35' and cep = '40015970' from empresas where id = v_emp), '[T73] empresa com CNPJ com letras e CEP');
  perform app_salvar_empresa(jsonb_build_object('id', v_emp, 'cnpj', '12ABC34501DE35', 'razao_social', 'QA Alfanumérica'));
  perform pg_temp.ok((select cep = '40015970' from empresas where id = v_emp), '[T73] painel antigo mantém o CEP');
  v_ok := false;
  begin perform app_salvar_empresa(jsonb_build_object('cnpj', '12ABC34501DE35', 'razao_social', 'QA', 'cep', '4001')); 
  exception when others then v_ok := sqlerrm like 'CEP inválido%'; end;
  perform pg_temp.ok(v_ok, '[T73] CEP inválido na empresa');
  v_loc := app_salvar_local(jsonb_build_object('nome', 'QA Local T73', 'cep', '40015970', 'cidade', 'Salvador'));
  perform pg_temp.ok((select cep = '40015970' and uf = 'BA' from locais where id = v_loc), '[T73] local com CEP');
  perform pg_temp.ok(fn_afd_cnpj('12.ABC.345/01DE-35') = '12ABC34501DE35' and fn_afd_cnpj('11.222.333/0001-81') = '11222333000181',
                     '[T73] CNPJ com letras no AFD');
end $$;

-- T74 exclusão definitiva de usuário (migration 134) -----------------------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_r jsonb; v_ok boolean;
begin
  insert into conta_membros (conta_id, email, nome, papel) values
    (v_b, 'qa-sai@teste.local', 'QA Sai', 'gestor'), (v_b, 'qa-fica@teste.local', 'QA Fica', 'leitura'),
    ('00000000-0000-0000-0000-000000000001', 'qa-fica@teste.local', 'QA Fica', 'leitura');
  insert into convites (conta_id, email, autor, resultado) values (v_b, 'qa-sai@teste.local', 'qa-b@teste.local', 'enviado');
  -- quem não é admin da conta não exclui
  v_ok := false;
  begin perform fn_usuario_excluir('qa-fica@teste.local', 'aal2', v_b, 'qa-sai@teste.local');
  exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T74] não admin não exclui');
  v_ok := false;
  begin perform fn_usuario_excluir('qa-b@teste.local', 'aal2', v_b, 'qa-b@teste.local');
  exception when others then v_ok := sqlerrm like 'Você não pode excluir o próprio%'; end;
  perform pg_temp.ok(v_ok, '[T74] não exclui a si mesmo');
  -- o único admin ativo não sai (excluído pela plataforma)
  v_ok := false;
  begin perform fn_usuario_excluir('qa-admin@teste.local', 'aal2', v_b, 'qa-b@teste.local');
  exception when others then v_ok := sqlerrm like 'Este é o único administrador%'; end;
  perform pg_temp.ok(v_ok, '[T74] último admin não sai');
  -- excluído de vez; sem outra conta, o login entra na resposta (aqui sem auth.users: null)
  v_r := fn_usuario_excluir('qa-b@teste.local', 'aal2', v_b, 'qa-sai@teste.local');
  perform pg_temp.ok(not exists (select 1 from conta_membros where email = 'qa-sai@teste.local')
                     and exists (select 1 from usuarios_excluidos where email = 'qa-sai@teste.local' and conta_id = v_b and autor = 'qa-b@teste.local')
                     and v_r ? 'login' and not (v_r->>'plataforma')::boolean, '[T74] excluído e registrado');
  perform pg_temp.ok((select situacao = 'mantido' and login_id is null from usuarios_excluidos where email = 'qa-sai@teste.local'),
                     '[T74] sem login no Auth: situação mantido');
  -- com login no Auth: fica pendente com o id até a Edge Function responder
  insert into conta_membros (conta_id, email, nome, papel) values (v_b, 'qa-auth@teste.local', 'QA Auth', 'gestor');
  insert into auth.users (id, email, aud, role) values ('00000000-0000-0000-0000-0000000000a7', 'qa-auth@teste.local', 'authenticated', 'authenticated');
  v_r := fn_usuario_excluir('qa-b@teste.local', 'aal2', v_b, 'qa-auth@teste.local');
  perform pg_temp.ok(v_r->>'login' = '00000000-0000-0000-0000-0000000000a7'
                     and (select situacao = 'pendente' and login_id = '00000000-0000-0000-0000-0000000000a7' from usuarios_excluidos where email = 'qa-auth@teste.local')
                     and fn_usuario_login_livre('qa-auth@teste.local'), '[T74] login a apagar fica pendente');
  perform fn_usuario_excluir_resultado((v_r->>'id')::bigint, true);
  perform fn_usuario_excluir_resultado((v_r->>'id')::bigint, false);
  perform pg_temp.ok((select situacao = 'apagado' from usuarios_excluidos where email = 'qa-auth@teste.local'), '[T74] resultado gravado uma vez');
  perform pg_temp.ok(exists (select 1 from convites where email = 'qa-sai@teste.local'), '[T74] histórico de convites fica');
  -- quem é de outra conta perde só esta; o login fica
  v_r := fn_usuario_excluir('qa-b@teste.local', 'aal2', v_b, 'qa-fica@teste.local');
  perform pg_temp.ok(v_r->>'login' is null and exists (select 1 from conta_membros where email = 'qa-fica@teste.local'),
                     '[T74] login fica quando há outra conta');
  v_ok := false;
  begin perform fn_usuario_excluir('qa-b@teste.local', 'aal2', v_b, 'qa-sai@teste.local');
  exception when others then v_ok := sqlerrm like 'Usuário não encontrado%'; end;
  perform pg_temp.ok(v_ok, '[T74] excluir de novo avisa');
  -- histórico só da conta, só para o admin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok((select count(*) from app_usuarios_excluidos()) = 3, '[T74] histórico da conta');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T75 alerta por e-mail da Evolution (migration 135) ------------------------------------------------------------------
do $$
declare
  v_req bigint; v_tok text := repeat('ab', 32); v_d jsonb; v_id bigint;
begin
  insert into config (chave, valor) values ('evolution_url', 'https://evo.teste'), ('evolution_instancia', 'qa-inst')
    on conflict (chave) do update set valor = excluded.valor;
  delete from config where chave = 'alerta_email_url';
  if not exists (select 1 from vault.secrets where name = 'EVOLUTION_API_KEY') then perform vault.create_secret('qa', 'EVOLUTION_API_KEY'); end if;
  delete from evolution_vigia; delete from alertas_email;
  -- 1ª volta: só pede o estado
  perform fn_vigiar_evolution();
  -- respostas "close" em duas voltas: na segunda, sai o e-mail de queda
  for i in 1..2 loop
    select req_id into v_req from evolution_vigia;
    insert into net._http_response (id, status_code, content, created) values (v_req, 200, '{"instance":{"state":"close"}}', now());
    perform fn_vigiar_evolution();
  end loop;
  perform pg_temp.ok((select falhas = 2 and alertado_em is not null and estado = 'close' from evolution_vigia)
                     and (select count(*) from alertas_email where assunto = 'Trilha: WhatsApp fora do ar') = 1, '[T75] queda avisada uma vez');
  select req_id into v_req from evolution_vigia;
  insert into net._http_response (id, status_code, content, created) values (v_req, 200, '{"instance":{"state":"close"}}', now());
  perform fn_vigiar_evolution();
  perform pg_temp.ok((select count(*) from alertas_email where assunto = 'Trilha: WhatsApp fora do ar') = 1, '[T75] sem e-mail repetido');
  -- resposta que não é JSON conta como falha, sem quebrar o vigia
  select req_id into v_req from evolution_vigia;
  insert into net._http_response (id, status_code, content, created) values (v_req, 200, '<html>', now());
  perform fn_vigiar_evolution();
  perform pg_temp.ok((select estado = 'sem_resposta' from evolution_vigia), '[T75] resposta inválida');
  -- volta: e-mail de volta e contador zerado
  select req_id into v_req from evolution_vigia;
  insert into net._http_response (id, status_code, content, created) values (v_req, 200, '{"instance":{"state":"open"}}', now());
  perform fn_vigiar_evolution();
  perform pg_temp.ok((select falhas = 0 and alertado_em is null and estado = 'open' from evolution_vigia)
                     and exists (select 1 from alertas_email where assunto = 'Trilha: WhatsApp de volta'), '[T75] volta avisada');
  -- a Edge Function: token errado recusado; dados com a plataforma; resultado gravado
  perform fn_segredo_gravar('ALERTA_EMAIL_TOKEN', v_tok);
  select id into v_id from alertas_email where assunto = 'Trilha: WhatsApp fora do ar';
  begin perform fn_alerta_email_dados('cd' || repeat('0', 62), v_id); perform pg_temp.ok(false, '[T75] token errado');
  exception when others then perform pg_temp.ok(sqlerrm = 'token inválido', '[T75] token errado recusado'); end;
  v_d := fn_alerta_email_dados(v_tok, v_id);
  perform pg_temp.ok(v_d->'para' ? 'qa-admin@teste.local' and v_d->'smtp'->>'host' is not null and not (v_d->'smtp' ? 'senha'),
                     '[T75] dados para a Edge Function');
  perform fn_alerta_email_resultado(v_tok, v_id, true, null);
  perform pg_temp.ok((select enviado_em is not null from alertas_email where id = v_id) and fn_alerta_email_dados(v_tok, v_id) is null,
                     '[T75] enviado não sai de novo');
  -- teste pela tela Contas, só a plataforma
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(app_plataforma_testar_alerta() > 0, '[T75] teste pela plataforma');
  perform pg_temp.ok(jsonb_array_length(app_plataforma_alertas()->'alertas') >= 3, '[T75] teste e lista');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  begin perform app_plataforma_testar_alerta(); perform pg_temp.ok(false, '[T75] admin de conta testa');
  exception when others then perform pg_temp.ok(sqlerrm like 'Sem permissão%', '[T75] admin de conta não testa'); end;
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T76 monitor externo pelo painel (migration 136) ---------------------------------------------------------------------
do $$
declare v_ok boolean;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform app_plataforma_salvar_monitor(' https://hc-ping.com/0123ABCD-0123-4567-89ab-0123456789ab ');
  perform pg_temp.ok((select valor = 'https://hc-ping.com/0123abcd-0123-4567-89ab-0123456789ab' from config where chave = 'monitor_ping_url')
                     and (app_plataforma_monitor()->>'ligado')::boolean and app_plataforma_monitor()->>'final' = '89ab'
                     and exists (select 1 from plataforma_log where acao = 'monitor_externo'), '[T76] monitor ligado e registrado');
  v_ok := false;
  begin perform app_plataforma_salvar_monitor('https://exemplo.com/ping');
  exception when others then v_ok := sqlerrm like 'Use o endereço de ping%'; end;
  perform pg_temp.ok(v_ok, '[T76] endereço fora do healthchecks recusado');
  perform app_plataforma_salvar_monitor('');
  perform pg_temp.ok(not (app_plataforma_monitor()->>'ligado')::boolean, '[T76] monitor desligado');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_salvar_monitor(''); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T76] admin de conta não mexe no monitor');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T77 multiempresa F5a: canal de WhatsApp por conta (migration 137) -------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tb uuid; v_d jsonb; v_ok boolean; v_r jsonb;
begin
  insert into config (chave, valor) values ('evolution_url', 'https://evo.teste'), ('evolution_instancia', 'qa-operadora')
    on conflict (chave) do update set valor = excluded.valor;
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  -- funcionário da conta B: sem canal, o envio não sai pelo número da operadora
  insert into tecnicos (conta_id, nome, telefone_e164, ativo, opt_in) values (v_b, 'QA Canal B', '5571977770077', true, true)
    returning id into v_tb;
  -- sem sessão nem contexto (F5b): a conta sai do telefone
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.ok(fn_conta_do_numero('5571977770077') = v_b and fn_conta_do_numero('5571900000999') = '00000000-0000-0000-0000-000000000001',
                     '[T77] conta pelo número de quem recebe');
  perform pg_temp.ok(fn_evo_destino('/message/sendText/qa-operadora', '5571977770077') is null, '[T77] conta sem canal não envia');
  perform pg_temp.ok((select prosrc ~ 'fn_evo_destino\(v_payload ->> ''path'', v_payload -> ''body'' ->> ''number''\) is null'
                        from pg_proc where oid = 'interno.fn_dispatcher_whatsapp()'::regprocedure), '[T77] motor registra falha sem canal');
  v_d := fn_evo_destino('/message/sendText/qa-operadora', '5571900000999');
  perform pg_temp.ok(v_d->>'path' = '/message/sendText/qa-operadora' and v_d->>'segredo' = 'EVOLUTION_API_KEY', '[T77] operadora como antes');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  -- cadastro pela plataforma: a chave vai para o Vault e não volta
  v_ok := false;
  begin perform app_plataforma_salvar_canal(v_b, 'qa-operadora', 'chave-qa-123456', true);
  exception when others then v_ok := sqlerrm like 'Esta é a instância da operadora%'; end;
  perform pg_temp.ok(v_ok, '[T77] instância da operadora recusada');
  v_ok := false;
  begin perform app_plataforma_salvar_canal(v_b, 'cliente-b', '', true);
  exception when others then v_ok := sqlerrm like 'Informe a chave%'; end;
  perform pg_temp.ok(v_ok, '[T77] canal novo sem chave');
  perform app_plataforma_salvar_canal(v_b, 'Cliente-B', 'chave-qa-123456', true);
  perform set_config('request.jwt.claims', '', true);
  v_d := fn_evo_destino('/message/sendText/qa-operadora', '5571977770077');
  perform pg_temp.ok(v_d->>'path' = '/message/sendText/cliente-b' and v_d->>'url' = 'https://evo.teste'
                     and fn_segredo(v_d->>'segredo') = 'chave-qa-123456', '[T77] envio pelo canal da conta B');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_r := app_plataforma_canais();
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(v_r) e where e->>'conta_id' = v_b::text and e->>'instancia' = 'cliente-b'
                             and (e->>'com_chave')::boolean and not (e ? 'segredo'))
                     and v_r::text not like '%chave-qa-123456%', '[T77] lista sem a chave');
  -- chave vazia mantém a do Vault; desativar volta a recusar
  perform app_plataforma_salvar_canal(v_b, 'cliente-b', '', false);
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.ok(fn_evo_destino('/message/sendText/qa-operadora', '5571977770077') is null
                     and fn_segredo('EVOLUTION_API_KEY_' || replace(v_b::text, '-', '')) = 'chave-qa-123456', '[T77] canal desativado');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_salvar_canal('00000000-0000-0000-0000-000000000001', 'outra', 'chave-qa-123456', true);
  exception when others then v_ok := sqlerrm like 'A operadora usa o canal%'; end;
  perform pg_temp.ok(v_ok, '[T77] operadora pelo canal da instalação');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_canais(); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T77] admin de conta não vê os canais');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;

-- T78 multiempresa F5b: entrada pela instância e telefone por conta (migration 138) ----------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_t1 uuid; v_tb uuid; v_ok boolean; v_tok text; v_r jsonb; v_c jsonb;
begin
  -- entrada pela instância do cliente como produção sem número esperado (o portão da 153 tem o T93)
  update config set valor = 'producao' where chave = 'ambiente';
  insert into config (chave, valor) values ('evolution_url', 'https://evo.teste'), ('evolution_instancia', 'qa-operadora'),
    ('webhook_url', 'https://exemplo.invalid/webhook')
    on conflict (chave) do update set valor = excluded.valor;
  perform fn_segredo_gravar('WEBHOOK_TOKEN', repeat('a', 64));
  -- a mesma pessoa nos dois clientes, com o mesmo telefone
  insert into tecnicos (conta_id, nome, telefone_e164, ativo, opt_in) values
    ('00000000-0000-0000-0000-000000000001', 'QA Dupla Op', '5571966660078', true, true) returning id into v_t1;
  insert into tecnicos (conta_id, nome, telefone_e164, ativo, opt_in) values (v_b, 'QA Dupla B', '5571966660078', true, true)
    returning id into v_tb;
  v_ok := false;
  begin insert into tecnicos (conta_id, nome, telefone_e164, ativo, opt_in) values (v_b, 'QA Dupla B2', '5571966660078', true, true);
  exception when unique_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T78] telefone repetido na mesma conta');
  -- sem contexto, o telefone ambíguo não sai; com o contexto, sai pela conta dele
  perform set_config('request.jwt.claims', '', true);
  perform set_config('trilha.conta', '', true);
  perform pg_temp.ok(fn_conta_do_numero('5571966660078') is null, '[T78] telefone em duas contas sem contexto');
  perform set_config('trilha.conta', v_b::text, true);
  perform pg_temp.ok(fn_conta_do_numero('5571966660078') = v_b, '[T78] contexto decide a conta');
  perform set_config('trilha.conta', '', true);
  -- canal da conta B com webhook próprio (cadastro pela plataforma)
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform app_plataforma_salvar_canal(v_b, 'cliente-b', 'chave-qa-123456', true);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('trilha.conta', '', true);
  v_tok := fn_segredo((select webhook_segredo from conta_canais where conta_id = v_b));
  -- a resposta do /webhook/set (com o token) é apagada pelo vigia assim que chega (o envio é o stub do T13: pedido 0)
  insert into net._http_response (id, status_code, content, created) values (987654, 200, 'x-webhook-token', now());
  update conta_canais set webhook_req = 987654 where conta_id = v_b;
  perform fn_vigiar_evolution();
  perform pg_temp.ok(not exists (select 1 from net._http_response where id = 987654)
                     and (select webhook_req is null from conta_canais where conta_id = v_b), '[T78] resposta com o token apagada');
  perform pg_temp.ok(v_tok ~ '^[0-9a-f]{64}$', '[T78] token do webhook da instância');
  perform pg_temp.ok(fn_webhook_conta(repeat('a', 64), 'qa-operadora') = '00000000-0000-0000-0000-000000000001'
                     and fn_webhook_conta(repeat('a', 64), null) = '00000000-0000-0000-0000-000000000001'
                     and fn_webhook_conta(v_tok, 'cliente-b') = v_b, '[T78] conta pela instância');
  v_ok := false;
  begin perform fn_webhook_conta(repeat('a', 64), 'cliente-b'); exception when others then v_ok := sqlerrm = 'token invalido'; end;
  perform pg_temp.ok(v_ok, '[T78] token da instalação não vale na instância do cliente');
  v_ok := false;
  begin perform fn_webhook_conta(v_tok, 'qa-operadora'); exception when others then v_ok := sqlerrm = 'token invalido'; end;
  perform pg_temp.ok(v_ok, '[T78] token do cliente não vale na instância da operadora');
  -- mensagem que chega pela instância do cliente: registrada na conta B e achada só lá
  v_r := fn_webhook_evolution(v_tok, jsonb_build_object('event', 'messages.upsert', 'instance', 'cliente-b',
           'data', jsonb_build_object('key', jsonb_build_object('remoteJid', '5571966660078@s.whatsapp.net', 'fromMe', false,
                                       'id', 'QA-T78'), 'message', jsonb_build_object('conversation', 'oi'))));
  perform pg_temp.ok((select conta_id = v_b from webhook_eventos order by id desc limit 1)
                     and coalesce(v_r->>'ignorado', '') not in ('numero nao cadastrado', 'instancia em numero errado'), '[T78] entrada na conta da instância: ' || coalesce(v_r::text, '-'));
  perform set_config('trilha.conta', '', true);
  v_c := fn_evo_canal_tecnico(v_tb);
  perform pg_temp.ok(v_c->>'inst' = 'cliente-b' and v_c->>'chave' = 'chave-qa-123456'
                     and fn_evo_canal_tecnico(v_t1)->>'inst' = 'qa-operadora', '[T78] mídia pelo canal da conta');
  perform pg_temp.ok((select prosrc ~ 'set_config\(''trilha.conta'', v_tec.conta_id::text, true\)' from pg_proc where proname = 'ponto_pedir_codigo')
                     and (select prosrc ~ 'set_config\(''trilha.conta'', v_conta::text, true\)' from pg_proc where proname = 'fn_dispatcher_whatsapp'),
                     '[T78] motor e ponto dizem a conta');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  update config set valor = 'homologacao' where chave = 'ambiente';   -- os testes seguintes seguem como antes
end $$;

-- T79 multiempresa F5c: fila justa, avisos com a conta e vigia por canal (migration 139) ------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_req bigint; v_nome text := (select nome from contas where id = (select v::uuid from qa where k = 'conta_b'));
begin
  -- o envio com a conta dita devolve o contexto que havia
  perform set_config('trilha.conta', '00000000-0000-0000-0000-000000000001', true);
  perform fn_evo_post_na_conta(v_b, '/message/sendText/qa-operadora', '{"number":"5571966660078","text":"x"}');
  perform pg_temp.ok(current_setting('trilha.conta', true) = '00000000-0000-0000-0000-000000000001', '[T79] contexto devolvido');
  perform set_config('trilha.conta', '', true);
  begin perform 1 from (select 1) x; update config set valor = 'x' where chave = 'envios_por_conta_por_execucao';
    perform pg_temp.ok(false, '[T79] teto por conta aceita texto');
  exception when others then perform pg_temp.ok(sqlerrm like 'Valor inválido%', '[T79] teto por conta só inteiro'); end;
  perform pg_temp.ok((select prosrc ~ 'partition by e.conta_id' and prosrc ~ 'ordem_conta <= v_limite_conta'
                               and prosrc ~ 'and \(v_webhook or p.acao not in \(''reenviar'',''nao_recebeu''\)\)'
                        from pg_proc where oid = 'interno.fn_dispatcher_whatsapp()'::regprocedure)
                     and (select prosrc ~ 'fn_wa_texto_na_conta\(s.conta_id' from pg_proc where proname = 'fn_avisar_supervisores')
                     and (select prosrc ~ 'fn_ponto_wa_na_conta\(t.conta_id' from pg_proc where proname = 'fn_ponto_lembrete_almoco'),
                     '[T79] fila justa e avisos com a conta');
  -- vigia do canal da conta B (ativo desde o T78): duas voltas fora do ar = um e-mail; a volta = outro
  delete from alertas_email;
  update conta_canais set ativo = true, vig_req = null, vig_falhas = 0, vig_alertado_em = null, vig_fora_desde = null where conta_id = v_b;
  perform fn_vigiar_canais();
  for i in 1..3 loop
    select vig_req into v_req from conta_canais where conta_id = v_b;
    insert into net._http_response (id, status_code, content, created) values (v_req, 200, '{"instance":{"state":"close"}}', now());
    perform fn_vigiar_canais();
  end loop;
  perform pg_temp.ok((select vig_falhas = 3 and vig_alertado_em is not null from conta_canais where conta_id = v_b)
                     and (select count(*) from alertas_email where assunto like 'Trilha: WhatsApp de % fora do ar') = 1,
                     '[T79] queda do canal avisada uma vez');
  select vig_req into v_req from conta_canais where conta_id = v_b;
  insert into net._http_response (id, status_code, content, created) values (v_req, 200, '{"instance":{"state":"open"}}', now());
  perform fn_vigiar_canais();
  perform pg_temp.ok((select vig_falhas = 0 and vig_alertado_em is null and vig_estado = 'open' from conta_canais where conta_id = v_b)
                     and exists (select 1 from alertas_email where assunto = 'Trilha: WhatsApp de ' || left(v_nome, 60) || ' de volta')
                     and not exists (select 1 from net._http_response where id = v_req), '[T79] volta do canal avisada');
end $$;

-- T80 recuperação da verificação em duas etapas (migration 140) ------------------------------------------------------
-- o texto do WhatsApp fica guardado (o envio é stub), para ler o código; o stub simples volta no fim
create or replace function fn_evo_post(p_path text, p_body jsonb) returns bigint language sql as $$
  insert into qa values ('ultimo_wa', p_body->>'number' || ':' || coalesce(p_body->>'text', '')) on conflict (k) do update set v = excluded.v;
  select 0::bigint $$;
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_uid uuid := '00000000-0000-0000-0000-0000000000f0';
  v_r jsonb; v_cod text; v_ok boolean; v_id bigint; v_ant uuid;
begin
  insert into conta_membros (conta_id, email, nome, papel) values (v_b, 'qa-recupera@teste.local', 'QA MFA', 'gestor');
  insert into auth.users (id, email, aud, role) values (v_uid, 'qa-recupera@teste.local', 'authenticated', 'authenticated');
  -- WhatsApp de recuperação pelo admin da conta, com aviso à pessoa
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_definir_telefone_usuario('qa-recupera@teste.local', '71955'); exception when others then v_ok := sqlerrm like 'WhatsApp inválido%'; end;
  perform pg_temp.ok(v_ok, '[T80] WhatsApp inválido');
  perform app_definir_telefone_usuario('qa-recupera@teste.local', '+55 71 95555-0080');
  perform pg_temp.ok((select telefone_e164 = '5571955550080' from conta_membros where conta_id = v_b and email = 'qa-recupera@teste.local')
                     and exists (select 1 from alertas_email where para = array['qa-recupera@teste.local'] and assunto like '%WhatsApp de recuperação%')
                     and exists (select 1 from app_usuarios() u where u.email = 'qa-recupera@teste.local' and u.telefone_e164 = '5571955550080'),
                     '[T80] WhatsApp cadastrado e pessoa avisada');
  perform set_config('request.jwt.claims', '', true);
  -- sem a Edge Function configurada, o texto sensível nem fica guardado
  perform fn_alerta_email('qa sensível', 'código 123456', array['qa-recupera@teste.local'], true);
  perform pg_temp.ok((select texto not like '%123456%' and erro is not null from alertas_email where assunto = 'qa sensível'),
                     '[T80] sem envio configurado, sensível não fica guardado');
  insert into config (chave, valor) values ('alerta_email_url', 'http://127.0.0.1:9/alerta-email')
    on conflict (chave) do update set valor = excluded.valor;
  -- código por e-mail: só para a pessoa, e o texto some depois do envio
  v_r := fn_mfa_recuperacao_pedir('QA-RECUPERA@teste.local', 'email');
  select id, substring(texto from '([0-9]{6})') into v_id, v_cod from alertas_email where para = array['qa-recupera@teste.local'] and sensivel order by id desc limit 1;
  perform pg_temp.ok(v_r->>'enviado' = 'email' and v_cod ~ '^[0-9]{6}$', '[T80] código pelo e-mail');
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa-recupera@teste.local', 'email'); exception when others then v_ok := sqlerrm like 'Código enviado há pouco%'; end;
  perform pg_temp.ok(v_ok, '[T80] pedido repetido em menos de um minuto');
  -- código errado: recusado sem exceção e a tentativa fica contada
  v_r := fn_mfa_recuperacao_confirmar('qa-recupera@teste.local', case when v_cod = '000000' then '111111' else '000000' end, null);
  perform pg_temp.ok(v_r->>'erro' = 'Código errado ou vencido.'
                     and (select tentativas = 1 from mfa_recuperacoes where email = 'qa-recupera@teste.local' and canal = 'email'), '[T80] código errado contado');
  v_r := fn_mfa_recuperacao_confirmar('qa-recupera@teste.local', v_cod, null);
  -- confirmar não gasta o código: só o concluir, depois de o Auth apagar os fatores
  perform pg_temp.ok((v_r->>'usuario')::uuid = v_uid and (v_r->>'email_ok')::boolean and not (v_r->>'whatsapp_ok')::boolean
                     and (select usado_em is null from mfa_recuperacoes where email = 'qa-recupera@teste.local' and canal = 'email'),
                     '[T80] confirmar não gasta o código');
  perform fn_mfa_recuperacao_concluir('qa-recupera@teste.local', true, false);
  perform pg_temp.ok((v_r->>'usuario')::uuid = v_uid
                     and (select usado_em is not null from mfa_recuperacoes where email = 'qa-recupera@teste.local' and canal = 'email')
                     and exists (select 1 from alertas_email where para = array['qa-recupera@teste.local'] and assunto like '%foi trocada')
                     and exists (select 1 from alertas_email where para is null and assunto like '%trocada (qa-recupera@teste.local)'),
                     '[T80] recuperação pelo e-mail, com avisos');
  perform pg_temp.ok((fn_mfa_recuperacao_confirmar('qa-recupera@teste.local', v_cod, null)->>'erro') is not null, '[T80] código não vale duas vezes');
  perform fn_segredo_gravar('ALERTA_EMAIL_TOKEN', repeat('cd', 32));
  perform fn_alerta_email_resultado(repeat('cd', 32), v_id, true, null);
  perform pg_temp.ok((select texto not like '%' || v_cod || '%' from alertas_email where id = v_id), '[T80] código apagado depois do envio');
  -- WhatsApp: pelo número cadastrado
  v_r := fn_mfa_recuperacao_pedir('qa-recupera@teste.local', 'whatsapp');
  v_cod := substring((select v from qa where k = 'ultimo_wa') from ':.*([0-9]{6})');
  perform pg_temp.ok(v_r->>'destino' = '***0080' and (select v like '5571955550080:%' from qa where k = 'ultimo_wa')
                     and (select envio_req = 0 from mfa_recuperacoes where email = 'qa-recupera@teste.local' and canal = 'whatsapp')
                     and (fn_mfa_recuperacao_confirmar('qa-recupera@teste.local', null, v_cod)->>'usuario')::uuid = v_uid,
                     '[T80] recuperação pelo WhatsApp');
  -- um pedido novo anula o código anterior
  update mfa_recuperacoes set criado_em = criado_em - interval '2 minutes' where email = 'qa-recupera@teste.local';
  select id into v_ant from mfa_recuperacoes where email = 'qa-recupera@teste.local' and canal = 'whatsapp' order by criado_em desc limit 1;
  perform fn_mfa_recuperacao_pedir('qa-recupera@teste.local', 'whatsapp');
  perform pg_temp.ok((select expira_em <= now() from mfa_recuperacoes where id = v_ant)
                     and (select count(*) = 1 from mfa_recuperacoes where email = 'qa-recupera@teste.local' and canal = 'whatsapp' and expira_em > now()),
                     '[T80] pedido novo anula o anterior');
  -- plataforma: um código só não basta
  insert into auth.users (id, email, aud, role) values ('00000000-0000-0000-0000-0000000000f1', 'qa-admin@teste.local', 'authenticated', 'authenticated')
    on conflict do nothing;
  perform fn_mfa_recuperacao_pedir('qa-admin@teste.local', 'email');
  v_cod := substring((select texto from alertas_email where para = array['qa-admin@teste.local'] and sensivel order by id desc limit 1) from '([0-9]{6})');
  perform pg_temp.ok((fn_mfa_recuperacao_confirmar('qa-admin@teste.local', v_cod, null)->>'erro') like 'Confirme os códigos%',
                     '[T80] plataforma precisa dos dois códigos');
  -- plataforma: WhatsApp só pelo número da conta da operadora, nunca pelo de um cliente
  insert into conta_membros (conta_id, email, nome, papel, telefone_e164) values (v_b, 'qa-admin@teste.local', 'QA admin', 'admin', '5571955550081')
    on conflict (conta_id, email) do update set telefone_e164 = excluded.telefone_e164, ativo = true;
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa-admin@teste.local', 'whatsapp'); exception when others then v_ok := sqlerrm like 'Nenhum WhatsApp cadastrado%'; end;
  perform pg_temp.ok(v_ok, '[T80] plataforma não recupera pelo número de um cliente');
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('ninguem@teste.local', 'email'); exception when others then v_ok := sqlerrm like 'Usuário sem acesso%'; end;
  perform pg_temp.ok(v_ok, '[T80] quem não é usuário não pede');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
create or replace function fn_evo_post(p_path text, p_body jsonb) returns bigint language sql as $$ select 0::bigint $$;
-- T81 entrada repetível e provisionamento (migration 141, F8a) -----------------------------------------------------
do $$
declare v_id uuid; v_ok boolean; v_n int; v_p jsonb;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_id := app_plataforma_criar_conta('QA Entrada', 'dono-entrada@teste.local', 'Dono', array['ponto', 'escala'], 'ba', 'Salvador');
  select count(*) into v_n from plataforma_log where conta_alvo = v_id;
  -- repetir com os mesmos dados (convite que falhou, rede que caiu) devolve a mesma conta e não grava nada
  perform pg_temp.ok(app_plataforma_criar_conta(' qa entrada ', 'Dono-Entrada@teste.local', null, array['escala', 'ponto', 'ponto']) = v_id
                     and (select count(*) from contas where lower(nome) = 'qa entrada') = 1
                     and (select count(*) from conta_membros where conta_id = v_id) = 1
                     and (select count(*) from conta_modulos where conta_id = v_id) = 2
                     and (select count(*) from plataforma_log where conta_alvo = v_id) = v_n,
                     '[T81] criar de novo devolve a mesma conta');
  v_ok := false;
  begin perform app_plataforma_criar_conta('QA Entrada', 'dono-entrada@teste.local', null, array['ponto']);
  exception when others then v_ok := sqlerrm like '%com outros módulos%'; end;
  perform pg_temp.ok(v_ok, '[T81] módulos diferentes recusados');
  v_ok := false;
  begin perform app_plataforma_criar_conta('QA Entrada', 'dono-entrada@teste.local', null, array['ponto', 'escala'], 'PE', 'Recife');
  exception when others then v_ok := sqlerrm like '%com outra sede%'; end;
  perform pg_temp.ok(v_ok, '[T81] sede diferente recusada');
  -- estado e a regra "ativa só no estado ativa"
  perform pg_temp.ok((select estado = 'ativa' from contas where id = v_id), '[T81] conta nasce no estado ativa');
  v_ok := false;
  begin update contas set estado = 'encerrada' where id = v_id; exception when check_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T81] conta encerrada não fica ativa');
  update contas set ativa = false, estado = 'encerrada', encerrada_em = now(), apagar_em = now() + interval '30 days' where id = v_id;
  v_ok := false;
  begin perform app_plataforma_criar_conta('QA Entrada', 'dono-entrada@teste.local', null, array['ponto', 'escala'], 'BA', 'Salvador');
  exception when others then v_ok := sqlerrm like '%encerrada. Escolha outro nome%'; end;
  perform pg_temp.ok(v_ok, '[T81] conta encerrada não é reaproveitada');
  update contas set estado = 'ativa', ativa = true, encerrada_em = null, apagar_em = null where id = v_id;
  -- provisionamento: o que falta aparece; a conta nova tem admin e sede, sem login, canal, empresa e equipe
  select x.p into v_p from (select e->'provisionamento' as p from jsonb_array_elements(app_plataforma_contas()) e
                             where (e->>'id')::uuid = v_id) x;
  perform pg_temp.ok(jsonb_array_length(v_p) = 6
                     and (select bool_and((i->>'ok')::boolean = (i->>'item' in ('admin', 'sede'))) from jsonb_array_elements(v_p) i),
                     '[T81] provisionamento mostra o que falta');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_criar_conta('QA Entrada', 'dono-entrada@teste.local', null, array['ponto', 'escala']);
  exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T81] só a plataforma cria conta');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
-- T82 encerrar e reabrir a conta (migration 142, F8b) -----------------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tec uuid; v_ok boolean; v_r jsonb; v_tok text; v_esc uuid; v_loc uuid;
begin
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  -- antes: a conta B opera (painel, WhatsApp, webhook, app do ponto)
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, conta_id) values ('QA82', '5571966660082', true, true, v_b) returning id into v_tec;
  insert into ponto_sessoes (tecnico_id, token_hash, expira_em) values (v_tec, fn_sha256('qa82-token'), now() + interval '1 hour');
  insert into ponto_codigos (tecnico_id, codigo_hash, origem, expira_em) values (v_tec, 'x', 'whatsapp', now() + interval '5 minutes');
  -- escala de amanhã da conta B, na fila do motor (janela de envio aberta o dia todo)
  insert into locais (conta_id, nome, cliente, cidade) values (v_b, 'QA82 local', 'QA', 'Salvador') returning id into v_loc;
  insert into escalas (conta_id, tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_b, v_tec, v_loc, current_date + 2, time '10:00', 'QA82', 'agendada', 'qa') returning id into v_esc;
  update config set valor = '00:00' where chave = 'janela_envio_inicio';
  update config set valor = '23:59' where chave = 'janela_envio_fim';
  v_tok := fn_segredo((select webhook_segredo from conta_canais where conta_id = v_b));
  -- desligado até a F8d (migration 146): recusa; o resto do teste liga o interruptor
  v_ok := false;
  begin perform app_plataforma_encerrar_conta(v_b, 'teste desligado'); exception when others then v_ok := sqlerrm like 'O encerramento de conta está desligado%'; end;
  perform pg_temp.ok(v_ok and (select ativa from contas where id = v_b), '[T82] encerramento desligado até a exclusão existir');
  insert into config (chave, valor) values ('encerramento_ativo', 'true') on conflict (chave) do update set valor = excluded.valor;
  perform set_config('trilha.conta', v_b::text, true);
  perform pg_temp.ok(fn_conta_operante(v_b) and fn_ponto_sessao('qa82-token') = v_tec
                     and fn_evo_destino('/message/sendText/' || fn_config('evolution_instancia'), '5571966660082') is not null
                     and fn_webhook_conta(v_tok, 'cliente-b') = v_b
                     and fn_conta_de('qa-b@teste.local', v_b::text) = v_b
                     and ((now() at time zone fn_config('fuso'))::time >= time '23:59' or exists (select 1 from vw_acoes_pendentes where escala_id = v_esc)),
                     '[T82] conta ativa opera');
  -- suspensão manual: para o painel e o envio, mas não o app do ponto nem a entrada do webhook (o ponto não pode parar)
  update contas set ativa = false where id = v_b;
  perform pg_temp.ok(fn_evo_destino('/message/sendText/' || fn_config('evolution_instancia'), '5571966660082') is null
                     and not exists (select 1 from vw_acoes_pendentes where escala_id = v_esc)
                     and fn_ponto_sessao('qa82-token') = v_tec and fn_webhook_conta(v_tok, 'cliente-b') = v_b,
                     '[T82] suspensa: envio para, ponto e webhook seguem');
  update contas set ativa = true where id = v_b;
  -- recusas
  v_ok := false;
  begin perform app_plataforma_encerrar_conta('00000000-0000-0000-0000-000000000001', 'teste'); exception when others then v_ok := sqlerrm like 'A conta da operadora%'; end;
  perform pg_temp.ok(v_ok, '[T82] operadora não encerra');
  v_ok := false;
  begin perform app_plataforma_encerrar_conta(v_b, ' '); exception when others then v_ok := sqlerrm like 'Informe o motivo%'; end;
  perform pg_temp.ok(v_ok, '[T82] motivo obrigatório');
  -- encerrar: tudo para na hora
  v_r := app_plataforma_encerrar_conta(v_b, 'fim do contrato (teste)');
  perform pg_temp.ok(v_r->>'estado' = 'encerrada'
                     and (select not ativa and estado = 'encerrada' and apagar_em between now() + interval '29 days' and now() + interval '31 days'
                            from contas where id = v_b)
                     and exists (select 1 from plataforma_log where conta_alvo = v_b and acao = 'encerrar_conta'),
                     '[T82] conta encerrada com prazo de 30 dias');
  v_ok := false;
  begin perform fn_ponto_sessao('qa82-token'); exception when others then v_ok := sqlerrm like 'Sessão encerrada%'; end;
  perform pg_temp.ok(v_ok and (select encerrada_em is not null from ponto_sessoes where tecnico_id = v_tec)
                     and not exists (select 1 from ponto_codigos where tecnico_id = v_tec and expira_em > now()),
                     '[T82] app do ponto parado');
  perform pg_temp.ok(not fn_conta_operante(v_b)
                     and fn_evo_destino('/message/sendText/' || fn_config('evolution_instancia'), '5571966660082') is null
                     and not exists (select 1 from vw_acoes_pendentes where escala_id = v_esc)
                     and not exists (select 1 from vw_ligacoes_pendentes p join escalas e on e.id = p.escala_id where e.conta_id = v_b),
                     '[T82] WhatsApp, painel e filas param');
  v_ok := false;
  begin perform fn_webhook_conta(v_tok, 'cliente-b'); exception when others then v_ok := sqlerrm = 'token invalido'; end;
  perform pg_temp.ok(v_ok, '[T82] webhook recusado');
  v_ok := false;
  begin perform fn_conta_de('qa-b@teste.local', v_b::text); exception when others then v_ok := sqlerrm like 'Sem acesso%'; end;
  perform pg_temp.ok(v_ok, '[T82] painel recusa a conta encerrada');
  -- a operadora segue enviando
  perform set_config('trilha.conta', '00000000-0000-0000-0000-000000000001', true);
  perform pg_temp.ok(fn_conta_operante('00000000-0000-0000-0000-000000000001'), '[T82] operadora não muda');
  perform set_config('trilha.conta', '', true);
  v_ok := false;
  begin perform app_plataforma_salvar_conta(v_b, 'QA B', true, array['escala', 'ponto']); exception when others then v_ok := sqlerrm like 'Conta encerrada%'; end;
  perform pg_temp.ok(v_ok, '[T82] editar não religa conta encerrada');
  perform pg_temp.ok((select e->>'estado' = 'encerrada' and e->>'apagar_em' is not null from jsonb_array_elements(app_plataforma_contas()) e
                       where (e->>'id')::uuid = v_b), '[T82] lista mostra o encerramento');
  -- reabrir: dentro do prazo volta; fora do prazo, não
  perform app_plataforma_reabrir_conta(v_b);
  perform pg_temp.ok((select ativa and estado = 'ativa' and apagar_em is null from contas where id = v_b)
                     and fn_webhook_conta(v_tok, 'cliente-b') = v_b
                     and exists (select 1 from plataforma_log where conta_alvo = v_b and acao = 'reabrir_conta'),
                     '[T82] reaberta dentro do prazo');
  v_ok := false;
  begin perform fn_ponto_sessao('qa82-token'); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T82] sessão antiga do ponto não volta');
  perform app_plataforma_encerrar_conta(v_b, 'teste do prazo');
  update contas set apagar_em = now() - interval '1 minute' where id = v_b;
  v_ok := false;
  begin perform app_plataforma_reabrir_conta(v_b); exception when others then v_ok := sqlerrm like 'O prazo para reabrir acabou%'; end;
  perform pg_temp.ok(v_ok, '[T82] fora do prazo não reabre');
  update contas set estado = 'ativa', ativa = true, encerrada_em = null, apagar_em = null where id = v_b;
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_encerrar_conta(v_b, 'sem poder'); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T82] só a plataforma encerra');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
-- T83 exportação completa da conta (migration 143, F8c-1) -------------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_id uuid; v_id2 uuid; v_ok boolean; v_d jsonb; v_csv text; v_tok text := repeat('ab', 32); v_n int;
begin
  perform set_config('request.headers', '{}', true);
  perform fn_segredo_gravar('EXPORTACAO_TOKEN', v_tok);
  delete from conta_exportacoes where conta_id = v_b;   -- as finais dos encerramentos do T82 ficaram na fila (sem URL)
  -- o que entra: toda tabela com conta_id, sem segredo, hash de acesso nem binário
  select count(*) into v_n from pg_class c where c.relnamespace = 'interno'::regnamespace and c.relkind in ('r', 'p')
     and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'conta_id' and not a.attisdropped);
  perform pg_temp.ok((select count(*) from fn_exportar_tabelas()) = v_n
                     and not exists (select 1 from fn_exportar_tabelas() t, unnest(t.colunas) c
                                      where c in ('segredo', 'webhook_segredo', 'token_hash', 'codigo_hash')
                                         or exists (select 1 from pg_attribute a where a.attrelid = ('interno.' || t.tabela)::regclass
                                                      and a.attname = c and a.atttypid = 'bytea'::regtype))
                     and not exists (select 1 from fn_exportar_tabelas() where cardinality(chave) = 0),
                     '[T83] todas as tabelas da conta, sem segredo nem binário');
  perform pg_temp.ok(fn_csv('a"b') = '"a""b"' and fn_csv(null) = '', '[T83] CSV com aspas e nulo');
  -- administrador da conta, só com duas etapas
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal1"}', true);
  v_ok := false;
  begin perform app_conta_exportar(); exception when others then v_ok := sqlerrm like '%duas etapas%' or sqlerrm like 'Confirme%'; end;
  perform pg_temp.ok(v_ok, '[T83] exportar exige duas etapas');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_id := app_conta_exportar();
  perform pg_temp.ok((select conta_id = v_b and estado = 'pendente' and origem = 'admin' from conta_exportacoes where id = v_id)
                     and exists (select 1 from jsonb_array_elements(app_exportacoes()) e where (e->>'id')::uuid = v_id),
                     '[T83] pedido do administrador na conta dele');
  v_ok := false;
  begin perform app_conta_exportar(); exception when others then v_ok := sqlerrm like 'Já há uma exportação%'; end;
  perform pg_temp.ok(v_ok, '[T83] um pedido por vez');
  perform set_config('request.jwt.claims', '', true);
  -- a Edge Function: token, páginas só da conta do pedido, resultado
  v_ok := false;
  begin perform fn_exportacao_dados(repeat('cd', 32), v_id); exception when others then v_ok := sqlerrm = 'token inválido'; end;
  perform pg_temp.ok(v_ok, '[T83] token errado recusado');
  v_d := fn_exportacao_dados(v_tok, v_id);
  perform pg_temp.ok((v_d->>'conta')::uuid = v_b and jsonb_array_length(v_d->'tabelas') = v_n
                     and fn_exportacao_dados(v_tok, v_id) is null, '[T83] pedido começa uma vez');
  v_csv := fn_exportar_csv(v_tok, v_id, 'tecnicos', 0, 20000);
  perform pg_temp.ok(array_length(string_to_array(v_csv, E'\n'), 1) = (select count(*) from tecnicos where conta_id = v_b)
                     and not exists (select 1 from tecnicos where conta_id <> v_b and v_csv like '%' || id::text || '%'),
                     '[T83] CSV só com a conta do pedido');
  perform pg_temp.ok(fn_exportar_csv(v_tok, v_id, 'tecnicos', 100000, 10) is null, '[T83] página depois do fim vem vazia');
  v_ok := false;
  begin perform fn_exportar_csv(v_tok, v_id, 'plataforma_admins', 0, 10); exception when others then v_ok := sqlerrm like 'tabela fora%'; end;
  perform pg_temp.ok(v_ok, '[T83] tabela de fora recusada');
  perform fn_exportacao_resultado(v_tok, v_id, true, v_b || '/' || v_id || '.zip', 1234, repeat('0', 64), null);
  perform pg_temp.ok((select estado = 'pronta' and expira_em > now() + interval '6 days' from conta_exportacoes where id = v_id),
                     '[T83] pronta por 7 dias');
  -- link: administrador ativo da conta ou plataforma, com duas etapas
  perform pg_temp.ok(fn_exportacao_link('qa-b@teste.local', 'aal2', v_id) = v_b || '/' || v_id || '.zip'
                     and fn_exportacao_link('qa-admin@teste.local', 'aal2', v_id) is not null, '[T83] link para quem pode');
  v_ok := false;
  begin perform fn_exportacao_link('qa-b@teste.local', 'aal1', v_id); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T83] link sem duas etapas recusado');
  v_ok := false;
  begin perform fn_exportacao_link('ninguem@teste.local', 'aal2', v_id); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T83] link para quem não é da conta recusado');
  update conta_exportacoes set expira_em = now() - interval '1 minute' where id = v_id;
  select count(*) into v_n from fn_exportacoes_vencidas(v_tok) a where a.arquivo = v_b || '/' || v_id || '.zip';
  -- só sai da lista depois de a Edge Function confirmar que apagou o arquivo
  perform pg_temp.ok(v_n = 1 and (select estado = 'expirando' from conta_exportacoes where id = v_id), '[T83] pacote vencido vai para a remoção');
  perform fn_exportacoes_apagadas(v_tok, array[v_id]);
  perform pg_temp.ok((select estado = 'expirada' from conta_exportacoes where id = v_id), '[T83] pacote vencido sai depois de apagado');
  -- encerramento: exportação final e o link por e-mail aos administradores
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform app_plataforma_encerrar_conta(v_b, 'teste da exportação final');
  select id into v_id2 from conta_exportacoes where conta_id = v_b and origem = 'encerramento';
  perform fn_exportacao_dados(v_tok, v_id2);
  perform fn_exportacao_resultado(v_tok, v_id2, true, v_b || '/' || v_id2 || '.zip', 10, repeat('1', 64), null, 'https://exemplo.local/link');
  perform pg_temp.ok(exists (select 1 from alertas_email where sensivel and assunto like '%exportação final%'
                               and 'qa-b@teste.local' = any (para)),
                     '[T83] exportação final avisada aos administradores');
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(app_plataforma_exportacoes(v_b)) e where (e->>'id')::uuid = v_id2),
                     '[T83] plataforma vê as exportações');
  perform app_plataforma_reabrir_conta(v_b);
  -- falha: volta para a fila até 3 tentativas
  v_id := app_plataforma_exportar_conta(v_b);
  perform fn_exportacao_dados(v_tok, v_id);
  perform fn_exportacao_resultado(v_tok, v_id, false, null, null, null, 'erro de teste');
  perform pg_temp.ok((select estado = 'pendente' and erro = 'erro de teste' from conta_exportacoes where id = v_id),
                     '[T83] falha volta para a fila');
  -- manutenção do motor: retoma a falha depois de 2 min e, na 3ª tentativa travada, dá como falha e avisa a plataforma
  insert into config (chave, valor) values ('exportacao_url', 'http://127.0.0.1:9/exportar-conta')
    on conflict (chave) do update set valor = excluded.valor;
  update conta_exportacoes set concluido_em = now() - interval '3 minutes' where id = v_id;
  select count(*) into v_n from net.http_request_queue;
  perform fn_exportacoes_manutencao();
  perform pg_temp.ok((select count(*) from net.http_request_queue) > v_n, '[T83] motor retoma o pedido que falhou');
  update conta_exportacoes set estado = 'gerando', tentativas = 3, iniciado_em = now() - interval '20 minutes', origem = 'encerramento'
   where id = v_id;
  perform fn_exportacoes_manutencao();
  perform pg_temp.ok((select estado = 'falhou' from conta_exportacoes where id = v_id)
                     and exists (select 1 from alertas_email where para is null and assunto like '%exportação final%falhou'),
                     '[T83] final travada vira falha e avisa a plataforma');
  delete from alertas_email where assunto like '%exportação final%falhou';
  update conta_exportacoes set estado = 'pendente', tentativas = 0, criado_em = now() - interval '2 hours' where id = v_id;
  perform fn_exportacoes_manutencao();
  perform pg_temp.ok((select estado = 'falhou' from conta_exportacoes where id = v_id)
                     and exists (select 1 from alertas_email where assunto like '%exportação final%falhou'),
                     '[T83] final que nunca começou avisa em 1 hora');
  -- saúde sai com a máscara do painel
  v_id := app_plataforma_exportar_conta(v_b);
  perform fn_exportacao_dados(v_tok, v_id);
  insert into ponto_justificativas (conta_id, empresa_id, tecnico_id, motivo, data, observacao, canal, status)
  select v_b, e.id, t.id, (select codigo from ponto_motivos where saude order by codigo limit 1), current_date,
         'qa83 dado de saúde', 'painel', 'pendente'
    from tecnicos t, empresas e where t.conta_id = v_b and e.conta_id = v_b limit 1;
  v_csv := fn_exportar_csv(v_tok, v_id, 'ponto_justificativas', 0, 20000);
  perform pg_temp.ok(v_csv not like '%qa83 dado de saúde%' and v_csv like '%"saude"%', '[T83] saúde mascarada no CSV');
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_plataforma_exportar_conta(v_b); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T83] só a plataforma exporta outra conta');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
-- T84 arquivos e saúde na exportação (migration 144, F8c-2) -----------------------------------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_id uuid; v_id2 uuid; v_ok boolean; v_a jsonb; v_tok text := repeat('ab', 32); v_jus uuid; v_anx uuid; v_csv text; v_n int;
begin
  perform set_config('request.headers', '{}', true);
  delete from conta_exportacoes where conta_id = v_b;
  -- planilha: fórmula escapada só no texto; número negativo fica como está
  perform pg_temp.ok(fn_csv_texto('=1+1') = '''=1+1' and fn_csv_texto('@x') = '''@x' and fn_csv_texto('normal') = 'normal'
                     and not exists (select 1 from fn_exportar_tabelas() t, unnest(t.colunas) c
                                      where t.tabela = 'conta_canais' and c in ('url', 'instancia')),
                     '[T84] fórmula escapada e canal sem endereço');
  -- desde a migration 147 o pedido do administrador nunca leva saúde (só o download protegido); as funções do pacote de
  -- saúde da exportação seguem testadas com um pedido com saúde feito direto
  update conta_membros set ve_saude = true where conta_id = v_b and email = 'qa-b@teste.local';
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_id := app_conta_exportar();
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.ok(not (select com_saude from conta_exportacoes where id = v_id), '[T84] pedido do administrador sem pacote de saúde');
  update conta_exportacoes set estado = 'falhou' where id = v_id;
  v_id := fn_exportar_pedir(v_b, 'qa-b@teste.local', 'admin', true, false);
  perform fn_exportacao_dados(v_tok, v_id);
  select j.id into v_jus from ponto_justificativas j where j.conta_id = v_b and j.observacao = 'qa83 dado de saúde';
  insert into ponto_justificativa_anexos (justificativa_id, tipo, tamanho, sha256, conteudo, conta_id)
  values (v_jus, 'image/png', 4, encode(sha256('qa84'::bytea), 'hex'), fn_ponto_cofre_cifrar('qa84'::bytea), v_b) returning id into v_anx;
  v_a := fn_exportar_arquivos(v_tok, v_id);
  perform pg_temp.ok((v_a->'anexos'->0->>'id')::uuid = v_anx and jsonb_typeof(v_a->'espelhos') = 'array'
                     and not exists (select 1 from jsonb_array_elements_text(v_a->'afd') x join empresas m on m.id = x::uuid where m.conta_id <> v_b),
                     '[T84] arquivos só da conta do pedido');
  select count(*) into v_n from ponto_anexo_acessos where anexo_id = v_anx;
  v_csv := fn_exportar_anexo(v_tok, v_id, v_anx);
  perform pg_temp.ok(decode(v_csv, 'base64') = 'qa84'::bytea
                     and (select count(*) from ponto_anexo_acessos where anexo_id = v_anx) = v_n + 1,
                     '[T84] anexo decifrado e o acesso registrado');
  v_csv := fn_exportar_saude_csv(v_tok, v_id);
  perform pg_temp.ok(v_csv like '%qa83 dado de saúde%', '[T84] saúde completa só no pacote de saúde');
  v_ok := false;
  begin perform fn_exportar_afd(v_tok, v_id, (select v::uuid from qa where k = 'emp')); exception when others then v_ok := sqlerrm like 'empresa fora%'; end;
  perform pg_temp.ok(v_ok, '[T84] AFD de empresa de outra conta recusado');
  perform fn_exportacao_resultado(v_tok, v_id, true, v_b || '/' || v_id || '.zip', 10, repeat('2', 64), null, null,
                                  v_b || '/' || v_id || '_saude.zip', 5, null);
  -- link: o pacote comum baixa e fica registrado; o de saúde guardado não sai mais (migration 147)
  v_ok := fn_exportacao_link('qa-admin@teste.local', 'aal2', v_id) = v_b || '/' || v_id || '.zip';
  perform pg_temp.ok(v_ok and (select count(*) from conta_exportacao_baixas where exportacao_id = v_id) = 1, '[T84] link e baixa registrada');
  v_ok := false;
  begin perform fn_exportacao_link('qa-b@teste.local', 'aal2', v_id, true); exception when others then v_ok := sqlerrm like 'Os dados de saúde agora saem%'; end;
  perform pg_temp.ok(v_ok, '[T84] pacote de saúde guardado não baixa mais');
  update conta_membros set ve_saude = false where conta_id = v_b and email = 'qa-b@teste.local';
  -- pedido da plataforma nunca tem saúde
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_id2 := app_plataforma_exportar_conta(v_b);
  perform fn_exportacao_dados(v_tok, v_id2);
  v_ok := false;
  begin perform fn_exportar_anexo(v_tok, v_id2, v_anx); exception when others then v_ok := sqlerrm like 'exportação sem saúde%'; end;
  perform pg_temp.ok(v_ok and not (select com_saude from conta_exportacoes where id = v_id2)
                     and fn_exportar_arquivos(v_tok, v_id2)->'anexos' = '[]'::jsonb, '[T84] plataforma sem saúde');
end $$;
-- T85 matriz de acesso única (migration 145; auditoria de 01/11, itens 1, 4, 6 e 8) -----------------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_um uuid := '00000000-0000-0000-0000-000000000001';
  v_tok text := repeat('ab', 32); v_id uuid; v_id2 uuid; v_csv text; v_txt text; v_tipo uuid; v_doc uuid; v_tec uuid; v_ok boolean; v_l jsonb;
begin
  perform set_config('request.headers', '{}', true);
  perform fn_segredo_gravar('EXPORTACAO_TOKEN', v_tok);
  -- lista branca: toda tabela de conta está classificada (tabela nova sem classificação faz este teste falhar)
  perform pg_temp.ok(not exists (select 1 from pg_class c where c.relnamespace = 'interno'::regnamespace and c.relkind in ('r', 'p')
                                    and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'conta_id' and not a.attisdropped)
                                    and c.relname not in (select tabela from fn_exportar_tabelas())),
                     '[T85] tabela de conta sem classificação na exportação');
  -- espelho assinado: sem rh_folhas, as colunas vão vazias e o PDF não entra
  select left(conteudo_texto, 30) into v_txt from ponto_espelhos where conta_id = v_um and conteudo_texto is not null limit 1;
  delete from conta_exportacoes where conta_id = v_um;
  v_id := fn_exportar_pedir(v_um, 'qa85', 'admin', false, false);
  perform fn_exportacao_dados(v_tok, v_id);
  v_csv := fn_exportar_csv(v_tok, v_id, 'ponto_espelhos', 0, 20000);
  perform pg_temp.ok(v_txt is not null and position(replace(v_txt, '"', '""') in v_csv) = 0
                     and fn_exportar_arquivos(v_tok, v_id)->'espelhos' = '[]'::jsonb, '[T85] sem rh_folhas, sem espelho assinado');
  update conta_exportacoes set estado = 'falhou' where id = v_id;
  v_id2 := fn_exportar_pedir(v_um, 'qa85', 'admin', false, true);
  perform fn_exportacao_dados(v_tok, v_id2);
  v_csv := fn_exportar_csv(v_tok, v_id2, 'ponto_espelhos', 0, 20000);
  perform pg_temp.ok(position(replace(v_txt, '"', '""') in v_csv) > 0, '[T85] com rh_folhas, o espelho vai inteiro');
  -- e na hora de baixar: o pacote com folha só para quem tem rh_folhas; a plataforma não leva
  perform fn_exportacao_resultado(v_tok, v_id2, true, v_um || '/' || v_id2 || '.zip', 1, repeat('5', 64), null);
  update conta_membros set rh_folhas = false where conta_id = v_um and email = 'qa-admin@teste.local';
  v_ok := false;
  begin perform fn_exportacao_link('qa-admin@teste.local', 'aal2', v_id2); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T85] sem rh_folhas não baixa o pacote com folha');
  update conta_membros set rh_folhas = true where conta_id = v_um and email = 'qa-admin@teste.local';
  perform pg_temp.ok(fn_exportacao_link('qa-admin@teste.local', 'aal2', v_id2) is not null, '[T85] com rh_folhas baixa');
  update conta_membros set rh_folhas = false where conta_id = v_um and email = 'qa-admin@teste.local';
  insert into plataforma_admins (email) values ('qa-plat85@teste.local') on conflict do nothing;
  v_ok := false;
  begin perform fn_exportacao_link('qa-plat85@teste.local', 'aal2', v_id2); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T85] plataforma não baixa o pacote com folha');
  delete from plataforma_admins where email = 'qa-plat85@teste.local';
  update conta_exportacoes set estado = 'falhou' where id = v_id2;
  -- plataforma: só o pacote comum
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  delete from conta_exportacoes where conta_id = v_b;
  v_id := app_plataforma_exportar_conta(v_b);
  perform pg_temp.ok((select not com_folha and not com_saude from conta_exportacoes where id = v_id), '[T85] plataforma sem folha nem saúde');
  -- ASO é saúde (o nome marca sozinho); o NR não
  insert into tipos_documento (nome, conta_id) values ('ASO periódico qa85', v_b) returning id into v_tipo;
  insert into tipos_documento (nome, conta_id) values ('Exame admissional qa85', v_b);
  perform pg_temp.ok((select saude from tipos_documento where id = v_tipo)
                     and (select saude from tipos_documento where nome = 'Exame admissional qa85')
                     and not (select saude from tipos_documento where nome like 'NR-10%' limit 1), '[T85] ASO e exame do PCMSO marcados como saúde');
  select id into v_tec from tecnicos where conta_id = v_b limit 1;
  insert into documentos (tecnico_id, caminho, nome_arquivo, enviado_por, tipo_documento_id, ocr_texto, conta_id)
  values (v_tec, v_tec || '/qa85.pdf', 'aso.pdf', 'qa', v_tipo, 'qa85 exame clinico', v_b) returning id into v_doc;
  -- admin sem ve_saude: vê a linha sem o caminho e não abre o arquivo; leitura nem vê
  update conta_membros set ve_saude = false where conta_id = v_b and email = 'qa-b@teste.local';
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  select e into v_l from jsonb_array_elements(app_documentos()) e where (e->>'id')::uuid = v_doc;
  perform pg_temp.ok(v_l->>'caminho' is null and (v_l->>'restrito')::boolean and not app_pode_gerir_documento(v_tec || '/qa85.pdf'),
                     '[T85] ASO fechado para quem não vê saúde');
  update conta_membros set ve_saude = true where conta_id = v_b and email = 'qa-b@teste.local';
  perform pg_temp.ok(app_pode_gerir_documento(v_tec || '/qa85.pdf'), '[T85] ASO abre com ve_saude');
  insert into conta_membros (conta_id, email, papel) values (v_b, 'qa-leitura85@teste.local', 'leitura');
  perform set_config('request.jwt.claims', '{"email":"qa-leitura85@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not exists (select 1 from jsonb_array_elements(app_documentos()) e where (e->>'id')::uuid = v_doc),
                     '[T85] leitura não vê ASO');
  perform set_config('request.jwt.claims', '', true);
  -- exportação: o ASO sai do pacote comum (arquivo e texto lido) e vai para o de saúde
  perform fn_exportacao_dados(v_tok, v_id);
  v_csv := fn_exportar_csv(v_tok, v_id, 'documentos', 0, 20000);
  v_l := fn_exportar_arquivos(v_tok, v_id);
  perform pg_temp.ok(v_csv not like '%qa85 exame clinico%'
                     and not exists (select 1 from jsonb_array_elements(v_l->'documentos') x where x->>'caminho' = v_tec || '/qa85.pdf')
                     and v_l->'documentos_saude' = '[]'::jsonb, '[T85] ASO fora do pacote comum');
  update conta_exportacoes set estado = 'falhou' where id = v_id;
  v_id := fn_exportar_pedir(v_b, 'qa85', 'admin', true, false);
  perform fn_exportacao_dados(v_tok, v_id);
  perform pg_temp.ok(exists (select 1 from jsonb_array_elements(fn_exportar_arquivos(v_tok, v_id)->'documentos_saude') x
                              where x->>'caminho' = v_tec || '/qa85.pdf'), '[T85] ASO no pacote de saúde');
end $$;
-- T86 saúde protegida (migration 147): termo, código na hora, download por pessoa, limite e limpeza ------------------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_tok text := repeat('ab', 32); v_r jsonb; v_ok boolean; v_d uuid; v_anx uuid; i int;
begin
  perform set_config('request.headers', '{}', true);
  perform fn_segredo_gravar('EXPORTACAO_TOKEN', v_tok);
  update conta_membros set ve_saude = false where conta_id = v_b and email = 'qa-b@teste.local';
  perform set_config('request.jwt.claims', '{"email":"qa-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false; begin perform app_saude_termo(); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T86] sem ve_saude não vê o termo');
  update conta_membros set ve_saude = true where conta_id = v_b and email = 'qa-b@teste.local';
  v_r := app_saude_termo();
  perform pg_temp.ok((v_r->>'versao')::int = 1 and not (v_r->>'aceito')::boolean and v_r->>'texto' like 'Termo de sigilo%', '[T86] termo vigente, ainda não aceito');
  -- sem aceite, não baixa
  v_ok := false; begin perform fn_saude_download_autorizar('qa-b@teste.local', 'aal2', now(), v_b, '1.2.3.4'); exception when others then v_ok := sqlerrm like 'Aceite o termo%'; end;
  perform pg_temp.ok(v_ok, '[T86] sem aceite do termo não baixa');
  v_ok := false; begin perform app_saude_aceitar_termo(99); exception when others then v_ok := sqlerrm like 'O termo mudou%'; end;
  perform pg_temp.ok(v_ok, '[T86] aceite de versão que não é a vigente recusado');
  perform app_saude_aceitar_termo(1);
  perform pg_temp.ok((app_saude_termo()->>'aceito')::boolean
                     and (select sha256 = (select sha256 from saude_termos where versao = 1) from saude_termo_aceites where conta_id = v_b and email = 'qa-b@teste.local'),
                     '[T86] aceite gravado com o hash do texto');
  v_ok := false; begin update saude_termo_aceites set ip = 'x' where conta_id = v_b; exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T86] aceite não se altera');
  perform set_config('request.jwt.claims', '', true);
  -- código do autenticador: precisa ser da hora (no máximo 5 min) e a sessão aal2
  v_ok := false; begin perform fn_saude_download_autorizar('qa-b@teste.local', 'aal1', now(), v_b, null); exception when others then v_ok := sqlerrm like 'Digite o código%'; end;
  perform pg_temp.ok(v_ok, '[T86] sem duas etapas recusado');
  v_ok := false; begin perform fn_saude_download_autorizar('qa-b@teste.local', 'aal2', now() - interval '10 minutes', v_b, null); exception when others then v_ok := sqlerrm like 'Digite o código%'; end;
  perform pg_temp.ok(v_ok, '[T86] código antigo (10 min) recusado');
  -- plataforma e leitura nunca
  v_ok := false; begin perform fn_saude_download_autorizar('qa-admin@teste.local', 'aal2', now(), v_b, null); exception when others then v_ok := sqlerrm like 'Sem permissão%'; end;
  perform pg_temp.ok(v_ok, '[T86] plataforma não baixa saúde');
  -- autorizado: registro, CSV completo e anexos da conta
  v_r := fn_saude_download_autorizar('qa-b@teste.local', 'aal2', now() - interval '1 minute', v_b, '1.2.3.4');
  v_d := (v_r->>'id')::uuid;
  select id into v_anx from ponto_justificativa_anexos where conta_id = v_b limit 1;
  perform pg_temp.ok(v_r->>'csv' like '%qa83 dado de saúde%' and exists (select 1 from jsonb_array_elements(v_r->'anexos') x where (x->>'id')::uuid = v_anx)
                     and exists (select 1 from saude_downloads where id = v_d and email = 'qa-b@teste.local' and ip = '1.2.3.4' and termo_versao = 1),
                     '[T86] download autorizado e registrado');
  v_ok := decode(fn_saude_anexo(v_d, v_anx), 'base64') = 'qa84'::bytea;
  perform pg_temp.ok(v_ok
                     and exists (select 1 from ponto_anexo_acessos where anexo_id = v_anx and email like 'download de saúde qa-b@teste.local%'),
                     '[T86] anexo decifrado e o acesso registrado');
  -- o download só vale 10 minutos
  update saude_downloads set criado_em = now() - interval '11 minutes' where id = v_d;
  v_ok := false; begin perform fn_saude_anexo(v_d, v_anx); exception when others then v_ok := sqlerrm like 'download fora%'; end;
  perform pg_temp.ok(v_ok, '[T86] download vencido não decifra');
  -- limite de 5 em 24 h
  for i in 1..4 loop perform fn_saude_download_autorizar('qa-b@teste.local', 'aal2', now(), v_b, null); end loop;
  v_ok := false; begin perform fn_saude_download_autorizar('qa-b@teste.local', 'aal2', now(), v_b, null); exception when others then v_ok := sqlerrm like 'Limite de 5%'; end;
  perform pg_temp.ok(v_ok, '[T86] limite de 5 downloads em 24 h');
  -- arquivo pronto vence em 15 min e só sai da lista depois de apagado
  perform fn_saude_resultado(v_d, true, v_b || '/saude/' || v_d || '.zip', 10, repeat('3', 64), 1, null);
  update saude_downloads set estado = 'pronto', criado_em = now() - interval '20 minutes' where id = v_d;
  perform pg_temp.ok(exists (select 1 from fn_saude_vencidos(v_tok) x where x.id = v_d), '[T86] arquivo de saúde vence em 15 min');
  perform fn_saude_apagados(v_tok, array[v_d]);
  perform pg_temp.ok((select estado = 'expirado' from saude_downloads where id = v_d), '[T86] sai da lista depois de apagado');
  -- zip que subiu sem o resultado gravado (gerando ou falhou): a limpeza apaga pelo caminho previsível
  update saude_downloads set estado = 'gerando', arquivo = null, criado_em = now() - interval '20 minutes'
   where id = (select id from saude_downloads where conta_id = v_b and estado = 'gerando' order by criado_em limit 1)
  returning id into v_d;
  update saude_downloads set estado = 'falhou', arquivo = null, criado_em = now() - interval '20 minutes'
   where id = (select id from saude_downloads where conta_id = v_b and estado = 'gerando' and id <> v_d order by criado_em limit 1)
  returning id into v_anx;
  perform pg_temp.ok((select count(*) = 2 from fn_saude_vencidos(v_tok) x
                       where (x.id = v_d and x.arquivo = v_b || '/saude/' || v_d || '.zip')
                          or (x.id = v_anx and x.arquivo = v_b || '/saude/' || v_anx || '.zip')),
                     '[T86] zip sem resultado gravado também é apagado');
  perform fn_saude_apagados(v_tok, array[v_d, v_anx]);
  perform pg_temp.ok((select count(*) = 2 from saude_downloads where id in (v_d, v_anx) and estado = 'expirado'), '[T86] e sai da lista');
  -- o texto do termo não muda (versão nova é linha nova)
  v_ok := false; begin update saude_termos set texto = 'x' where versao = 1; exception when others then v_ok := sqlerrm like 'O termo de confidencialidade%'; end;
  perform pg_temp.ok(v_ok, '[T86] texto do termo imutável');
end $$;
-- T87 painel da produção no Cloudflare (migration 148): o banco vazio nasce com a app_url da Vercel (migration 89) e a 148 troca
do $$
begin
  perform pg_temp.ok(fn_config('app_url') = 'https://trilha.david-cerqueira.workers.dev', '[T87] app_url no Worker trilha: ' || coalesce(fn_config('app_url'), '-'));
end $$;
-- T88 MFA obrigatório para administrador (migration 149): da pessoa, plataforma sempre, gestor livre, interruptor -------
do $$
declare
  v_b uuid := (select v::uuid from qa where k = 'conta_b');
  v_ok boolean; v_r jsonb;
begin
  update contas set ativa = true where id = v_b;
  insert into conta_membros (conta_id, email, nome, papel, ativo) values
    (v_b, 'qa-mfa-admin@teste.local', 'QA MFA admin', 'admin', true),
    (v_b, 'qa-mfa-gestor@teste.local', 'QA MFA gestor', 'gestor', true),
    (v_b, 'qa-mfa-alvo@teste.local', 'QA MFA alvo', 'leitura', true)
  on conflict (conta_id, email) do update set papel = excluded.papel, ativo = true;
  update interno.config set valor = 'true' where chave = 'mfa_obrigatorio_admin';
  perform set_config('request.headers', json_build_object('x-conta', v_b)::text, true);
  -- admin em aal1: recusado com o código TRMFA; o painel recebe mfa_obrigatorio = true
  perform set_config('request.jwt.claims', '{"email":"qa-mfa-admin@teste.local","role":"authenticated","aal":"aal1"}', true);
  v_ok := false; begin perform app_exigir(array['admin']); exception when sqlstate 'TRMFA' then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T88] admin sem a segunda etapa recusado (TRMFA)');
  v_r := app_meu_acesso();
  perform pg_temp.ok((v_r->>'mfa_obrigatorio')::boolean, '[T88] painel do admin recebe mfa_obrigatorio');
  perform pg_temp.ok(not app_pode_gerir_documentos(), '[T88] admin em aal1 não gere documentos');
  -- admin em aal2: passa
  perform set_config('request.jwt.claims', '{"email":"qa-mfa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(app_exigir(array['admin']) = 'qa-mfa-admin@teste.local', '[T88] admin com a segunda etapa passa');
  -- gestor em aal1: não muda
  perform set_config('request.jwt.claims', '{"email":"qa-mfa-gestor@teste.local","role":"authenticated","aal":"aal1"}', true);
  perform pg_temp.ok(app_exigir(array['gestor']) = 'qa-mfa-gestor@teste.local'
                     and not (app_meu_acesso()->>'mfa_obrigatorio')::boolean, '[T88] gestor sem a segunda etapa continua');
  -- Edge Functions de convite e exclusão (p_aal)
  v_ok := false; begin perform fn_convite_autorizar('qa-mfa-admin@teste.local', 'aal1', v_b, 'qa-mfa-alvo@teste.local');
  exception when others then v_ok := sqlerrm like 'Confirme o código%'; end;
  perform pg_temp.ok(v_ok, '[T88] convite de admin em aal1 recusado');
  v_ok := false; begin perform fn_usuario_excluir('qa-mfa-admin@teste.local', 'aal1', v_b, 'qa-mfa-alvo@teste.local');
  exception when others then v_ok := sqlerrm like 'Confirme o código%'; end;
  perform pg_temp.ok(v_ok, '[T88] exclusão de admin em aal1 recusada');
  -- a regra é da pessoa: admin da conta B e gestor da conta A, entrando em A em aal1, também é recusado
  insert into conta_membros (conta_id, email, nome, papel, ativo)
  values ('00000000-0000-0000-0000-000000000001', 'qa-mfa-admin@teste.local', 'QA MFA admin', 'gestor', true)
  on conflict (conta_id, email) do update set papel = 'gestor', ativo = true;
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-mfa-admin@teste.local","role":"authenticated","aal":"aal1"}', true);
  v_ok := false; begin perform app_exigir(array['gestor']); exception when sqlstate 'TRMFA' then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T88] admin de B entrando como gestor de A sem a segunda etapa é recusado');
  perform pg_temp.ok(not app_pode_gerir_documento('qualquer/arquivo.pdf'), '[T88] documento (Storage) fechado para ele em aal1');
  -- conta B inativa: deixa de ser admin ativo e a regra não o alcança mais
  update contas set ativa = false where id = v_b;
  perform pg_temp.ok(not fn_mfa_exigido('qa-mfa-admin@teste.local'), '[T88] admin só de conta inativa não é obrigado');
  update contas set ativa = true where id = v_b;
  perform set_config('request.headers', json_build_object('x-conta', v_b)::text, true);
  -- plataforma convidando em aal1: recusada
  insert into plataforma_admins (email) values ('qa-mfa-plat@teste.local') on conflict do nothing;
  v_ok := false; begin perform fn_convite_autorizar('qa-mfa-plat@teste.local', 'aal1', v_b, 'qa-mfa-alvo@teste.local');
  exception when others then v_ok := sqlerrm like 'Ative e confirme%'; end;
  perform pg_temp.ok(v_ok, '[T88] plataforma convidando sem a segunda etapa é recusada');
  delete from plataforma_admins where email = 'qa-mfa-plat@teste.local';
  -- interruptor desligado: libera o admin de conta, mas não a plataforma
  update interno.config set valor = 'false' where chave = 'mfa_obrigatorio_admin';
  perform set_config('request.jwt.claims', '{"email":"qa-mfa-admin@teste.local","role":"authenticated","aal":"aal1"}', true);
  perform pg_temp.ok(app_exigir(array['admin']) = 'qa-mfa-admin@teste.local', '[T88] interruptor desligado libera o admin de conta');
  insert into plataforma_admins (email) values ('qa-mfa-admin@teste.local') on conflict do nothing;
  v_ok := false; begin perform app_exigir(array['admin']); exception when sqlstate 'TRMFA' then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T88] plataforma continua obrigada com o interruptor desligado');
  delete from plataforma_admins where email = 'qa-mfa-admin@teste.local';
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.headers', '{}', true);
end $$;

-- T89 sábado de 4h (migration 150): a carga do dia decide; sem carga, ponto_jornada_sabado_min (240) -----------------
do $$
declare
  v_tec uuid := (select v::uuid from qa where k = 'tec7');
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_sab date := date '2031-03-08';   -- sábado
  v_sex date := date '2031-03-07';   -- sexta
  v_id uuid; r record; v_j jsonb; v_lim jsonb;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  perform pg_temp.ok(extract(isodow from v_sab) = 6 and extract(isodow from v_sex) = 5, '[T89] datas do teste');
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_sab, time '08:00', 'QA T89 sábado', 'rascunho', 'qa') returning id into v_id;
  select duracao_prevista_min, intervalo_min, hora_fim_prevista into r from escalas where id = v_id;
  perform pg_temp.ok(r.duracao_prevista_min = 240 and r.intervalo_min = 0 and r.hora_fim_prevista = time '12:00',
                     '[T89] sábado sai 08:00–12:00, 4h, sem intervalo: ' || r::text);
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, v_sex, time '08:00', 'QA T89 sexta', 'rascunho', 'qa') returning id into v_id;
  select duracao_prevista_min, intervalo_min, hora_fim_prevista into r from escalas where id = v_id;
  perform pg_temp.ok(r.duracao_prevista_min = 480 and r.intervalo_min = 60 and r.hora_fim_prevista = time '17:00',
                     '[T89] dia útil continua 8h: ' || r::text);
  -- mover de sexta para sábado recalcula (o gatilho olha o dia)
  delete from escalas where tecnico_id = v_tec and data_servico = v_sab;
  update escalas set data_servico = v_sab where id = v_id;
  select duracao_prevista_min, hora_fim_prevista into r from escalas where id = v_id;
  perform pg_temp.ok(r.duracao_prevista_min = 240 and r.hora_fim_prevista = time '12:00', '[T89] mover para o sábado recalcula: ' || r::text);
  -- Programação de sábado: o previsto é o mesmo da escala e não pede aceite de risco
  delete from escalas where id = v_id;
  v_lim := fn_programacao_limite(v_tec, v_sab, time '08:00');
  perform pg_temp.ok((v_lim->>'previsto_min')::int = 240 and (v_lim->>'excedente_min')::int = 0,
                     '[T89] Programação de sábado sem excedente: ' || v_lim::text);
  -- prévia do painel: com a data, o sábado; sem a data, a regra de sempre
  v_j := app_simular_jornada(time '08:00', v_sab);
  perform pg_temp.ok((v_j->>'trabalho_min')::int = 240 and v_j->>'hora_fim' = '12:00:00', '[T89] prévia do sábado: ' || v_j::text);
  v_j := app_simular_jornada(time '08:00');
  perform pg_temp.ok((v_j->>'trabalho_min')::int = 480, '[T89] prévia sem data continua 8h');
  -- CLT art. 71: de mais de 4h até 6h, 15 minutos de pausa; até 4h, nenhuma; 8h continua com 1h
  select * into r from fn_calcular_jornada(time '08:00', 300);
  perform pg_temp.ok(r.trabalho_min = 300 and r.intervalo_min = 15 and r.hora_fim = time '13:15', '[T89] 5h com 15 min de pausa: ' || r::text);
  select * into r from fn_calcular_jornada(time '08:00', 240);
  perform pg_temp.ok(r.intervalo_min = 0, '[T89] 4h sem pausa');
  perform pg_temp.ok((select pg_get_triggerdef(oid) ~ 'UPDATE OF hora_inicio, data_servico, tecnico_id'
                        from pg_trigger where tgname = 'trg_escalas_jornada'), '[T89] gatilho olha o dia e o técnico');
  perform set_config('request.headers', '{}', true);
end $$;

-- T90 régua de avisos (migration 150): +1h lembrete, +2h uma ligação, +3h último e gestor; nada a partir do fim ------
create or replace function fn_evo_post(p_path text, p_body jsonb) returns bigint language sql as $$
  insert into qa values ('r90:' || coalesce(p_body->>'number', ''), coalesce(current_setting('trilha.conta', true), ''))
  on conflict (k) do update set v = excluded.v;
  select 0::bigint $$;
do $$
declare
  v_tec uuid;
  v_loc uuid := (select v::uuid from qa where k = 'loc');
  v_a   uuid := '00000000-0000-0000-0000-000000000001';
  v_local time := (now() at time zone 'America/Bahia')::time;
  v_dow int := extract(isodow from now() at time zone 'America/Bahia')::int;
  v_e59 uuid; v_e60 uuid; v_e180 uuid; v_ontem uuid; v_lig uuid; v_tec_lig uuid; v_n int; v_ok boolean;
  v_old uuid; v_fal uuid; v_rec uuid;
  v_gestor text := '5571955559001';
  v_sup text;
  r record;
begin
  if v_local < time '00:05' or v_local > time '23:50' then
    raise notice 'T90: perto da meia-noite local, régua não conferida';
    return;
  end if;
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  update config set valor = 'America/Bahia' where chave = 'fuso';
  update config set valor = '00:00' where chave = 'janela_envio_inicio';
  update config set valor = '23:59' where chave = 'janela_envio_fim';
  update config set valor = '23:59' where chave = 'regua_fim';
  update config set valor = 'true' where chave = 'webhook_ativo';
  update config set valor = '1000' where chave in ('envios_por_execucao', 'envios_por_conta_por_execucao', 'supervisor_avisos_por_execucao');
  insert into config (chave, valor) values ('evolution_url', 'https://evo.teste'), ('evolution_instancia', 'qa-operadora')
  on conflict (chave) do update set valor = excluded.valor;
  perform pg_temp.ok(fn_config('max_tentativas') = '5' and fn_config('ligacao_max_por_escala') = '1'
                     and fn_config('ligacao_janela_fim') = '18:00' and fn_config('ligacao_max_por_dia') = '20',
                     '[T90] configs da régua');
  begin update config set valor = '0' where chave = 'regua_lembrete_min'; v_ok := false;
  exception when others then v_ok := sqlerrm like 'Valor inválido%'; end;
  perform pg_temp.ok(v_ok, '[T90] passo da régua não aceita zero');

  -- funcionário próprio (os da carga podem ter sido afastados ou desligados por testes anteriores)
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA T90 Régua', '5571955559004', true, true, pg_temp.cpf('790000004'), (select v::uuid from qa where k = 'emp'), true)
  returning id into v_tec;
  -- uma escala por cenário, cada uma com a escala entregue há N minutos
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-05-05', time '09:00', 'QA T90 59', 'notificada', 'qa-gestor90@teste.local') returning id into v_e59;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-05-06', time '09:00', 'QA T90 60', 'notificada', 'qa-gestor90@teste.local') returning id into v_e60;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-05-07', time '09:00', 'QA T90 180', 'notificada', 'qa-gestor90@teste.local') returning id into v_e180;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-05-08', time '09:00', 'QA T90 ontem', 'notificada', 'qa-gestor90@teste.local') returning id into v_ontem;
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, entregue_em, passo) values
    (v_e59,  'primeira', 1, 'texto_evolution', 'entregue', now() - interval '59 minutes',  now() - interval '59 minutes', 0),
    (v_e60,  'primeira', 1, 'texto_evolution', 'lida',     now() - interval '61 minutes',  now() - interval '61 minutes', 0),
    (v_e180, 'primeira', 1, 'texto_evolution', 'entregue', now() - interval '181 minutes', now() - interval '181 minutes', 0);
  -- enviada ontem: o passo vencido não sai hoje
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, entregue_em, passo, created_at)
  values (v_ontem, 'primeira', 1, 'texto_evolution', 'lida', now() - interval '1 day', now() - interval '1 day', 0, now() - interval '1 day');

  perform pg_temp.ok(not exists (select 1 from vw_acoes_pendentes where escala_id = v_e59 and acao is not null), '[T90] +59 min: nada');
  select acao, passo into r from vw_acoes_pendentes where escala_id = v_e60;
  perform pg_temp.ok(r.acao = 'reenviar' and r.passo = 1, '[T90] +60 min (lida): lembrete, passo 1: ' || coalesce(r::text, 'nada'));
  select acao, passo into r from vw_acoes_pendentes where escala_id = v_e180;
  perform pg_temp.ok(r.acao = 'reenviar' and r.passo = 3, '[T90] +180 min sem lembrete: vai direto ao último (não lido igual ao lido): ' || coalesce(r::text, 'nada'));
  perform pg_temp.ok(not exists (select 1 from vw_acoes_pendentes where escala_id = v_ontem and acao is not null), '[T90] passo de ontem não sai hoje');

  -- corte das 18h (aqui: o fim já passou) — nada sai
  update config set valor = to_char(v_local - interval '2 minutes', 'HH24:MI') where chave = 'regua_fim';
  perform pg_temp.ok(not exists (select 1 from vw_acoes_pendentes where escala_id in (v_e60, v_e180) and acao is not null), '[T90] depois do fim: nada');
  update config set valor = '23:59' where chave = 'regua_fim';

  -- falha de entrega repete o passo, não avança
  update notificacoes set status_envio = 'enviada', entregue_em = null, enviada_em = now() - interval '70 minutes' where escala_id = v_e60;
  select acao, passo into r from vw_acoes_pendentes where escala_id = v_e60;
  perform pg_temp.ok(r.acao = 'nao_recebeu' and r.passo = 0, '[T90] sem entrega: reenvia a escala, sem avançar: ' || coalesce(r::text, 'nada'));
  update notificacoes set status_envio = 'lida', entregue_em = now() - interval '61 minutes', enviada_em = now() - interval '61 minutes' where escala_id = v_e60;

  -- gestor que criou: membro ativo da conta da escala, com WhatsApp
  insert into conta_membros (conta_id, email, nome, papel, ativo, telefone_e164) values (v_a, 'qa-gestor90@teste.local', 'QA Gestor 90', 'gestor', true, v_gestor);
  select telefone_e164 into v_sup from tecnicos where is_supervisor and ativo and conta_id = v_a
     and (empresa_id is null or empresa_id = (select empresa_id from tecnicos where id = v_tec)) limit 1;
  update escalas set supervisor_avisado_em = now() where supervisor_avisado_em is null and not (id = any(array[v_e59, v_e60, v_e180, v_ontem]));
  delete from qa where k like 'r90:%';

  -- duas execuções seguidas: um envio por passo; o último avisa o gestor uma vez, pelo canal da conta
  perform fn_dispatcher_whatsapp();
  perform fn_dispatcher_whatsapp();
  select count(*) into v_n from notificacoes where escala_id = v_e60 and passo = 1;
  perform pg_temp.ok(v_n = 1, '[T90] lembrete saiu ' || v_n || ' vez(es)');
  select count(*) into v_n from notificacoes where escala_id = v_e180 and passo = 3;
  perform pg_temp.ok(v_n = 1, '[T90] último saiu ' || v_n || ' vez(es)');
  perform pg_temp.ok(not exists (select 1 from notificacoes where escala_id = v_e180 and passo = 1), '[T90] último não manda o lembrete atrasado junto');
  perform pg_temp.ok((select supervisor_avisado_em is not null from escalas where id = v_e180)
                     and (select supervisor_avisado_em is null from escalas where id = v_e60), '[T90] só o último avisa');
  perform pg_temp.ok((select v from qa where k = 'r90:' || v_gestor) = v_a::text, '[T90] gestor recebeu pelo canal da conta da escala');
  perform pg_temp.ok(v_sup is null or not exists (select 1 from qa where k = 'r90:' || v_sup), '[T90] com gestor, supervisores não recebem');
  perform pg_temp.ok((select detalhe->>'destino' = 'gestor' and not (detalhe ? 'telefone') from escala_eventos
                       where escala_id = v_e180 and evento = 'supervisor_acionado'), '[T90] histórico sem contato do gestor');
  v_ok := false;
  begin
    insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, passo)
    values (v_e60, 'lembrete', 9, 'texto_evolution', 'enviada', now(), 1);
  exception when unique_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T90] o banco recusa o mesmo passo duas vezes');
  perform pg_temp.ok((select prosrc ~ 'when unique_violation then' from pg_proc where oid = 'interno.fn_dispatcher_whatsapp()'::regprocedure),
                     '[T90] passo repetido no motor não vira falha');

  -- registros anteriores à 150 (sem passo): o lembrete conta como passo 1, então em +61 min nada sai
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-05-10', time '09:00', 'QA T90 antiga', 'notificada', 'qa') returning id into v_old;
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, entregue_em, created_at) values
    (v_old, 'primeira', 1, 'texto_evolution', 'entregue', now() - interval '61 minutes', now() - interval '61 minutes', now() - interval '61 minutes'),
    (v_old, 'lembrete', 2, 'texto_evolution', 'entregue', now() - interval '31 minutes', now() - interval '31 minutes', now() - interval '31 minutes');
  perform pg_temp.ok(not exists (select 1 from vw_acoes_pendentes where escala_id = v_old and acao is not null), '[T90] lembrete antigo sem passo conta como passo 1');

  -- dois reenvios por falha de entrega e falhou de novo: para de reenviar e avisa
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec, v_loc, date '2031-05-11', time '09:00', 'QA T90 falhas', 'notificada', 'qa') returning id into v_fal;
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, passo, created_at) values
    (v_fal, 'primeira',      1, 'texto_evolution', 'falha',   now() - interval '50 minutes', 0, now() - interval '50 minutes'),
    (v_fal, 'reenvio_falha', 2, 'texto_evolution', 'enviada', now() - interval '35 minutes', 0, now() - interval '35 minutes');
  select acao into r from vw_acoes_pendentes where escala_id = v_fal;
  perform pg_temp.ok(r.acao = 'nao_recebeu', '[T90] 1 reenvio sem entrega: reenvia de novo: ' || coalesce(r::text, 'nada'));
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, passo, created_at)
  values (v_fal, 'reenvio_falha', 3, 'texto_evolution', 'falha', now() - interval '20 minutes', 0, now() - interval '20 minutes');
  select acao into r from vw_acoes_pendentes where escala_id = v_fal;
  perform pg_temp.ok(r.acao = 'escalonar', '[T90] 2 reenvios e falhou de novo: avisa, sem 4ª cópia: ' || coalesce(r::text, 'nada'));
  -- com a régua fechada (depois das 18h), a falha esgotada ainda avisa (como antes da 150)
  update config set valor = to_char(v_local - interval '2 minutes', 'HH24:MI') where chave = 'regua_fim';
  select acao into r from vw_acoes_pendentes where escala_id = v_fal;
  perform pg_temp.ok(r.acao = 'escalonar', '[T90] falha esgotada avisa mesmo depois do fim da régua: ' || coalesce(r::text, 'nada'));
  update config set valor = '23:59' where chave = 'regua_fim';

  -- editar com nova confirmação abre outro ciclo: a régua recomeça e o gestor não é avisado na hora
  -- (funcionário sem a marca de teste: escala de teste não manda nada ao editar)
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA T90 Reconfirma', '5571955559005', true, true, pg_temp.cpf('790000005'), (select v::uuid from qa where k = 'emp'), false)
  returning id into v_rec;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por, supervisor_avisado_em)
  values (v_rec, v_loc, date '2031-05-12', time '09:00', 'QA T90 reconfirma', 'notificada', 'qa', now()) returning id into v_rec;
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, entregue_em, passo, created_at) values
    (v_rec, 'primeira', 1, 'texto_evolution', 'lida', now() - interval '200 minutes', now() - interval '200 minutes', 0, now() - interval '200 minutes'),
    (v_rec, 'lembrete', 2, 'texto_evolution', 'lida', now() - interval '140 minutes', now() - interval '140 minutes', 1, now() - interval '140 minutes'),
    (v_rec, 'lembrete', 3, 'texto_evolution', 'lida', now() - interval '20 minutes',  now() - interval '20 minutes',  3, now() - interval '20 minutes');
  perform app_editar_escala(jsonb_build_object('id', v_rec, 'hora_inicio', '10:00'));
  select acao, ciclo into r from vw_acoes_pendentes where escala_id = v_rec;
  perform pg_temp.ok(r.acao is null and r.ciclo = 2, '[T90] reconfirmação: ciclo 2, sem aviso imediato: ' || coalesce(r::text, 'nada'));
  -- só a entrega recua (a criação fica hoje): perto da meia-noite, recuar a criação poria o ciclo no dia anterior
  update notificacoes set status_envio = 'entregue', entregue_em = now() - interval '61 minutes'
   where escala_id = v_rec and ciclo = 2;
  select acao, passo, ciclo into r from vw_acoes_pendentes where escala_id = v_rec;
  perform pg_temp.ok(r.acao = 'reenviar' and r.passo = 1 and r.ciclo = 2, '[T90] reconfirmação: lembrete 1h depois do novo envio: ' || coalesce(r::text, 'nada'));
  -- reenvio manual repete o passo do ciclo, sem avançar
  update notificacoes set status_envio = 'lida' where escala_id = v_rec and ciclo = 2;
  perform app_reenviar_escala(v_rec);
  perform pg_temp.ok((select passo = 0 and ciclo = 2 and tipo = 'reenvio_falha' from notificacoes where escala_id = v_rec
                       order by created_at desc, tentativa desc limit 1), '[T90] reenvio manual repete o passo');

  -- gestor que desligou os avisos, ou só com telefone em outra conta: supervisores
  update conta_membros set recebe_avisos = false where conta_id = v_a and email = 'qa-gestor90@teste.local';
  update escalas set supervisor_avisado_em = null where id = v_e180;
  delete from qa where k like 'r90:%';
  perform fn_dispatcher_whatsapp();
  perform pg_temp.ok(not exists (select 1 from qa where k = 'r90:' || v_gestor), '[T90] gestor sem avisos não recebe');
  perform pg_temp.ok(exists (select 1 from escala_eventos where escala_id = v_e180 and evento = 'supervisor_acionado'
                               and detalhe->>'destino' = 'supervisores'), '[T90] sem gestor, vai aos supervisores');
  update conta_membros set recebe_avisos = true, telefone_e164 = null where conta_id = v_a and email = 'qa-gestor90@teste.local';
  insert into conta_membros (conta_id, email, nome, papel, ativo, telefone_e164)
  values ((select v::uuid from qa where k = 'conta_b'), 'qa-gestor90@teste.local', 'QA Gestor 90 B', 'gestor', true, '5571955559002');
  update escalas set supervisor_avisado_em = null where id = v_e180;
  delete from qa where k like 'r90:%';
  perform fn_dispatcher_whatsapp();
  perform pg_temp.ok(not exists (select 1 from qa where k = 'r90:5571955559002'), '[T90] telefone do mesmo gestor em outra conta não recebe');
  -- a opção de avisos avisa o dono do número por e-mail, só quando muda
  select count(*) into v_n from alertas_email where assunto = 'Trilha: avisos de programação no seu WhatsApp';
  perform app_definir_avisos_usuario('qa-gestor90@teste.local', true);
  perform pg_temp.ok((select count(*) from alertas_email where assunto = 'Trilha: avisos de programação no seu WhatsApp') = v_n, '[T90] sem mudança, sem e-mail');
  perform app_definir_avisos_usuario('QA-Gestor90@teste.local ', false);
  perform app_definir_avisos_usuario('qa-gestor90@teste.local', false);
  perform pg_temp.ok((select count(*) from alertas_email where assunto = 'Trilha: avisos de programação no seu WhatsApp') = v_n + 1
                     and not (select recebe_avisos from conta_membros where conta_id = v_a and email = 'qa-gestor90@teste.local'),
                     '[T90] desligar avisa o dono do número uma vez');
  perform app_definir_avisos_usuario('qa-gestor90@teste.local', true);

  -- ligação: uma, 2h depois da entrega, só da conta da operadora, nunca de escala de teste
  if v_dow > 5 or fn_feriado_da_escala((now() at time zone 'America/Bahia')::date, v_e60) is not null then
    raise notice 'T90: fim de semana ou feriado, ligação não conferida';
    return;
  end if;
  update config set valor = '00:00' where chave = 'ligacao_janela_inicio';
  update config set valor = '23:59' where chave = 'ligacao_janela_fim';
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste)
  values ('QA T90 Ligação', '5571955559003', true, true, pg_temp.cpf('790000003'), (select empresa_id from tecnicos where id = v_tec), false)
  returning id into v_tec_lig;
  insert into escalas (tecnico_id, local_id, data_servico, hora_inicio, descricao_tarefa, status, criado_por)
  values (v_tec_lig, v_loc, date '2031-05-09', time '09:00', 'QA T90 ligação', 'notificada', 'qa') returning id into v_lig;
  insert into notificacoes (escala_id, tipo, tentativa, template_nome, status_envio, enviada_em, entregue_em, passo)
  values (v_lig, 'primeira', 1, 'texto_evolution', 'entregue', now() - interval '119 minutes', now() - interval '119 minutes', 0);
  perform pg_temp.ok(not exists (select 1 from vw_ligacoes_pendentes where escala_id = v_lig), '[T90] ligação antes de 2h');
  update notificacoes set enviada_em = now() - interval '121 minutes', entregue_em = now() - interval '121 minutes' where escala_id = v_lig;
  perform pg_temp.ok(exists (select 1 from vw_ligacoes_pendentes where escala_id = v_lig), '[T90] ligação com 2h');
  update escalas set teste = true where id = v_lig;
  perform pg_temp.ok(not exists (select 1 from vw_ligacoes_pendentes where escala_id = v_lig), '[T90] escala de teste não liga');
  update escalas set teste = false where id = v_lig;
  insert into ligacoes (escala_id, tecnico_id, telefone, tentativa, status) values (v_lig, v_tec_lig, '5571955559003', 1, 'encerrada');
  update ligacoes set criada_em = now() - interval '2 hours' where escala_id = v_lig;
  perform pg_temp.ok(not exists (select 1 from vw_ligacoes_pendentes where escala_id = v_lig), '[T90] uma ligação por escala');
  delete from ligacoes where escala_id = v_lig;
  update config set valor = to_char(v_local - interval '2 minutes', 'HH24:MI') where chave = 'ligacao_janela_fim';
  perform pg_temp.ok(not exists (select 1 from vw_ligacoes_pendentes where escala_id = v_lig), '[T90] ligação vencida depois do fim da janela não sai');
  update config set valor = '23:59' where chave = 'ligacao_janela_fim';
  -- teto diário: com 20 ligações hoje, a fila não liga e avisa uma vez só
  perform pg_temp.ok(exists (select 1 from vw_ligacoes_pendentes where escala_id = v_lig), '[T90] escala na fila antes do teto');
  insert into config (chave, valor) values ('twilio_caller_id', '5571900000001') on conflict (chave) do update set valor = excluded.valor;
  update config set valor = 'true' where chave = 'ligacao_ativa';
  insert into ligacoes (escala_id, tecnico_id, telefone, tentativa, status)
  select v_e60, v_tec, '5571955559004', 1, 'encerrada' from generate_series(1, 20);
  delete from alertas_enviados where tipo = 'ligacao_teto_dia';
  perform pg_temp.ok(fn_disparar_ligacoes() = 0 and fn_disparar_ligacoes() = 0, '[T90] teto diário segura a fila');
  perform pg_temp.ok((select count(*) from alertas_enviados where tipo = 'ligacao_teto_dia') = 1, '[T90] aviso do teto uma vez por dia');
  perform pg_temp.ok(not exists (select 1 from ligacoes where escala_id = v_lig), '[T90] nenhuma ligação acima do teto');
  update config set valor = 'false' where chave = 'ligacao_ativa';
  delete from ligacoes where escala_id = v_e60;
  -- "Ligar agora" também recusa escala de teste
  update escalas set teste = true where id = v_lig;
  v_ok := false;
  begin perform fn_preparar_ligacao(v_lig); exception when others then v_ok := sqlerrm = 'Programação de teste não recebe ligação.'; end;
  perform pg_temp.ok(v_ok, '[T90] Ligar agora recusa escala de teste');
  update escalas set teste = false where id = v_lig;
  perform pg_temp.ok((select prosrc ~ 'A ligação pela URA ainda não está disponível para esta conta' from pg_proc where proname = 'fn_preparar_ligacao')
                     and (select prosrc ~ 'ligacao_max_por_dia' from pg_proc where proname = 'fn_disparar_ligacoes')
                     and (select prosrc ~ 'fn_evo_post_na_conta\(v_conta' from pg_proc where proname = 'fn_dispatcher_whatsapp'),
                     '[T90] URA só da operadora, teto diário e gestor pelo canal da conta');
  perform pg_temp.ok(pg_get_viewdef('interno.vw_ligacoes_pendentes'::regclass) ~ '00000000-0000-0000-0000-000000000001',
                     '[T90] fila de ligações só da conta da operadora');
end $$;
-- T91 recuperação das duas etapas entre empresas (migration 151, B3): admin e plataforma com os dois códigos; quem
-- está em mais de uma empresa só pelo e-mail; WhatsApp só de conta ativa e, do admin, só das contas que ele administra
create or replace function fn_evo_post(p_path text, p_body jsonb) returns bigint language sql as $$
  insert into qa values ('ultimo_wa', p_body->>'number' || ':' || coalesce(p_body->>'text', '')) on conflict (k) do update set v = excluded.v;
  select 0::bigint $$;
do $$
declare
  v_a uuid := '00000000-0000-0000-0000-000000000001';
  v_x uuid := gen_random_uuid();
  v_y uuid := gen_random_uuid();
  v_z uuid := gen_random_uuid();
  v_r jsonb; v_ok boolean; v_cod text; v_cod_e text; v_e text;
begin
  perform set_config('request.jwt.claims', '', true);
  perform set_config('request.headers', '{}', true);
  update interno.config set valor = 'true' where chave = 'mfa_obrigatorio_admin';
  insert into config (chave, valor) values ('alerta_email_url', 'http://127.0.0.1:9/alerta-email'), ('evolution_instancia', 'qa-operadora')
    on conflict (chave) do update set valor = excluded.valor;
  insert into contas (id, nome) values (v_x, 'QA T91 X'), (v_y, 'QA T91 Y'), (v_z, 'QA T91 Z');
  insert into auth.users (id, email, aud, role) values
    ('00000000-0000-0000-0000-0000000009a1', 'qa91-um@teste.local', 'authenticated', 'authenticated'),
    ('00000000-0000-0000-0000-0000000009a2', 'qa91-dois@teste.local', 'authenticated', 'authenticated'),
    ('00000000-0000-0000-0000-0000000009a3', 'qa91-admin@teste.local', 'authenticated', 'authenticated');

  -- membro de uma empresa: qualquer um dos canais (como antes)
  insert into conta_membros (conta_id, email, papel, telefone_e164) values (v_x, 'qa91-um@teste.local', 'gestor', '5571955559101');
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-um@teste.local') = 'qualquer', '[T91] uma empresa: qualquer canal');
  v_r := fn_mfa_recuperacao_pedir('qa91-um@teste.local', 'whatsapp');
  v_cod := substring((select v from qa where k = 'ultimo_wa') from ':.*([0-9]{6})');
  perform pg_temp.ok(v_r->>'destino' = '***9101', '[T91] uma empresa: WhatsApp enviado');
  -- ganhou a segunda empresa entre o pedido e a confirmação: o código do WhatsApp não vale nem gasta tentativa
  insert into conta_membros (conta_id, email, papel) values (v_y, 'qa91-um@teste.local', 'leitura');
  v_r := fn_mfa_recuperacao_confirmar('qa91-um@teste.local', null, v_cod);
  perform pg_temp.ok(v_r->>'erro' like 'Como você usa o Trilha em mais de uma empresa%'
                     and (select usado_em is null and tentativas = 0 from mfa_recuperacoes where email = 'qa91-um@teste.local' and canal = 'whatsapp'),
                     '[T91] regra recalculada no confirmar: ' || v_r::text);

  -- duas empresas: WhatsApp recusado no pedido; e-mail vale; com os dois códigos, só o do e-mail conta
  insert into conta_membros (conta_id, email, papel, telefone_e164) values
    (v_x, 'qa91-dois@teste.local', 'gestor', '5571955559102'), (v_y, 'qa91-dois@teste.local', 'leitura', null);
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-dois@teste.local') = 'email', '[T91] duas empresas: só e-mail');
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa91-dois@teste.local', 'whatsapp');
  exception when others then v_ok := sqlerrm like 'Como você usa o Trilha em mais de uma empresa%'; end;
  perform pg_temp.ok(v_ok and not exists (select 1 from mfa_recuperacoes where email = 'qa91-dois@teste.local'),
                     '[T91] WhatsApp recusado antes de gravar o pedido');
  v_r := fn_mfa_recuperacao_pedir('qa91-dois@teste.local', 'email');
  select substring(texto from '([0-9]{6})') into v_cod_e from alertas_email where para = array['qa91-dois@teste.local'] and sensivel order by id desc limit 1;
  v_r := fn_mfa_recuperacao_confirmar('qa91-dois@teste.local', v_cod_e, '123456');
  perform pg_temp.ok((v_r->>'email_ok')::boolean and not (v_r->>'whatsapp_ok')::boolean and v_r->>'regra' = 'email',
                     '[T91] duas empresas: e-mail aceito, WhatsApp ignorado: ' || v_r::text);
  -- vínculo desativado e empresa suspensa continuam contando; empresa encerrada não
  update conta_membros set ativo = false where conta_id = v_y and email = 'qa91-dois@teste.local';
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-dois@teste.local') = 'email', '[T91] vínculo desativado ainda conta');
  update conta_membros set ativo = true where conta_id = v_y and email = 'qa91-dois@teste.local';
  update contas set ativa = false where id = v_y;
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-dois@teste.local') = 'email', '[T91] empresa suspensa ainda conta');
  update contas set estado = 'encerrada', encerrada_em = now(), apagar_em = now() + interval '30 days' where id = v_y;
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-dois@teste.local') = 'qualquer', '[T91] empresa encerrada não conta');
  -- o número de uma empresa encerrada não é usado
  update conta_membros set telefone_e164 = null where conta_id = v_x and email = 'qa91-dois@teste.local';
  update conta_membros set telefone_e164 = '5571955559103' where conta_id = v_y and email = 'qa91-dois@teste.local';
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa91-dois@teste.local', 'whatsapp');
  exception when others then v_ok := sqlerrm like 'Nenhum WhatsApp cadastrado%'; end;
  perform pg_temp.ok(v_ok, '[T91] número de empresa encerrada não serve');

  -- administrador: os dois códigos, mesmo com o interruptor da 149 desligado; WhatsApp só da empresa que administra
  insert into conta_membros (conta_id, email, papel, telefone_e164) values
    (v_z, 'qa91-admin@teste.local', 'admin', null), (v_x, 'qa91-admin@teste.local', 'gestor', '5571955559104');
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-admin@teste.local') = 'dois', '[T91] admin: os dois códigos');
  update interno.config set valor = 'false' where chave = 'mfa_obrigatorio_admin';
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-admin@teste.local') = 'dois', '[T91] interruptor da 149 não afrouxa a recuperação');
  update interno.config set valor = 'true' where chave = 'mfa_obrigatorio_admin';
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa91-admin@teste.local', 'whatsapp');
  exception when others then v_ok := sqlerrm like 'Administrador precisa também do código pelo WhatsApp%'; end;
  perform pg_temp.ok(v_ok, '[T91] admin: o número de outra empresa (onde não é admin) não serve');
  update conta_membros set telefone_e164 = '5571955559105' where conta_id = v_z and email = 'qa91-admin@teste.local';
  v_r := fn_mfa_recuperacao_pedir('qa91-admin@teste.local', 'whatsapp');
  v_cod := substring((select v from qa where k = 'ultimo_wa') from ':.*([0-9]{6})');
  perform pg_temp.ok(v_r->>'destino' = '***9105', '[T91] admin: número da empresa que administra, mesmo com outro número em outra empresa');
  v_r := fn_mfa_recuperacao_confirmar('qa91-admin@teste.local', null, v_cod);
  perform pg_temp.ok(v_r->>'erro' = 'Confirme os códigos do e-mail e do WhatsApp.', '[T91] admin com só um código recusado');
  v_r := fn_mfa_recuperacao_pedir('qa91-admin@teste.local', 'email');
  select substring(texto from '([0-9]{6})') into v_cod_e from alertas_email where para = array['qa91-admin@teste.local'] and sensivel order by id desc limit 1;
  v_r := fn_mfa_recuperacao_confirmar('qa91-admin@teste.local', v_cod_e, v_cod);
  perform pg_temp.ok((v_r->>'email_ok')::boolean and (v_r->>'whatsapp_ok')::boolean, '[T91] admin com os dois códigos: ' || v_r::text);
  -- cota de 6 pedidos por dia por canal: o e-mail esgotado não trava o WhatsApp
  insert into mfa_recuperacoes (email, canal, codigo_hash, expira_em, criado_em)
  select 'qa91-admin@teste.local', 'email', 'x', now(), now() - interval '2 hours' from generate_series(1, 6);
  update mfa_recuperacoes set criado_em = criado_em - interval '2 minutes' where email = 'qa91-admin@teste.local' and canal = 'whatsapp';
  v_r := fn_mfa_recuperacao_pedir('qa91-admin@teste.local', 'whatsapp');
  perform pg_temp.ok(v_r->>'enviado' = 'whatsapp', '[T91] cota por canal: e-mail esgotado não trava o WhatsApp');
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa91-admin@teste.local', 'email'); exception when others then v_ok := sqlerrm like 'Muitos pedidos hoje%'; end;
  perform pg_temp.ok(v_ok, '[T91] cota do e-mail esgotada');
  -- admin de duas empresas com números diferentes: recusa com texto próprio
  update conta_membros set papel = 'admin' where conta_id = v_x and email = 'qa91-admin@teste.local';
  update mfa_recuperacoes set criado_em = criado_em - interval '2 minutes' where email = 'qa91-admin@teste.local' and canal = 'whatsapp';
  v_ok := false;
  begin perform fn_mfa_recuperacao_pedir('qa91-admin@teste.local', 'whatsapp');
  exception when others then v_ok := sqlerrm like 'Seu WhatsApp de recuperação está diferente entre as empresas que você administra%'; end;
  perform pg_temp.ok(v_ok, '[T91] admin com números diferentes nas empresas que administra');
  update conta_membros set papel = 'gestor' where conta_id = v_x and email = 'qa91-admin@teste.local';
  -- plataforma: pelo número da conta da operadora
  update conta_membros set telefone_e164 = '5571955559106' where conta_id = v_a and email = 'qa-admin@teste.local';
  update mfa_recuperacoes set criado_em = criado_em - interval '2 minutes' where email = 'qa-admin@teste.local';
  v_r := fn_mfa_recuperacao_pedir('qa-admin@teste.local', 'whatsapp');
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa-admin@teste.local') = 'dois' and v_r->>'destino' = '***9106',
                     '[T91] plataforma pelo número da conta da operadora: ' || v_r::text);
  -- admin desativado ou de empresa suspensa não é 'dois'
  update conta_membros set ativo = false where conta_id = v_z and email = 'qa91-admin@teste.local';
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-admin@teste.local') <> 'dois', '[T91] admin desativado deixa de ser dois');
  update conta_membros set ativo = true where conta_id = v_z and email = 'qa91-admin@teste.local';
  update contas set ativa = false where id = v_z;
  perform pg_temp.ok(fn_mfa_recuperacao_regra('qa91-admin@teste.local') <> 'dois', '[T91] admin de empresa suspensa deixa de ser dois');
  update contas set ativa = true where id = v_z;

  -- a regra 'dois' bate com o fn_mfa_exigido (interruptor ligado, global desligado) para todos os e-mails de membros
  update interno.config set valor = 'false' where chave = 'mfa_obrigatorio';
  select string_agg(email, ', ') into v_e from (select distinct email from conta_membros
    union select email from plataforma_admins) m
   where (fn_mfa_recuperacao_regra(m.email) = 'dois') is distinct from fn_mfa_exigido(m.email);
  perform pg_temp.ok(v_e is null, '[T91] regra dois diferente do fn_mfa_exigido em: ' || coalesce(v_e, ''));
  update interno.config set valor = 'false' where chave = 'mfa_obrigatorio_admin';
end $$;

create or replace function pg_temp.t92(p_id text, p_quando timestamptz, p_tel text default '5571966669292') returns jsonb language sql as $$
  select interno.fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'messages.upsert', 'instance', 'qa-operadora',
    'data', jsonb_build_object('key', jsonb_build_object('id', p_id, 'remoteJid', p_tel || '@s.whatsapp.net', 'fromMe', false),
      'message', jsonb_build_object('conversation', 'oi'),
      'messageTimestamp', extract(epoch from coalesce(p_quando, now()))::bigint))) $$;

-- T92 webhook com reenvio seguro (migration 152, B4): falha de infraestrutura pede reenvio, o reenvio não processa
-- duas vezes, erro de regra não pede reenvio, 3ª falha desiste e avisa o técnico, reenvio atrasado não processa
-- (o aviso cai no stub de fn_wa_texto do T62, chave w62:<telefone>)
create or replace function interno.qa_t92_falhar() returns trigger language plpgsql as $$
declare v_st text := (select v from qa where k = 't92_falhar');
begin
  if v_st is not null and new.resultado is not null and new.resultado not like 'ERRO%' then
    if v_st = 'P0001' then raise exception 'regra QA T92'; end if;
    raise exception 'falha QA T92' using errcode = v_st;
  end if;
  return new;
end $$;
create trigger qa_t92 before update on interno.webhook_eventos for each row execute function interno.qa_t92_falhar();
create or replace function interno.qa_t92_ponto() returns trigger language plpgsql as $$
begin
  if exists (select 1 from qa where k = 't92_ponto') then raise exception 'lock QA T92' using errcode = '55P03'; end if;
  return new;
end $$;
create trigger qa_t92_ponto before insert or update on interno.ponto_conversas for each row execute function interno.qa_t92_ponto();
do $$
declare
  v_tok text := repeat('a', 64);
  v_r jsonb; v_r2 jsonb; v_ok boolean; v_n int;
  v_outra uuid := gen_random_uuid();
begin
  perform set_config('request.jwt.claims', '', true);
  perform set_config('trilha.conta', '', true);
  -- o reenvio vale nos dois ambientes; aqui como produção sem número esperado (o portão da 153 tem o T93)
  update config set valor = 'producao' where chave = 'ambiente';
  delete from qa where k in ('t92_falhar', 'w62:5571966669292', 'w62:5571966669293');
  -- o aviso de perda só vai a técnico ativo da conta
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, conta_id)
  values ('QA T92', '5571966669292', true, true, pg_temp.cpf('920000001'),
          (select id from empresas where conta_id = '00000000-0000-0000-0000-000000000001' order by id limit 1), false,
          '00000000-0000-0000-0000-000000000001');
  perform pg_temp.ok(fn_erro_infra('55P03') and fn_erro_infra('40P01') and fn_erro_infra('08006') and fn_erro_infra('53300')
                     and not fn_erro_infra('P0001') and not fn_erro_infra('23505') and not fn_erro_infra('XX000')
                     and not fn_erro_infra('57014') and not fn_erro_infra(null), '[T92] classificação de infraestrutura');

  -- a) processada uma vez; o reenvio é ignorado e o log dele não guarda outra cópia do conteúdo
  v_r := pg_temp.t92('QA-T92-A', null);
  v_r2 := pg_temp.t92('QA-T92-A', null);
  perform pg_temp.ok(coalesce(v_r->>'reprocessar', '') = '' and v_r2->>'ignorado' = 'reenvio'
                     and (select resultado = 'reenvio ignorado' and payload->'data'->'message' is null
                            from webhook_eventos order by id desc limit 1), '[T92] reenvio ignorado: ' || v_r2::text);

  -- b) infraestrutura (lock): pede reenvio, solta a chave; o reenvio depois processa
  insert into qa values ('t92_falhar', '55P03');
  v_r := pg_temp.t92('QA-T92-B', null);
  perform pg_temp.ok((v_r->>'reprocessar')::boolean
                     and (select resultado like 'ERRO (reprocessar) 55P03%' and wa_msg_id is null and wa_msg_ref = 'QA-T92-B'
                            from webhook_eventos order by id desc limit 1), '[T92] lock pede reenvio: ' || v_r::text);
  delete from qa where k = 't92_falhar';
  v_r := pg_temp.t92('QA-T92-B', null);
  perform pg_temp.ok(coalesce(v_r->>'reprocessar', '') = '' and coalesce(v_r->>'ignorado', '') <> 'reenvio'
                     and (select count(*) from webhook_eventos where wa_msg_id = 'QA-T92-B') = 1, '[T92] reenvio processa: ' || v_r::text);

  -- c) deadlock também; erro de regra (P0001) não pede reenvio e conta como processada
  insert into qa values ('t92_falhar', '40P01');
  perform pg_temp.ok((pg_temp.t92('QA-T92-C', null)->>'reprocessar')::boolean, '[T92] deadlock pede reenvio');
  update qa set v = 'P0001' where k = 't92_falhar';
  v_r := pg_temp.t92('QA-T92-D', null);
  delete from qa where k = 't92_falhar';
  perform pg_temp.ok(coalesce(v_r->>'reprocessar', '') = '' and v_r->>'erro' = 'regra QA T92'
                     and pg_temp.t92('QA-T92-D', null)->>'ignorado' = 'reenvio', '[T92] regra sem reenvio: ' || v_r::text);

  -- d) sem key.id e evento de sistema: sem controle, processam como antes
  v_r := fn_webhook_evolution(v_tok, '{"event":"messages.upsert","instance":"qa-operadora","data":{"key":{"remoteJid":"5571966669292@s.whatsapp.net","fromMe":false},"message":{"conversation":"oi"}}}');
  v_r2 := fn_webhook_evolution(v_tok, '{"event":"messages.upsert","instance":"qa-operadora","data":{"key":{"remoteJid":"5571966669292@s.whatsapp.net","fromMe":false},"message":{"conversation":"oi"}}}');
  perform pg_temp.ok(coalesce(v_r2->>'ignorado', '') <> 'reenvio', '[T92] sem id processa sempre');
  perform fn_webhook_evolution(v_tok, '{"event":"messages.upsert","instance":"qa-operadora","data":{"key":{"id":"QA-T92-S","remoteJid":"5571966669292@s.whatsapp.net"},"messageStubType":1,"message":{"conversation":"x"}}}');
  perform pg_temp.ok((select wa_msg_id is null from webhook_eventos order by id desc limit 1), '[T92] evento de sistema sem chave');

  -- e) o mesmo id em outra conta é outra mensagem
  insert into contas (id, nome) values (v_outra, 'QA T92');
  v_ok := true;
  begin insert into webhook_eventos (conta_id, evento, payload, wa_msg_id) values (v_outra, 'messages.upsert', '{}', 'QA-T92-A');
  exception when unique_violation then v_ok := false; end;
  perform pg_temp.ok(v_ok, '[T92] chave por conta');

  -- f) 3ª falha seguida da mesma mensagem: desiste, avisa o técnico, e o reenvio seguinte é ignorado
  insert into qa values ('t92_falhar', '55P03');
  perform pg_temp.t92('QA-T92-F', null); perform pg_temp.t92('QA-T92-F', null);
  v_r := pg_temp.t92('QA-T92-F', null);
  delete from qa where k = 't92_falhar';
  perform pg_temp.ok(v_r->>'erro' = 'desistiu' and coalesce(v_r->>'reprocessar', '') = ''
                     and (select v like '%Não consegui processar sua mensagem%' from qa where k = 'w62:5571966669292')
                     and pg_temp.t92('QA-T92-F', null)->>'ignorado' = 'reenvio', '[T92] desiste na 3ª: ' || v_r::text
                     || ' / ' || coalesce((select v from qa where k = 'w62:5571966669292'), '-'));

  -- desconhecido (não é técnico) não recebe o aviso
  insert into qa values ('t92_falhar', '55P03');
  perform pg_temp.t92('QA-T92-F2', null, '5571966669293'); perform pg_temp.t92('QA-T92-F2', null, '5571966669293');
  v_r := pg_temp.t92('QA-T92-F2', null, '5571966669293');
  delete from qa where k = 't92_falhar';
  perform pg_temp.ok(v_r->>'erro' = 'desistiu' and not exists (select 1 from qa where k = 'w62:5571966669293'),
                     '[T92] desconhecido sem aviso');

  -- g) reenvio que chega mais de 10 min depois da mensagem não processa e avisa; a 1ª entrega atrasada processa
  delete from qa where k = 'w62:5571966669292';
  v_r := pg_temp.t92('QA-T92-G0', now() - interval '30 minutes');
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'reenvio atrasado', '[T92] 1ª entrega atrasada processa');
  insert into qa values ('t92_falhar', '55P03');
  perform pg_temp.t92('QA-T92-G', now() - interval '20 minutes');
  delete from qa where k = 't92_falhar';
  v_r := pg_temp.t92('QA-T92-G', now() - interval '20 minutes');
  perform pg_temp.ok(v_r->>'ignorado' = 'reenvio atrasado'
                     and (select v like '%Não consegui processar sua mensagem das %' from qa where k = 'w62:5571966669292'),
                     '[T92] reenvio atrasado: ' || v_r::text);

  -- h) ponto e hora extra devolvem a infraestrutura para o reenvio; ao gestor, só a mensagem de regra
  insert into qa values ('t92_ponto', '1');
  v_r := fn_webhook_evolution(v_tok, '{"event":"messages.upsert","instance":"qa-operadora","data":{"key":{"id":"QA-T92-P","remoteJid":"5571966669292@s.whatsapp.net","fromMe":false},"message":{"conversation":"ponto"}}}');
  delete from qa where k = 't92_ponto';
  perform pg_temp.ok((v_r->>'reprocessar')::boolean, '[T92] lock no ponto pede reenvio: ' || coalesce(v_r::text, '-'));
  -- JSON null no messageStubType não desliga o controle
  perform fn_webhook_evolution(v_tok, '{"event":"messages.upsert","instance":"qa-operadora","data":{"key":{"id":"QA-T92-N","remoteJid":"5571966669292@s.whatsapp.net"},"messageStubType":null,"message":{"conversation":"x"}}}');
  perform pg_temp.ok((select wa_msg_id = 'QA-T92-N' from webhook_eventos order by id desc limit 1), '[T92] stub nulo com chave');
  perform pg_temp.ok((select count(*) from pg_proc where proname in ('fn_ponto_wh', 'fn_ponto_he_resposta', 'fn_webhook_evolution')
                        and prosrc ~ 'if fn_erro_infra\(sqlstate\) then raise; end if;') = 3
                     and (select prosrc !~ 'hora extra: '' \|\| sqlerrm\)' from pg_proc where proname = 'fn_ponto_he_resposta'),
                     '[T92] ponto e hora extra sobem a infraestrutura');

  -- i) retenção do log no mínimo 1 dia (é o controle de reenvio)
  v_ok := false;
  begin update config set valor = '0' where chave = 'retencao_webhook_dias'; exception when others then v_ok := sqlerrm like 'Valor inválido%'; end;
  perform pg_temp.ok(v_ok, '[T92] retenção zero recusada');
end $$;
drop trigger qa_t92 on interno.webhook_eventos;
drop trigger qa_t92_ponto on interno.ponto_conversas;

-- T93 portão do webhook e ordem do ponto (migration 153, decisão 137, incidente de 12/11): instância no número
-- errado recusada sem conteúdo e com alerta limitado; homologação só com os números de teste; mensagem fora de ordem
-- ignorada nos ramos do ponto (não nas escalas); ponto em silêncio para técnico sem autorização do WhatsApp
create or replace function pg_temp.t93(p_id text, p_tel text, p_dono text, p_msg jsonb, p_quando timestamptz,
                                       p_de_mim boolean default false) returns jsonb language sql as $$
  select interno.fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'messages.upsert', 'instance', 'qa-operadora',
    'sender', p_dono,
    'data', jsonb_build_object('key', jsonb_build_object('id', p_id, 'remoteJid', p_tel || '@s.whatsapp.net', 'fromMe', p_de_mim),
      'message', p_msg, 'messageTimestamp', extract(epoch from p_quando)::bigint))) $$;
do $$
declare
  v_dono text := '5571999930001@s.whatsapp.net';
  v_t0 timestamptz := now() - interval '1 minute';
  v_r jsonb; v_ok boolean; v_n int; v_tec uuid; v_x uuid := gen_random_uuid(); v_y uuid := gen_random_uuid();
  v_alertas int;
begin
  perform set_config('request.jwt.claims', '', true);
  perform set_config('trilha.conta', '', true);
  update config set valor = 'producao' where chave = 'ambiente';
  update config set valor = '5571999930001' where chave = 'evolution_numero';
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, conta_id)
  values ('QA T93', '5571966669393', true, true, pg_temp.cpf('930000001'),
          (select id from empresas where conta_id = '00000000-0000-0000-0000-000000000001' order by id limit 1), false,
          '00000000-0000-0000-0000-000000000001') returning id into v_tec;
  delete from qa where k like 'w62:557196666939%';

  -- a) número dono certo (inclusive com sufixo de aparelho) processa; errado é recusado sem conteúdo
  v_r := pg_temp.t93('QA-T93-A1', '5571966669393', v_dono, '{"conversation":"oi"}', now());
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'instancia em numero errado', '[T93] dono certo processa: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-A2', '5571966669393', '5571999930001:12@s.whatsapp.net', '{"conversation":"oi"}', now());
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'instancia em numero errado', '[T93] dono com sufixo de aparelho');
  v_r := pg_temp.t93('QA-T93-A2b', '5571966669393', '557199930001@s.whatsapp.net', '{"conversation":"oi"}', now());
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'instancia em numero errado', '[T93] dono sem o 9 (forma canônica)');
  select count(*) into v_alertas from alertas_email where assunto like 'Trilha: WhatsApp no número errado%';
  v_r := pg_temp.t93('QA-T93-A3', '5571966669393', '5571999930002@s.whatsapp.net', '{"conversation":"segredo"}', now());
  perform pg_temp.ok(v_r->>'ignorado' = 'instancia em numero errado'
                     and (select resultado = 'recusado: instancia em numero errado' and payload->'data' is null
                                 and payload->>'dono_final' = '0002' from webhook_eventos order by id desc limit 1)
                     and not exists (select 1 from webhook_eventos where payload::text like '%segredo%'),
                     '[T93] número errado recusado sem conteúdo: ' || v_r::text);
  perform pg_temp.t93('QA-T93-A4', '5571966669393', '5571999930002@s.whatsapp.net', '{"conversation":"x"}', now());
  perform pg_temp.ok((select count(*) from alertas_email where assunto like 'Trilha: WhatsApp no número errado%') = v_alertas + 1,
                     '[T93] um alerta por hora');
  update alertas_email set criado_em = now() - interval '61 minutes' where assunto like 'Trilha: WhatsApp no número errado%';
  perform pg_temp.t93('QA-T93-A5', '5571966669393', '5571999930002@s.whatsapp.net', '{"conversation":"x"}', now());
  perform pg_temp.ok((select count(*) from alertas_email where assunto like 'Trilha: WhatsApp no número errado%'
                        and criado_em > now() - interval '1 minute') = 1, '[T93] alerta volta depois de uma hora');
  v_r := pg_temp.t93('QA-T93-A6', '5571966669393', null, '{"conversation":"x"}', now());
  perform pg_temp.ok(v_r->>'ignorado' = 'instancia em numero errado', '[T93] mensagem sem dono recusada');
  v_r := fn_webhook_evolution(repeat('a', 64), '{"event":"connection.update","instance":"qa-operadora","data":{"state":"connecting"}}');
  perform pg_temp.ok(v_r->>'ignorado' = 'sem dono', '[T93] pareamento sem dono só com a marca');
  -- produção sem número cadastrado: como antes
  update config set valor = '' where chave = 'evolution_numero';
  v_r := pg_temp.t93('QA-T93-A7', '5571966669393', '5571999930002@s.whatsapp.net', '{"conversation":"oi"}', now());
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'instancia em numero errado', '[T93] produção sem número segue');

  -- b) homologação: sem número esperado recusa tudo; com ele, só os números de teste têm conteúdo
  update config set valor = 'homologacao' where chave = 'ambiente';
  v_r := pg_temp.t93('QA-T93-B1', '5571966669393', v_dono, '{"conversation":"oi"}', now());
  perform pg_temp.ok(v_r->>'ignorado' = 'instancia em numero errado', '[T93] homologação sem número recusa');
  update config set valor = '5571999930001' where chave = 'evolution_numero';
  update config set valor = '5571966669393' where chave = 'telefones_homologacao';
  v_r := pg_temp.t93('QA-T93-B2', '5571966669393', v_dono, '{"conversation":"oi"}', now());
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') not in ('fora da lista', 'instancia em numero errado'), '[T93] número de teste processa: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-B3', '5571966660000', v_dono, '{"conversation":"dado real"}', now());
  perform pg_temp.ok(v_r->>'ignorado' = 'fora da lista'
                     and (select payload->'data' is null and resultado = 'descartado: fora da lista' from webhook_eventos order by id desc limit 1),
                     '[T93] fora da lista sem conteúdo: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-B4', '5571966660000', v_dono, '{"conversation":"escala real"}', now(), true);
  perform pg_temp.ok(v_r->>'ignorado' = 'fora da lista', '[T93] o que o número enviou a terceiros também');
  v_r := fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'messages.upsert', 'instance', 'qa-operadora', 'sender', v_dono,
           'data', jsonb_build_object('key', jsonb_build_object('id', 'QA-T93-B5', 'remoteJid', '1203630@g.us', 'participant', '5571966669393@s.whatsapp.net'),
                                      'message', jsonb_build_object('conversation', 'grupo'))));
  perform pg_temp.ok(v_r->>'ignorado' = 'fora da lista', '[T93] grupo descartado');
  v_r := fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'messages.update', 'instance', 'qa-operadora', 'sender', v_dono,
           'data', jsonb_build_object('keyId', 'X', 'remoteJid', '5571966660000@s.whatsapp.net', 'status', 'READ', 'fromMe', true)));
  perform pg_temp.ok(v_r->>'ignorado' = 'fora da lista', '[T93] status de terceiro descartado');
  v_r := fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'messages.update', 'instance', 'qa-operadora', 'sender', v_dono,
           'data', jsonb_build_object('keyId', 'X', 'status', 'READ', 'fromMe', true)));
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'fora da lista', '[T93] status sem número segue');
  v_r := fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'contacts.update', 'instance', 'qa-operadora', 'sender', v_dono,
           'data', jsonb_build_object('remoteJid', '5571966660000@s.whatsapp.net', 'pushName', 'Fulano')));
  perform pg_temp.ok(v_r->>'ignorado' = 'contacts.update'
                     and (select payload->'data' is null from webhook_eventos order by id desc limit 1), '[T93] outro evento só com a marca');

  -- c) número esperado: formato, unicidade por conta e diferente da conta 1
  v_ok := false;
  begin update config set valor = '71999' where chave = 'evolution_numero'; exception when others then v_ok := sqlerrm like 'Valor inválido%'; end;
  perform pg_temp.ok(v_ok, '[T93] evolution_numero inválido recusado');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  insert into contas (id, nome) values (v_x, 'QA T93 X'), (v_y, 'QA T93 Y');
  perform app_plataforma_salvar_canal(v_x, 'qa-t93-x', 'chave-qa-93x1234', true);
  perform app_plataforma_salvar_canal(v_y, 'qa-t93-y', 'chave-qa-93y1234', true);
  perform set_config('request.jwt.claims', '', true);
  perform set_config('trilha.conta', '', true);
  update conta_canais set numero_esperado = '5571988880001' where conta_id = v_x;
  v_ok := false;
  begin update conta_canais set numero_esperado = '557188880001' where conta_id = v_y; exception when unique_violation then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T93] o mesmo número (com e sem o 9) em duas contas recusado');
  v_ok := false;
  begin update conta_canais set numero_esperado = '5571999930001' where conta_id = v_y; exception when others then v_ok := sqlerrm like '%conta principal%'; end;
  perform pg_temp.ok(v_ok, '[T93] número da conta 1 recusado numa conta');
  v_ok := false;
  begin update config set valor = '5571988880001' where chave = 'evolution_numero'; exception when others then v_ok := sqlerrm like 'Valor inválido%'; end;
  perform pg_temp.ok(v_ok, '[T93] número de uma conta recusado na conta 1');

  -- d) B4.1: botão do ponto, depois o "ponto" atrasado (carimbo anterior), depois a localização: registra
  update config set valor = 'producao' where chave = 'ambiente';
  delete from qa where k like 'w62:557196666939%';
  v_r := pg_temp.t93('QA-T93-D1', '5571966669393', v_dono,
           jsonb_build_object('buttonsResponseMessage', jsonb_build_object('selectedButtonId', 'ponto:entrada')), v_t0 + interval '7 seconds');
  perform pg_temp.ok(v_r->>'acao' = 'ponto_pediu_localizacao', '[T93] botão pede localização: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-D2', '5571966669393', v_dono, '{"conversation":"ponto"}', v_t0);
  perform pg_temp.ok(v_r->>'ignorado' = 'ponto: mensagem antiga'
                     and (select etapa = 'aguardando_local' from ponto_conversas where tecnico_id = v_tec),
                     '[T93] "ponto" atrasado ignorado: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-D3', '5571966669393', v_dono, '{"conversation":"sim"}', v_t0 + interval '1 second');
  perform pg_temp.ok(coalesce(v_r->>'ignorado', '') <> 'ponto: mensagem antiga', '[T93] resposta de escala atrasada segue para as escalas: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-D4', '5571966669393', v_dono,
           jsonb_build_object('liveLocationMessage', jsonb_build_object('degreesLatitude', -12.9301, 'degreesLongitude', -38.4501, 'accuracyInMeters', 10)),
           v_t0 + interval '18 seconds');
  perform pg_temp.ok(v_r->>'acao' = 'ponto_registrado', '[T93] localização depois do atraso registra: ' || v_r::text);
  -- gatilho: sem carimbo o valor fica; carimbo menor não diminui
  perform set_config('trilha.msg_ts', '', true);
  update ponto_conversas set expira_em = expira_em where tecnico_id = v_tec;
  perform set_config('trilha.msg_ts', (v_t0 - interval '1 hour')::text, true);
  update ponto_conversas set expira_em = expira_em where tecnico_id = v_tec;
  perform set_config('trilha.msg_ts', '', true);
  perform pg_temp.ok((select ultima_msg_em >= v_t0 + interval '7 seconds' from ponto_conversas where tecnico_id = v_tec),
                     '[T93] carimbo da conversa só sobe');

  -- mensagem sem carimbo não mexe na ordem da conversa (least ignora nulo)
  delete from ponto_conversas where tecnico_id = v_tec;   -- o gatilho não deixa o carimbo descer
  v_r := fn_webhook_evolution(repeat('a', 64), jsonb_build_object('event', 'messages.upsert', 'instance', 'qa-operadora', 'sender', v_dono,
           'data', jsonb_build_object('key', jsonb_build_object('id', 'QA-T93-D5', 'remoteJid', '5571966669393@s.whatsapp.net', 'fromMe', false),
                                      'message', jsonb_build_object('conversation', 'ponto'))));
  perform pg_temp.ok(v_r->>'acao' = 'ponto_menu' and (select ultima_msg_em is null from ponto_conversas where tecnico_id = v_tec),
                     '[T93] sem carimbo não grava ordem: ' || v_r::text);
  v_r := pg_temp.t93('QA-T93-D6', '5571966669393', v_dono, '{"conversation":"cancelar"}', now());
  perform pg_temp.ok(v_r->>'acao' = 'ponto_cancelado', '[T93] mensagem seguinte vale: ' || v_r::text);

  -- e) sem autorização do WhatsApp: silêncio total no ponto
  update tecnicos set opt_in = false where id = v_tec;
  delete from qa where k like 'w62:557196666939%';
  v_r := pg_temp.t93('QA-T93-E1', '5571966669393', v_dono, '{"conversation":"ponto"}', now());
  perform pg_temp.ok(v_r->>'ignorado' = 'ponto: sem autorizacao WhatsApp'
                     and not exists (select 1 from qa where k like 'w62:557196666939%'), '[T93] sem autorização, silêncio: ' || v_r::text);
  update tecnicos set opt_in = true where id = v_tec;
  v_r := pg_temp.t93('QA-T93-E2', '5571966669393', v_dono, '{"conversation":"ponto"}', now() + interval '30 seconds');
  perform pg_temp.ok(v_r->>'acao' = 'ponto_menu', '[T93] com autorização, menu: ' || v_r::text);

  -- f) pedido de ajuste sobe a infraestrutura
  perform pg_temp.ok((select prosrc ~ 'if fn_erro_infra\(sqlstate\) then raise; end if;' from pg_proc where proname = 'fn_ponto_wh_ajuste'),
                     '[T93] ajuste sobe a infraestrutura');
end $$;

-- T94 reinício do módulo de ponto (migrations 155 e 156, decisão 138): a função foi executada (só na produção) e
-- removida; nenhum caminho de exclusão do ponto sobrou; as travas da Portaria estão ligadas; o registro do reinício é
-- imutável; empresa sem ponto_nsr começa no NSR 1 com hash anterior zerado e segue para o 2
do $$
declare
  v_trunc text[] := array['ponto_abonos', 'ponto_afd_geracoes', 'ponto_ajustes', 'ponto_documento_registros',
    'ponto_documento_sequencia', 'ponto_documento_verificacoes', 'ponto_espelho_acessos', 'ponto_espelho_pdfs',
    'ponto_espelhos', 'ponto_folha_fechamentos', 'ponto_justificativas', 'ponto_marcacoes', 'ponto_nsr',
    'ponto_reinicios', 'ponto_rep_registros', 'ponto_aej_geracoes'];
  v text; v_ok boolean; v_t uuid; v_emp uuid; c jsonb;
begin
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.ok(to_regprocedure('interno.fn_ponto_reiniciar_modulo(text,text)') is null, '[T94] função do reinício removida');
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname in ('interno', 'public') and p.prosrc ~* '(disable\s+trigger|session_replication_role)';
  perform pg_temp.ok(v is null, '[T94] função com caminho para desligar as travas: ' || coalesce(v, ''));
  -- toda tabela com a trava de truncate continua com ela ligada (e as que deviam ter, têm)
  select string_agg(t, ', ') into v from unnest(v_trunc) t
   where not exists (select 1 from pg_trigger g where g.tgrelid = ('interno.' || t)::regclass and not g.tgisinternal
                        and (g.tgtype & 32) <> 0 and g.tgenabled = 'O');
  perform pg_temp.ok(v is null, '[T94] trava de truncate ausente ou desligada: ' || coalesce(v, ''));
  perform pg_temp.ok(not exists (select 1 from pg_trigger g join pg_class c2 on c2.oid = g.tgrelid join pg_namespace n on n.oid = c2.relnamespace
                                  where n.nspname = 'interno' and c2.relname like 'ponto\_%' and not g.tgisinternal and g.tgenabled = 'D'),
                     '[T94] nenhuma trava do ponto desligada');
  v_ok := false;
  begin truncate interno.ponto_marcacoes cascade; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T94] truncate de marcações recusado');
  v_ok := false;
  begin update interno.ponto_reinicios set motivo = motivo || '.'; raise exception 'alterou';
  exception when others then v_ok := sqlerrm like '%Portaria%' or sqlerrm = 'alterou' and not exists (select 1 from interno.ponto_reinicios); end;
  perform pg_temp.ok(v_ok, '[T94] update do registro de reinício recusado');
  v_ok := false;
  begin truncate interno.ponto_reinicios; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T94] truncate do registro de reinício recusado');
  -- empresa nova: a cadeia começa no NSR 1 (o tipo 2, decisão 139) com hash anterior zerado; o tipo 5 do funcionário no
  -- 2 e as marcações em 3 e 4
  insert into empresas (cnpj, razao_social, nome_fantasia, fuso, empregadora, ativo, conta_id)
  values ('94729494000193', 'QA T94 Ltda', 'QA T94', 'America/Bahia', true, true, '00000000-0000-0000-0000-000000000001') returning id into v_emp;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, perfil_teste, conta_id)
  values ('QA T94', '5579900009494', true, true, pg_temp.cpf('949494940'), v_emp, true, '00000000-0000-0000-0000-000000000001') returning id into v_t;
  c := fn_ponto_registrar(v_t, 'entrada', 'app', -12.930101, -38.450101, 10, '{"qa":"T94-1"}');
  perform pg_temp.ok((c->>'nsr')::bigint = 3 and (select hash_anterior = repeat('0', 64) and tipo = 2 from ponto_rep_registros r
                        where r.empresa_id = v_emp and r.nsr = 1)
                     and (select operacao = 'I' and tecnico_id = v_t from ponto_rep_registros r where r.empresa_id = v_emp and r.nsr = 2),
                     '[T94] empresa nova começa no NSR 1: ' || c::text);
  c := fn_ponto_registrar(v_t, 'saida', 'app', -12.930101, -38.450101, 10, '{"qa":"T94-2"}');
  perform pg_temp.ok((c->>'nsr')::bigint = 4, '[T94] e segue para 4: ' || c::text);
  -- as travas de linha valem sobre a marcação que este teste acabou de criar
  v_ok := false;
  begin delete from interno.ponto_marcacoes where empresa_id = v_emp and nsr = 3; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T94] delete de marcação recusado');
  v_ok := false;
  begin update interno.ponto_marcacoes set tipo = tipo where empresa_id = v_emp and nsr = 3; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T94] update de marcação recusado');
  -- fora da produção (CI, homologação) a 156 não apagou nada
  if interno.fn_config('evolution_instancia') is distinct from 'infoxtec' then
    perform pg_temp.ok(not exists (select 1 from ponto_reinicios), '[T94] fora da produção nenhum reinício');
  end if;
end $$;
-- T95 AFD oficial e AEJ (migration 157, decisão 139): tipos 2 e 5 no mesmo NSR das marcações, derivados do cadastro e
-- idempotentes; portas e travas; verificação da cadeia mista; AFD com os tipos em ordem e o trailer certo; AEJ com
-- marcação desconsiderada ("D" com motivo) e incluída ("I"), contagens do trailer e período de até 31 dias
do $$
declare
  c1 constant uuid := '00000000-0000-0000-0000-000000000001';
  v_emp uuid; v_emp2 uuid; v_a uuid; v_b uuid; v_c uuid; v_d uuid; c jsonb; r jsonb; l text[]; v_ok boolean; v_n int;
  v_ult bigint; v_cont jsonb; v_marc uuid; x text; v_tipos text; i int;
begin
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  insert into empresas (cnpj, razao_social, nome_fantasia, endereco, cidade, uf, fuso, empregadora, ativo, conta_id)
  values ('95729595000127', 'QA T95 Ltda', 'QA T95', 'Rua T95, 1', 'Salvador', 'BA', 'America/Bahia', true, true, c1) returning id into v_emp;
  insert into empresas (cnpj, razao_social, fuso, empregadora, ativo, conta_id)
  values ('95729595000208', 'QA T95 Filial', 'America/Bahia', true, true, c1) returning id into v_emp2;
  perform app_ponto_definir_responsavel(v_emp, pg_temp.cpf('959595950'));
  v_ok := false;
  begin perform app_ponto_definir_responsavel(v_emp, '12345678900'); exception when others then v_ok := sqlerrm like '%CPF inválido%'; end;
  perform pg_temp.ok(v_ok, '[T95] CPF do responsável inválido aceito');
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T95 Ana', '5579900009501', true, true, pg_temp.cpf('959595951'), v_emp, c1) returning id into v_a;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T95 Bia', '5579900009502', true, true, pg_temp.cpf('959595952'), v_emp, c1) returning id into v_b;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T95 Caio', '5579900009503', false, true, pg_temp.cpf('959595953'), v_emp, c1) returning id into v_c;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, empresa_id, perfil_teste, conta_id) values
    ('QA T95 Davi', '5579900009504', true, true, v_emp, true, c1) returning id into v_d;
  -- antes da primeira marcação, nada (o NSR recomeçado e o uso oficial ficam limpos)
  perform pg_temp.ok(not exists (select 1 from ponto_rep_registros where empresa_id = v_emp), '[T95] registro do REP antes da primeira marcação');
  c := fn_ponto_registrar(v_a, 'entrada', 'app', -12.930101, -38.450101, 10, '{}');
  -- tipo 2 e o "I" de quem bateu; quem só está cadastrado não entra (cadastro errado não vira registro imutável)
  select string_agg(tipo::text || coalesce(operacao, ''), ',' order by nsr) into v_tipos from ponto_rep_registros where empresa_id = v_emp;
  perform pg_temp.ok((c->>'nsr')::int = 3 and v_tipos = '2,5I', '[T95] início da cadeia: ' || coalesce(v_tipos, '') || ' / NSR ' || (c->>'nsr'));
  c := fn_ponto_registrar(v_b, 'entrada', 'ura', null, null, null, '{}');
  perform pg_temp.ok((c->>'nsr')::int = 5, '[T95] I da segunda funcionária antes da marcação dela: ' || (c->>'nsr'));
  perform pg_temp.ok((select dados ->> 'cpf_responsavel' = pg_temp.cpf('959595950') and dados ->> 'cnpj' = '95729595000127'
                        and dados ->> 'local' = 'Rua T95, 1, Salvador/BA' from ponto_rep_registros where empresa_id = v_emp and nsr = 1),
                     '[T95] dados do tipo 2');
  -- salvar sem mudar não grava nada; nome muda: A; desativar: E; reativar e ganhar CPF: nada (o I vem na marcação)
  select ultimo into v_ult from ponto_nsr where empresa_id = v_emp;
  update tecnicos set nome = nome, cpf = cpf, ativo = ativo, telefone_e164 = '5579900009592' where id = v_b;
  perform pg_temp.ok((select ultimo from ponto_nsr where empresa_id = v_emp) = v_ult, '[T95] salvar sem mudança gerou registro');
  update tecnicos set nome = 'QA T95 Bia Souza' where id = v_b;
  update tecnicos set ativo = false where id = v_b;
  update tecnicos set ativo = true where id = v_b;
  update tecnicos set cpf = pg_temp.cpf('959595954') where id = v_d;
  select string_agg(operacao, ',' order by nsr) into v_tipos from ponto_rep_registros where empresa_id = v_emp and nsr > v_ult;
  perform pg_temp.ok(v_tipos = 'A,E', '[T95] eventos do cadastro: ' || coalesce(v_tipos, ''));
  perform pg_temp.ok((select dados ->> 'nome' = 'QA T95 Bia Souza' from ponto_rep_registros where empresa_id = v_emp and nsr = v_ult + 1),
                     '[T95] alteração sem o nome novo');
  -- troca de empresa: E na origem e, como a outra ainda não começou, nada nela
  c := fn_ponto_registrar(v_b, 'saida', 'ura', null, null, null, '{}');   -- volta a ser incluída (I) e marca
  update tecnicos set empresa_id = v_emp2 where id = v_b;
  perform pg_temp.ok((select operacao from ponto_rep_registros where empresa_id = v_emp and tecnico_id = v_b order by nsr desc limit 1) = 'E'
                     and not exists (select 1 from ponto_rep_registros where empresa_id = v_emp2), '[T95] troca de empresa');
  -- empresa que nunca bateu ponto não ganha cadeia pelo cadastro (a demonstração continua apagável)
  perform pg_temp.ok(not exists (select 1 from ponto_nsr where empresa_id = v_emp2), '[T95] cadastro criou a cadeia da empresa');
  -- desligamento: a gravação não gera nada (no último dia ainda bate); a rotina diária gera o E do dia seguinte
  update tecnicos set desligado_em = (now() at time zone 'America/Bahia')::date - 1 where id = v_a;
  perform pg_temp.ok((select operacao from ponto_rep_registros where empresa_id = v_emp and tecnico_id = v_a order by nsr desc limit 1) = 'E',
                     '[T95] desligamento passado sem E');
  update tecnicos set desligado_em = null where id = v_a;
  c := fn_ponto_registrar(v_a, 'entrada', 'app', -12.930101, -38.450101, 10, '{}');   -- volta: I
  update tecnicos set desligado_em = (now() at time zone 'America/Bahia')::date where id = v_a;
  perform pg_temp.ok((select operacao from ponto_rep_registros where empresa_id = v_emp and tecnico_id = v_a order by nsr desc limit 1) = 'I',
                     '[T95] desligamento de hoje gerou E antes do fim do dia');
  perform pg_temp.ok(fn_ponto_rep_desligamentos() = 0, '[T95] rotina diária deu E a quem sai hoje');
  update tecnicos set desligado_em = null where id = v_a;
  -- a rotina diária mantém as limpezas do ponto da migration 55 (código de login de 2 dias some) e informa os desligamentos
  insert into ponto_codigos (tecnico_id, codigo_hash, origem, expira_em, created_at)
  values (v_a, md5('t95'), 'gestor', now() - interval '2 days', now() - interval '2 days');
  r := fn_limpeza_logs();
  perform pg_temp.ok(not exists (select 1 from ponto_codigos where tecnico_id = v_a and codigo_hash = md5('t95'))
                     and r ?& array['ponto_codigos', 'ponto_sessoes', 'ponto_acessos', 'rep_desligamentos'],
                     '[T95] limpeza diária: ' || r::text);
  -- empresa: razão muda -> tipo 2; nome fantasia não entra no AFD
  select ultimo into v_ult from ponto_nsr where empresa_id = v_emp;
  update empresas set nome_fantasia = 'QA T95 novo' where id = v_emp;
  perform pg_temp.ok((select ultimo from ponto_nsr where empresa_id = v_emp) = v_ult, '[T95] nome fantasia gerou tipo 2');
  update empresas set razao_social = 'QA T95 Serviços Ltda' where id = v_emp;
  perform pg_temp.ok((select tipo = 2 and dados ->> 'razao' = 'QA T95 Serviços Ltda' from ponto_rep_registros where empresa_id = v_emp
                       and nsr = v_ult + 1), '[T95] razão social não gerou tipo 2');
  -- marcação de quem não está incluído: o "I" vem antes, na mesma transação
  update tecnicos set empresa_id = v_emp where id = v_b;   -- volta: nada até marcar
  c := fn_ponto_registrar(v_b, 'entrada', 'ura', null, null, null, '{}');
  perform pg_temp.ok((select operacao from ponto_rep_registros where empresa_id = v_emp and tecnico_id = v_b order by nsr desc limit 1) = 'I',
                     '[T95] marcação sem inclusão');
  c := fn_ponto_registrar(v_a, 'saida', 'app', -12.930101, -38.450101, 10, '{}');
  v_marc := (c->>'marcacao_id')::uuid;
  -- portas: inserção por fora, NSR repetido entre as tabelas, alteração e truncate recusados; ponto_nsr forjado recusado
  v_ok := false;
  begin
    insert into ponto_rep_registros (conta_id, empresa_id, nsr, tipo, momento, dados, hash_anterior, hash)
    values (c1, v_emp, (select ultimo + 1 from ponto_nsr where empresa_id = v_emp), 2, now(), '{}', 'x', 'y');
  exception when others then v_ok := sqlerrm like '%porta única%'; end;
  perform pg_temp.ok(v_ok, '[T95] registro do REP fora da porta');
  v_ok := false;
  begin update ponto_rep_registros set dados = dados where empresa_id = v_emp and nsr = 1; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T95] update de registro do REP');
  v_ok := false;
  begin delete from ponto_rep_registros where empresa_id = v_emp and nsr = 1; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T95] delete de registro do REP');
  v_ok := false;
  begin truncate ponto_rep_registros; exception when others then v_ok := sqlerrm like '%Portaria%'; end;
  perform pg_temp.ok(v_ok, '[T95] truncate de registros do REP');
  v_ok := false;
  begin update ponto_nsr set ultimo = ultimo + 1, ultimo_hash = (select hash from ponto_rep_registros where empresa_id = v_emp and nsr = 1)
         where empresa_id = v_emp;
  exception when others then v_ok := sqlerrm like '%Controle de NSR%'; end;
  perform pg_temp.ok(v_ok, '[T95] ponto_nsr forjado com hash de registro antigo');
  -- a cadeia mista confere; um campo de tipo 5 trocado em memória não confere
  r := app_ponto_verificar(v_emp);
  perform pg_temp.ok((r->>'integra')::boolean and (r->>'conferidas')::bigint = (select ultimo from ponto_nsr where empresa_id = v_emp)
                     and (r->>'marcacoes')::int = 6, '[T95] verificação: ' || r::text);
  perform pg_temp.ok((select fn_ponto_rep_hash(q.z) <> (q.z).hash from (select jsonb_populate_record(p, '{"dados":{"cpf":"0","nome":"x"}}') z
                        from ponto_rep_registros p where p.empresa_id = v_emp and p.tipo = 5 limit 1) q),
                     '[T95] hash do registro do REP não cobre os dados');
  -- AFD completo: tipos em ordem de NSR, tamanhos, CRC e trailer
  r := app_ponto_afd(v_emp, null, (now() at time zone 'America/Bahia')::date);
  l := string_to_array(left(r->>'conteudo', -2), E'\r\n');
  v_n := array_length(l, 1);
  perform pg_temp.ok(v_n = (select ultimo from ponto_nsr where empresa_id = v_emp) + 2, '[T95] AFD com ' || v_n || ' linhas');
  for i in 2 .. v_n - 1 loop
    x := substr(l[i], 10, 1);
    perform pg_temp.ok(left(l[i], 9)::int = i - 1, '[T95] AFD fora da ordem de NSR na linha ' || i);
    perform pg_temp.ok(case x when '2' then length(l[i]) = 331 and right(l[i], 4) = fn_afd_crc16(convert_to(left(l[i], 327), 'LATIN1'))
                              when '5' then length(l[i]) = 118 and right(l[i], 4) = fn_afd_crc16(convert_to(left(l[i], 114), 'LATIN1'))
                                        and substr(l[i], 104, 11) = pg_temp.cpf('959595950')
                              when '7' then length(l[i]) = 137 else false end,
                       '[T95] linha ' || i || ' tipo ' || x || ' fora do leiaute (tamanho ' || length(l[i]) || ')');
  end loop;
  perform pg_temp.ok(substr(l[v_n], 10, 9)::int = (select count(*) from ponto_rep_registros where empresa_id = v_emp and tipo = 2)
                     and substr(l[v_n], 37, 9)::int = (select count(*) from ponto_rep_registros where empresa_id = v_emp and tipo = 5)
                     and substr(l[v_n], 55, 9)::int = 6 and length(l[v_n]) = 64, '[T95] trailer: ' || l[v_n]);
  perform pg_temp.ok((r->>'de')::date = (now() at time zone 'America/Bahia')::date, '[T95] AFD completo sem a data inicial');
  -- AEJ: desconsiderar uma original e incluir uma saída; "D" com fonte O e motivo, "I" com motivo; trailer confere
  insert into ponto_ajustes (empresa_id, tecnico_id, marcacao_id, acao, motivo, autor)
  values (v_emp, v_a, v_marc, 'desconsiderar', 'Saída em dobro', 'qa-admin@teste.local');
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor)
  values (v_emp, v_a, 'incluir', now() - interval '1 minute', 'saida', 'Saída esquecida', 'qa-admin@teste.local');
  -- inclusão ligada a uma justificativa de saúde: o AEJ leva "Atestado", nunca o nome do motivo (LGPD art. 11)
  insert into ponto_justificativas (empresa_id, tecnico_id, motivo, data, canal, status)
  values (v_emp, v_a, 'comparecimento', current_date, 'painel', 'aprovada') returning id into v_marc;
  insert into ponto_ajustes (empresa_id, tecnico_id, acao, momento, tipo, motivo, autor, justificativa_id)
  values (v_emp, v_a, 'incluir', now() - interval '2 minutes', 'entrada', 'Consulta com comprovante', 'qa-admin@teste.local', v_marc);
  r := app_ponto_aej(v_emp, (now() at time zone 'America/Bahia')::date, (now() at time zone 'America/Bahia')::date);
  perform pg_temp.ok(position('Atestado' in r->>'conteudo') > 0
                     and position((select nome from ponto_motivos where codigo = 'comparecimento') in r->>'conteudo') = 0,
                     '[T95] motivo de saúde pelo nome no AEJ');
  l := string_to_array(left(r->>'conteudo', -2), E'\r\n');
  v_n := array_length(l, 1);
  perform pg_temp.ok(left(l[1], 3) = '01|' and l[2] = '02|1|3|' || repeat('0', 17) and left(l[v_n], 3) = '99|', '[T95] AEJ início/fim');
  perform pg_temp.ok(l[v_n] = '99|1|1|' || (select count(*) from unnest(l) z where z like '03|%') || '|'
                       || (select count(*) from unnest(l) z where z like '04|%') || '|'
                       || (select count(*) from unnest(l) z where z like '05|%') || '|0|'
                       || (select count(*) from unnest(l) z where z like '07|%') || '|1', '[T95] trailer do AEJ: ' || l[v_n]);
  perform pg_temp.ok(exists (select 1 from unnest(l) z where z like '05|%|D|%|O||Saída em dobro'), '[T95] AEJ sem a desconsiderada');
  perform pg_temp.ok(exists (select 1 from unnest(l) z where z like '05|%||S|%|I||Saída esquecida'), '[T95] AEJ sem a incluída');
  perform pg_temp.ok((select count(*) from unnest(l) z where z like '03|%') = 2, '[T95] AEJ vínculos');
  perform pg_temp.ok(r->>'nome' ~ '^AEJ_95729595000127_[0-9]{8}_[0-9]{8}_CONFERENCIA\.txt$', '[T95] nome do AEJ: ' || (r->>'nome'));
  perform pg_temp.ok(exists (select 1 from ponto_aej_geracoes where empresa_id = v_emp and sha256 = r->>'sha256'), '[T95] geração do AEJ não registrada');
  v_ok := false;
  begin perform app_ponto_aej(v_emp, current_date - 40, current_date - 1); exception when others then v_ok := sqlerrm like '%31 dias%'; end;
  perform pg_temp.ok(v_ok, '[T95] AEJ de mais de 31 dias aceito');
  -- gestor não gera AEJ nem vê o CPF do responsável
  perform set_config('request.jwt.claims', '{"email":"qa-gestor-afd@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin perform app_ponto_aej(v_emp, current_date, current_date); exception when others then v_ok := sqlerrm ~* 'permiss|acesso|papel'; end;
  perform pg_temp.ok(v_ok, '[T95] gestor gerou AEJ');
  v_ok := false;
  begin perform app_ponto_responsavel(v_emp); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T95] gestor viu o CPF do responsável');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
-- T96 relógio do app do ponto (migration 158, Anexo IX item 3): hora do servidor e fuso da empresa, só com sessão válida
do $$
declare v_tec uuid := (select v::uuid from qa where k = 'tec1'); c jsonb; v_tok text; r jsonb; v_ok boolean := false;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  update tecnicos set ativo = true where id = v_tec;
  c := app_ponto_gerar_codigo(v_tec);
  v_tok := ponto_entrar((select cpf from tecnicos where id = v_tec), c->>'codigo')->>'token';
  r := ponto_hora(v_tok);
  perform pg_temp.ok(abs((r->>'agora_ms')::bigint - floor(extract(epoch from clock_timestamp()) * 1000)::bigint) < 2000
                     and r->>'fuso' = (select coalesce(e.fuso, 'America/Bahia') from tecnicos t join empresas e on e.id = t.empresa_id where t.id = v_tec),
                     '[T96] hora do servidor: ' || coalesce(r::text, 'nula'));
  begin perform ponto_hora('token-falso'); exception when others then v_ok := sqlerrm like '%Sessão encerrada%'; end;
  perform pg_temp.ok(v_ok, '[T96] hora com token falso');
  perform pg_temp.ok(has_function_privilege('anon', 'public.ponto_hora(text)', 'execute')
                     and not has_function_privilege('service_role', 'public.ponto_hora(text)', 'execute'), '[T96] permissões');
end $$;
-- T97 aviso fora do envio automático (migration 159, decisão 141): a regra da janela é a do motor, com horários fixos;
-- próxima abertura; escala que começa antes da abertura não sai sozinha; sem janela configurada é "fora"; só admin e gestor
do $$
declare r jsonb; v_ok boolean := false;
  v_ini text := interno.fn_config('janela_envio_inicio'); v_fim text := interno.fn_config('janela_envio_fim');
  d date := date '2026-12-07';
begin
  update interno.config set valor = '06:00' where chave = 'janela_envio_inicio';
  update interno.config set valor = '21:00' where chave = 'janela_envio_fim';
  -- bordas iguais às do motor (vw_acoes_pendentes: >= início e <= fim, com segundos)
  perform pg_temp.ok(not (interno.fn_janela_envio(d + time '05:59:59')->>'dentro')::boolean, '[T97] 05:59:59 dentro');
  perform pg_temp.ok((interno.fn_janela_envio(d + time '06:00:00')->>'dentro')::boolean, '[T97] 06:00:00 fora');
  perform pg_temp.ok((interno.fn_janela_envio(d + time '21:00:00')->>'dentro')::boolean, '[T97] 21:00:00 fora');
  perform pg_temp.ok(not (interno.fn_janela_envio(d + time '21:00:00.001')->>'dentro')::boolean, '[T97] 21:00:00.001 dentro');
  -- próxima abertura: hoje antes do início, amanhã depois do fim; dentro da janela, nenhuma
  r := interno.fn_janela_envio(d + time '05:00');
  perform pg_temp.ok(r->>'proxima_abertura_texto' = 'hoje às 06:00' and r->>'proxima_abertura' = '2026-12-07T06:00', '[T97] abre hoje: ' || r::text);
  r := interno.fn_janela_envio(d + time '22:00');
  perform pg_temp.ok(r->>'proxima_abertura_texto' = 'amanhã às 06:00' and r->>'proxima_abertura' = '2026-12-08T06:00', '[T97] abre amanhã: ' || r::text);
  perform pg_temp.ok(interno.fn_janela_envio(d + time '10:00')->'proxima_abertura' = 'null'::jsonb, '[T97] próxima abertura dentro da janela');
  -- escala às 05:00 criada às 22:00: o motor nunca a envia (já começou às 06:00); às 09:00, sai às 06:00
  perform pg_temp.ok((interno.fn_janela_envio(d + time '22:00', d + 1 + time '05:00')->>'sai_antes_do_inicio')::boolean = false
                     and (interno.fn_janela_envio(d + time '22:00', d + 1 + time '09:00')->>'sai_antes_do_inicio')::boolean,
                     '[T97] escala antes da abertura');
  -- sem a janela configurada o motor não envia: aqui é "fora", sem próxima abertura
  delete from interno.config where chave = 'janela_envio_fim';
  r := interno.fn_janela_envio(d + time '10:00');
  perform pg_temp.ok(not (r->>'dentro')::boolean and r->'proxima_abertura' = 'null'::jsonb, '[T97] sem janela: ' || r::text);
  insert into interno.config (chave, valor) values ('janela_envio_fim', coalesce(v_fim, '21:00')) on conflict (chave) do update set valor = excluded.valor;
  update interno.config set valor = coalesce(v_ini, '06:00') where chave = 'janela_envio_inicio';
  -- a função do painel: admin e gestor; leitura recusado
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  r := app_janela_envio(null);
  perform pg_temp.ok(r ? 'dentro' and r->'sai_antes_do_inicio' = 'null'::jsonb, '[T97] app_janela_envio: ' || r::text);
  insert into conta_membros (conta_id, email, nome, papel, ativo) values ('00000000-0000-0000-0000-000000000001', 'qa-leitura-t97@teste.local', 'QA leitura', 'leitura', true) on conflict do nothing;
  perform set_config('request.jwt.claims', '{"email":"qa-leitura-t97@teste.local","role":"authenticated","aal":"aal2"}', true);
  begin perform app_janela_envio(null); exception when others then v_ok := true; end;
  perform pg_temp.ok(v_ok, '[T97] leitura viu a janela de envio');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
-- T98 marcação sem localização (migration 160, decisão 140): app e WhatsApp gravam sem coordenada, o gestor é avisado
-- (WhatsApp sem repetir número e e-mail sensível com assunto sem nome), limite de avisos, falha do aviso não desfaz a
-- marcação, sem destinatário não promete aviso, frase solta ou citando outra mensagem não marca
do $$
declare
  c1 constant uuid := '00000000-0000-0000-0000-000000000001';
  v_emp uuid := (select id from empresas where cnpj = '95729595000127');
  v_emp2 uuid := (select id from empresas where cnpj = '95729595000208');
  v_f uuid; v_g uuid; v_h uuid; v_w uuid; v_sup uuid; c jsonb; r jsonb; v_tok text; v_n int; v_ok boolean; v_def text;
  v_ae int;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T98 Ana Souza', '5579900009801', true, true, pg_temp.cpf('989898981'), v_emp, c1) returning id into v_f;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T98 Gil', '5579900009802', true, true, pg_temp.cpf('989898982'), v_emp, c1) returning id into v_g;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T98 Hugo', '5579900009803', true, true, pg_temp.cpf('989898983'), v_emp2, c1) returning id into v_h;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T98 Wal', '5579900009804', true, true, pg_temp.cpf('989898984'), v_emp, c1) returning id into v_w;
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, is_supervisor, empresa_id, conta_id) values
    ('QA T98 Supervisora', '5579988009809', true, true, true, v_emp, c1) returning id into v_sup;
  -- o admin da conta com o mesmo WhatsApp da supervisora (sem o 9): recebe uma vez só
  update conta_membros set telefone_e164 = '557988009809', recebe_avisos = true where conta_id = c1 and email = 'qa-admin@teste.local';

  -- a regra da tabela
  perform pg_temp.ok(not exists (select 1 from pg_constraint where conrelid = 'interno.ponto_marcacoes'::regclass
                                  and pg_get_constraintdef(oid) like '%canal = ''ura''::text) OR (latitude IS NOT NULL)%')
                     and exists (select 1 from pg_constraint where conname = 'ponto_marcacoes_sem_coordenada_check' and convalidated),
                     '[T98] regras de localização da tabela');

  -- registrar direto: grava sem coordenada (meia coordenada e precisão caem), devolve a marca e não avisa
  select count(*) into v_n from alertas_email;
  c := fn_ponto_registrar(v_g, 'entrada', 'app', -12.93, null, 15, '{}');
  perform pg_temp.ok((c->>'sem_localizacao')::boolean and (select latitude is null and longitude is null and precisao_m is null
                       and dentro_area is null from ponto_marcacoes where id = (c->>'marcacao_id')::uuid), '[T98] meia coordenada: ' || c::text);
  perform pg_temp.ok((select count(*) from alertas_email) = v_n and not exists (select 1 from alertas_enviados
                       where tipo = 'ponto_sem_local_' || (c->>'marcacao_id')), '[T98] o registrar avisou sozinho');
  c := fn_ponto_registrar(v_g, 'saida', 'ura', null, null, null, '{}');
  perform pg_temp.ok(not (c->>'sem_localizacao')::boolean, '[T98] URA marcada como sem localização');
  v_ok := false;
  begin perform fn_ponto_registrar(v_g, 'saida', 'app', 1000, 10, 5, '{}'); exception when others then v_ok := sqlerrm like 'Localização inválida%'; end;
  perform pg_temp.ok(v_ok, '[T98] coordenada fora da faixa aceita');

  -- app sem localização: grava, avisa supervisora/admin (um WhatsApp) e o e-mail do admin; o funcionário não recebe
  c := app_ponto_gerar_codigo(v_f);
  v_tok := ponto_entrar((select cpf from tecnicos where id = v_f), c->>'codigo')->>'token';
  select count(*) into v_n from alertas_email;
  c := ponto_bater(v_tok, 'entrada', null, null, null, 'qa');
  perform pg_temp.ok(c->>'aviso_gestor' = 'avisado' and c->>'aviso_gestor_texto' like '%o seu gestor foi avisado%'
                     and (c->>'sem_localizacao')::boolean, '[T98] app sem localização: ' || c::text);
  perform pg_temp.ok((select (length(v) - length(replace(v, 'Ponto registrado sem localização', ''))) / length('Ponto registrado sem localização')
                       from qa where k = 'w62:5579988009809') = 1, '[T98] WhatsApp ao gestor: um só para o mesmo número');
  perform pg_temp.ok((select v like '%· QA*%' and v like '%Entrada em % pelo app (NSR %' and v not like '%Souza%' and v not like '%CPF%'
                       from qa where k = 'w62:5579988009809'), '[T98] texto ao gestor: '
                       || coalesce((select v from qa where k = 'w62:5579988009809'), 'nenhum'));
  perform pg_temp.ok(not exists (select 1 from qa where k = 'w62:557988009809')
                     and not exists (select 1 from qa where k = 'w62:5579900009801' and v like '%Ponto registrado sem localização%'),
                     '[T98] WhatsApp ao número errado');
  perform pg_temp.ok((select count(*) from alertas_email) = v_n + 1
                     and (select sensivel and para @> array['qa-admin@teste.local'] and assunto = 'Trilha: marcação de ponto sem localização'
                            and not exists (select 1 from unnest(para) e where e like 'qa-leitura%')
                          from alertas_email order by id desc limit 1), '[T98] e-mail ao gestor');
  perform pg_temp.ok((select enviado and (detalhe->>'whatsapp')::int = 1 from alertas_enviados
                       where tipo = 'ponto_sem_local_' || (c->>'marcacao_id')), '[T98] rastro do aviso');
  -- a segunda em menos de 10 minutos não avisa de novo, e o comprovante diz que o gestor já sabe
  select count(*) into v_n from alertas_email;
  c := ponto_bater(v_tok, 'saida_almoco', null, null, null, 'qa');
  perform pg_temp.ok(c->>'aviso_gestor' = 'limitado' and c->>'aviso_gestor_texto' like '%já foi avisado%'
                     and (select count(*) from alertas_email) = v_n, '[T98] limite de avisos: ' || c::text);
  -- com localização, nada muda
  c := ponto_bater(v_tok, 'volta_almoco', -12.930101, -38.450101, 10, 'qa');
  perform pg_temp.ok(not (c->>'sem_localizacao')::boolean and not c ? 'aviso_gestor', '[T98] com localização: ' || c::text);

  -- a plataforma não vê os avisos das contas
  perform pg_temp.ok((select prosrc like '%where para is null%' from pg_proc where oid = 'public.app_plataforma_alertas()'::regprocedure),
                     '[T98] alertas da plataforma sem filtro');

  -- sem destinatário (empresa sem supervisor, membros sem avisos): grava, não enfileira e pede para avisar o gestor
  update conta_membros set recebe_avisos = false where conta_id = c1;
  c := app_ponto_gerar_codigo(v_h);
  v_tok := ponto_entrar((select cpf from tecnicos where id = v_h), c->>'codigo')->>'token';
  select count(*) into v_n from alertas_email;
  c := ponto_bater(v_tok, 'entrada', null, null, null, 'qa');
  perform pg_temp.ok(c->>'aviso_gestor' = 'sem_destinatario' and c->>'aviso_gestor_texto' like '%Avise o seu gestor%'
                     and (select count(*) from alertas_email) = v_n, '[T98] sem destinatário: ' || c::text);
  update conta_membros set recebe_avisos = true where conta_id = c1;

  -- falha no aviso: a marcação fica, o NSR anda e fica o rastro (sem dado pessoal)
  v_def := pg_get_functiondef('interno.fn_ponto_avisar_sem_local(uuid)'::regprocedure);
  execute $f$create or replace function interno.fn_ponto_avisar_sem_local(p_marcacao uuid) returns text language plpgsql
    set search_path to 'interno', 'public', 'extensions', 'pg_temp' as $b$ begin raise exception 'QA T98 falha'; end $b$ $f$;
  c := app_ponto_gerar_codigo(v_w);
  v_tok := ponto_entrar((select cpf from tecnicos where id = v_w), c->>'codigo')->>'token';
  c := ponto_bater(v_tok, 'entrada', null, null, null, 'qa');
  execute v_def;
  perform pg_temp.ok(c->>'aviso_gestor' = 'falhou' and exists (select 1 from ponto_marcacoes where id = (c->>'marcacao_id')::uuid)
                     and (select not enviado and detalhe = '{"erro":"P0001"}'::jsonb from alertas_enviados
                           where tipo = 'ponto_sem_local_' || (c->>'marcacao_id')), '[T98] falha do aviso: ' || c::text);
  -- o aviso que falhou não conta no limite: a marcação seguinte, em menos de 10 minutos, avisa
  c := ponto_bater(v_tok, 'saida_almoco', null, null, null, 'qa');
  perform pg_temp.ok(c->>'aviso_gestor' = 'avisado', '[T98] falha contou como aviso: ' || c::text);
  perform pg_temp.ok((select 'lock_timeout=1s' = any(proconfig) from pg_proc where oid = 'interno.fn_ponto_avisar_sem_local(uuid)'::regprocedure),
                     '[T98] lock_timeout do aviso');

  -- WhatsApp: frase solta e citação não marcam; "Sem localização!" marca, fecha a conversa e o comprovante promete o aviso
  update tecnicos set telefone_e164 = '5579900009805' where id = v_g;   -- telefone novo para ler só esta conversa
  perform fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W1', '{"conversation":"ponto"}'));
  r := fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W2', '{"conversation":"4"}'));
  perform pg_temp.ok(r->>'acao' = 'ponto_pediu_localizacao'
                     and (select v like '%Escreva *sem localização*%' from qa where k = 'w62:5579900009805'), '[T98] pedido de localização: ' || r::text);
  select count(*) into v_n from ponto_marcacoes where tecnico_id = v_g;
  perform fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W3', '{"extendedTextMessage":{"text":"sem gps","contextInfo":{"stanzaId":"X"}}}'));
  r := fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W4', '{"conversation":"sim"}'));
  perform fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W4b', '{"conversation":"4"}'));
  perform fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W5', '{"conversation":"não consigo"}'));
  perform pg_temp.ok((select count(*) from ponto_marcacoes where tecnico_id = v_g) = v_n, '[T98] frase solta ou citação marcou');
  perform fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W6', '{"conversation":"4"}'));
  r := fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W7', '{"conversation":"Sem localização!"}'));
  -- (o Gil já marcou sem localização há menos de 10 minutos, pelo registrar direto, sem aviso: este avisa)
  perform pg_temp.ok(r->>'acao' = 'ponto_registrado_sem_local' and r->>'aviso_gestor' = 'avisado'
                     and (select count(*) from ponto_marcacoes where tecnico_id = v_g and tipo = 'saida' and canal = 'whatsapp'
                            and latitude is null and origem->>'msg_id' = 'T98W7') = 1
                     and not exists (select 1 from ponto_conversas where tecnico_id = v_g and expira_em > now())
                     and (select v like '%📍 Sem localização: ponto registrado normalmente; o seu gestor foi avisado.%'
                                and v like '%CPF ***.%' from qa where k = 'w62:5579900009805'),
                     '[T98] WhatsApp sem localização: ' || r::text);
  select count(*) into v_n from ponto_marcacoes where tecnico_id = v_g;
  perform fn_ponto_wh(pg_temp.msg('5579900009805', 'T98W7', '{"conversation":"Sem localização!"}'));
  perform pg_temp.ok((select count(*) from ponto_marcacoes where tecnico_id = v_g) = v_n, '[T98] reentrega marcou de novo');

  perform pg_temp.ok(not has_function_privilege('anon', 'interno.fn_ponto_avisar_sem_local(uuid)', 'execute')
                     and not has_function_privilege('authenticated', 'interno.fn_ponto_avisar_sem_local_seguro(uuid)', 'execute')
                     and has_function_privilege('anon', 'public.ponto_bater(text,text,numeric,numeric,integer,text)', 'execute'),
                     '[T98] permissões');
  update conta_membros set telefone_e164 = null where conta_id = c1 and email = 'qa-admin@teste.local';
end $$;
-- T99 limpeza dos e-mails de alerta pela rotina (migration 161): o vigia do motor limpa o texto sensível com mais de 1 h
-- e as linhas com mais de 90 dias; o envio do alerta não limpa mais
do $$
declare v_s bigint; v_n bigint; v_v bigint; v_l bigint; v_ok boolean;
begin
  insert into alertas_email (assunto, texto, sensivel, criado_em) values ('QA T99 sensível', 'Nome QA T99', true, now() - interval '2 hours')
    returning id into v_s;
  insert into alertas_email (assunto, texto, sensivel, criado_em) values ('QA T99 recente', 'Nome QA T99 recente', true, now() - interval '10 minutes')
    returning id into v_n;
  insert into alertas_email (assunto, texto, criado_em) values ('QA T99 velho', 'texto velho', now() - interval '91 days')
    returning id into v_v;
  insert into alertas_email (assunto, texto, sensivel, criado_em)
    values ('QA T99 limpo', '(conteúdo sensível removido depois do envio)', true, now() - interval '3 hours') returning id into v_l;
  perform interno.fn_alerta_email('QA T99 novo', 'texto novo');
  perform pg_temp.ok((select texto = 'Nome QA T99' from alertas_email where id = v_s) and exists (select 1 from alertas_email where id = v_v),
                     '[T99] o envio do alerta ainda limpa');
  perform interno.fn_vigiar_motor();
  perform pg_temp.ok((select texto = '(conteúdo sensível removido)' from alertas_email where id = v_s), '[T99] sensível de 2 h ficou');
  perform pg_temp.ok((select texto = 'Nome QA T99 recente' from alertas_email where id = v_n), '[T99] sensível recente apagado antes de 1 h');
  perform pg_temp.ok(not exists (select 1 from alertas_email where id = v_v), '[T99] linha de 91 dias ficou');
  perform pg_temp.ok((select texto = '(conteúdo sensível removido depois do envio)' from alertas_email where id = v_l),
                     '[T99] linha já limpa foi regravada');
  perform pg_temp.ok(interno.fn_alerta_email_limpar() = 0, '[T99] segunda limpeza ainda mudou linhas');
  perform pg_temp.ok((select 'lock_timeout=2s' = any(proconfig) from pg_proc where oid = 'interno.fn_alerta_email_limpar()'::regprocedure)
                     and not has_function_privilege('authenticated', 'interno.fn_alerta_email_limpar()', 'execute')
                     and not has_function_privilege('anon', 'interno.fn_alerta_email_limpar()', 'execute')
                     and not has_function_privilege('service_role', 'interno.fn_alerta_email_limpar()', 'execute'),
                     '[T99] lock_timeout e permissões da limpeza');
end $$;
-- T100 contagem de marcações sem localização por funcionário (migration 162): conta app e WhatsApp sem coordenada,
-- não conta URA nem marcação com coordenada, respeita os dias e o perfil leitura não acessa
do $$
declare
  c1 constant uuid := '00000000-0000-0000-0000-000000000001';
  v_emp uuid := (select id from empresas where cnpj = '95729595000127');
  v_f uuid; v_b uuid; c jsonb; v_q int; v_u text; v_ok boolean;
begin
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);
  insert into tecnicos (nome, telefone_e164, ativo, opt_in, cpf, empresa_id, conta_id) values
    ('QA T100 Rui', '5579900010001', true, true, pg_temp.cpf('100100101'), v_emp, c1) returning id into v_f;
  c := fn_ponto_registrar(v_f, 'entrada', 'app', null, null, null, '{}');
  c := fn_ponto_registrar(v_f, 'saida_almoco', 'whatsapp', null, null, null, '{}');
  c := fn_ponto_registrar(v_f, 'volta_almoco', 'app', -10.91, -37.07, 10, '{}');
  c := fn_ponto_registrar(v_f, 'saida', 'ura', null, null, null, '{}');
  -- uma antiga, fora dos 7 dias e dentro dos 30
  alter table ponto_marcacoes disable trigger user;
  update ponto_marcacoes set momento = momento - interval '10 days' where id = (
    select id from ponto_marcacoes where tecnico_id = v_f and canal = 'whatsapp');
  alter table ponto_marcacoes enable trigger user;
  select quantidade, ultima into v_q, v_u from public.app_ponto_sem_local() where tecnico_id = v_f;
  perform pg_temp.ok(v_q = 2 and v_u ~ '^\d\d/\d\d \d\d:\d\d$', '[T100] 30 dias: ' || coalesce(v_q::text, 'nulo') || ' ' || coalesce(v_u, ''));
  select quantidade into v_q from public.app_ponto_sem_local(7) where tecnico_id = v_f;
  perform pg_temp.ok(v_q = 1, '[T100] 7 dias: ' || coalesce(v_q::text, 'nulo'));

  -- outra conta não enxerga
  v_b := gen_random_uuid();
  insert into contas (id, nome) values (v_b, 'QA T100 Conta B');
  insert into conta_membros (conta_id, email, nome, papel) values (v_b, 'qa-t100-b@teste.local', 'QA T100 B', 'admin');
  perform set_config('request.headers', '{}', true);
  perform set_config('request.jwt.claims', '{"email":"qa-t100-b@teste.local","role":"authenticated","aal":"aal2"}', true);
  perform pg_temp.ok(not exists (select 1 from public.app_ponto_sem_local() where tecnico_id = v_f), '[T100] a conta B viu o funcionário da conta 1');
  perform set_config('request.headers', '{"x-conta":"00000000-0000-0000-0000-000000000001"}', true);

  insert into conta_membros (conta_id, email, nome, papel, ativo) values (c1, 'qa-t100-leitura@teste.local', 'QA T100 Leitura', 'leitura', true);
  perform set_config('request.jwt.claims', '{"email":"qa-t100-leitura@teste.local","role":"authenticated","aal":"aal2"}', true);
  v_ok := false;
  begin
    perform public.app_ponto_sem_local();
  exception when others then v_ok := true;
  end;
  perform pg_temp.ok(v_ok, '[T100] o perfil leitura viu a contagem');
  perform set_config('request.jwt.claims', '{"email":"qa-admin@teste.local","role":"authenticated","aal":"aal2"}', true);
end $$;
select 'REGRESSÃO OK: T1 a T100' as resultado,
       (select v from qa where k = 't5_seg') as t5_2000_marcacoes_seg,
       (select v from qa where k = 't6_seg') as t6_300_mensagens_seg;
rollback;
