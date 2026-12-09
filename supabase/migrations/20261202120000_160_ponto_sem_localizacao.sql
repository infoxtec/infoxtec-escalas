-- Marcação sem localização: grava e avisa o gestor (decisão 140, confirmada pelo responsável em 09/12).
-- Antes, o app e o WhatsApp recusavam a marcação sem localização (bloqueio na marcação: Portaria 671, arts. 74 e 98).
-- Agora a marcação vale sem coordenada; o funcionário é informado de que o gestor recebe um aviso na hora, e o gestor
-- recebe o aviso por WhatsApp e por e-mail. A URA continua como era (canal sem GPS, sem aviso por marcação).
-- Revisões: juridico (textos), seguranca (assunto sem nome, limite de avisos, frase explícita, isolamento por conta,
-- rastro da falha), arquiteto-dados (regra da tabela, lock_timeout no aviso, aviso nos chamadores, por último).

set lock_timeout = '5s';

-- 1. A regra da tabela que exigia coordenada fora da URA sai; entra a que vale no dado: sem coordenada, nada de
--    precisão, local, distância ou área. A regra antiga não tem nome escrito: acha pela definição e exige uma só.
do $$
declare v_nome text; v_n int;
begin
  select count(*), min(conname) into v_n, v_nome from pg_constraint
   where conrelid = 'interno.ponto_marcacoes'::regclass and contype = 'c'
     and pg_get_constraintdef(oid) = 'CHECK (((canal = ''ura''::text) OR (latitude IS NOT NULL)))';
  if v_n <> 1 then raise exception 'regra da localização em ponto_marcacoes: esperava 1, achei %', v_n; end if;
  execute format('alter table interno.ponto_marcacoes drop constraint %I', v_nome);
end $$;
alter table interno.ponto_marcacoes add constraint ponto_marcacoes_sem_coordenada_check
  check (latitude is not null or (precisao_m is null and local_id is null and distancia_m is null and dentro_area is null))
  not valid;
-- (numa transação só, a trava do drop/add segura a tabela até o fim, com a validação dentro: no volume atual, < 1 s)
alter table interno.ponto_marcacoes validate constraint ponto_marcacoes_sem_coordenada_check;

-- 2. Registro: aceita app e WhatsApp sem coordenada e devolve sem_localizacao (o aviso fica com o chamador)
CREATE OR REPLACE FUNCTION interno.fn_ponto_registrar(p_tecnico uuid, p_tipo text, p_canal text, p_lat numeric DEFAULT NULL::numeric, p_lng numeric DEFAULT NULL::numeric, p_precisao integer DEFAULT NULL::integer, p_origem jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'interno', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_tec          record;
  v_emp          record;
  v_nsr          bigint;
  v_ant          text;
  v_hash         text;
  v_agora        timestamptz := now();   -- para achar a escala; a hora da marcação é tomada depois da trava
  v_origem       jsonb;
  v_m            ponto_marcacoes;
  v_escala       uuid;
  v_escala_local uuid;
  v_local_id     uuid;
  v_local_nome   text;
  v_raio         int;
  v_dist         int;
  v_dentro       boolean;
  v_id           uuid;
  v_lat          numeric(9,6);
  v_lng          numeric(9,6);
  v_prec         int;
begin
  if p_tipo not in ('entrada','saida_almoco','volta_almoco','saida','inicio_he','fim_he') then
    raise exception 'Tipo de marcação inválido: %', p_tipo;
  end if;
  if p_canal not in ('app','whatsapp','ura') then raise exception 'Canal inválido: %', p_canal; end if;
  -- Sem localização a marcação vale (decisão 140, migration 160): grava sem coordenada e o chamador avisa o gestor.
  -- Meia coordenada não grava; precisão sem coordenada também não. Faixa conferida antes do cast (entrada do anon)
  if p_lat is not null and p_lng is not null then
    if p_lat not between -90 and 90 or p_lng not between -180 and 180 then
      raise exception 'Localização inválida: tente de novo.';
    end if;
    v_lat := p_lat; v_lng := p_lng; v_prec := case when p_precisao is not null then greatest(p_precisao, 0) end;
  end if;

  select t.id, t.nome, t.cpf, t.ativo, t.empresa_id into v_tec from tecnicos t where t.id = p_tecnico;
  if not found then raise exception 'Funcionário não encontrado.'; end if;
  if not v_tec.ativo then raise exception 'Funcionário inativo: procure o seu gestor.'; end if;
  if v_tec.cpf is null or v_tec.empresa_id is null then
    raise exception 'Cadastro incompleto para o ponto (CPF e empresa): procure o seu gestor.';
  end if;
  select e.id, e.cnpj, e.razao_social, e.fuso, e.conta_id into v_emp from empresas e where e.id = v_tec.empresa_id;

  -- Escala de hoje mais próxima do horário (no fuso da empresa)
  select e.id, e.local_id into v_escala, v_escala_local from escalas e
   where e.tecnico_id = p_tecnico and e.data_servico = (v_agora at time zone v_emp.fuso)::date
     and e.status <> 'cancelada'
   order by abs(extract(epoch from (e.hora_inicio - (v_agora at time zone v_emp.fuso)::time)))
   limit 1;

  -- Local de referência: o da escala, se tiver área; senão, o local ativo com área mais perto
  if v_lat is not null then
    select l.id, l.nome, l.raio_m into v_local_id, v_local_nome, v_raio
      from locais l where l.id = v_escala_local and l.latitude is not null and l.conta_id = v_emp.conta_id;
    if v_local_id is null then
      select l.id, l.nome, l.raio_m into v_local_id, v_local_nome, v_raio
        from locais l where l.latitude is not null and l.ativo and l.conta_id = v_emp.conta_id
       order by fn_distancia_m(v_lat, v_lng, l.latitude, l.longitude) limit 1;
    end if;
    if v_local_id is not null then
      select fn_distancia_m(v_lat, v_lng, l.latitude, l.longitude) into v_dist from locais l where l.id = v_local_id;
      -- tolerância: a precisão informada pelo aparelho, até 100 m
      v_dentro := v_dist <= v_raio + least(coalesce(v_prec, 0), 100);
    end if;
  end if;

  -- NSR: empresa (key share) e a linha de ponto_nsr ficam travadas até o fim da transação; rollback não deixa lacuna.
  perform fn_ponto_nsr_travar(v_emp.id);
  -- registros do REP antes da marcação (decisão 139): o tipo 2 na primeira vez e o "I" deste funcionário
  perform fn_ponto_rep_iniciar(v_emp.id);
  perform fn_ponto_rep_sincronizar(v_emp.id, p_tecnico, true);
  select ultimo + 1, ultimo_hash into v_nsr, v_ant from ponto_nsr where empresa_id = v_emp.id;
  -- hora tomada com a trava na mão: NSR maior nunca tem hora menor
  v_agora := clock_timestamp();
  -- origem: só identificadores técnicos do canal, nunca conteúdo
  select coalesce(jsonb_object_agg(k, left(v #>> '{}', 120)), '{}'::jsonb) into v_origem
    from jsonb_each(coalesce(p_origem, '{}'::jsonb)) e(k, v)
   where k in ('msg_id', 'call_sid', 'app_versao', 'login_origem', 'gestor') and jsonb_typeof(v) <> 'null';

  v_m := row(gen_random_uuid(), v_emp.id, v_nsr, p_tecnico, v_tec.cpf, v_agora, p_tipo, p_canal, v_lat, v_lng,
             v_prec, v_local_id, v_dist, v_dentro, v_escala, v_origem, v_ant, null, v_emp.conta_id)::ponto_marcacoes;
  v_hash := fn_ponto_hash(v_m);
  v_m.hash := v_hash;
  insert into ponto_marcacoes select v_m.* returning id into v_id;
  update ponto_nsr set ultimo = v_nsr, ultimo_hash = v_hash where empresa_id = v_emp.id;

  -- Comprovante ao trabalhador (o dado é dele: CPF inteiro)
  return jsonb_build_object(
    'marcacao_id', v_id, 'nsr', v_nsr,
    'empresa', v_emp.razao_social, 'cnpj', v_emp.cnpj,
    'trabalhador', v_tec.nome, 'cpf', v_tec.cpf,
    'data', to_char(v_agora at time zone v_emp.fuso, 'DD/MM/YYYY'),
    'hora', to_char(v_agora at time zone v_emp.fuso, 'HH24:MI:SS'),
    'tipo', p_tipo, 'canal', p_canal,
    'local', v_local_nome, 'dentro_area', v_dentro, 'distancia_m', v_dist,
    'sem_localizacao', p_canal <> 'ura' and v_lat is null,
    'login_origem', v_origem ->> 'login_origem',
    'autenticacao', left(v_hash, 16));
end $function$

;

-- 3. Texto da linha do comprovante ao funcionário (app e WhatsApp: o mesmo texto, regra no banco)
create or replace function interno.fn_ponto_texto_sem_local(p_aviso text)
 returns text
 language sql
 immutable
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
  select case p_aviso
    when 'avisado'  then 'Sem localização: ponto registrado normalmente; o seu gestor foi avisado.'
    when 'limitado' then 'Sem localização: ponto registrado normalmente; o seu gestor já foi avisado.'
    else 'Sem localização: ponto registrado normalmente. Avise o seu gestor.' end
$function$;

-- 4. Aviso ao gestor. Destinatários da conta e da empresa da marcação, nunca do contexto nem de parâmetro:
--    WhatsApp aos supervisores da empresa e aos admins/gestores da conta com WhatsApp e avisos ligados (sem repetir
--    número, nunca o do próprio funcionário); e-mail aos admins/gestores da conta com avisos ligados (sensível: o texto
--    sai da fila em 1 h; assunto sem nome). Limite (seguranca): no máximo um aviso enviado a cada 10 minutos e 6 avisos
--    enviados por dia por funcionário (conta o que saiu de fato, em alertas_enviados: "já foi avisado" é sempre
--    verdade); além disso a marcação vale e aparece no painel. lock_timeout curto: espera vira erro que o chamador
--    engole, nunca cancela a marcação. Devolve avisado | limitado | sem_destinatario.
create or replace function interno.fn_ponto_avisar_sem_local(p_marcacao uuid)
 returns text
 language plpgsql
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
 set lock_timeout to '1s'
as $function$
declare
  m       ponto_marcacoes;
  v_nome  text;
  v_tel   text;
  v_fuso  text;
  v_hoje  int;
  v_rec   int;
  v_dia   int;
  v_texto text;
  v_para  text[];
  v_wa    int := 0;
  s       record;
begin
  select * into m from ponto_marcacoes where id = p_marcacao;
  if not found or m.latitude is not null or m.canal = 'ura' then return null; end if;
  select split_part(trim(t.nome), ' ', 1), t.telefone_e164, coalesce(e.fuso, 'America/Bahia')
    into v_nome, v_tel, v_fuso
    from tecnicos t join empresas e on e.id = m.empresa_id where t.id = m.tecnico_id;
  v_fuso := coalesce(v_fuso, 'America/Bahia');

  -- v_hoje: marcações sem localização do dia (para o texto); v_dia e v_rec: avisos que saíram de fato
  select count(*),
         count(*) filter (where ae.enviado),
         count(*) filter (where ae.enviado and x.momento > m.momento - interval '10 minutes')
    into v_hoje, v_dia, v_rec
    from ponto_marcacoes x
    left join alertas_enviados ae on ae.conta_id = m.conta_id and ae.tipo = 'ponto_sem_local_' || x.id
   where x.tecnico_id = m.tecnico_id and x.id <> m.id and x.canal in ('app', 'whatsapp') and x.latitude is null
     and x.momento >= (date_trunc('day', m.momento at time zone v_fuso)) at time zone v_fuso and x.momento <= m.momento;
  if v_rec > 0 or v_dia >= 6 then
    insert into alertas_enviados (conta_id, tipo, data_ref, enviado, detalhe)
    values (m.conta_id, 'ponto_sem_local_' || m.id, (m.momento at time zone v_fuso)::date, false,
            jsonb_build_object('motivo', 'limite'))
    on conflict do nothing;
    return 'limitado';
  end if;

  v_texto := '📍 *Ponto registrado sem localização · ' || v_nome || '*' || E'\n'
    || fn_ponto_rotulo(m.tipo) || ' em ' || to_char(m.momento at time zone v_fuso, 'DD/MM "às" HH24:MI')
    || ' pelo ' || case m.canal when 'app' then 'app' else 'WhatsApp' end || ' (NSR ' || m.nsr || '). '
    || 'A marcação foi registrada normalmente; só faltou a localização do aparelho.'
    || case when v_hoje > 0 then ' É a ' || (v_hoje + 1) || 'ª sem localização hoje.' else '' end
    || ' Se precisar, fale com ' || v_nome || '. Painel › Ponto › Marcações.';

  for s in
    select distinct on (fn_tel_canonico(d.tel)) d.tel
      from (select t.telefone_e164 tel from tecnicos t
             where t.is_supervisor and t.ativo and t.opt_in and not t.perfil_teste and t.id <> m.tecnico_id
               and t.empresa_id = m.empresa_id and t.conta_id = m.conta_id
            union all
            select cm.telefone_e164 from conta_membros cm
             where cm.conta_id = m.conta_id and cm.ativo and cm.papel in ('admin', 'gestor') and cm.recebe_avisos
               and cm.telefone_e164 is not null) d
     where d.tel is not null
       and fn_tel_canonico(d.tel) is distinct from fn_tel_canonico(v_tel)
     order by fn_tel_canonico(d.tel)
  loop
    perform fn_ponto_wa_na_conta(m.conta_id, s.tel, v_texto);
    v_wa := v_wa + 1;
  end loop;

  select array_agg(distinct lower(btrim(cm.email))) into v_para from conta_membros cm
   where cm.conta_id = m.conta_id and cm.ativo and cm.papel in ('admin', 'gestor') and cm.recebe_avisos
     and btrim(cm.email) ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$';
  -- sem destinatário não enfileira: para nulo mandaria à plataforma
  if coalesce(cardinality(v_para), 0) > 0 then
    perform fn_alerta_email('Trilha: marcação de ponto sem localização', v_texto, v_para, true);
  end if;

  insert into alertas_enviados (conta_id, tipo, data_ref, enviado, detalhe)
  values (m.conta_id, 'ponto_sem_local_' || m.id, (m.momento at time zone v_fuso)::date,
          v_wa + coalesce(cardinality(v_para), 0) > 0,
          jsonb_build_object('whatsapp', v_wa, 'email', coalesce(cardinality(v_para), 0)))
  on conflict do nothing;
  return case when v_wa + coalesce(cardinality(v_para), 0) > 0 then 'avisado' else 'sem_destinatario' end;
end $function$;

-- O chamador usa esta: qualquer falha do aviso fica só no aviso (savepoint) e deixa rastro sem dado pessoal
create or replace function interno.fn_ponto_avisar_sem_local_seguro(p_marcacao uuid)
 returns text
 language plpgsql
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
begin
  return fn_ponto_avisar_sem_local(p_marcacao);
exception when others then
  raise warning 'ponto: aviso de marcação sem localização falhou (%), marcação %', sqlstate, p_marcacao;
  begin
    insert into alertas_enviados (conta_id, tipo, data_ref, enviado, detalhe)
    select m.conta_id, 'ponto_sem_local_' || m.id, (m.momento at time zone coalesce(e.fuso, 'America/Bahia'))::date, false,
           jsonb_build_object('erro', sqlstate)
      from ponto_marcacoes m left join empresas e on e.id = m.empresa_id where m.id = p_marcacao
    on conflict do nothing;
  exception when others then null;
  end;
  return 'falhou';
end $function$;

-- 5. Comprovante do WhatsApp (CPF mascarado: o canal passa por terceiros), o mesmo para os dois ramos
create or replace function interno.fn_ponto_wa_comprovante(c jsonb, p_avisos text[], p_aviso_gestor text)
 returns text
 language sql
 stable
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
  select '✅ *Ponto registrado*' || E'\n\n'
    || '*' || fn_ponto_rotulo(c->>'tipo') || '* — ' || (c->>'data') || ' às ' || (c->>'hora') || E'\n'
    || 'NSR ' || (c->>'nsr') || ' · ' || (c->>'empresa') || E'\n'
    || (c->>'trabalhador') || ' · CPF ***.' || substr(c->>'cpf', 4, 3) || '.' || substr(c->>'cpf', 7, 3) || '-**' || E'\n'
    || coalesce('Local: ' || (c->>'local') || case when (c->>'dentro_area')::boolean is false
                 then ' (a ' || (c->>'distancia_m') || ' m: o gestor será avisado)' else '' end || E'\n', '')
    || case when coalesce((c->>'sem_localizacao')::boolean, false)
            then '📍 ' || fn_ponto_texto_sem_local(p_aviso_gestor) || E'\n' else '' end
    || 'Autenticação: ' || (c->>'autenticacao')
    -- avisos de jornada (intervalo, hora extra, interjornada): a marcação vale, o gestor é avisado
    || coalesce(E'\n\n' || array_to_string(p_avisos, E'\n'), '')
$function$;

-- 6. App do ponto: avisos de jornada e, por último, o aviso de sem localização
create or replace function public.ponto_bater(p_token text, p_tipo text, p_lat numeric, p_lng numeric, p_precisao integer default null::integer, p_app_versao text default null::text)
 returns jsonb
 language plpgsql
 security definer
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
declare
  v_tec uuid := fn_ponto_sessao(p_token);
  v_login text;
  v_gestor text;
  v_avisos text[];
  v_sl text;
  c jsonb;
begin
  select login_origem, criado_por into v_login, v_gestor from ponto_sessoes where token_hash = fn_sha256(p_token);
  c := fn_ponto_registrar(v_tec, p_tipo, 'app', p_lat, p_lng, p_precisao,
                          jsonb_build_object('app_versao', p_app_versao, 'login_origem', v_login, 'gestor', v_gestor));
  v_avisos := fn_ponto_avisar(v_tec, p_tipo);
  if coalesce((c->>'sem_localizacao')::boolean, false) then
    v_sl := fn_ponto_avisar_sem_local_seguro((c->>'marcacao_id')::uuid);
    c := c || jsonb_build_object('aviso_gestor', v_sl, 'aviso_gestor_texto', fn_ponto_texto_sem_local(v_sl));
  end if;
  return c || jsonb_build_object('avisos', to_jsonb(v_avisos));
end $function$;

-- 7. WhatsApp: a frase "sem localização" no pedido de localização (e o comprovante pelo helper)
CREATE OR REPLACE FUNCTION interno.fn_ponto_wh(p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'interno', 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_key    jsonb := p_data->'key';
  v_msg    jsonb := p_data->'message';
  v_wa_id  text  := p_data->'key'->>'id';
  v_jid    text;
  v_tec    record;
  v_conv   record;
  v_norm   text;
  v_ultima text;
  v_tipo   text;
  v_loc    jsonb;
  v_lat    numeric;
  v_lng    numeric;
  v_prec   int;
  c        jsonb;
  v_btn    text;
  v_citou  boolean;
  v_aviso  text;
  v_ult    timestamptz;
  v_tsm    timestamptz;
  v_antiga boolean;
  v_avisos text[];
  v_sl     text;
begin
  if coalesce((v_key->>'fromMe')::boolean, false) or v_wa_id is null then return null; end if;
  -- grupo, status e canal não são do ponto
  if coalesce(v_key->>'remoteJid', '') ~ '@(g\.us|broadcast|newsletter)$' then return null; end if;
  select j into v_jid from unnest(array[v_key->>'remoteJid', v_key->>'remoteJidAlt',
                                        v_key->>'senderPn', p_data->>'sender']) as j
   where j like '%@s.whatsapp.net' limit 1;
  if v_jid is null then return null; end if;

  select t.id, t.nome, t.telefone_e164, t.cpf, t.empresa_id, coalesce(e.fuso, 'America/Bahia') as fuso, t.opt_in
    into v_tec from tecnicos t left join empresas e on e.id = t.empresa_id
   where fn_tel_canonico(t.telefone_e164) = fn_tel_canonico(split_part(v_jid, '@', 1)) and t.ativo
     and t.conta_id = coalesce(fn_conta_contexto(), t.conta_id);   -- F5b: só a conta da instância que recebeu
  -- telefone canônico ambíguo (com e sem o 9): não arrisca marcar no funcionário errado
  if (select count(*) from tecnicos t where t.ativo
        and fn_tel_canonico(t.telefone_e164) = fn_tel_canonico(split_part(v_jid, '@', 1))
        and t.conta_id = coalesce(fn_conta_contexto(), t.conta_id)) > 1 then
    return null;
  end if;
  -- só quem está cadastrado para o ponto (CPF e empresa) conversa com o ponto
  if v_tec.id is null or v_tec.cpf is null or v_tec.empresa_id is null then return null; end if;
  -- sem a autorização do WhatsApp ("o sistema não envia nenhuma mensagem para este técnico"): não responde nem
  -- marca; o log do webhook guarda a mensagem pela retenção; o app do ponto continua valendo (migration 153)
  if not coalesce(v_tec.opt_in, false) then return jsonb_build_object('ignorado', 'ponto: sem autorizacao WhatsApp'); end if;

  -- trava a conversa: duas localizações simultâneas não geram duas marcações
  select * into v_conv from ponto_conversas where tecnico_id = v_tec.id and expira_em > now() for update;
  -- B4.1 (migration 153): mensagem com carimbo anterior à última que o ponto já consumiu chegou fora de ordem
  -- (reenvio depois de falha): não volta o menu nem cancela o passo seguinte. Vale só nos ramos do ponto;
  -- o que segue para as escalas não é descartado aqui
  select pc.ultima_msg_em into v_ult from ponto_conversas pc where pc.tecnico_id = v_tec.id;
  begin
    v_tsm := to_timestamp((p_data->>'messageTimestamp')::bigint);
    if v_tsm is not null then v_tsm := least(v_tsm, now() + interval '1 minute'); end if;   -- least ignora nulo
  exception when others then v_tsm := null;
  end;
  v_antiga := coalesce(v_tsm < v_ult, false);
  v_norm := lower(trim(translate(coalesce(v_msg->>'conversation', v_msg->'extendedTextMessage'->>'text', ''),
                                 'áàâãéêíóôõúçÁÀÂÃÉÊÍÓÔÕÚÇ', 'aaaaeeiooouc' || 'aaaaeeiooouc')));
  v_norm := regexp_replace(v_norm, '[.!?]+$', '');
  v_loc := coalesce(v_msg->'liveLocationMessage', v_msg->'locationMessage');
  -- resposta de botão (mesmos formatos de fn_wh_mensagem) e mensagem que cita outra
  v_btn := coalesce(v_msg->'buttonsResponseMessage'->>'selectedButtonId',
                    v_msg->'templateButtonReplyMessage'->>'selectedId');
  if v_btn is null and v_msg ? 'interactiveResponseMessage' then
    begin
      v_btn := ((v_msg->'interactiveResponseMessage'->'nativeFlowResponseMessage'->>'paramsJson')::jsonb)->>'id';
    exception when others then v_btn := null; end;
  end if;
  v_citou := v_msg->'extendedTextMessage'->'contextInfo'->>'stanzaId' is not null;

  -- Foto, vídeo ou arquivo pelo WhatsApp: só dentro do pedido de ajuste, na etapa do documento (E2b). O
  -- arquivo não passa pelo log: a Edge Function baixa da Evolution e entrega direto ao cofre
  if v_msg ?| array['imageMessage', 'documentMessage', 'documentWithCaptionMessage', 'videoMessage', 'stickerMessage']
     or exists (select 1 from unnest(array['ephemeralMessage', 'viewOnceMessage', 'viewOnceMessageV2', 'viewOnceMessageV2Extension']) w
                 where v_msg->w->'message' ?| array['imageMessage', 'documentMessage', 'documentWithCaptionMessage', 'videoMessage']) then
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    if v_conv.tecnico_id is not null and v_conv.etapa = 'aj_documento' then
      return fn_ponto_documento_recebido(v_tec.id, v_tec.telefone_e164, v_wa_id, v_msg, v_conv.dados);
    end if;
    perform fn_ponto_wa(v_tec.telefone_e164, 'Para enviar atestado ou outro documento, escreva *ajuste*, escolha o motivo e, '
      || 'quando o pedido pedir, mande a foto ou o PDF. Também dá pelo *app do ponto*, aba *Ajuste*.');
    return jsonb_build_object('acao', 'ponto_midia_recusada');
  end if;

  -- 0. Pedido de ajuste (decisão 55): a palavra "ajuste" abre a conversa; dentro dela, as respostas
  -- são do pedido (resposta citando outra mensagem segue para as escalas)
  -- escala enviada ou ocorrência aberta depois do início do pedido: a resposta é da escala, e a conversa
  -- de ajuste termina (o funcionário recomeça com "ajuste")
  if v_conv.tecnico_id is not null and v_conv.etapa like 'aj\_%'
     and (exists (select 1 from ocorrencias o join escalas e on e.id = o.escala_id
                   where e.tecnico_id = v_tec.id and o.status = 'aberta' and o.detalhe is null
                     and o.created_at > now() - interval '2 hours')
          or exists (select 1 from notificacoes n join escalas e on e.id = n.escala_id
                      where e.tecnico_id = v_tec.id
                        and n.created_at > coalesce((v_conv.dados->>'inicio')::timestamptz, now() - interval '15 minutes'))) then
    update ponto_conversas set expira_em = now() where tecnico_id = v_tec.id;
    v_conv.tecnico_id := null;
  end if;
  if v_loc is null and v_btn is null and not v_citou
     and (v_norm in ('ajuste', 'justificar', 'justificativa')
          or (v_conv.tecnico_id is not null and v_conv.etapa like 'aj\_%' and v_norm <> '')) then
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    return fn_ponto_wh_ajuste(v_tec.id, v_tec.nome, v_tec.telefone_e164, v_tec.fuso,
                              case when v_conv.etapa like 'aj\_%' then v_conv.etapa end, v_conv.dados, v_norm);
  end if;

  select m.tipo into v_ultima from ponto_marcacoes m
   where m.tecnico_id = v_tec.id and (m.momento at time zone v_tec.fuso)::date = (now() at time zone v_tec.fuso)::date
   order by m.nsr desc limit 1;

  -- 1. Localização
  if v_loc is not null then
    if exists (select 1 from ponto_marcacoes where origem ->> 'msg_id' = v_wa_id) then
      return jsonb_build_object('ignorado', 'ponto: evento duplicado');
    end if;
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    if v_conv.tecnico_id is null or v_conv.etapa <> 'aguardando_local' then
      -- atualização da localização em tempo real fora da conversa: ignora em silêncio
      if v_msg ? 'liveLocationMessage' then return jsonb_build_object('ignorado', 'ponto: localização sem conversa'); end if;
      perform fn_ponto_wa(v_tec.telefone_e164, 'Para bater o ponto, escreva *ponto* primeiro e depois mande a localização.');
      return jsonb_build_object('acao', 'ponto_localizacao_sem_conversa');
    end if;
    -- lugar escolhido no mapa traz nome ou endereço; a localização atual não
    if v_msg ? 'locationMessage' and (coalesce(v_loc->>'name', '') <> '' or coalesce(v_loc->>'address', '') <> '') then
      perform fn_ponto_wa(v_tec.telefone_e164, 'Essa localização é um lugar escolhido no mapa. Mande a sua *localização atual*: 📎 → Localização → *Enviar localização atual*.');
      return jsonb_build_object('acao', 'ponto_localizacao_recusada');
    end if;
    -- localização encaminhada (de outra pessoa ou uma antiga do próprio funcionário). A Evolution 2.x
    -- traz o contexto em data.contextInfo; o protocolo o põe dentro da localização (messageContextInfo
    -- fica por garantia)
    if exists (select 1 from (values (v_loc->'contextInfo'), (p_data->'contextInfo'), (v_msg->'messageContextInfo')) x(ci)
                where coalesce(ci->>'isForwarded', '') = 'true'
                   or coalesce(nullif(ci->>'forwardingScore', ''), '0') <> '0') then
      perform fn_ponto_wa(v_tec.telefone_e164, 'Localização encaminhada não vale para o ponto. Mande a *sua localização atual*: 📎 → Localização → *Enviar localização atual*.');
      return jsonb_build_object('acao', 'ponto_localizacao_encaminhada');
    end if;
    v_lat := (v_loc->>'degreesLatitude')::numeric;
    v_lng := (v_loc->>'degreesLongitude')::numeric;
    v_prec := nullif(v_loc->>'accuracyInMeters', '')::numeric::int;
    if v_lat is null or v_lng is null then return null; end if;
    -- localização FIXA com a coordenada exata (6 casas, ~10 cm) de uma marcação anterior: pode ser
    -- reenviada. Pede a localização em tempo real, que não pode ser encaminhada e é sempre leitura nova
    -- (GPS com cache dentro de prédio também repete coordenada: o funcionário honesto tem saída)
    if v_msg ? 'locationMessage' and exists (select 1 from ponto_marcacoes m
                where m.tecnico_id = v_tec.id and m.momento > now() - interval '60 days'
                  and m.latitude = round(v_lat, 6) and m.longitude = round(v_lng, 6)) then
      perform fn_ponto_wa(v_tec.telefone_e164, 'Essa localização é igual à de uma marcação anterior. Mande a sua *localização em tempo real*: 📎 → Localização → *Compartilhar localização em tempo real* (pode ser por 15 minutos).');
      return jsonb_build_object('acao', 'ponto_localizacao_repetida');
    end if;
    begin
      c := fn_ponto_registrar(v_tec.id, v_conv.tipo, 'whatsapp', v_lat, v_lng, v_prec,
                              jsonb_build_object('msg_id', v_wa_id));
    exception when unique_violation then
      return jsonb_build_object('ignorado', 'ponto: evento duplicado');   -- entrega simultânea
    when others then
      -- falha de infraestrutura sobe: a mensagem volta para a Evolution reenviar (migration 152, decisão 136)
      if fn_erro_infra(sqlstate) then raise; end if;
      -- só a mensagem de regra (raise exception) vai ao funcionário; o detalhe técnico fica no log
      perform fn_ponto_wa(v_tec.telefone_e164, case when sqlstate = 'P0001'
        then 'Não foi possível registrar o ponto: ' || sqlerrm
        else 'Não foi possível registrar o ponto agora. Tente de novo ou fale com o gestor.' end);
      return jsonb_build_object('acao', 'ponto_erro', 'erro', sqlerrm);
    end;
    update ponto_conversas set expira_em = now() where tecnico_id = v_tec.id;
    -- comprovante no WhatsApp (CPF mascarado) com os avisos de jornada: a marcação vale, o gestor é avisado
    perform fn_ponto_wa(v_tec.telefone_e164, fn_ponto_wa_comprovante(c, fn_ponto_avisar(v_tec.id, c->>'tipo'), null));
    return jsonb_build_object('acao', 'ponto_registrado', 'nsr', c->'nsr');
  end if;

  -- 1b. Sem localização (decisão 140, migration 160): com a conversa esperando a localização, a frase explícita
  -- registra o tipo escolhido sem coordenada, e o gestor é avisado. Frase solta ("não consigo") ou resposta citando
  -- outra mensagem não marcam
  if v_loc is null and v_btn is null and not v_citou and v_conv.tecnico_id is not null
     and v_conv.etapa = 'aguardando_local'
     and v_norm ~ '^(sem (localizacao|local|gps)|nao consigo (mandar|enviar) (a )?localizacao)$' then
    if exists (select 1 from ponto_marcacoes where origem ->> 'msg_id' = v_wa_id) then
      return jsonb_build_object('ignorado', 'ponto: evento duplicado');
    end if;
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    begin
      c := fn_ponto_registrar(v_tec.id, v_conv.tipo, 'whatsapp', null, null, null, jsonb_build_object('msg_id', v_wa_id));
    exception when unique_violation then
      return jsonb_build_object('ignorado', 'ponto: evento duplicado');   -- entrega simultânea
    when others then
      -- mesmo tratamento do ramo da localização: infraestrutura sobe para a Evolution reenviar (decisão 136)
      if fn_erro_infra(sqlstate) then raise; end if;
      perform fn_ponto_wa(v_tec.telefone_e164, case when sqlstate = 'P0001'
        then 'Não foi possível registrar o ponto: ' || sqlerrm
        else 'Não foi possível registrar o ponto agora. Tente de novo ou fale com o gestor.' end);
      return jsonb_build_object('acao', 'ponto_erro', 'erro', sqlerrm);
    end;
    update ponto_conversas set expira_em = now() where tecnico_id = v_tec.id;
    v_avisos := fn_ponto_avisar(v_tec.id, c->>'tipo');
    -- aviso ao gestor por último (ordem das travas: empresa, NSR, alerta); falha nele não desfaz a marcação
    v_sl := fn_ponto_avisar_sem_local_seguro((c->>'marcacao_id')::uuid);
    perform fn_ponto_wa(v_tec.telefone_e164, fn_ponto_wa_comprovante(c, v_avisos, v_sl));
    return jsonb_build_object('acao', 'ponto_registrado_sem_local', 'nsr', c->'nsr', 'aviso_gestor', v_sl);
  end if;

  -- Recusa de escala aberta esperando o motivo, sem conversa do ponto aberta depois dela (a recusa fecha a
  -- conversa que havia, em fn_wh_mensagem): o número ou a palavra solta é a resposta do técnico — "1" é o
  -- motivo, "almoço" pode ser o problema — e segue para as escalas. Pedir "ponto" de propósito ainda abre o
  -- menu, e o botão do ponto continua valendo. Com o motivo já dado, o detalhe é opcional: os atalhos do
  -- ponto ("entrada", "saída") voltam a valer, e o resto do texto segue como detalhe (regra mais abaixo)
  if v_btn is null and v_conv.tecnico_id is null
     and v_norm not in ('ponto', 'bater ponto', 'registro de ponto', 'registrar ponto', 'marcar ponto')
     and exists (select 1 from ocorrencias o join escalas e on e.id = o.escala_id
                  where e.tecnico_id = v_tec.id and o.status = 'aberta' and o.motivo is null
                    and o.created_at > now() - interval '2 hours') then
    return null;
  end if;

  -- 2. Botão, número do menu ou palavra do ponto
  if v_btn is not null then
    -- botão de outro fluxo (escala) segue para as escalas
    if v_btn !~ '^ponto:(entrada|saida_almoco|volta_almoco|saida|inicio_he|fim_he)$' then return null; end if;
    v_tipo := substring(v_btn from 7);
  elsif v_conv.tecnico_id is not null and v_conv.etapa = 'escolher_tipo' and v_norm ~ '^[1-6]$' and not v_citou then
    -- número só vale como escolha do menu se não for resposta citando outra mensagem (ex.: a escala)
    v_tipo := (array['entrada','saida_almoco','volta_almoco','saida','inicio_he','fim_he'])[v_norm::int];
  elsif v_conv.tecnico_id is not null and not v_citou and v_norm in ('0', 'cancelar', 'sair') then
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    update ponto_conversas set expira_em = now() where tecnico_id = v_tec.id;
    perform fn_ponto_wa(v_tec.telefone_e164, 'Registro de ponto cancelado. Para recomeçar, escreva *ponto*.');
    return jsonb_build_object('acao', 'ponto_cancelado');
  elsif v_norm in ('entrada', 'entrei', 'cheguei', 'inicio do expediente') then
    v_tipo := 'entrada';
  elsif v_norm in ('almoco', 'saida almoco', 'saida para almoco', 'saida para o almoco', 'sai para almoco', 'intervalo') then
    v_tipo := case when v_ultima = 'saida_almoco' then 'volta_almoco' else 'saida_almoco' end;
  elsif v_norm in ('volta', 'volta do almoco', 'voltei', 'retorno', 'retorno do almoco') then
    v_tipo := 'volta_almoco';
  elsif v_norm in ('saida', 'fim do expediente') then
    v_tipo := 'saida';
  elsif v_norm in ('he', 'hora extra', 'horas extras') then
    v_tipo := case when v_ultima = 'inicio_he' then 'fim_he' else 'inicio_he' end;
  elsif v_norm in ('ponto', 'bater ponto', 'registro de ponto', 'registrar ponto', 'marcar ponto') then
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    perform fn_ponto_menu(v_tec.id, v_tec.nome, v_tec.telefone_e164, v_ultima, null);
    return jsonb_build_object('acao', 'ponto_menu');
  elsif v_norm ~ '^(1|2|s|n|sim|nao|ok|ciente|confirmado|confirmada|confirmo|ciente, confirmado|problema|tenho um problema)$'
     or exists (select 1 from ocorrencias o join escalas e on e.id = o.escala_id
                 where e.tecnico_id = v_tec.id and o.status = 'aberta' and o.detalhe is null
                   and o.created_at > now() - interval '2 hours') then
    -- resposta típica de escala, ou detalhe de ocorrência aberta (como em fn_wh_mensagem): segue
    -- para as escalas mesmo dentro da conversa do ponto
    return null;
  elsif v_conv.tecnico_id is not null and not v_citou and v_norm <> '' then
    -- dentro da conversa do ponto, resposta que não é opção válida volta para o menu
    if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
    perform fn_ponto_menu(v_tec.id, v_tec.nome, v_tec.telefone_e164, v_ultima, 'Não entendi essa opção.');
    return jsonb_build_object('acao', 'ponto_menu_repetido');
  else
    return null;   -- não é do ponto: segue para as escalas
  end if;

  if v_antiga then return jsonb_build_object('ignorado', 'ponto: mensagem antiga'); end if;
  insert into ponto_conversas (tecnico_id, etapa, tipo, expira_em)
  values (v_tec.id, 'aguardando_local', v_tipo, now() + interval '10 minutes')
  on conflict (tecnico_id) do update set etapa = 'aguardando_local', tipo = excluded.tipo, expira_em = excluded.expira_em;
  -- aviso ANTES de registrar a volta do almoço com intervalo abaixo do mínimo (não bloqueia)
  v_aviso := fn_ponto_aviso_previo(v_tec.id, v_tipo);
  perform fn_ponto_wa(v_tec.telefone_e164,
    coalesce(v_aviso || E'\n\n', '')
    || '*' || fn_ponto_rotulo(v_tipo) || '*. Agora mande a sua *localização atual*:' || E'\n'
    || '📎 → Localização → *Enviar localização atual*.' || E'\n\n'
    || 'A hora registrada é a do recebimento da localização.' || E'\n\n'
    || 'Não consegue mandar a localização? Escreva *sem localização*: o ponto é registrado normalmente e o seu '
    || 'gestor recebe um aviso na hora.');
  return jsonb_build_object('acao', 'ponto_pediu_localizacao', 'tipo', v_tipo);
end $function$

;

-- 8. Alertas da plataforma: só os da plataforma (para nulo). Avisos com destinatário escolhido (de uma conta, ou o
--    código de recuperação) não aparecem ao operador da plataforma
create or replace function public.app_plataforma_alertas()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'interno', 'public', 'extensions', 'pg_temp'
as $function$
begin
  perform interno.fn_exigir_plataforma();
  return jsonb_build_object(
    'vigia', (select jsonb_build_object('estado', estado, 'falhas', falhas, 'fora_desde', fora_desde, 'verificado_em', verificado_em)
                from interno.evolution_vigia where id),
    'alertas', coalesce((select jsonb_agg(jsonb_build_object('assunto', a.assunto, 'criado_em', a.criado_em,
                                  'enviado_em', a.enviado_em, 'erro', a.erro) order by a.criado_em desc)
                           from (select * from interno.alertas_email where para is null
                                  order by criado_em desc limit 10) a), '[]'::jsonb));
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
