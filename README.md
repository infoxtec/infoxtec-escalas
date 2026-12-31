# Infoxtec Escalas

Gestão de escalas da equipe técnica de campo, com envio e confirmação pelo WhatsApp.

O produto se chama **Trilha** — *cada passo conta*. Este repositório é o módulo de
escalas e documentos, que é a base dele; a visão comercial (módulos, pacotes e preço) está no
[Plano comercial](docs/plano-comercial.md) e a marca na [Marca](docs/marca.md).

O gestor cadastra a escala no painel, para um ou vários técnicos. Em até um minuto o técnico
recebe no WhatsApp a escala completa — data, horário com término pela jornada CLT, local,
endereço, mapa e tarefa — com dois botões, "Ciente, confirmado" e "Tenho um problema", e a
alternativa de responder 1 ou 2. A resposta volta sozinha para o painel. Sem resposta, o sistema
reenvia a cada 30 minutos, até 3 vezes, e aciona os supervisores. Todo dia às 16h os supervisores
são lembrados da escala do dia seguinte, com prazo às 18h.

## Documentação

| Documento | Para quê |
|---|---|
| [**Manual de uso**](docs/manual.md) | **Tela a tela: o que cada botão faz e o que o técnico recebe** |
| [Plano comercial](docs/plano-comercial.md) | O que é vendido, para quem, a que preço, o que ainda não existe e o que bloqueia a venda |
| [Marca](docs/marca.md) | Trilha: nome, narrativa, posicionamento, identidade e o que a marca não promete |
| [**Módulo Registro de Ponto**](docs/modulo-registro-de-ponto/README.md) | **Trilha Ponto: decisões, plano por fases, parte legal e aviso de privacidade** |
| [Arquitetura](docs/arquitetura.md) | Como as peças se encaixam e por que o banco é o centro |
| [Banco de dados](docs/banco-de-dados.md) | Tabelas, views, funções, gatilhos e parâmetros |
| [Operação](docs/operacao.md) | Diagnóstico do dia a dia: o que consultar quando algo falha |
| [Segurança](docs/seguranca.md) | Login, papéis, segredos, LGPD e riscos conhecidos |
| [Análise de segurança e LGPD](docs/analise-seguranca.md) | Os riscos abertos, o inventário de dados pessoais, os prazos e o que se pode afirmar |
| [Análise de infraestrutura](docs/analise-infraestrutura.md) | Componentes, pontos únicos de falha, capacidade, backup e observabilidade |
| [Análise do código](docs/analise-codigo.md) | Banco, painel e Edge Functions: estrutura, duplicação, defeitos e o que fazer primeiro |
| [Decisões](docs/decisoes.md) | O que foi decidido, o que foi descartado e por quê |
| [Backlog](docs/backlog.md) | Análise de viabilidade dos 16 itens planejados (o quadro vive na aba Roadmap) |
| [Análise do backlog](docs/analise-backlog.md) | Revisão consolidada: o que está pronto sem estar marcado, duplicidades, bloqueios por decisão e a fila recomendada |
| [Agente de IA](docs/agente-ia.md) | Roteiro para predições: instrumentar, consultar, prever, sugerir |
| [Segurança e homologação](docs/seguranca-homologacao.md) | Caminho para uso comercial: ordem das tarefas, LGPD e o que afirmar sobre certificação |
| [Telefonia (item 2)](docs/telefonia.md) | URA de voz: fornecedor, custos, script e resultado do piloto |
| [**Plano de trabalho**](docs/plano-de-trabalho.md) | **O que falta fazer, na ordem, e o ciclo homologação → produção de cada mudança** |
| [**Análise da topologia**](docs/analise-topologia.md) | **Desempenho medido, estrutura do banco, microserviços e achados por prioridade** |
| [**Fluxo de desenvolvimento**](docs/fluxo-de-desenvolvimento.md) | **Ambientes, caminho de uma mudança até a produção e roteiro de adoção** |
| [Ambiente de desenvolvimento no Mac](docs/ambiente-dev-mac.md) | Máquina Linux e banco de homologação para rodar o painel localmente |
| [Publicar no Vercel](docs/deploy-vercel.md) | Passo a passo do deploy e da liberação de usuários |
| [Retool (legado)](docs/retool.md) | Painel antigo, a ser desligado |

## Materiais por área

**O que falta fazer, com ID para escolher onde atuar:** [Painel de temas](docs/painel-de-temas.md)
(o texto) e **[Painel de controle](docs/painel-de-controle.html)** (a versão interativa, com a
referência exata de cada tema no banco, no painel ou no script e o controle de quem corrige).

Três áreas concentram as análises e as decisões. Cada documento responde a uma pergunta diferente.

### Segurança e LGPD

| Documento | Pergunta que responde |
|---|---|
| [Segurança](docs/seguranca.md) | Como o acesso é controlado hoje e quais riscos já são conhecidos |
| [Análise de segurança e LGPD](docs/analise-seguranca.md) | O que ainda não está protegido, quais dados pessoais existem, por quanto tempo ficam, e o que a Segurança veta |
| [Evidências de segurança](docs/evidencias-seguranca.md) | O que responder ao questionário de segurança de um cliente, com a consulta que comprova cada afirmação |
| [Rotação de segredos](docs/rotacao-de-segredos.md) | O passo a passo para trocar cada credencial, o que pode quebrar e o inventário que precisa ser mantido |
| [Segurança e homologação](docs/seguranca-homologacao.md) | O que falta para vender com segurança e o que é honesto afirmar sobre certificação |

### Código e infraestrutura

| Documento | Pergunta que responde |
|---|---|
| [Análise de infraestrutura](docs/analise-infraestrutura.md) | Onde cada coisa roda, quanto custa, o que quebra primeiro, como se recupera e o que fica invisível |
| [Análise do código](docs/analise-codigo.md) | Como o banco, o painel e as Edge Functions estão escritos: o que está morto, o que duplica e o que consertar primeiro |
| [Análise da topologia](docs/analise-topologia.md) | Desempenho medido e estrutura do banco |
| [Banco de dados](docs/banco-de-dados.md) · [Operação](docs/operacao.md) | Referência do modelo e diagnóstico do dia a dia |

### Comercial

| Documento | Pergunta que responde |
|---|---|
| [Plano comercial](docs/plano-comercial.md) | O que se vende, para quem, a que preço, o que ainda não existe e o que bloqueia a venda |
| [Marca](docs/marca.md) | Trilha: nome, narrativa, posicionamento e o que a marca não promete |
| [Análise do backlog](docs/analise-backlog.md) | O que existe, o que duplica, o que está bloqueado por decisão e a fila recomendada |
| [Backlog](docs/backlog.md) | Análise de viabilidade item a item |

**Ordem de leitura para quem chega agora:** plano comercial (o que se pretende) → análises de
infraestrutura e de código (o que existe de fato) → análise de segurança (o que falta proteger) →
[plano de trabalho](docs/plano-de-trabalho.md) (a ordem de execução).

## Stack

| Camada | Tecnologia | Custo |
|---|---|---|
| Painel | React 18 + TypeScript + Vite + Tailwind, na Vercel | R$ 0 |
| Login | Supabase Auth (e-mail e senha) | R$ 0 |
| Banco, regras, agendamento, segredos | Supabase: PostgreSQL, pg_cron, pg_net, Vault | R$ 0 |
| Edge Functions | Supabase (Deno): `webhook-evolution`, `voz-escala` e `documento-ocr` | R$ 0 |
| Ligação de voz | Twilio (URA) | ~R$ 0,24 por ligação |
| WhatsApp | Evolution API 2.4 em VPS própria | custo da VPS |

Painel em produção: **https://infoxtec-escalas.vercel.app**
Projeto Supabase: `infoxtec-escalas` (ref `zpckrxydqqmmcrphrkxz`, região sa-east-1).
Homologação: projeto Supabase `infoxtec-escalas-dev`, sem WhatsApp nem ligações reais.

## Estrutura

```
web/                          painel React (o que vai para a Vercel, Root Directory = web)
supabase/
  migrations/                 01 a 62 — espelho do banco (igual à produção em 10/10)
  functions/                  Edge Functions: webhook-evolution, voz-escala, documento-ocr
  setup/                      config por ambiente, cron e segredos (rodar uma vez)
  seed.sql                    dados fictícios para desenvolvimento
scripts/                      aplicar-homologacao.sh e aplicar-producao.sh (migrations com travas)
                              backlog-conferir.sh (quadro do backlog e travas, com limite de espera)
                              rotacionar-evolution.sh (rotação da chave da Evolution, com ensaio)
docs/                         a documentação da tabela acima
```

## Integração do Supabase com o GitHub

O nome do arquivo de migration **precisa ser idêntico à versão gravada no banco** — é assim que a
verificação do Supabase confere o repositório. Para listar as versões reais:

```sql
select version || '_' || name || '.sql' from supabase_migrations.schema_migrations order by version;
```

Se a verificação acusar *"Remote migration versions not found in local migrations directory"*, é
porque algum arquivo está com nome diferente da versão aplicada. Renomear resolve; não é erro de
permissão.

A verificação **reexecuta todo o histórico num banco vazio**, então uma migration antiga não pode
depender do estado atual. Em especial: nenhum `grant` deve citar assinatura de função — use o laço
sobre o prefixo `app_`, como fazem todas as migrations deste repositório.

## Montar em um projeto novo

```bash
supabase link --project-ref <ref>
supabase db push
supabase functions deploy webhook-evolution --no-verify-jwt
supabase functions deploy espelho-pdf --no-verify-jwt
```

Depois: rodar `supabase/setup/config.sql`, criar os segredos conforme
`supabase/setup/segredos.md`, apontar o webhook na Evolution e rodar `supabase/setup/cron.sql`.
O painel é publicado pela Vercel com Root Directory `web` e as duas variáveis de ambiente.

## Histórico

- [x] Banco, painel, envio pela Evolution com botões
- [x] Webhook: entrega, leitura, confirmação, recusa e detalhe do problema
- [x] Lembretes de 30 em 30 minutos e alerta aos supervisores
- [x] Exclusão definitiva de técnico e escala para vários técnicos
- [x] Painel próprio na Vercel com login, papéis e aba Usuários
- [x] Jornada CLT automática, painel de técnicos sem escala, alerta das 18h, colunas ajustáveis
- [x] Escala cancelada libera o horário
- [x] Item 2 do backlog: URA de voz pela Twilio, testada em produção (1 aprova, 2 nega)
- [x] Aba Roadmap: backlog, entregas e dívidas técnicas dentro do painel, com Kanban
- [x] Itens 11, 12 e 13: perfil de teste, indicadores clicáveis e submenu da Agenda
- [x] Item 10: documentos em armazenamento privado ou vinculados ao Drive, com leitura de PDF e imagem no navegador
- [x] Sessão expira em 30 min de inatividade e cada publicação recarrega o painel aberto
- [x] Habilidades e documentos separados, envio em lote com classificação automática, atribuição no cadastro do técnico
- [x] Escala sempre no futuro (mínimo 5 minutos) e escala de teste fora das estatísticas
- [x] Item 5 do backlog: habilidades, requisitos por tipo de atividade e gestão de documentos (NRs, CNH, ASO)
- [x] Item 3 do backlog (parcial): painel de acompanhamento por local
- [x] Ambiente de homologação: projeto Supabase dev com as migrations e dados fictícios
- [x] Migration 39: fuso do motor, acesso aos documentos, permissões e limpeza de logs (homologação)
- [x] Produção comparada com o repositório; migration 40 sincroniza a fase 6 do motor
- [x] Migration 41: habilidades voltam a salvar, motor isola falha por escala, fuso no webhook (homologação)
- [x] Backlog numerado em sequência (001) e painel local nos dois ambientes (painel 3.2)
- [x] Painel 3.3: alerta de motor parado (migration 44), logomarca Infoxtec, painel local em segundo plano (`scripts/painel.sh`) e subagentes especialistas em `.claude/agents/` (homologação)
- [x] Migrations 45 e 46, Edge Functions corrigidas, CI, backup diário e painel 3.4 com senha forte (homologação, 27/09)
- [x] Painel 3.4.1: aba esquecida em segundo plano não encerra mais a sessão da aba em uso (27/09)
- [x] Painel 3.4.2: senha de 8 com letras e números e biblioteca de planilhas sem vulnerabilidade (27/09)
- [x] Painel 3.5: motivo de recusa por número, editar escala e substituir técnico (homologação, 27/09)
- [x] Migrations 47 a 49 na produção: motivo de recusa, editar e substituir escala (28/09)
- [x] Sem motivo de saúde na recusa e sem vínculo por Google Drive: decisões 40 e 41, migration 49 e painel 3.5.1 (28/09)
- [x] Migration 50 e painel 3.5.2: o modo Drive sai da estrutura — colunas `origem` e `url`, view e três funções (decisão 42); produção e homologação em 01 a 50 (28/09)
- [x] Painel de controle interno: 47 temas pendentes com referência exata e as avaliações de segurança, infraestrutura e código atualizadas (28/09)
- [x] Evolution própria na Oracle Cloud, versão 2.4 com botões; produção virada e SEG-01/SEG-02 fechados (28/09)
- [x] Migration 51 e painel 3.6.0: Administração do Sistema > Checklist, estado de saúde da plataforma (homologação, 29/09)
- [x] Migration 69 e painel 3.17.0: **validade do atestado** — no afastamento o funcionário não marca ponto nem recebe escala; atestado de aptidão (alta médica) libera (decisão 60; produção, 11/10)
- [x] Migration 70: **documento pelo WhatsApp** — o *ajuste* aceita saúde, família e convocação com foto ou PDF, baixado pela Edge Function direto ao cofre (decisão 61; produção, 11/10)
- [x] Migration 71 e painel 3.18.0: **timbre com QR** no documento do cofre — registro sequencial por empresa, data e hora do recebimento, integridade (SHA-256) e conferência pelo QR (decisão 62; produção, 11/10)
- [x] Painel 3.19.0: **cofre contra print de tela** — termo de sigilo, documento oculto ao perder o foco ou nas teclas de captura, fechamento em 3 minutos (decisão 63; produção, 11/10)
- [x] Migration 72 e painel 3.20.0: **justificativa E3** — reincidência (só o fato), pedido parado há mais de 2 dias úteis com aviso aos supervisores e métrica de 30 dias (produção, 11/10)
- [x] Migration 74 e painel 3.21.0: **alta antecipada pelo gestor** — afastados no painel e alta registrada com a liberação médica no cofre (decisão 64; produção, 11/10)
- [x] Migration 77 e painel 3.22.0: **feriado e afastado** fora da cobrança de escala e **verificação em duas etapas** (autenticador no celular; obrigatoriedade pronta, desligada até todos cadastrarem — decisões 65 e 67; produção, 11/10)
- [x] Migration 78 e painel 3.23.0: **teto nos avisos aos supervisores** (sem rajada no WhatsApp depois de queda) e **duas etapas opcional por usuário**, com desativar pelo código (decisão 68; produção, 12/10)
- [x] Migration 85 e painel 3.25.0: **Indicadores** — painel gerencial da escala (WhatsApp, URA, ligações) e do ponto (ajustes, abonos, desvios e saldo da jornada de 44 h) (13/10)
- [x] Migration 86 e painel 3.26.0: **Dossiê de conformidade** por local — situação dos documentos de cada funcionário escalado na data do serviço, para entregar ao cliente tomador (13/10)
- [x] **Demonstração com dados fictícios** na homologação: `./scripts/demo-homologacao.sh criar` monta uma empresa com 10 técnicos, 5 locais e uma semana de escalas; `apagar` remove tudo (13/10)
- [x] Migration 87 e painel 3.27.0: **AFD do ponto, versão de conferência** — Arquivo Fonte de Dados no leiaute da Portaria 671 para a contadora validar, ainda sem assinatura e sem INPI (13/10)
- [x] Migration 88 e painel 3.28.0: **Espelho mensal com registro e QR público** (parte A) — o gestor emite o espelho do mês congelado; o QR confere a autenticidade sem mostrar dado pessoal. Parte B: envio pelo WhatsApp e assinatura do funcionário (13/10)
- [x] Migration 89 e painel 3.29.0: **Espelho mensal assinado** (parte B) — link pelo WhatsApp, assinatura desenhada no app do ponto, PDF com QR (13/10)
- [x] Migration 90 e painel 3.30.0: **Resumo de pagamento no espelho** — HE 50% e 100%, adicional noturno, débito e abonos por dia, e o quadro *a pagar / a descontar* em HH:MM (13/10)
- [x] Migration 91 e painel 3.31.0: **Folga compensatória e assinatura com HMAC** — o gestor lança a folga de um domingo ou feriado trabalhado, que deixa de sair a 100%; a assinatura do espelho passa a ser conferida com chave no Vault (13/10)
- [x] **Homologação com painel publicado próprio** em https://infoxtec-escalas-homologacao.vercel.app (decisão 92, 14/10)
- [x] **Homologação no Cloudflare** em https://trilha-homologacao.david-cerqueira.workers.dev (decisão 110, 24/10); produção segue na Vercel
- [x] **App do ponto avisa CPF não encontrado** (com freio por IP) e o formulário de ajuste diz o que falta (decisão 111, painel 3.47.0)
- [x] **Marca animada** no login, no cabeçalho do painel e no app do ponto (painel 3.48.0, 25/10)
- [x] **WhatsApp na homologação** com instância própria (`trilha-homologacao`), agendador próprio e envio só para os números de teste (decisão 94, 14/10)
- [x] Migration 116: **contas (multiempresa F1)** — conta 1 Infoxtec, membros, módulos, admins da plataforma e `conta_id` em toda tabela de cliente (decisão 113, 26/10)
- [x] Migration 115: **esquema privado `interno`** — só `app_*` e `ponto_*` na API (decisão 112, 26/10)
- [x] Migration 112: **aviso só ao supervisor da mesma empresa** (decisão 107)
- [x] Migration 111: **o mês fecha na assinatura ou 10 dias após a emissão** (decisão 106)
- [x] Migration 110 e painel 3.46.0: **comprovante de cada marcação em PDF** com os campos do art. 79 (últimas 48 h, no app) e pedido de almoço com o tipo trocado barrado na origem (decisão 105)
- [x] Migration 107, Edge Function `espelho-pdf` e painel 3.45.0: **espelho com o art. 84 completo e PDF assinado** guardado no sistema, enviado ao WhatsApp do funcionário e disponível no app e no cofre do RH (decisão 104)
- [x] Migration 106 e painel 3.44.0: **hora extra com aprovação do gestor** — Programação autoriza; fora dela, botões Aprovar e Reprovar no WhatsApp do supervisor e no painel; pendente trava o fechamento (decisão 100, parte 2)
- [x] Migration 105 e painel 3.43.0: **abono até a assinatura do espelho** do mês, no lugar de 62 dias; estorno e desconsiderar com 62 dias ou mês com espelho emitido; aviso de espelho desatualizado (decisão 100, 16/10)
- [x] Migration 104 e painel 3.42.0: **intervalo não registrado trava o fechamento** (opção por empresa), gestor nunca cria marcação, comprovante com o horário de retorno do intervalo, aviso no dia seguinte (decisão 100, parte 1)
- [x] Migration 103: **token do webhook trocado pelo próprio sistema** — sem troca manual nunca mais; o anterior vale 15 min na troca; falha volta sozinha e avisa; token na URL não é mais aceito (decisão 98, 15/10)
- [x] Migration 102 e painel 3.41.0: **Checagens mínimas do fechamento** — marcação duplicada e faltando bloqueiam; falta injustificada, intervalo, HE acima de 2 h, descanso curto e abono em dia trabalhado pedem confirmação; prévia do espelho; abono do atestado sai como "Abono - Atestado" (decisão 97, 14/10)
- [x] Migration 101 e painel 3.40.0: **Fechamento da folha num clique, com validação antes** — aba que aponta por funcionário o que falta (pedido pendente, marcação incompleta, falta sem justificativa), fecha só quem está pronto e registra quem confirmou as faltas; logotipo da empresa no espelho (decisão 96, 14/10)
- [x] Migration 100: **WhatsApp sem prévia de link** — o espelho para assinatura não chegava ao celular por causa da prévia do link (decisão 95, 14/10)
- [x] Painel 3.39.0: **Indicadores sem cara de alarme quando está tudo zerado** — o Alerta Crítico só fica vermelho com alguém acima do limite; o Ponto sem funcionários mostra um aviso no lugar dos cartões zerados (pedido do responsável, 14/10)
- [x] Migration 98 e painel 3.38.0: **Indicadores pela escala** — hora extra, saldo e semanas pela jornada do dia na escala de cada funcionário, como o espelho (decisão 93, backlog 104, 14/10)
- [x] Migration 97 e painel 3.37.0: **espelho de ponto pela escala** — débito e hora extra pela jornada do dia; DSR a 100%, outra folga a 50%, feriado compensado na 12x36 (decisão 91, backlog 104 etapa 2, 14/10)
- [x] Migration 96 e painel 3.36.0: **limite de 2 h extras pela escala e Alerta Crítico** — Programação acima do limite só com o aceite da empresa (motivo do art. 61 e justificativa); ponto avisa e manda o Alerta Crítico ao supervisor; Indicadores com quem passou hoje e no mês (decisão 90, backlog 105, 14/10)
- [x] Migration 94 e painel 3.35.0: **Escala / Carga Horária e Times** (etapa 1) — escala da empregadora, atribuída à empresa, a um time ou ao funcionário, com vigência anual; validação pela CLT, com bloqueio do ilegal e aceite de risco assinado; o campo Equipe vira Time; rodapé do WhatsApp "Trilha" (decisão 88, backlog 104, 13/10)
- [x] Migration 95: **o gestor não inclui marcação** — sai "Incluir marcação esquecida" dos ajustes; a esquecida entra pelo pedido do funcionário ou o gestor abona com justificativa (decisão 89, 13/10)
- [x] Migration 93 e painel 3.34.0: **Programação e Gestão de Ponto** — a ordem de serviço passa a se chamar Programação no painel, no WhatsApp e na URA; o ponto vira menu próprio com abas (decisão 87, backlog 102 e 103, 13/10)
- [x] Migration 92 e painel 3.33.0: **Cofre das folhas assinadas (RH)** — só o RH abre a folha assinada; cópia em PDF e prova para perícia; cada abertura registrada (decisão 86, 13/10)
- [x] Painel 3.32.0: **Ponto por mês** — marcações, espelho de jornada e ajustes filtrados pelo mês, com o dia da semana nas datas (decisão 85, 13/10)
- [x] Migration 84: **recusa de escala não vira ponto** — o motivo ("1") e a explicação do técnico não são mais capturados pelo ponto (13/10)
- [x] Migration 83: **intervalo de 15 minutos** — jornada de mais de 4 h sem intervalo gera aviso (CLT art. 71, §1º) (13/10)
- [x] Migration 82 e painel 3.24.0: **registro das duas etapas** — quem ativou e desativou, visível na tela Usuários (13/10)
- [x] Migration 81: **endurecimento** — ping do monitor só no healthchecks.io, corpo do webhook lido com teto, CORS da leitura de documento só do painel (13/10)
- [x] Migration 80: Checklist aponta **supervisor ou técnico sem empresa**; alerta de documentos aceita **domingo** (produção, 13/10)
- [x] Migration 79: **avisos aos supervisores só da empresa do técnico** — recusa, URA, motor, escala de amanhã e documentos (decisão 69; produção, 12/10)
- [x] Migration 68 e painel 3.16.0: **atestado e faltas com documento** pelo app — cofre criptografado, permissão "vê atestados", visualização sem baixar com marca d'água e registro de acesso, alerta de limite legal, abono por dia (084 entrega 3, E2; decisão 56; produção, 11/10)
- [x] Migration 66 e painel 3.15.1: **justificativa de ponto pelo funcionário** — app (aba Ajuste) e WhatsApp (palavra *ajuste*), aprovação do gestor, **abono** sem marcação e **falta** no espelho (084 entrega 3, E1; decisões 55 a 59; produção, 11/10)
- [x] Migration 65 e painel 3.14.0: **ajustes de ponto com justificativa** (incluir marcação esquecida, desconsiderar marcação errada; original guardada, funcionário avisado sem o motivo) e aba **Ajustes** no Registro de Ponto; leitura sem motivo nem autor, aviso ao gestor só com o primeiro nome (084 entrega 2, decisão 52; produção, 10/10)
- [x] Migration 62: nenhuma função interna executável pelo `service_role`, função nova nasce fechada e **suíte de regressão e carga** no CI (decisão 51, produção, 08/10)
- [x] Backup diário com **âncora da cadeia do ponto**, conferida no dia seguinte e na restauração (decisão 51, parte 2, 09/10)
- [x] Migration 61 e painel 3.13.0: jornada no ponto — avisos da CLT (intervalo abaixo de 1 h, antes e depois da marcação; hora extra acima de 2 h; interjornada; atraso) e **Espelho de jornada** no Registro de Ponto (produção, 09/10)
- [x] Migration 60: ponto no WhatsApp recusa localização encaminhada ou reenviada (bug do teste do responsável, produção, 08/10)
- [x] Migration 59: ponto no WhatsApp com **botões** (3 mais prováveis) e menu numerado; opção inválida volta ao menu, *0* cancela (produção, 08/10)
- [x] Migration 58 e painel 3.12.0: Registro de Ponto com **bairro e cidade** de cada marcação (OpenStreetMap, gratuito; decisão 50) e coluna **GPS** com a localização exata (produção, 08/10)
- [x] Migration 57 e painel 3.11.2: **escala nunca é criada nem enviada sem local** — trava no banco e no painel (produção, 08/10)
- [x] Painel 3.11.1: o acompanhamento do ponto passa para a Agenda, submenu **Registro de Ponto** (produção, 07/10)
- [x] Migration 56 e painel 3.11.0: ponto pelo WhatsApp (palavras, menu, localização atual, comprovante), lembrete da saída para o almoço e tela **Ponto** do gestor — hoje online e histórico (produção, 07/10)
- [x] Migration 55 e painel 3.10.0: app do ponto do funcionário em `/ponto` — CPF + código no WhatsApp (ou do gestor), sessão única, aviso de privacidade, comprovante (produção, 07/10)
- [x] Migrations 53 e 54 e painel 3.9.0: Módulo Registro de Ponto, F1 — Empresas (CNPJ), CPF/matrícula do funcionário, área do local; marcações só de inclusão com NSR e hash encadeado (produção, 07/10)
- [x] Painel 3.8.0: tela principal com botões grandes; "Administração do Sistema" passa a ser **Checklist Sistema**; botão de voltar em cada tela (produção, 04/10)
- [x] Painel 3.7.0: marca Trilha no painel — logo (∴ em verde, azul e amarelo, nome em Montserrat e check verde), assinatura *Cada passo conta.* — e grito *Trilha em campo, operação em dia.* (produção, decisão 46, 04/10)
- [x] Marca v5 documentada e plano de branding iniciado: kit da logo, chamada para ação, proposta, site e INPI em `docs/marca.md` §11 (04/10)
- [ ] Próximas etapas: ver [docs/plano-de-trabalho.md](docs/plano-de-trabalho.md)
- [x] Fluxo por pull request com CI (ver [docs/fluxo-de-desenvolvimento.md](docs/fluxo-de-desenvolvimento.md))
- [x] Desligar o painel Retool e remover as funções da bancada de teste
- [x] Painel da homologação também no Cloudflare (etapa 17, fase 1, 22/10); produção segue na Vercel
- [ ] Backlog de 60 dias (ver [docs/backlog.md](docs/backlog.md))
- [x] Multiempresa F1 a F3 (contas de cliente, usuário por conta, seletor de conta, tela Contas), convite por e-mail e espelho do ponto 65 vezes mais rápido: produção em 27/10 (migrations 117 a 128)
- [x] Multiempresa F6 (CPF e CNPJ por conta) e URA com falas curtas: produção em 29/10 (migrations 129 e 130)
- [x] Multiempresa F4: feriado por estado e município (migrations 131 e 132, painel 3.52.0 com a aba Feriados; produção em 30/10)
- [x] Pacote de cadastro: CNPJ com letras, consulta de CNPJ e CEP com preenchimento automático e aviso de CPF (migration 133, painel 3.53.0; produção em 30/10)
- [x] Exclusão definitiva de usuário pela tela Usuários (migration 134, painel 3.54.0; produção em 30/10)
- [x] Alerta por e-mail quando o WhatsApp cai e volta (migration 135, painel 3.55.0; produção em 30/10)
- [x] Multiempresa F5a: canal de WhatsApp por conta (migration 137, painel 3.57.0; produção em 30/10)
- [x] Multiempresa F5b: entrada pela instância e telefone único por conta (migration 138; produção em 30/10)
- [x] Multiempresa F5c: fila justa, avisos com a conta e vigia por canal (migration 139; produção em 30/10)
- [x] Recuperação da verificação em duas etapas por e-mail ou WhatsApp (migration 140, painel 3.59.1; homologação em 30/10; produção em 30/10, congelamento furado a pedido do responsável)
- [x] Multiempresa F8a: criar conta repetível e lista do que falta para cada conta operar (migration 141, painel 3.60.0; produção em 31/10)
- [x] Convite por e-mail mandado pelo nosso SMTP, sem o limite de 10 s do Auth (Edge Function `convidar-usuario`, decisão 130; produção em 31/10)
- [x] Multiempresa F8b: encerrar e reabrir a conta do cliente (migration 142, painel 3.61.0; produção em 31/10)
- [x] Multiempresa F8c-1: exportação completa da conta em CSV (migration 143, Edge Function `exportar-conta`, painel 3.62.0; produção em 01/11)
- [x] Multiempresa F8c-2: espelhos, documentos e AFD na exportação, com o pacote de saúde à parte (migration 144, painel 3.63.0; produção em 03/11)
- [x] Matriz de acesso única: exportação por lista branca, espelho assinado só com acesso às folhas, ASO como saúde, Checklist só da plataforma (migration 145, painel 3.64.0; produção em 03/11)
- [x] Encerramento de conta desligado até a exclusão automática existir (migration 146, painel 3.65.0; produção em 03/11)
- [x] Saúde protegida: download de saúde com termo de sigilo, código novo e marca d'água (migration 147, painel 3.66.0; homologação testada e termo aprovado em 03/11)
- [x] Exportar dados e saúde em Empresas; Checklist Sistema só da plataforma (painel 3.67.0; produção em 03/11)
- [x] Produção do painel no Cloudflare (antecipada para 04/11, sprint 04–17/11, decisão 133); Vercel só redireciona
- [x] Trilha instalável no celular (PWA) e responsivo (painel 3.68.0; produção em 05/11, testado no celular)
- [x] CSP em observação e OCR servido pelo próprio site (painel 3.69.0; produção em 10/11)
- [x] Verificação em duas etapas obrigatória para administrador (migration 149, painel 3.70.0; produção em 10/11)
- [x] Sábado de 4h e régua de avisos: +1h lembrete, +2h uma ligação, +3h último e aviso ao gestor, nada depois das 18h (migration 150, painel 3.71.0; produção em 10/11)
- [x] Recuperação das duas etapas entre empresas: admin com os dois códigos, quem está em mais de uma empresa só pelo e-mail (migration 151, painel 3.72.0; produção em 12/11; procedimento em `docs/procedimentos/recuperar-duas-etapas.md`)
- [x] Webhook do WhatsApp com reenvio seguro e travas do incidente de 12/11: falha de banco pede reenvio sem duplicar, instância no número errado recusada, homologação só com números de teste, ordem da conversa do ponto, silêncio para quem não autorizou o WhatsApp (migrations 152 a 154; produção em 13/11)
- [x] Reinício do módulo de ponto antes do uso oficial em 01/12/2026: registros de teste apagados de todas as contas, técnicos e escalas intactos, NSR recomeçando em 1 (migrations 155 e 156; produção em 13/11; ata em `docs/atas/2026-11-reinicio-do-ponto.md`)
- [ ] AFD oficial e AEJ pelo leiaute de 2021: registros de empresa e de empregado no mesmo NSR das marcações, AFD completo, AEJ por até 31 dias, CPF do responsável, assinatura fora do painel; em conferência até a contadora validar contra o gov.br (migration 157, painel 3.74.0, decisão 139; produção em 08/12)
- [x] Relógio no app do ponto com a hora oficial do servidor, em horas, minutos e segundos (migration 158, painel 3.75.0, decisão 140; produção em 08/12)
- [x] Aviso ao programar fora do envio automático (06h às 21h), com orientação para o envio forçado (migration 159, painel 3.76.0, decisão 141; produção em 08/12)
- [x] Marcação sem localização vale: o app e o WhatsApp registram e o gestor recebe aviso na hora por WhatsApp e e-mail (migration 160, painel 3.77.0, decisão 142); aviso de privacidade v6 com a fase de implantação e o aviso ao gestor (painel 3.78.0) — produção em 31/12
- [x] Limpeza dos e-mails de alerta pela rotina: o texto sensível sai em até 1 h mesmo sem e-mail novo (migration 161) — produção em 31/12
- [ ] Contagem de marcações sem localização por funcionário nos últimos 30 dias, na aba Hoje do Registro de Ponto (migration 162, painel 3.79.0)
