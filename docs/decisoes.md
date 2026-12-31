# Decisões de arquitetura

Registro do que foi decidido, quando e por quê — inclusive o que foi descartado.

## 1. Regra de negócio no banco, não no painel

**Decisão:** toda regra em SQL (views e funções); o painel só chama funções.
**Por quê:** permite trocar de painel sem reescrever regra — o que de fato aconteceu na migração
do Retool para o Vercel. Mudanças de regra entram sem deploy.
**Custo:** quem mantém precisa saber SQL; depurar PL/pgSQL é mais chato que depurar TypeScript.

## 2. Supabase no lugar do n8n

**Decisão:** `pg_cron` + `pg_net` + Edge Function, sem orquestrador externo.
**Por quê:** o n8n era o único item pago (~R$ 130/mês) de uma stack que precisava custar zero.
**Descartado:** n8n Cloud (pago) e n8n auto-hospedado (servidor a manter).

## 3. Evolution API no lugar da API oficial da Meta

**Decisão:** Evolution API em VPS própria.
**Por quê:** decisão do cliente, com VPS já disponível.
**Ressalva registrada:** a Meta custaria cerca de R$ 8 a R$ 11 por mês para o volume atual,
sem risco de banimento e com botões garantidos. A Evolution usa biblioteca não oficial, o que
viola os termos do WhatsApp e expõe o número a bloqueio.
**Mitigações:** chip dedicado, no máximo 3 tentativas, envios espaçados, janela de silêncio.

## 4. Botões com resposta numérica junto

**Decisão:** enviar botões e, no mesmo texto, "responda 1 ou 2".
**Por quê:** na Evolution 2.3 os botões chegavam como "visualização única" e não abriam no
celular. Na 2.4 passaram a funcionar. Como isso pode quebrar de novo numa atualização do
WhatsApp, o caminho numérico sempre acompanha. `usar_botoes` desliga os botões sem deploy.

## 5. Envio em duas fases

**Decisão:** marcar `enviada` só depois de conferir a resposta da Evolution.
**Por quê:** o dispatcher anterior marcava como enviada antes da confirmação e o painel mostrava
"notificada" para mensagens que tinham falhado com erro 400.

## 6. Painel próprio no Vercel em vez do Retool

**Decisão:** React + Vite publicado no Vercel.
**Por quê:** o Retool travou em três limites — créditos de IA para qualquer alteração, código
somente leitura e teto de 5 usuários no plano gratuito.
**Ressalva registrada:** o plano Hobby do Vercel é restrito a uso não comercial pela definição
da própria Vercel, que considera comercial qualquer projeto produzido por funcionário pago.
O Cloudflare Pages não tem essa cláusula.

## 7. Jornada calculada, sem campo de duração

**Decisão:** o término vem da CLT, a partir da hora de início.
**Por quê:** evita que cada escala tenha uma duração digitada à mão, e garante coerência entre
o que o técnico recebe e a jornada legal.
**A validar:** a regra deve ser confirmada pelo RH. Não é parecer jurídico.

## 8. Exclusão definitiva apaga o histórico

**Decisão:** excluir técnico remove escalas, mensagens e auditoria dele.
**Por quê:** "removido" significa removido, e atende pedido de exclusão de dados pessoais.
**Travas:** não exclui quem tem escala aberta, nem o último supervisor ativo; exige digitar o
nome para confirmar; registra em `log_exclusoes`.

## 9. Cancelada libera o horário

**Decisão:** índice único parcial ignorando `cancelada`.
**Por quê:** escala cancelada não ocupa mais o horário do técnico.
**Em aberto:** escalas `recusadas` ainda bloqueiam o horário.

## 10. Validade só onde faz sentido

**Decisão:** o controle de vencimento vale para NRs, CNH e ASO; habilidades técnicas não expiram.
**Histórico:** a validade foi removida por completo na migration 21 e retomada com essa regra na 22.
**Como funciona:** `habilidades.exige_validade` liga a cobrança da data no cadastro e a classificação
em válido, vence em breve (30 dias), vencido e sem data. Toda segunda às 8h os supervisores recebem
a lista pelo WhatsApp.

## 11. Excluir habilidade exige confirmação em duas etapas

**Decisão:** excluir do catálogo é recusado quando a habilidade está em uso; o usuário precisa
marcar "excluir mesmo estando em uso" para prosseguir, e aí as atribuições e requisitos vão junto.
**Por quê:** apagar uma NR usada por 20 técnicos por engano é caro de reconstruir. Desativar
continua sendo o caminho recomendado.

## 12. Permissões concedidas por laço, não por lista

**Decisão:** ao fim de cada migration, revogar tudo e conceder `execute` percorrendo todas as
funções com prefixo `app_`.
**Por quê, na primeira vez:** a migration 26 usou lista manual e esqueceu 34 funções, derrubando o
acesso ao painel com "Sem permissão para esta ação".
**Por quê, na segunda:** a verificação do Supabase no GitHub reexecuta todo o histórico num banco
vazio. Listas fixas citam a assinatura que existia no dia — e `app_criar_escalas` mudou duas vezes
(ganhou `p_tipo` e depois `p_teste`). No banco real nunca quebrou, porque cada migration rodou
sobre o estado daquele momento; no replay, quebrava. Todas as listas antigas foram convertidas
para o laço.
**Regra:** nenhuma migration deve citar assinatura de função num `grant`.

## 13. Escala sempre no futuro

**Decisão:** a escala precisa começar no mínimo 5 minutos à frente, validado no banco e na tela.
**Por quê:** escala no passado não é enviada pelo motor (a view só considera escalas futuras) e
ficava presa no painel sem explicação.

## 14. Escala de teste

**Decisão:** escala marcada como teste funciona por completo, fica fora de todos os indicadores e
pode ser removida a qualquer momento, mesmo depois de entregue e respondida.
**Por quê:** homologar o fluxo de ponta a ponta sem sujar estatística. Escala de técnico com
perfil de teste já nasce marcada.

## 15. OCR sugere, pessoa confirma

**Decisão:** a leitura automática preenche o campo de validade, mas o salvamento exige
confirmação humana.
**Por quê:** uma data errada lida de um ASO vencido cria falsa conformidade — pior que campo
vazio. Também por isso PDF não é lido automaticamente em vez de arriscar leitura ruim.

## 16. OCR roda no navegador, não na nuvem

**Decisão:** o padrão é tesseract.js no navegador; o Google Vision fica como botão opcional.
**Por quê:** documento pessoal (ASO, CNH) não sai da máquina de quem cadastra, o custo é zero de
verdade e não exige conta de faturamento — o Google pede cartão mesmo na cota gratuita.
**Custo:** primeira leitura baixa ~12 MB de motor e idioma, e cada leitura leva de 2 a 8 segundos
contra menos de 1 na nuvem. Para ler datas, a precisão se mostrou suficiente.

## 17. Documento no Drive é vínculo, não cópia

**Decisão:** o modo Drive guarda só o link; o arquivo permanece no Google Drive da empresa.
**Consequência registrada:** o controle de acesso passa a ser do Drive e a retenção de 5 anos vira
manual. Para documento pessoal, o modo bucket continua sendo o recomendado.

## 18. Leitura de PDF em duas etapas

**Decisão:** tentar primeiro o texto embutido no PDF e só recorrer ao OCR quando não houver.
**Por quê:** PDF gerado por sistema (a maioria dos ASO e certificados de NR) tem o texto dentro do
arquivo — ler dali é instantâneo e sem erro, enquanto o OCR levaria segundos e poderia errar.

## 19. Sessão expira em 30 minutos e deploy recarrega o painel

**Decisão:** inatividade de 30 min encerra a sessão; publicação nova recarrega o navegador aberto.
**Por quê:** painel em operação fica aberto em computador compartilhado, e tela antiga conversando
com banco novo produz erro difícil de diagnosticar. O `version.json` é gerado no build e comparado
a cada 3 minutos e a cada foco na janela.

## 20. Indicadores contam só escala ativa de campo

**Decisão:** ficam fora das contagens as canceladas, as de teste, os técnicos de homologação e os
supervisores.
**Por quê:** supervisor é administração do sistema, não produção de campo; cancelada não ocupa o
técnico; e escala de teste existe justamente para não sujar estatística.

## 21. Habilidade e documento são entidades diferentes

**Decisão:** `habilidades` guarda o que o técnico sabe fazer e nunca vence; `tipos_documento`
guarda NR, CNH e ASO, que vencem e podem bloquear a atividade.
**Por quê:** misturar os dois num catálogo só com a marca "exige validade" confundia a tela e
obrigava a inventar situações ("habilidade vencida") que não existem no mundo real.
**Efeito colateral bom:** a aptidão passou a distinguir os motivos — "sem a habilidade", "nível
abaixo", "documento vencido", "documento não cadastrado".
**Migração:** os dados existentes foram convertidos na migration 36, sem perda.

## 22. Atribuição de habilidade mora no cadastro do técnico

**Decisão:** o submenu "Por técnico" saiu; marcar habilidades passou a ser parte de editar o
técnico.
**Por quê:** era uma tela a mais para fazer o que já se está fazendo ao cadastrar alguém.

## 23. Classificação de documento por nome, depois por conteúdo

**Decisão:** no envio em lote, o tipo é deduzido primeiro do nome do arquivo e só depois do texto
lido; a palavra-chave mais específica ganha (`nr-35` antes de `nr-3`).
**Por quê:** o nome é instantâneo e costuma bastar; ler o conteúdo de 30 arquivos leva minutos.
**Limite aceito:** nada é enviado sem conferência humana na tabela de revisão.

## 24. Dado novo só depois da tela que o suporta

**Decisão:** nunca inserir no banco um valor que o painel publicado não saiba exibir.
**Por quê:** a migration 38 criou os grupos `seguranca` e `saas` e inseriu 32 itens antes de a
versão 3.1 do painel estar no ar. A aba Roadmap procurava a etiqueta do grupo, não encontrava e
quebrava a tela inteira. Os itens foram movidos para `backlog` com prefixo no título até o deploy.
**Prevenção aplicada:** o painel passou a tratar grupo desconhecido como "Outros" em vez de falhar.

## 25. Hora da escala é local e se compara com hora local

**Decisão:** `data_servico + hora_inicio` é comparada com `now() at time zone fn_config('fuso')`,
calculado uma vez por consulta.
**Por quê:** a comparação com `now()` tratava a hora local como UTC. Escala marcada para as 3
horas seguintes nunca era enviada, e lembretes e alertas paravam 3 horas antes (migration 39).
**Descartado:** função auxiliar chamada por linha: correta, mas dobrava o tempo do motor (146 ms
contra 71 ms com um ano de dados), porque função com `search_path` fixo não é expandida na view.
**Longo prazo:** guardar o início como `timestamptz`.

## 26. Sem microserviços; o provedor de WhatsApp vira adaptador

**Decisão:** o núcleo continua no banco. O único componente a separar é o envio de mensagens:
uma fila de saída no banco e uma Edge Function que fala com o provedor.
**Por quê:** microserviços trariam rede, autenticação entre serviços e deploys coordenados sem
ganho no volume atual (consultas de 8 a 76 ms com um ano de dados). Já o formato da Evolution
embutido no SQL tornaria cara a migração para a API da Meta.
**Quando:** junto com a migração para a Meta. Análise completa em
[analise-topologia.md](analise-topologia.md).

## 27. Produção só muda por migration, e é conferida contra o repositório

**Decisão:** nenhuma alteração direta no banco de produção. Divergências são detectadas por uma
consulta que compara a estrutura da produção com a do repositório, só lendo definições.
**Por quê:** a fase 6 do motor foi aplicada direto na produção e ficou fora do repositório. Quem
recriasse o motor a partir do repositório desligaria as ligações sem perceber. A comparação de
26/09 mostrou que essa era a única divergência real (migration 40).
**Complemento:** o `plpgsql_check` encontrou duas funções que usavam uma coluna removida. Rodá-lo
depois de cada migration pega esse tipo de erro antes da produção.

## 28. Backlog direto na produção; o resto passa pela homologação

**Decisão:** registros do backlog vão direto para a produção, numerados em sequência única (001,
002...) pelo próprio banco. Qualquer outra mudança é aplicada primeiro na homologação, testada, e
só vai para a produção com o comando do responsável, pelo `scripts/aplicar-producao.sh`.
**Por quê:** o backlog é registro de trabalho, não parte do sistema: não há o que testar antes. Já
banco, painel e Edge Functions afetam a operação. O script mantém o histórico de migrations da
produção igual ao do repositório; aplicar por outro caminho gravaria outra versão e quebraria o
próximo `db push`.
**Numeração:** quem já tinha número manteve; os itens sem número foram numerados na ordem do id,
por escolha do responsável. O número deixou de ser digitado. Quem cria não escolhe, e o número não muda depois
(migration 43), para que "item 017" signifique sempre a mesma coisa.

## 29. Nenhuma assinatura paga

**Decisão:** o sistema roda só em planos gratuitos. O que o plano gratuito não oferece é resolvido
com alternativa gratuita ou sai do plano.
**Substituições:**
- Proteção contra senha vazada (paga no Supabase): senha mínima de 12 caracteres e consulta à base
  pública Have I Been Pwned feita pelo painel, sem enviar a senha.
- Backup com restauração (pago no Supabase): cópia diária criptografada pelo GitHub Actions, com
  teste mensal de restauração num banco temporário.
- Vercel Pro (o gratuito proíbe uso comercial): Cloudflare Pages gratuito.
**Fora do escopo desta regra:** serviços cobrados por uso, sem assinatura, que o sistema já usa ou
planeja usar (ligação pela Twilio, mensagens pela API oficial da Meta). Cada um é decidido à parte.


## 30. Escala encerrada vira concluída sozinha

**Decisão (responsável, 27/09):** escala `confirmada` ou `em_execucao` passa a `concluida` 5 minutos
depois do término previsto (início + jornada + intervalo). Parâmetro `conclusao_automatica_min`.
**Por quê:** escala confirmada ficava "confirmada" para sempre e contaminava os indicadores.
**Como:** fase 7 do motor (`fn_concluir_escalas`), registrada na linha do tempo com o ator
`conclusao_automatica` (migration 45). Escala que ninguém confirmou não é tocada.

## 31. Recusa libera o horário

**Decisão (responsável, 27/09):** escala `recusada` não ocupa mais o horário do técnico. Fecha o
ponto em aberto da decisão 9.
**Como:** o índice único parcial ignora `cancelada` e `recusada`; o técnico que só tem escala
recusada no dia volta para "Técnicos sem escala" e para o alerta das 18h (migrations 45 e 46).
Reabrir uma recusada cujo horário já foi ocupado é recusado com mensagem.

## 32. Documentos disciplinares, CNH e CPF

**Decisão (responsável, 27/09), para as etapas 20 e 21:**
- Suspensão e advertência: só administradores veem; guardadas por 3 anos.
- CNH continua como categoria de documento.
- O cadastro do técnico passa a ter CPF, usado para identificar o técnico nos documentos.
**Consequência:** CPF e registros disciplinares são dados pessoais sensíveis para a LGPD; entram
com acesso restrito por papel e prazo de retenção, e o aviso de privacidade aos técnicos passa a
ser pré-requisito das etapas 20 e 21.

## 33. WhatsApp continua pela Evolution

**Decisão (responsável, 27/09):** o custo por uso da API oficial da Meta não foi aceito; a Evolution
continua. A etapa 22 sai do plano.
**Risco aceito:** a Evolution usa o WhatsApp de forma não oficial; o número pode ser bloqueado.
**Mitigação:** monitor externo (decisão 34), avisos técnicos, e o plano manual de contingência em
`docs/operacao.md`.

## 34. Avisos técnicos por dois caminhos

**Decisão (27/09):** falhas técnicas avisam o responsável por dois caminhos independentes:
1. **WhatsApp, pela Evolution:** motor parado, motor normalizado e banco perto do limite vão aos
   supervisores e aos telefones de `alerta_tecnico_telefones` (David Cerqueira).
2. **Monitor externo gratuito (healthchecks.io), por e-mail e Telegram:** o motor manda um sinal a
   cada minuto; sem sinal (motor parado, Supabase fora ou pausado) ou com sinal de falha (Evolution
   recusando envios), o monitor avisa.
**Por quê os dois:** quando a própria Evolution ou o Supabase caem, o WhatsApp não tem como avisar.
O aviso por WhatsApp no healthchecks.io é pago (decisão 29), por isso e-mail e Telegram.

## 35. Sessão do painel: inatividade medida no navegador, saída só local

**Problema (27/09):** o painel "deslogava sozinho" 3 a 60 segundos depois do login. Os `auth_logs`
mostraram que a saída era pedida pelo próprio navegador. Uma aba do painel esquecida em segundo
plano media a própria inatividade, achava que tinham passado 30 minutos e chamava `signOut()`,
cujo escopo padrão (`global`) encerra a sessão em todas as abas e aparelhos. Reproduzido num
navegador com duas abas.
**Decisão:**
- A inatividade é medida no navegador inteiro: toda aba grava a última atividade em
  `localStorage`, e nenhuma aba encerra a sessão enquanto houver uso em outra.
- O login conta como atividade.
- Toda saída do painel (por inatividade ou pelo botão Sair) usa `scope: 'local'`: encerra só
  aquele navegador. Para derrubar a sessão em todos os aparelhos, um administrador redefine a
  senha do usuário.

## 36. Senha: 8 caracteres, com letras e números

**Decisão (responsável, 27/09):** a senha do painel tem no mínimo 8 caracteres, com letras e
números, configurado nos dois projetos do Supabase. Substitui o mínimo de 12 da decisão 29. A
consulta à base de senhas vazadas (Have I Been Pwned) continua no painel.

## 38. Motivo da recusa por número e edição de escala

**Decisão (27/09, backlog 064 e 065):** depois do "2", o técnico escolhe o motivo por número (1 a 5).
O sistema só pergunta quando ele não tem outra escala aguardando resposta, para o número não ser
lido como 1/2 de outra escala. Editar escala já enviada pede nova confirmação só quando muda data,
hora ou local (responsável, 27/09); mudar a tarefa apenas avisa o técnico.
**LGPD (migration 48):** o motivo "saúde" é dado sensível. É gravado como `saude` para uso
restrito, mas aparece como "Motivo pessoal" no WhatsApp dos supervisores e no painel. Finalidade:
entender recusas e planejar escalas; nunca critério de punição. Retenção: a mesma das escalas.
Edições da mesma escala têm intervalo mínimo de 2 minutos, e escala de teste não avisa o técnico.

## 37. Biblioteca de planilhas guardada no repositório

**Decisão (27/09):** a versão corrigida do `xlsx` (0.20.3) só é distribuída pelo site da SheetJS,
fora do npm. O arquivo oficial foi baixado pelo GitHub Actions e guardado em
`web/vendor/xlsx-0.20.3.tgz`, forma recomendada pela própria SheetJS. O build não depende mais do
site deles. Para atualizar, trocar o arquivo e rodar `npm install file:vendor/<arquivo>`.

## 39. Documento não entra no fluxo da escala; o atestado é do módulo de ponto

**Decisão (responsável, 27/09):** a negação da escala **não pede nem aceita documento**. O técnico
informa o motivo por número (1 a 5) e, se quiser, o detalhe por texto — nada mais. O upload de
**atestado médico, com janela de 48 horas**, é requisito do **módulo de ponto**, que ainda não
começou, e **não** da gestão de escala.

**Por quê:** no momento da recusa o trabalhador não tem documento em mãos. Pedir anexo ali criaria
atrito e um caminho a mais para dado de saúde circular sem necessidade. O atestado pertence ao
registro de jornada, onde a ausência é justificada — não ao planejamento da escala.

**Consequência 1 — não há nada a remover.** Esse fluxo nunca existiu. O que existe hoje é o upload de
NR, CNH e ASO **pelo painel**, feito por admin/gestor (`web/src/lib/api.ts:113`), e a recusa gravando
apenas `ocorrencias.motivo` e `detalhe` (migration 47). A decisão vale como **proibição de construir**:
nem agora, nem quando o módulo de ponto chegar, o anexo entra no caminho da escala.

**Consequência 2 — o que continua aberto não é o fluxo, é o acesso.** O motivo `saude` e os documentos
(NR, CNH, ASO) seguem visíveis ao papel `leitura` — é o achado **SEG-03**, independente desta decisão.
Eliminar o fluxo de anexo **reduz o desenho**, não fecha o vazamento.

**Consequência 3 — o módulo de ponto nasce com um requisito de acesso.** Quando o atestado passar a
ser enviado pelo trabalhador, ele **não pode** cair na visibilidade dos documentos atuais, que é
`admin` + `gestor`: isso daria a qualquer gestor de operação acesso a atestado alheio. O módulo
precisa de uma classe de visibilidade própria (proposta: papel `rh`), que é o mesmo caminho do RBAC
com escopo da etapa de acesso por área. Fica registrado agora para não virar retrabalho depois.

## 40. Não existe motivo de saúde na recusa da escala

**Decisão (responsável, 27/09):** o aceite de escala **não tem motivo de saúde em lugar nenhum**. O
técnico que responde "2" escolhe entre **1 Transporte, 2 Conflito de agenda, 3 Falta de material e
4 Outro**. O valor `saude` sai do enum `ocorrencia_motivo` (migration 49) e o rótulo "Motivo pessoal"
deixa de existir, porque não há mais o que rotular.

**Por quê:** era o único dado de saúde do fluxo de escala, existia apenas para explicar uma recusa e
obrigava a LGPD a acompanhar dado sensível (art. 11) num lugar onde ele não é necessário. Eliminar o
motivo é mais barato e mais seguro do que classificar quem pode vê-lo.

**Consequência 1 — o vazamento do motivo fecha por desenho.** O papel `leitura` deixa de ter qualquer
contato com dado de saúde pela recusa. O achado S1 da análise de segurança deixa de existir.

**Consequência 2 — o atestado fica só no módulo de ponto**, com janela de 48 h e visibilidade própria
(decisão 39). Nada de saúde no caminho da escala.

**Ocorrências antigas:** as que tinham `saude` viram `outro`, com a contagem registrada no log da
migration. Não há exclusão de dado.

## 41. Vínculo de documento por link do Google Drive: descontinuado

**Decisão (responsável, 27/09):** o painel **não oferece mais** a opção de vincular documento por link
do Google Drive. Todo documento passa a ser enviado como arquivo para o bucket privado (PDF, JPG ou
PNG, até 8 MB), aberto por link assinado de 2 minutos.

**Por quê:** no modo Drive o acesso e a retenção saem do controle do sistema — quem manda é a permissão
do Drive, que muitas vezes é "qualquer pessoa com o link". Isso furava as duas promessas do módulo:
acesso restrito por papel e guarda definida.

**Consequência:** `app_registrar_documento` recusa `origem = 'drive'` com mensagem clara (migration 49)
e o botão saiu da tela. **Vínculos já existentes continuam listados e legíveis**, para não sumir com
dado sem decisão — a limpeza desses vínculos é decisão pendente e está no painel (SEG-14).

**Substitui** a decisão 17 na parte do vínculo por link.

## 42. O modo Drive sai do código, não só da tela

**Decisão (responsável, 28/09):** com o arquivo removido do Drive, o vínculo deixa de existir também
na estrutura: a **migration 50** apaga as linhas com `origem = 'drive'` (informando a contagem no log),
recria `vw_documentos_expirados` sem as duas colunas, simplifica `app_registrar_documento`,
`app_excluir_documento` e `app_documentos`, e **derruba as colunas `documentos.origem` e
`documentos.url`**, junto das restrições que as citavam.

**Por quê:** deixar a coluna viva sem uso é o padrão que a própria análise do código apontou como
dívida (12 colunas mortas no tema DEV-10). Uma coluna que existe convida a ser usada de novo por
engano, e a decisão 41 existe justamente para não haver mais esse caminho.

**Plano de volta:** as duas colunas não carregam informação — depois do passo 1, `url` é sempre nula
e `origem` é sempre `'storage'`. Reverter é uma migration que recria as colunas e as funções a partir
da definição da 49. Está escrito no cabeçalho da 50.

**Ordem de aplicação:** o painel que não usa mais os campos é publicado **antes** (merge do pull
request, publica na Vercel) — é a decisão 24 lida ao contrário: campo que sai do banco só sai depois
de o painel parar de pedi-lo. Na prática o painel antigo não quebraria (o teste `d.origem === 'drive'`
simplesmente seria falso), mas a ordem certa é painel primeiro.

## 43. Evolution própria, na Oracle Cloud Always Free

**Decisão (responsável, 28/09):** a Evolution sai do servidor de terceiros (`evo.vluma.com.br`), onde
não havia controle da chave, para um servidor da Infoxtec na Oracle Cloud Always Free (sem custo,
decisão 29). O Linux do Mac continua só para desenvolvimento: produção precisa de máquina ligada
24 h, com IP público.
**Como:** Docker com Evolution, Postgres e Redis internos e Caddy com HTTPS (`infra/evolution/`);
roteiro em `docs/evolution-propria.md`. A Evolution não guarda conversas, contatos nem chats
(minimização). A virada gera chave e token de webhook novos, o que fecha `SEG-01` e `SEG-02`.
**Consequência:** a Infoxtec passa a cuidar do servidor (atualização mensal, versão fixa da imagem);
o monitor externo (`INF-02`) vira pré-requisito prático.
**Como ficou (28/09, executado):** a Ampere A1 estava sem capacidade em São Paulo; o servidor é uma
`VM.Standard.E2.1.Micro` (1 GB), sem Redis e com swap. A v2.3.7 entrega botões como "visualização
única" (decisão 4), então a produção roda a `2.4.0-rc2`, que corrige isso mas **exige ativação de
licença** no Manager (gratuita, confirmado pelo responsável em 28/09). A 2.3.7 ficou no ar
como volta até a consolidação (backlog 073).

## 44. Trava de envio por ambiente, e nenhuma migration fora do repositório

**O que aconteceu (28–29/09):** a trava de ambiente foi aplicada direto nos bancos, sem passar pelo
repositório. Na produção entrou como `20260928235626_39_trava_de_envio_por_ambiente` (o "39" repete o
número de outra migration); na homologação, como `20260929001258_trava_de_ambiente_homologacao`, com
dados próprios daquele ambiente. O `db push` da produção passou a recusar a migration 51 porque o
histórico não batia com o repositório.
**Decisão:** a migration da produção entra no repositório com o conteúdo exato que foi aplicado
(conferido: nenhuma migration posterior redefine as funções que ela troca). A da homologação **não**
entra: ela grava `ambiente = homologacao` e um técnico de teste, e num `db push` para a produção
bloquearia todos os envios. Na homologação ela sai só do histórico (`migration repair --status
reverted`), mantendo os dados.
**O que a trava faz:** `fn_pode_enviar(telefone)` libera tudo quando `config.ambiente = 'producao'`;
em homologação, só técnico com `perfil_teste` ou número em `telefones_homologacao`. `fn_evo_post` e
`fn_preparar_ligacao` consultam a trava antes de enviar ou ligar; `app_config` passa a devolver
`ambiente`.
**Regra reforçada, para o Claude e para o DeepSeek:** estrutura e funções só pelo ciclo do `CLAUDE.md`
— arquivo no repositório, homologação, revisão do `seguranca`, PR, e só então
`scripts/aplicar-producao.sh`. Aplicar SQL direto num banco, mesmo que correto, quebra o `db push` de
todo mundo depois.

## 45. WhatsApp em dois canais no SaaS: Evolution e API oficial da Meta

**Decisão (responsável, 01/10):** complementa a decisão 33. Na operação da Infoxtec, o canal continua
sendo a **Evolution**, e o responsável aceita o risco (biblioteca não oficial, possibilidade de
bloqueio do número). Quando o Trilha virar SaaS, ele **nasce com os dois canais prontos e integrados**,
Evolution e API oficial da Meta, e **cada cliente escolhe** qual usar, com ciência e aceite registrados do
risco da Evolution.
**Consequência:** o envio precisa de uma camada de canal por cliente (hoje `fn_evo_post` é a porta
única); entra junto com o multi-tenant (backlog 029). Backlog 027 e 023 deixam de ser "migração" e
passam a ser a fase SaaS. O custo da API da Meta é do cliente que a escolher.

## 46. Identidade da marca Trilha

**Decisão (responsável, 04/10):** assinatura *Trilha. Cada passo conta.*; grito de campanha *Trilha em
campo, operação em dia.*; logo com o sinal **∴** em três pontos (verde, azul e amarelo) à esquerda, o
nome em **Montserrat** azul `#2563eb` e o **check verde** depois do nome, sem sombra, borda nem caixa.
A chamada para ação segue em definição. Detalhes e razões em `docs/marca.md`.
**Consequência:** o painel (3.7.0) usa a logo e a assinatura. A fonte é servida pelo próprio painel
(`web/public/fontes/`), sem chamada ao Google Fonts: nenhum dado do usuário vai a terceiro só para
desenhar o nome. Frase de marca nova só entra no repositório depois de aprovada pelo responsável.

## 47. Papéis dos agentes no banco (cenário A)

**Decisão (responsável, 05/10):** o **DeepSeek Harness não executa SQL em banco nenhum**, nem
consulta, e todo pacote dele só segue com a **validação e a revisão do Claude** no pull request. O
**Claude Code** continua como no `CLAUDE.md`: aplica na homologação pelo script, roda o
`plpgsql_check` e grava na produção só o backlog. Merge e produção são do responsável.
**Por quê:** o incidente de 28–29/09 (decisão 44) mostrou o custo de dois agentes mexendo no banco
por caminhos diferentes; concentrar a homologação num agente só mantém o histórico de versões igual ao
repositório. Protocolo em `docs/equipe.md`.

**Atualizado em 05/10, por autorização do responsável:** o DeepSeek **pode consultar** os bancos —
leitura, para diagnóstico — e continua **proibido de alterar** qualquer coisa, em qualquer ambiente.
A leitura é sempre dentro de uma **transação somente-leitura** (`begin read only; … rollback;`), que é
o próprio banco impondo o limite, e não a disciplina do agente. Duas medições de 05/10 ficam
registradas porque a primeira tentativa não funcionou: `PGOPTIONS='-c
default_transaction_read_only=on'` **não** é respeitado (a sessão abriu com
`default_transaction_read_only = off`), enquanto `begin read only` devolve
`transaction_read_only = on`. Seguem proibidos: escrever, alterar estrutura ou função, `migration
repair`, `db pull` e despejar dados. Em produção, a leitura continua só de metadado — **dado de
técnico não se lê** — e a alteração é do responsável, pelo script.

## 48. Módulo Registro de Ponto (Trilha Ponto)

**Decisão (responsável, 06/10):** o Trilha ganha o módulo de ponto eletrônico, **vendável**, começando
pela avaliação na Infoxtec. Enquadramento pretendido **REP-P** (Portaria MTP 671/2021), a confirmar
no parecer jurídico. **App web** é o canal principal, **WhatsApp** complementar e **URA** só de
contingência. Hora do servidor; **localização obrigatória** no momento da marcação, conferida contra a
área do local, que **sinaliza e nunca bloqueia**; **sem selfie nem biometria**. Marcações **só de
inclusão**, NSR por empresa, guarda de 5 anos fora de qualquer limpeza. Login do funcionário com
sessão única. Tabela de **empresas (CNPJ)** desde já; separação por cliente (074) antes do primeiro
cliente externo. Mesmo banco e mesma Evolution. Custos aprovados: INPI, e-CNPJ, número de entrada da
Twilio. Nenhuma promessa comercial sem lastro ("homologado pelo MTE" não existe para software).
**Consequência:** plano, parte legal e aviso de privacidade em `docs/modulo-registro-de-ponto/`;
backlog 075 a 089; etapas 26 a 31 do plano de trabalho. Supera a opção de só integrar (backlog 4).

**Limite conhecido do canal WhatsApp (07/10, revisão da migration 56):** o ponto recusa lugar escolhido no mapa (com nome ou endereço) e localização encaminhada, mas não detecta GPS falso, WhatsApp modificado nem alfinete arrastado e enviado sem nome. Mitigação: conferência pela área do local, precisão guardada na marcação e sinalização ao gestor; o app web segue como canal principal.

## 49. API do funcionário no app do ponto: funções `ponto_*`

**Decisão (Claude, dentro do plano aprovado em 06/10; a confirmar pelo responsável no PR #56):** o
funcionário não é usuário do painel nem do Supabase Auth. Ele entra no app do ponto com **CPF + código
de 6 dígitos** (WhatsApp; contingência: código gerado pelo gestor) e recebe um token de sessão que só
existe no aparelho — o banco guarda o hash. **Sessão única**: login novo encerra a anterior; validade
de 12 horas. A API dele é uma família própria, **`ponto_*`**, executável pelo papel `anon`, e toda
função valida o token na primeira linha (`fn_ponto_sessao`) e tira o funcionário da sessão, nunca de
parâmetro. Pedir código e entrar respondem igual com ou sem cadastro, código errado, vencido ou
bloqueio (não revelam quem é funcionário). Limites (revisão do `seguranca`): códigos por WhatsApp — 3
a cada 15 min e 6 por dia por funcionário, 10 pedidos por IP na hora e teto total por hora
(`config.ponto_max_codigos_hora`); login — trava por funcionário, 5 erros vencem o código, 10 erros na
hora bloqueiam o funcionário (o código do gestor destrava), 20 por IP e teto total
(`config.ponto_max_erros_hora`). **Login pelo código do gestor fica marcado** na sessão, em cada
marcação (`origem.login_origem`) e no comprovante, e o funcionário é avisado pelo WhatsApp. O CI
confere que só `ponto_*` abre para `anon` e que toda `ponto_*` valida a sessão.
**Consequência:** o bloco de permissões por laço do `CLAUDE.md` ganha a segunda volta (`ponto_*` para
`anon` e `authenticated`). Migration que usar o bloco antigo derruba o app do ponto — o CI e a revisão
do Claude conferem.

## 50. Bairro e cidade das marcações pelo OpenStreetMap (Nominatim), não pelo Google

**Data:** 08/10/2026. **Contexto:** o responsável pediu bairro e cidade de cada marcação, a partir da
latitude e longitude, no Registro de Ponto. **Decisão:** geocodificação reversa no banco, pelo
**Nominatim (OpenStreetMap)**: gratuito, sem cartão e sem chave, com dados ODbL que podem ser
guardados com atribuição. O Google Geocoding foi descartado: exige conta de faturamento com cartão e
os termos proíbem guardar o resultado por mais de 30 dias. **Como:** `ponto_geo` guarda bairro e
cidade por coordenada **arredondada em 3 casas (~110 m)** — só isso sai do banco, sem nome, CPF ou
horário (minimização, LGPD); `fn_ponto_geo_processar` faz uma consulta por minuto (política do
Nominatim: até 1 por segundo, User-Agent identificado, cache). A marcação não muda (é imutável).
**LGPD:** a coordenada arredondada, sem identificador e enviada a quem não tem as marcações (a OSMF,
no Reino Unido), é tratada como dado anonimizado (art. 12): a OSMF não tem meio razoável de ligar o
ponto a uma pessoa. O momento da consulta (até um minuto depois da marcação) não acompanha nome nem
CPF. O papel `leitura` não vê bairro nem cidade, como já não via as coordenadas. **Consequência:**
aviso de privacidade menciona a consulta e o país (avisar os funcionários já cadastrados da nova
versão do texto, junto com a revisão do Gabriel); o painel mostra a atribuição do OpenStreetMap. Se o volume passar do razoável para o serviço público, troca-se `geocodificacao_url`
por um Nominatim próprio ou outro provedor, sem mudar o painel.

## 51. Nenhuma função interna executável pelo `service_role`; suíte de regressão no CI

**Data:** 09/10/2026. **Contexto:** reavaliação do pacote de segurança do DeepSeek (08/10), conferida
pelo dev-banco, fullstack e QA: o bloco de permissões revogava de `public`, `anon` e `authenticated`,
mas não do `service_role`, e o Supabase concede execute ao `service_role` em toda função nova. Quem
tivesse a chave `service_role` chamaria `fn_ponto_registrar` (que recebe o funcionário por parâmetro)
ou `fn_segredo`. **Decisão:** (1) o bloco de permissões revoga também do `service_role`; nada
legítimo usa esse papel (painel → `app_*` como `authenticated`, app do ponto → `ponto_*` como `anon`,
Edge Functions, pg_cron e backup → `postgres`); (2) `alter default privileges` faz função nova nascer
fechada (o execute do `public` vem do padrão global do `postgres` e também é revogado); (3)
`supabase/tests/regressao.sql` roda no CI a cada PR, num banco vazio com todas as migrations: permissões
(T1), escala exige local, login e app do ponto, imutabilidade, carga de 2.000 marcações com NSR e
cadeia de hash íntegros, conversa do WhatsApp com 300 mensagens, jornada, webhook e painel.
É defesa em profundidade **nas funções**: a chave `service_role` continuava com acesso total às
tabelas (ignora o RLS) até a migration 63, e segue sendo segredo de nível máximo. **Consequência:** migration nova que esquecer o bloco não abre função; o CI recusa qualquer função
fora de `app_*`/`ponto_*` executável por papel da API. Partes 2 (âncora da cadeia no backup) e 3
(token do webhook no cabeçalho) seguem em PRs próprios. **Parte 2 (09/10):** âncora da cadeia do ponto no backup diário, conferida na restauração (`docs/operacao.md`, Backup). Tabelas e sequências do `public` revogadas do `service_role` (e as sequências também de `anon` e `authenticated`) na migration 63, de 10/10. Pendente (20/10): desativar a chave `service_role` antiga no Supabase, que nada usa.

## 52. Sprint de 13 a 23/10 e as três regras da 084 entrega 2

**Data:** 10/10/2026. **Contexto:** revisão do backlog pelo PO e pelo Scrum Master; sprint aprovada pelo
responsável (`docs/sprint-13-23-out.html`), seguindo a recomendação do time nas três decisões que
bloqueavam a 084 entrega 2. **Decisão:**
- **A. Papel leitura e o espelho de jornada:** vê os totais e os avisos, **sem localização** (coerente
  com a decisão 50: a leitura já não vê coordenadas, bairro nem cidade).
- **B. Aviso ao gestor:** leva o **primeiro nome** do funcionário, nunca o CPF.
- **C. Ajuste de ponto:** lançado por **admin e gestor**, sempre com justificativa; a marcação original
  não muda e o funcionário é avisado do ajuste pelo WhatsApp.
**Consequência:** A e B mudam funções da migration 61 e entram com C na 084 entrega 2 (painel 3.14.0),
com revisão do `seguranca` sobre quem vê o ajuste e por quanto tempo fica guardado (proposta: 5 anos,
como as marcações). *Na implementação (migration 65, revisão do `seguranca` em 10/10):* o motivo
**não deve conter dado de saúde** — o painel orienta "atestado apresentado", nunca diagnóstico, CID ou
doença (minimização, LGPD art. 6º, III); inclusão com hora errada se corrige com outro ajuste que a
desconsidera, porque nada em `ponto_ajustes` se altera ou apaga. Ficam para a revisão de 23/10: repositório público, persona engenheiro-saas,
parecer REP-P (076) e o bloqueio da assinatura da Twilio (prazo 27/10).

## 53. Assinatura da Twilio: ligar o bloqueio por teste controlado, não por espera

**Data:** 10/10/2026. **Contexto:** a etapa 12 (27/09) previa ligar o bloqueio da assinatura
`X-Twilio-Signature` na `voz-escala` depois de 10 ligações reais com "assinatura da Twilio ok", no
máximo em 30 dias (27/10). Em 14 dias houve **zero** ligações: o disparo automático da URA está
desligado, então o critério nunca se cumpriria sozinho, e a URA segue protegida só pelo token da URL.
**Decisão:** trocar a espera por **teste controlado**: duas ligações pelo "Ligar agora" do painel para o
técnico de teste; com "assinatura da Twilio ok" nas duas, ligar o bloqueio
(`TWILIO_ASSINATURA=obrigatoria`) e confirmar com uma terceira ligação. Prazo: até 13/10. Se a
assinatura falhar, corrigir antes de ligar o bloqueio. **Consequência:** o prazo de 27/10 deixa de ser
o limite; a regra geral fica no papel do PO — decisão com os dados disponíveis é tomada na hora, e
critério que depende de evento que não vai ocorrer é trocado por um teste que produza a evidência.
**Revogada em 10/10 pela decisão 54:** o responsável decidiu não ligar o bloqueio.

## 54. URA automática ativada, sem bloqueio da assinatura da Twilio, só em dia útil

**Data:** 10/10/2026. **Decisão do responsável:** (1) **não** ligar o bloqueio da assinatura da Twilio
— a `voz-escala` segue conferindo a assinatura em modo observação (só registra no log) e protegida pelo
`VOZ_TOKEN`; (2) **ativar o disparo automático** da URA (`ligacao_ativa = true`) para ligações reais;
(3) ligações **só em dia útil, das 08:00 às 20:00, nunca em sábado, domingo ou feriado**.
**Como:** migration 64 — tabela `feriados` (nacionais, 2 de Julho, 24/06 e 08/12 de Salvador, Sexta-feira
Santa, e Carnaval e Corpus Christi como ponto facultativo, de 2026 a 2030, editável) e a regra única
`fn_ligacao_permitida()`, aplicada ao disparo automático (`vw_ligacoes_pendentes`) e ao "Ligar agora"
(`fn_preparar_ligacao`); a `voz-escala` só disca uma ligação recém-criada, uma vez, e no horário
permitido. **Risco aceito pelo responsável** (achados S4, S5 e S9 de `analise-seguranca.md`): sem o
bloqueio, a URA fica protegida só pelo `VOZ_TOKEN`, que viaja na URL de cada chamada e aparece no
console e nos registros da Twilio (quem tem acesso à conta Twilio ou a esses registros o vê). Com ele,
alguém poderia chamar `?acao=digito` e **registrar confirmação ou recusa de escala em nome do
técnico** — exatamente o que a assinatura bloquearia. O abuso de custo (repetir `?acao=iniciar` com um
id antigo) foi fechado nesta mesma entrega. **Revisão:** no próximo rodízio do `VOZ_TOKEN` ou se
aparecer `assinatura da Twilio invalida` no log com ligações legítimas fora do esperado. **Também:**
escala de segunda-feira antes das 08:00, notificada na sexta à noite, não recebe ligação (o primeiro
horário permitido já é depois do início); feriados a partir de 2031 precisam ser incluídos antes do fim
de 2030.

## 55. Justificativa de ponto pelo funcionário: abono como registro próprio

**Data:** 11/10/2026. **Contexto:** planejamento com o time todo (PO, CTO, `seguranca`, `marca`) do
pedido do responsável — o funcionário justifica falta, atraso ou falha no registro pelo WhatsApp
(palavra *ajuste*) ou pelo app (aba Ajuste), e o gestor aprova ou nega. Análise e textos em
`docs/modulo-registro-de-ponto/justificativas.md`. **Decisão (todas as recomendações do PO
aprovadas pelo responsável):** ausência ou atraso aprovado vira **abono** (`ponto_abonos`, só
inclusão), nunca marcação; falha de registro aprovada vira `ponto_ajustes incluir` ligado ao pedido;
o espelho passa a mostrar falta (dia com escala e sem marcação) e abonado. Menu em dois níveis com 4
opções (Saúde, Família, Convocação, Ponto); limite legal em tabela editável por empresa, que **alerta
e nunca bloqueia**; atestado depois de 48 h aceito como "fora do prazo"; declaração de comparecimento
abona só o horário; comprovante opcional em Ponto e obrigatório nas faltas; reincidência só como fato.
Entregas: E1 (Ponto, sem dado de saúde) na sprint de 13 a 23/10; E2 (saúde, família, convocação, com
anexo); E3 (reincidência e alertas).

## 56. Anexo de justificativa: cofre criptografado, só visualização dentro do sistema

**Data:** 11/10/2026. **Decisão do responsável:** o documento da justificativa (atestado, certidão,
convocação) fica num **repositório secreto e criptografado**, visto **só por pessoa autorizada**,
**dentro do sistema**, para aprovar ou negar — nunca impresso nem baixado. **Como:** o arquivo é
cifrado no banco (chave no Vault, nunca no repositório nem no navegador), em tabela com RLS e sem
políticas, sem Storage e sem chave secreta nova (coerente com a decisão 51); entra no backup
criptografado e é apagado junto com o funcionário e ao fim da guarda (5 anos). Quem vê: usuário do
painel com a permissão **"vê saúde"**, dada por nome pelo admin (fecha a consequência 3 da decisão
39); o papel `leitura` nunca vê motivo de saúde nem anexo. Visualização por uma função `app_*` que
confere a permissão e **registra cada acesso**; o painel mostra o documento numa área de
visualização sem botão de baixar ou imprimir, com marca d'água (nome de quem vê, data e hora).
Sem OCR e sem CID. **Limite técnico, registrado:** nenhum sistema impede foto da tela; a marca d'água
e o registro de acesso tornam o vazamento rastreável.

## 57. Texto da justificativa sem ameaça de punição

**Data:** 11/10/2026. **Decisão do responsável**, seguindo o time: justa causa e desídia (CLT 482)
**não aparecem** no WhatsApp nem no app. O aviso legal diz só que falta ou atraso sem justificativa
pode ser descontado, conforme as regras da empresa. Medida disciplinar é ato do empregador e cabe no
regulamento interno.

## 58. Seguir sem o parecer do advogado, com consultor jurídico de apoio

**Data:** 11/10/2026. **Decisão do responsável:** seguir com a justificativa de ponto, inclusive até a
produção, **sem esperar** as respostas do Gabriel (076). Criada a persona **`juridico`**
(`.claude/agents/juridico.md`, `.dsh/skills/juridico/`): perfil de advogado trabalhista e cível, com
domínio da CLT, da Constituição e de convenções coletivas, que confere base legal, prazos e textos.
**Limite registrado:** é uma persona de IA, sem inscrição na OAB; não assina parecer nem substitui o
advogado da empresa. **Risco aceito pelo responsável:** valor legal errado na tabela de motivos ou texto
impreciso ao funcionário. **Mitigação:** os valores ficam em `ponto_motivos` (corrigir é dado, não
código), o sistema alerta e não bloqueia, e as perguntas seguem para o Gabriel quando ele puder
responder.

## 59. Texto livre do pedido de ajuste: guarda e descarte

**Data:** 11/10/2026. **Contexto:** revisão do `seguranca` da migration 66 (P2). A observação do
funcionário e a resposta do gestor em `ponto_justificativas` são texto livre: mesmo com o aviso "não
escreva doença nem CID", podem conter dado de saúde, e a resposta vai pelo WhatsApp. **Decisão:**
finalidade — registrar e decidir o ajuste de ponto (Portaria 671; base legal: obrigação legal e
exercício de direitos, LGPD art. 7º II e VI); quem vê — admin e gestor (o papel `leitura` não vê);
guarda — **5 anos depois da decisão** (prescrição trabalhista), como as marcações; descarte — a linha
não se apaga (trilha do ajuste), mas `observacao` e `resposta` são **anonimizadas por update** ao fim da
guarda (o gatilho `fn_ponto_justificativa_guarda` permite só isso num pedido decidido). O executor do
descarte entra com a rotina de guarda do cofre de anexos (E2, decisão 56); o primeiro texto vence em
10/2031. No painel, o campo da negativa avisa que o texto vai ao funcionário pelo WhatsApp.
**Decisão 56, implementação (11/10, migration 68):** pgcrypto AES-256 com chave `COFRE_PONTO` gerada no próprio banco
e guardada no Vault; permissão `ve_saude` em `painel_usuarios`; visualização em canvas com marca d'água
de quem vê, sem botão de baixar e com a impressão bloqueada enquanto o documento está aberto; foto
reduzida e regravada no aparelho (sai a localização da foto). **Consequência operacional:** a chave
precisa de cópia fora do Supabase (`docs/operacao.md`), senão um backup restaurado não abre os
documentos. Mídia pelo WhatsApp fica para a E2b; até lá, Saúde, Família e Convocação são pelo app, e foto ou
arquivo mandado pelo WhatsApp é recusado e não fica no log do webhook. **Da revisão do `seguranca`:** pedido com
documento (saúde, família e convocação) só é decidido por quem tem "vê atestados e documentos" — o
repositório é visto só por pessoa autorizada, como pedido; o código do motivo de saúde sai mascarado;
cada concessão da permissão fica registrada; documento enviado por engano ou a pedido do titular é
descartado pelo painel, ficando a marca. **Limites registrados:** "sem baixar" é dissuasão (o conteúdo passa
pelo navegador de quem vê, e a tela pode ser fotografada); a limpeza dos dados da foto é feita no app —
quem contornar o app pode enviar PDF ou JPEG com metadados.

## 60. Atestado com validade: sem ponto e sem escala no afastamento

**Data:** 11/10/2026. **Decisão do responsável:** o atestado tem **validade obrigatória** ("válido até").
Do primeiro dia até a validade, o funcionário **não marca ponto** (app, WhatsApp, qualquer canal) e **não
recebe escala**, salvo se passar por nova avaliação médica e der entrada no **atestado de aptidão (alta
médica)**, que encerra o afastamento na data da alta. **Como (migration 69):** `fn_ponto_afastado_ate`
(atestado pendente ou aprovado, sem alta posterior); gatilho em `ponto_marcacoes` recusa a marcação;
gatilho em `escalas` recusa criar ou mover escala para o técnico afastado; o motor (WhatsApp e URA) não
envia nem liga para escala já existente no período, e os supervisores são avisados das escalas a
substituir ("afastado", nunca o motivo); o app mostra o afastamento e desliga os botões. Atestado negado
deixa de bloquear. **Risco aceito pelo responsável:** a Portaria MTP 671/2021 trata de restrição à
marcação de ponto; bloquear a marcação no afastamento pode ser questionado em fiscalização. A
alternativa (alertar sem bloquear) foi levantada e não escolhida. **Revisão:** parecer do advogado (076).

## 61. Documento da justificativa também pelo WhatsApp, direto ao cofre

**Data:** 11/10/2026. **Contexto:** a decisão 56 levou o documento só para o app, e o WhatsApp recusava
foto e arquivo. Muitos funcionários usam só o WhatsApp. **Decisão (E2b, aprovada pelo responsável):** o
pedido de ajuste no WhatsApp aceita Saúde, Família e Convocação e pede a foto ou o PDF na última etapa.
**Como (migration 70):** o arquivo só é aceito nessa etapa; a Edge Function `webhook-evolution`, que até
aqui só repassava, passa a baixar o arquivo da Evolution quando o banco pede (`ponto_baixar_midia`),
tira os metadados da imagem e entrega ao banco, que confere o tipo pelos bytes e cifra no cofre. O log
do webhook continua sem mídia (lista de chaves da migration 68); a chave da mídia não é guardada; o
texto ao funcionário diz só "Saúde". **Limites aceitos:** o arquivo passa pelo WhatsApp (Meta) e pela
Evolution antes do cofre, como a foto que hoje vai ao celular do gestor; a remoção de EXIF vale para JPG
e PNG (PDF vai como veio, com o tipo conferido pelos bytes; o painel desenha em canvas, sem executar
nada do PDF nem oferecer download); o aviso de escalas aos supervisores, só no atestado, deixa deduzir
que foi saúde — aceito, porque precisam remanejar. **Condição para a produção (revisão `seguranca`,
P2):** conferir que a Evolution não guarda a mídia (`S3_ENABLED` desligado, `WEBHOOK_BASE64` desligado,
o que `DATABASE_SAVE_DATA_NEW_MESSAGE` grava) e desligar o download automático de mídia no celular da
empresa; se algo guardar, definir a limpeza e o prazo aqui. **Conferido em 11/10 (responsável, opção A
com o CTO):** download automático de mídia desligado no celular da empresa e atestados já baixados
apagados; no servidor em execução, `DATABASE_SAVE_DATA_NEW_MESSAGE=false` e `S3_ENABLED` e
`WEBHOOK_BASE64` ausentes (desligados por padrão), igual a `infra/evolution/docker-compose.yml`. Nada no
sistema depende de mensagem guardada na Evolution. **Revisão:** quando sair a API oficial (decisão 33)
ou ao trocar a configuração da Evolution.

## 62. Timbre com registro e QR de verificação no documento do cofre

**Data:** 12/10/2026. **Pedido do responsável:** além da marca d'água, um timbre com QR, número de
registro sequencial e data e hora do envio, para comprovar a autenticidade. **Decisão (PO e `seguranca`):**
o QR comprova o **registro**, não o atestado: prova que o sistema recebeu *aquele arquivo*, *naquela
hora*, sem alteração (SHA-256 gravado no recebimento e conferido a cada abertura). A emissão do documento
se confere com quem o emitiu; o timbre diz isso. **Como (migration 71, painel 3.18.0):** número de registro
**por empresa, sem lacuna** (contador na mesma transação do documento), código de verificação aleatório de
16 caracteres (80 bits, não dá para adivinhar nem percorrer), registro imutável que sobrevive ao descarte.
Timbre e QR são desenhados **só na tela**, por cima da imagem: o arquivo do cofre não muda, porque mudar
quebraria a prova de integridade. O QR leva ao próprio painel (`/?verificar=código`), **com login**: mostra
registro, pedido, recebimento, canal e integridade, nunca o documento; motivo de saúde só para quem vê
atestados; cada conferência fica registrada; só admin e gestor conferem (minimização: o QR lido quase sempre
vem de uma foto da tela, e o registro da conferência com a marca d'água ajuda a achar quem vazou); até 20
conferências por minuto por usuário. **Limite assumido (revisão `seguranca`):** o SHA-256 fica no mesmo
banco do arquivo: detecta alteração acidental ou fora do sistema, não quem administra o banco; prova contra
o próprio administrador pede carimbo de tempo de terceiros (RFC 3161), com custo, a decidir. A conferência
vale para o arquivo guardado, não para a foto ou cópia em mãos de quem confere. **Guarda:** registro e
conferências seguem a guarda da justificativa (5 anos, executor pendente no plano). **Não escolhido:**
página pública de verificação (exporia dado de saúde de um empregado a quem tivesse a foto do QR).

## 63. Print de tela no cofre: dificultar e rastrear, não bloquear

**Data:** 12/10/2026. **Pedido do responsável:** impedir o print de tela do documento do cofre no Windows
e no Mac (o teste mostrou que a captura funcionava). **Fato técnico:** uma página no navegador não consegue
impedir a captura do sistema operacional (PrintScreen, Win+Shift+S, Cmd+Shift+3/4/5, ferramentas de
terceiros) nem a foto com o celular; nenhum navegador oferece isso. **Decisão (painel 3.19.0):** dificultar
e rastrear: (1) termo de sigilo antes de abrir; (2) documento oculto quando a janela perde o foco, quando o
cursor sai dela, quando a aba fica escondida e ao apertar teclas de captura (PrintScreen, Win/Cmd, Shift
com Ctrl ou Alt), e só volta com um clique; (3) fechamento automático em 3 minutos; (4) a marca d'água com
usuário, data e hora e o registro de cada abertura continuam sendo o controle que identifica quem vazou.
**Limite aceito:** a captura feita no instante exato de uma tecla que o sistema não repassa ao navegador
(ex.: PrintScreen no Windows) e a foto com celular passam. **Bloqueio real, a decidir (custo):** (a)
aplicativo de desktop próprio para o cofre, com a janela excluída da captura (`setContentProtection` no
Windows e no macOS); (b) política de DLP/MDM nas máquinas da empresa (ex.: Microsoft Intune/Purview).

## 64. Alta antecipada do afastamento: o gestor registra, com a liberação médica

**Data:** 12/10/2026. **Decisão do responsável (opção A):** o funcionário afastado (decisão 60) que quer voltar
antes da validade do atestado tem a **liberação médica em mãos e fala com o gestor**; o gestor com "vê
atestados e documentos" registra a alta no painel (Registro de Ponto › Ajustes › Afastados agora), anexando
o documento, que vai para o cofre (canal `painel`). A alta já nasce aprovada por quem registrou; o atestado
é abonado até a véspera, como na decisão 60. A recusa da marcação (migration 73) e os textos do app e do
WhatsApp passam a orientar assim. O caminho do próprio funcionário (enviar a alta pelo app ou pelo
WhatsApp) continua existindo. **Revisão (opção B, o funcionário envia e o gestor aprova):** quando o modelo
estiver maduro ou quando vier o parecer do especialista de RH, que o **PO busca** (backlog), para decidir
com base em quem conhece a rotina de afastamento e retorno. **Revisão `seguranca` (P3, registrados):** quem
registrou e quem aprovou coincidem por construção (separar quando vier a opção B); o pedido do gestor conta
na cota do funcionário (5 em 24 h, 10 em análise); afastamento de 30 dias ou mais pede exame de retorno
(ASO, NR-7), não só a liberação médica — levar ao `juridico` junto com o parecer de RH.

## 65. Véspera de feriado sem alerta de escala

**Data:** 11/10/2026. **Decisão do responsável:** trabalho em feriado é excepcional; na véspera de feriado
não sai o alerta da escala de amanhã (aviso das 16h e prazo das 18h). Saiu na véspera de 12/10 porque o
alerta só olhava o dia da semana. **Como (migration 75):** `fn_alerta_prazo_escala` consulta a tabela
`feriados` (a mesma da URA, migration 64). Escala para feriado continua podendo ser criada e enviada.
Teste T21.

## 66. Limpeza da estrutura: tarefas obrigatórias conferidas e objetos sem uso removidos

**Data:** 11/10/2026. **Origem:** diagnóstico do DeepSeek (item 3) aprofundado pelo time. **Achado
principal:** a tarefa `limpeza-logs` nunca foi agendada na produção — o histórico do agendador crescia
cerca de 3 mil linhas por dia e o log do webhook passaria do prazo de 30 dias em 21/10. **Decisão do
responsável:** agendar a limpeza (feito pelo responsável em 11/10: tarefa 8, 03:17 em Salvador) e, na migration 76: o Checklist Sistema passa a
apontar tarefa obrigatória faltando; saem 6 objetos sem chamador (conferidos no painel, Edge Functions,
gatilhos, funções e views): `app_config`, `app_documentos_expirados`, `app_salvar_tecnico_habilidade`,
`app_ponto_marcacoes`, `vw_resumo_dia`, `fn_set_ator`. `vw_documentos_expirados` fica (consulta de
retenção da operação). `banco-de-dados.md` ganha o mapa por domínio. **Não feito, de propósito:** índices
sem uso ficam (as tabelas ainda são pequenas e eles sustentam as chaves estrangeiras); colunas e chaves de
`config` sem uso só depois de levantamento uma a uma (remover coluna não tem volta).

## 67. Verificação em duas etapas (MFA) no painel

**Data:** 11/10/2026. **Origem:** backlog 037 (P0): uma senha vazada entregava o banco inteiro, agora
incluindo os atestados do cofre. **Decisão do responsável:** MFA com código de aplicativo autenticador
(TOTP do Supabase Auth), entregue junto com o ajuste de feriado (decisão 65) num pacote pequeno.
**Como (migration 77, painel 3.22.0):** o painel cadastra o aplicativo (QR) e pede o código quando o
usuário tem fator cadastrado; `app_exigir` exige a sessão confirmada (aal2) quando
`config.mfa_obrigatorio = 'true'`. **Nasce desligado:** o responsável cadastra o próprio código, os
demais usuários cadastram, e só então liga a obrigatoriedade — ninguém fica sem acesso. **Perda do
celular:** um administrador remove o fator do usuário no Supabase (Authentication › Users), e o usuário
cadastra de novo. **Também (decisão 65 ampliada):** o painel "Técnicos sem escala" e o alerta deixam de
cobrar escala em feriado e de contar técnico afastado como "sem escala".


## 68. Duas etapas opcional por usuário; teto nos avisos aos supervisores

**Data:** 12/10/2026. **Decisão do responsável:** a verificação em duas etapas fica **opcional por
gestor**: cada usuário ativa ou desativa a sua no topo do painel ("Ativar duas etapas" / "Duas etapas
ativas"); desativar pede um código atual do aplicativo. `config.mfa_obrigatorio` continua `false`; ligá-la segue possível (decisão 67), e aí o botão
de desativar some. Desativar exige a sessão já confirmada com o código (regra do Supabase Auth): quem
só tem a senha não consegue tirar o código de outra pessoa. **Teto (diagnóstico do DeepSeek, item 2):**
a fase 3 do motor avisa no máximo `config.supervisor_avisos_por_execucao` escalas (5) por execução, as
mais antigas primeiro; o resto vai no minuto seguinte (o teto conta escalas: o pico é 5 × supervisores
ativos por minuto; escala que falha não ocupa o teto). Evita rajada no número do WhatsApp depois de uma
queda da Evolution ou do motor (migration 78, painel 3.23.0, teste T24).

## 69. Avisos aos supervisores só da empresa do técnico

**Data:** 12/10/2026. **Origem:** diagnóstico do DeepSeek, item 1; pré-requisito do segundo cliente.
**Decisão do responsável:** seguir agora, num pacote pequeno. **Regra única** (a mesma do ponto desde a
migration 66): o supervisor recebe aviso de técnico da própria empresa; **supervisor sem empresa** recebe
de todas e **técnico sem empresa** avisa todos, até o cadastro estar completo. **Onde (migration 79):**
`fn_avisar_supervisores` (recusa, detalhe, URA — filtra pela empresa do técnico; ganha `p_empresa`), fase
3 do motor, escala de amanhã e documentos a vencer (uma mensagem por empresa, só com os técnicos dela,
quando houver mais de uma cadastrada). **Continuam para todos:** alertas de sistema (motor parado, teto do
app do ponto). **Antes do 2º cliente:** cadastrar a empresa de todo supervisor e técnico — supervisor sem
empresa veria nomes dos dois clientes.

## 70. Cópia cifrada do banco guardada no GitHub (tratamento LGPD)

**Data:** 13/10/2026. **Origem:** pendência da revisão de segurança do PR #3. **Registro:** o backup
diário (`.github/workflows/backup.yml`) leva ao GitHub uma cópia do banco de produção (sem `webhook_eventos`
e sem os arquivos do Storage), com dados
pessoais dos funcionários (nome, telefone, CPF, marcações de ponto e documentos já cifrados no cofre),
**cifrada com `BACKUP_SENHA`** e guardada 30 dias como artefato (âncora do ponto, 90 dias). O GitHub atua
como operador de armazenamento (LGPD art. 39); a medida de segurança é a cifra (art. 46). **Repositório
público:** artefato de repositório público pode ser baixado por qualquer conta do GitHub — por isso a cifra
é obrigatória, a senha fica só no ambiente `producao-backup` (segredo de ambiente, liberado só para a
`main`) e com o responsável, nunca em log, e a restauração mensal
(`restauracao.yml`) prova que a cópia abre com ela. Tornar o repositório privado é a decisão E (21/10).
**Se a senha vazar:** trocar `BACKUP_SENHA`, apagar os artefatos antigos na aba Actions e rodar um backup
novo. Entra no registro de operações de tratamento quando ele for feito (legalização, etapa 26).

## 71. Registro do pacote vai no próprio pacote

**Data:** 13/10/2026. **Decisão do responsável:** plano, README, backlog, sprint e documentação são
atualizados **no mesmo PR** da entrega, antes do merge — nunca num PR depois da produção. O que só se sabe
depois da produção (conferência) é registrado no PR seguinte que já vai abrir, sem PR próprio.

## 72. Gatilho nosso no schema `auth` (registro das duas etapas)

**Data:** 13/10/2026. **Contexto:** backlog 097, migration 82. O registro de quem ativa e desativa a
verificação em duas etapas nasce num gatilho em `auth.mfa_factors`, tabela do Supabase Auth: assim não
depende do painel nem pode ser pulado por quem chama a API do Auth direto. **Cuidados:** é o primeiro
objeto nosso em `auth.*`; o gatilho não lista colunas (não prende `status` a uma migration do Auth), toda a
lógica fica dentro de um bloco que só avisa em caso de erro (nunca barra login nem cadastro) e grava só
e-mail, ação e hora. **Plano B:** se uma atualização do Supabase Auth falhar por causa dele, `drop trigger
trg_mfa_registrar on auth.mfa_factors` (`docs/operacao.md`) — perde-se só o histórico daí em diante.


## 73. Não se envia escala sem local definido

**Data:** 13/10/2026. **Decisão do responsável, sem negociação:** escala sem local definido não é
enviada (a regra já vale desde a migration 57). A pendência P3 "confirmação de escala antiga sem local
diz 'local a confirmar'" fica encerrada sem mudança: não gera valor.

## 74. WhatsApp na venda: o cliente escolhe o canal e assume o risco (G1)

**Data:** 13/10/2026. **Decisão do responsável, que assume o risco e a responsabilidade:** a venda
oferece dois canais e **o cliente decide na contratação**: (1) **Evolution**, com aceite por escrito do
risco de bloqueio do número — adequado a operação pequena (até cerca de 20 funcionários: poucas
mensagens por dia, e o número bloqueado é trocado por um novo rapidamente); (2) **API oficial da Meta**,
com o custo por conversa repassado. A Infoxtec (10 funcionários) segue na Evolution. **Estado real:** o
conector da API oficial **ainda não existe** no produto — é construído quando o primeiro cliente
escolher essa opção; até lá, a proposta diz "sob demanda" (`docs/plano-comercial.md` §3). Complementa a
decisão 33 (que valia só para o uso interno).

## 75. Painel segue na Vercel gratuita até haver demanda (G2)

**Data:** 13/10/2026. **Decisão do responsável:** a infraestrutura e a validação seguem na Vercel
gratuita; a migração para o Cloudflare Pages (etapa 17) acontece quando houver demanda comercial — o
painel é estático e não depende do provedor. **A primeira venda exige a migração** (o plano gratuito da
Vercel proíbe uso comercial). Item no backlog, **aguardando aprovação** do responsável,
que quer conhecer a ferramenta antes de validar.

## 76. Multiempresa: estimativa até 30/11/2026 (G4)

**Data:** 13/10/2026. **Decisão do responsável:** o CTO entrega a estimativa da multiempresa (opção B
do `docs/plano-comercial.md` §5, backlog 029, com o 074 como pré-requisito) até **30/11/2026**: esforço em semanas, risco de
segurança e plano de migração. Já preparado: avisos aos supervisores por empresa (decisão 69) e o
Checklist do cadastro sem empresa (migration 80).

## 77. Ajustes de processo do Scrum Master

**Data:** 13/10/2026. Depois da rodada de pacotes de 11 a 13/10: (1) no máximo **2 pacotes abertos**;
item fora da sprint passa pelo PO; (2) **um pacote por PR**, saindo da `main` atualizada, e nunca
force-push em branch com PR aberto; (3) script na produção **só depois de o PR aparecer "Merged"** no
GitHub; (4) teste que depende do relógio usa stub ou fixa a hora dentro da transação.

## 78. Painel gerencial de aderência: critérios da jornada

**Data:** 13/10/2026. **Decisão do responsável:** o gestor mede a aderência da escala e do ponto com
dados (backlog 099; migration 85, painel 3.25.0, aba **Indicadores**). **Escala:** % resolvida pelo
WhatsApp, % que precisou da URA, ligações atendidas, sem resposta e tempo de resposta. **Ponto:** %
de marcações ajustadas, dias e horas abonados, hora extra, desvios por tipo (alertas da CLT) e as
semanas e meses fora da jornada. **Jornada de referência** (CLT art. 58; Constituição art. 7º, XIII):
8 h de segunda a sexta, **4 h no sábado** (44 h na semana); feriado e domingo, 0 (ponto facultativo não
zera). **As 220 h mensais são o divisor do salário (CLT art. 64), não limite de horas trabalhadas** — a
jornada normal de um mês fica perto de 191 h; por isso o mês aparece como **saldo de horas** (trabalhado
menos esperado), não como "acima de 220 h" (revisão do `seguranca`). **Sábado
sem expediente** (sem nenhuma marcação) é **abonado por decisão gerencial interna da Infoxtec**
(`config.ponto_sabado_sem_expediente_abona`, ligada). Sábado com escala e sem marcação continua devido. Abono
lançado desconta do esperado. Cada funcionário conta só entre a admissão e o desligamento. Contam só
semanas inteiras já fechadas; período de até 62 dias, carregado no botão Atualizar. **Só números do conjunto:** nenhum nome de funcionário sai da
função, e o papel leitura vê o mesmo.

## 79. Dossiê de conformidade por local: situação, nunca o arquivo

**Data:** 13/10/2026. **Pedido do responsável** (pacote comercial, backlog 100; migration 86, painel
3.26.0, botão **Dossiê** em Locais). O RH entrega ao cliente tomador, para um local e uma data, cada
funcionário escalado e a situação de cada documento que a atividade exige (`tipo_atividade_documentos`):
**válido, vence em breve** (até `certificacao_aviso_dias`, padrão 30, depois da data), **vencido, sem
validade ou não cadastrado**. A situação é calculada **na data do serviço**, não na de hoje: um ASO que
vence antes da obra já aparece vencido. Funcionário com documento vencido, sem validade ou não cadastrado
sai como **pendente**; escala sem tipo de atividade também (exigência desconhecida: "atividade não informada", nunca apto). **Só a situação:** o arquivo nunca é aberto, anexado nem citado (ASO é dado de
saúde, LGPD art. 11), e o dossiê não traz CPF nem telefone. Entram as escalas do local na data, fora as de
teste, canceladas, recusadas e rascunhos. **Cada geração fica registrada** em `dossie_geracoes` (quem,
local, data, quantos funcionários, quando; só inclusão, sem update, delete nem truncate) e só o número do registro sai
impresso — o e-mail de quem gerou não vai ao cliente. Finalidade: prestação de contas ao tomador (LGPD art.
7º, II e IX); guarda alinhada à dos documentos trabalhistas (5 anos). Papéis admin, gestor e leitura
(gerar só lê e registra; o responsável confirma no teste da homologação se o leitura deve entregar o dossiê). A impressão é do navegador (salvar como PDF); PDF assinado fica para quando um
cliente pedir.

## 80. Demonstração com dados fictícios, só na homologação

**Data:** 13/10/2026. **Pedido do responsável** (pacote comercial, backlog 101). Para mostrar o produto a
um cliente sem expor ninguém real, `./scripts/demo-homologacao.sh criar` monta na homologação uma empresa
fictícia (CNPJ 99.999.999/0001-91) com 10 técnicos de nomes inventados, 5 locais de clientes fictícios e
uma semana de escalas com respostas, ligações da URA e documentos; `apagar` remove tudo. **Nunca na
produção:** o comando só aponta para o projeto de homologação, e o SQL exige `config.ambiente =
homologacao` (migration 39) e nenhuma tarefa no pg_cron — mesmo colado no editor da produção, recusa. **Nada sai para fora:** telefones com DDD 00, que
não existe, e a homologação não tem o motor no cron nem os segredos da Evolution e da Twilio. **Sem CPF:**
os técnicos da demonstração não entram no ponto, porque marcação de ponto é imutável e impediria apagar.
Diferente dos scripts de uma vez só de `supabase/setup/`, este fica no repositório (`supabase/demo/`)
porque é reusado a cada apresentação; o T33 do CI cria e apaga para ele não envelhecer com o esquema.
O `apagar` só remove tipo "(demo)" que nada fora da demonstração usa, e recusa se houver ponto da empresa.
Nomes de locais e clientes inventados, sem lembrar empresa real. Pendente: conferir na Receita que o CNPJ
de exemplo não pertence a empresa ativa (os dígitos precisam ser válidos para o cadastro aceitar).

## 81. AFD do REP-P: primeiro em versão de conferência

**Data:** 13/10/2026. **Pedido do responsável** (F5, backlog 085; migration 87, painel 3.27.0). Sem o
Arquivo Fonte de Dados o Trilha Ponto não se vende como REP-P (Portaria 671, Art. 81). A base é o Anexo V do
texto consolidado (`docs/AFD.pdf`, enviado pelo responsável; em 17/10 conferiu-se que o arquivo é a compilação
inteira de 21/07/2026, ver `legal.md` §8), que a Portaria 1.486/2022 **revogou**, passando
o leiaute para o portal gov.br (inacessível deste ambiente). Por isso o arquivo sai como **versão de
conferência**: a Andreia confere contra o leiaute vigente antes de valer. **Escolhas a confirmar nessa
conferência:** CRC-16 na variante KERMIT (o anexo não nomeia); hash SHA-256 em hexadecimal minúsculo sobre os
campos 1 a 7 formatados mais o hash anterior; CNO/CAEPF ausente preenchido com espaço; coletor "02" (navegador)
para o app web e "05" (outro) para WhatsApp e URA; gravação igual à marcação (on-line, "0"). **Fica fora
agora:** a linha de assinatura do anexo antigo (o Art. 88 §2º pede CAdES em `.p7s` destacado, com e-CNPJ, após
o parecer L1), o número do INPI (zerado até o registro, backlog 078), os tipos 2, 5 e 6 (entrega 2: precisam
da mesma sequência de NSR das marcações, mudança na `fn_ponto_registrar`) e o AEJ. Só o admin gera, porque o
arquivo tem o CPF de todos; cada geração fica registrada com o sha256. **Nunca confundido com o oficial**
(revisão do `seguranca`): enquanto `config.afd_leiaute_conferido` não for ligada pelo responsável — depois da
conferência da contadora e da assinatura CAdES —, o nome sai com `_CONFERENCIA`; ter o número do INPI não
basta. **LGPD:** base legal é obrigação legal (art. 7º, II; Portaria 671, Art. 81 §2º); `ponto_afd_geracoes`
não guarda CPF e segue a guarda de 5 anos do ponto; o painel avisa para guardar o arquivo baixado em local
protegido e apagar depois do uso. **Desempenho:** o hash encadeia desde a primeira marcação, então o custo
cresce com a história: 4,2 s com 100 mil marcações (homologação, 13/10), dentro do limite de 8 s das chamadas
do painel. Antes de um cliente passar de uns 50 mil registros, guardar o hash do AFD por marcação ou um ponto
de controle (item no plano).

## 82. Espelho de ponto mensal com QR público e assinatura do funcionário

**Data:** 13/10/2026. **Pedido e decisões do responsável:** o documento do ponto vai ao funcionário pelo
WhatsApp, com hash auditável em QR, e ele assina. Documento: **o espelho mensal** (Portaria 671, Art. 84).
Assinatura: **desenho com o dedo e ciência** no app do ponto, já logado pelo CPF e código (assinatura
eletrônica simples, Lei 14.063, art. 4º, I; vale como ciência do funcionário). QR: **conferência pública sem
dado pessoal**. **Parte A (migration 88, painel 3.28.0):** o gestor emite o espelho de um mês encerrado; o
conteúdo fica congelado com SHA-256, número de registro por empresa sem lacuna e código de 80 bits.
Reemissão gera nova versão e marca a anterior como substituída; espelho assinado não é reemitido. O QR leva
a `/v?c=código`, que qualquer pessoa abre sem login (o fiscal, um juiz, o próprio funcionário) e que mostra
só registro, empresa, mês, emissão, integridade e se foi assinado — nunca nome, CPF ou horário. Diferente do
cofre (decisão 62, conferência só com login), porque aqui o documento não tem dado de saúde e a conferência
não revela nada além do que a cópia em mãos já mostra. A função pública é da família `ponto_*`
(executável por `anon`) e entra na lista de exceções à sessão do CI, como `ponto_entrar`. **Limite assumido:**
o hash fica no mesmo banco (como na decisão 62): prova contra alteração fora do sistema, não contra quem o
administra. **Revisão do `seguranca` (aplicada):** o hash é dos bytes exatos guardados em `conteudo_texto`
(forma canônica gravada na emissão, que não depende da versão do Postgres); marcações desconsideradas entram
com a hora da marcação desfeita (Art. 84, V); espelho assinado não é substituído (gatilho, trava na emissão e
uma só versão vigente por mês); assinatura entra inteira ou não entra. **Guarda:** obrigação legal (LGPD art.
7º, II), 5 anos como o resto do ponto; o descarte, quando houver executor, passa por migration própria.
**Requisito da parte B:** o hash da assinatura amarra a versão assinada (SHA-256 do hash do espelho com o PNG,
a hora e a origem), para a assinatura não poder ser transplantada. **Parte B:** envio do link pelo WhatsApp, tela do espelho no app do funcionário, desenho da
assinatura, registro de quando e de qual aparelho, e o espelho assinado para baixar em PDF com o QR.

**Parte B (13/10/2026, migration 89, painel 3.29.0):** o gestor envia o link pelo WhatsApp
(`/ponto?espelho=id`, só para quem tem WhatsApp liberado; a trava da homologação vale). O funcionário entra
no app pelo CPF e código, confere o espelho, desenha a assinatura e marca a ciência; só assina se o hash do
que viu for o da versão vigente. Ficam gravados a imagem (PNG validado, até 300 KB), a hora, o IP e o
aparelho, e o hash da assinatura amarra o hash do espelho, a imagem, a hora e a origem — a conferência
pública diz se a assinatura confere, sem mostrar a imagem. A informação ao titular é dada no momento da
coleta, na própria tela de assinatura. O espelho (assinado ou não) sai em PDF pela impressão do navegador,
com o QR. O gestor vê e imprime o espelho com a assinatura; o papel leitura não. **Revisão do `seguranca`
(aplicada):** as funções do app que abrem o espelho são `volatile` (a sessão grava o último uso; `stable` roda
só leitura no PostgREST); desligado não recebe o link (não entra no app; recebe em papel); envio barrado não
marca enviado, e o gestor pode reenviar um espelho; o PNG é conferido pelos bytes; o hash da assinatura usa IP
e aparelho como texto. **Pendentes (decisão do responsável e do `juridico`):** ~~base legal da origem~~ e ~~HMAC com chave no
Vault~~ resolvidos na decisão 84; testar a impressão de um mês cheio no Chrome e no Safari do iOS.

## 83. Resumo de pagamento no espelho mensal, em horas

**Data:** 13/10/2026. **Pedido do responsável:** o AFD foi validado; o espelho para assinatura deve contar
HE total, 50% e 100%, adicional noturno, horas em débito, horas abonadas e dias com atestado, e trazer um
resumo do que será pago e do que será descontado do funcionário, em horas (HH:MM). **Decisão (migration 90,
painel 3.30.0):** o conteúdo congelado do espelho passa a ter, por dia, a jornada prevista, HE 50%, HE 100%,
minutos noturnos e débito, e no fim um bloco `resumo` com **a pagar**, **a descontar** e **informativo**, mais
sete avisos ao funcionário. Em reais, nada: o valor é da folha. **Critérios (parecer do `juridico`):**
jornada prevista de 8 h de segunda a sexta e 4 h no sábado (decisão 78), domingo e feriado 0, ponto
facultativo é dia útil; HE 50% é o que passa da jornada do dia (art. 59), inclusive além de 2 h, que vira só
contagem de alerta (Súmula 376); HE 100% é todo o domingo e feriado trabalhado (Lei 605/49, art. 9º; Súmula
146); adicional noturno pela hora reduzida de 52'30" entre 22 h e 5 h (art. 73), que também conta na jornada
do dia; débito é falta, atraso e saída antecipada não abonados, com tolerância de 10 min no dia (art. 58, §1º);
atestado de dia inteiro nunca gera débito (o parcial desconta só as horas abonadas); abono separado entre o justificado pelo funcionário e o dado pela empresa
(liberalidade); intervalo não concedido sai a pagar (art. 71, §4º, indenização de 50%); faltas aparecem
como semanas que podem perder o DSR (Lei 605/49, art. 6º), só a contagem; interjornada curta é só alerta;
HE e débito não se compensam (não há banco de horas). **Motivo de saúde fora do documento (revisão do `seguranca`, escolha do responsável):** o espelho é
visto por qualquer gestor, sai impresso para a contabilidade e fica congelado depois de assinado, então não
diz "atestado" (decisão 56): o dia aparece como abono, sem débito, e o resumo conta "dias abonados com
justificativa". A contagem de atestados, inclusive os 15 dias do INSS, fica no módulo de justificativas, para
quem tem "vê atestados". **Limites assumidos:** a jornada só é cobrada a partir da primeira marcação do
funcionário (implantação do ponto no meio do mês, ou quem nunca marcou, não vira débito), mas os dias com
registro antes dela continuam listados; tolerância fixa de 10 min no dia; prorrogação após as 5 h da
jornada noturna não entra como noturna; jornada que cruza a meia-noite fica dividida entre os dois dias;
folga compensatória de domingo ou feriado ainda não é registrada, então o domingo trabalhado sai sempre a
100%; convenção coletiva com percentual diferente não é lida (o aviso diz isso). Espelhos emitidos antes da
migration 90 são cópias congeladas e continuam mostrando os totais antigos. **AFD:** a Andreia validou o
arquivo; `afd_leiaute_conferido` continua `false` até a assinatura CAdES (decisão 81) — ligar é decisão do
responsável. **Pendentes:** ~~folga compensatória~~ e ~~débito em dia útil sem escala~~ resolvidos na decisão 84;
medir a emissão de um mês cheio com muitos funcionários (duas leituras de marcações por dia).

## 84. Respostas do responsável sobre o espelho: débito, folga, base legal, HMAC e AFD

**Data:** 13/10/2026. **Decisões do responsável:**
- **Débito:** dia útil sem ponto é débito do funcionário, com ou sem escala ("pode até ocorrer sem escala,
  mas nunca sem ponto"). É a regra da decisão 83, agora confirmada; segue valendo só a partir da primeira
  marcação do funcionário.
- **Folga compensatória (migration 91, painel 3.31.0):** o gestor lança, em Ponto › Ajustes, a folga de um
  domingo ou feriado trabalhado (`app_ponto_folga_compensatoria`). O dia de folga fica abonado inteiro
  (`ponto_abonos.folga_de` aponta o dia trabalhado) e o domingo ou feriado deixa de sair a 100%: vira
  trabalho comum, e só o que passa de 8 h é HE 50% (Lei 605/1949, art. 9º; Súmula 146). A folga fica a até 6
  dias do trabalho (OJ 410 da SDI-1: repouso depois do 7º dia seguido é pago em dobro), em dia que não é
  domingo nem feriado, até 7 dias à frente, uma por domingo ou feriado, e só se houver trabalho no ponto
  naquele dia. Não conta como abono por liberalidade; o espelho mostra a folga e o dia compensado. O motivo
  `folga_compensatoria` entra no catálogo inativo (o funcionário não pede folga pelo app; o gestor lança).
  **Revisão do `seguranca` (aplicada):** a folga precisa ser descanso de verdade — recusada em sábado sem
  expediente, fora do vínculo e em dia com trabalho no ponto; e o espelho só tira o 100% quando a folga já
  aconteceu sem trabalho (folga futura na emissão mantém o 100%, a favor do funcionário; o gestor reemite
  depois). **Folga retroativa (padrão adotado, o responsável pode afrouxar):** folga passada só até 7 dias
  depois, e nunca em mês com espelho já emitido — para uma falta não virar "folga" semanas depois.
- **Base legal da assinatura:** cumprimento de obrigação legal (LGPD art. 7º, II): o registro de horas
  mensal precisa ser assinado pelo empregado. Fecha a pendência da decisão 82.
- **HMAC (migration 91):** o hash da assinatura passa a ser HMAC-SHA256 com chave `ESPELHO_ASSINATURA` no
  Vault, gerada no próprio banco (nunca no repositório). Quem só altera a tabela não consegue refazer o hash
  de uma assinatura. **Limite assumido:** quem lê o Vault (o administrador do projeto Supabase) ainda poderia;
  a defesa contra ele é a cópia assinada que o funcionário baixa. Cada assinatura guarda a impressão da chave
  (`assinatura_chave`, 8 hexadecimais do SHA-256): restauração sem a chave aparece como "chave indisponível",
  nunca como "assinatura não confere". Procedimento de guarda em `docs/operacao.md`. Não havia espelho assinado em nenhum
  ambiente (conferido em 13/10), então nenhuma assinatura antiga deixou de conferir. **Guardar cópia da
  chave fora do Supabase**, como a do cofre: sem ela as assinaturas não conferem mais.
- **AFD:** segue em versão de conferência na produção até a confirmação do responsável; o uso continua na
  homologação.
- **Pendente (P3 do `seguranca`):** `app_ponto_abonar` não trava a linha do funcionário como a folga; um abono e
  uma folga no mesmo dia, ao mesmo tempo, podem duplicar o abono. Corrigir na próxima migration que tocar o abono.

## 85. O ponto é visto por mês e por funcionário

**Data:** 13/10/2026. **Pedido do responsável (validação de setembro):** marcações, espelho de jornada e
ajustes são filtrados sempre pelo **mês** (e pelo funcionário), nunca por um período de dias: o filtro por dia
induz ao erro, e não existe fechamento que cruze meses. O mês corrente vai até hoje. As datas mostram o dia da
semana. **Decisão (painel 3.32.0):** o filtro "De/Até" da página Ponto vira "Mês"; as funções do banco não
mudam (recebem o primeiro e o último dia do mês). **Validação de setembro (roteiro):** marcações, espelho de
jornada e ajustes OK; AFD em análise; emissão, QR e assinatura ainda por testar.

## 86. Cofre das folhas de ponto assinadas, só para o RH

**Data:** 13/10/2026. **Pedido do responsável:** a folha assinada precisa estar à mão numa ação judicial, num
cofre que só os gestores de RH abrem. **Não há restrição da CLT nem da Portaria 671 para o empregador ver a folha
assinada** — ela é dele e precisa ser apresentada em juízo (Súmula 338 do TST: a prova da jornada é do
empregador). O painel já mostrava a folha no botão "Ver"; o que faltava era guarda e acesso de RH. **Decisão
(migration 92, painel 3.33.0):** permissão "Cofre de folhas assinadas (RH)" por nome, dada pelo admin
(`painel_usuarios.rh_folhas`, com histórico, como o "vê atestados" da decisão 56). A folha **assinada** — com a
imagem da assinatura, o IP e o aparelho — só abre para quem tem a permissão; admin e gestor sem ela veem só a
situação ("No cofre do RH"). A folha ainda não assinada continua com admin e gestor. O cofre lista as folhas
assinadas por mês, com **Ver** (imprimir ou salvar o PDF, com o QR e a assinatura) e **Baixar prova**: um arquivo
com os bytes exatos do documento, o SHA-256 guardado e o recalculado, a imagem, a hora UTC, a origem, o HMAC e a
impressão da chave, e se o HMAC confere — para um perito refazer a conta. Cada abertura e cada prova ficam
registradas (`ponto_espelho_acessos`, só inclusão). O documento em si não muda de lugar: continua imutável em
`ponto_espelhos`, com o backup diário cifrado (decisão 51), pelos 5 anos do ponto. **Revisão do `seguranca` (aplicada):** aviso no cofre de que a prova e o PDF têm dados pessoais (guardar só na
pasta do processo, enviar por canal seguro, apagar dos downloads); o aviso de privacidade cobre a extração para
defesa em processo (LGPD art. 7º, VI); a prova não repete o CPF (já está no documento). **Pendentes:** consulta
de quem abriu cada folha (hoje só a contagem); descarte depois dos 5 anos, junto com o resto do ponto.

## 87. "Escala" vira "Programação"; o ponto ganha menu próprio (Gestão de Ponto)

**Data:** 13/10/2026. **Pedidos do responsável (1 e 4; backlog 102 e 103):** a ordem de serviço enviada ao
técnico (dia, hora, local e tarefa) passa a se chamar **Programação** em todo o painel e já nas mensagens do
WhatsApp e da URA. "Escala" fica reservada para a **carga horária** do funcionário (Pedido 2, backlog 104). O
botão azul "+ Nova escala" sai; fica a aba "Nova Programação". O Registro de Ponto sai da Agenda e vira o menu
**Gestão de Ponto**, com abas: Hoje, Marcações, Espelho de jornada, Ajustes e pedidos, Folhas mensais, Cofre
(RH) e AFD (as duas últimas só para quem tem a permissão). **Decisão (migration 93, painel 3.34.0):** só
textos — nenhuma regra, tabela, nome interno ou permissão muda (a tabela continua `escalas`). As 21 funções
do banco com texto ao técnico, ao supervisor ou de erro foram recriadas a partir da definição atual (idêntica
à da homologação, conferida pelo MD5 do corpo) trocando só o que está entre aspas; a marca "Trilha Escala" e
os registros internos ("escala ja respondida") ficam como estão. **Respostas do responsável aos Pedidos 2 e 3**
(escala da empresa, times opcionais, vigência anual, modelos, validação CLT com aceite de risco, limites de HE
pela CLT, alerta crítico no painel e no WhatsApp, limpeza da homologação com carga nova) estão nos itens 104 e
105 do backlog; a implantação é decidida depois desta entrega.

## 88. Escala / Carga Horária: da empregadora, validada pela CLT, com aceite de risco; equipe vira time

**Data:** 13/10/2026. **Pedido do responsável (Pedido 2; backlog 104), respostas de 13/10:** a escala (carga
horária contratual) pertence à empregadora e não se aplica a funcionário de outra; times opcionais, vários por
empresa; prioridade funcionário > time > empresa; vigência com início, anual por padrão; modelos prontos;
validação pela CLT, bloqueando o ilegal e pedindo aceite de risco, assinado no sistema por admin ou gestor, para o
que depende de acordo ou norma coletiva; o campo "equipe" vira time; rodapé dos botões do WhatsApp "Trilha".
**Parecer do `juridico` (decisão 58):** a validação vem da Constituição e da CLT (a Portaria 671 trata do registro,
não dos limites); intervalo de 30 a 59 min só com convenção ou acordo coletivo, nunca individual; turno de
revezamento acima de 8h é bloqueio; o aceite registra a decisão, mas não supre a norma coletiva nem afasta
passivo — e o texto do termo diz isso. **Decisão (migration 94, painel 3.35.0):** tabelas novas `times`,
`cargas_horarias`, `carga_aceites` e `carga_atribuicoes` (RLS sem políticas, acesso só pelas funções). Escala salva
e aceite não mudam (gatilhos); para mudar, cria-se outra escala e atribui-se no lugar, o que preserva o histórico
do que valia em cada data. A validação (`fn_carga_validar`) fica no banco e o painel só mostra a resposta. A
atribuição começa hoje ou depois (não reescreve o passado) e encerra a anterior do mesmo alvo na véspera. O time
é resolvido pelo nome da equipe na empresa do funcionário (gatilho), para a importação e o cadastro continuarem
funcionando como hoje. Cada empregadora ativa recebe a escala da regra atual (44h 6x1, 8h + 4h no sábado), para
nada mudar até alguém atribuir outra. `fn_carga_minutos_dia` dá os minutos contratuais do dia, base do limite de
HE (backlog 105). **Fora desta etapa:** espelho, débito e HE pela escala (etapa 2); aviso de vencimento; menor e
aprendiz e domingo a cada 3 semanas no comércio (o cadastro não tem idade nem setor).
**Revisão do `seguranca` (aplicada):** o papel leitura não vê quem criou nem o termo do aceite (padrão das
migrations 65 e 66; o termo em que a empresa assume o risco é prova do empregador); o termo é montado pelo banco,
o painel mostra exatamente esse texto e devolve os riscos que mostrou — se mudaram, o aceite é recusado; nome de
time sem teto no banco (vem do campo equipe), 60 caracteres no cadastro do time; funcionário não entra em time
inativo; atribuição só muda o fim (de hoje em diante) ou é cancelada; instrumento até 200 caracteres; a escala
inicial segue `jornada_min` e `ponto_jornada_sabado_min`. **LGPD:** entram o nome, o e-mail e o papel de quem
assina o aceite (base: exercício regular de direito, art. 7º, VI, e cumprimento de obrigação legal da jornada,
art. 7º, II) e a jornada contratual e o time do funcionário (execução do contrato, art. 7º, V). Veem admin e
gestor; o leitura vê a escala, sem autor nem termo. Retenção: o aceite e a escala ficam enquanto houver
atribuição e por 5 anos depois do fim da última vigência (prazo prescricional, CF art. 7º, XXIX); o descarte
entra com o do ponto.
**Correção do responsável (13/10), termo da empregadora:** quem aceita o risco é a **empresa**, pelo gestor ou
administrador que assina no painel (o RH), **nunca o funcionário**. O termo é documento interno do empregador: não
aparece no app do ponto nem em mensagem ao funcionário (nenhuma função `ponto_*` lê `carga_aceites`; teste no T40).
Texto reescrito pelo `juridico` como prova trabalhista: fala a empregadora (razão social e CNPJ), "por meio de"
quem assina (nome, e-mail e papel por extenso), registra o alerta e a decisão "sob sua responsabilidade" e evita
confissão desnecessária ("não indicou instrumento" em vez de "não há instrumento"; sai "não elimina passivo"). A
hora vai em horário de Brasília. Riscos apontados: o termo prova a ciência e pode ser exigido em juízo (CPC art.
396); não valida a escala sem norma coletiva; a assinatura eletrônica simples e o hash no próprio banco são
frágeis se contestados (cópia do hash fora do banco, a avaliar); falta confirmar o ato interno que dá ao gestor
poder de representar a empresa nisso (com o Gabriel, item 076).

## 89. O gestor não inclui marcação de ponto

**Data:** 13/10/2026. **Pedido do responsável:** "incluir marcação esquecida" sai de Gestão de Ponto > Ajustes e
pedidos > Novo ajuste — "essa função não pode existir". A marcação esquecida entra só pelo **pedido de ajuste do
funcionário** (app do ponto), que o gestor aprova ou recusa; se o funcionário não pedir, o supervisor **abona** a
falta ou o atraso com justificativa. **Decisão (migration 95, painel 3.35.0):** `app_ponto_ajustar` recusa
`incluir` com essa orientação; continuam desconsiderar marcação errada (inclusive uma inclusão vinda de pedido
aprovado), abono e folga compensatória. As inclusões já lançadas não mudam (ajuste é imutável) e seguem no espelho.
O indicador "Inclusões manuais do gestor" passa a mostrar só o histórico.

## 90. Limite de 2 horas extras pela escala, aceite da empresa na Programação e Alerta Crítico

**Data:** 14/10/2026. **Pedido do responsável (Pedido 3; backlog 105), respostas de 13/10:** limites pela CLT; a base
é a escala do funcionário (ou do time, ou da empresa), e a regra vale para os novos envios, sem mexer no que já foi
enviado; ao enviar uma Programação acima do limite, aceite de risco com justificativa; no ponto, alerta no painel e
no WhatsApp do gestor; em Indicadores, "Alerta Crítico – Funcionário com carga horária excedida". **Esclarecimento do
responsável (14/10):** a empresa pode ter várias escalas; o time tem uma e o funcionário tem uma (é o que a
atribuição com vigência já garante: uma vigente por alvo). **Parecer do `juridico` (decisão 58):** art. 59 limita a
2 h por dia; passar disso só em necessidade imperiosa (art. 61: força maior, serviço inadiável, prejuízo evidente),
até 12 h fora da força maior, com 11 h entre jornadas (art. 66); o termo, interno da empresa, registra o alerta e a
decisão sem confissão desnecessária e diz que a jornada que vale é a do ponto; risco alto se o excesso virar rotina.
**Decisão (migration 96, painel 3.36.0):** `fn_programacao_limite` calcula o dia previsto; `app_criar_escalas` ganha
`p_aceite` (a versão antiga sai, para a chamada não ficar ambígua) e `app_editar_escala` aceita `p.aceite`; o banco
confere o motivo, a justificativa e os excessos que a tela mostrou, e grava `programacao_aceites` (texto, SHA-256,
assinante; imutável). `app_substituir_tecnico` recusa quando o novo técnico passaria do limite. No ponto,
`fn_ponto_jornada_dia` passa a dar `contratual_min`, `he_escala_min` e `limite_min`, e o alerta `he_acima_limite`
conta pela escala; `he_min` (pagamento) continua na jornada padrão até a etapa 2. `fn_ponto_avisar` manda ao
supervisor o Alerta Crítico com o texto do `juridico` (só o primeiro nome, sem motivo). `app_carga_excedida` alimenta
os Indicadores. **Efeito na regra de hoje:** o sábado passa a contar 4 h de jornada (antes, 8 h fixas para o aviso
de HE), então o aviso sai a partir de 6 h no sábado, como manda a escala 44h 6x1.
**Revisão do `seguranca` (aplicada):** `programacao_aceites` sem chave estrangeira para Programação, técnico e
empresa (o termo guarda data, nome e excesso), para a Programação e o técnico continuarem removíveis; Programação de
teste pede o aceite, mas não gera termo; criação e edição travam por técnico e dia (duas ao mesmo tempo não passam
juntas do limite); o Alerta Crítico calcula a jornada só nos dias com marcação ou ajuste; a tela pede que a
justificativa não traga motivo de saúde, afastamento ou dado pessoal; a lista de termos vai até 62 dias. O Alerta
Crítico é a exceção pedida pelo responsável à regra da decisão 78 (Indicadores sem nome): mostra o funcionário,
como já mostram as telas do ponto ao papel leitura; o leitura não vê os aceites nem os termos. **LGPD:** o termo
guarda o nome do funcionário e o nome, o e-mail e o papel de quem assina, mais a justificativa em texto livre.
Finalidade: prova de gestão da jornada pela empregadora (CLT arts. 59 e 61). Base: art. 7º, II (obrigação legal) e
VI (exercício regular de direitos). Veem admin e gestor. Retenção: 5 anos, mais o prazo de uma ação em curso;
descarte junto com o do ponto. **Pendências:** concorrência com outras escritas na mesma Programação; fuso por
empresa no "hoje" do Alerta Crítico (antes do segundo cliente, backlog 074); aceite na importação em lote.

## 91. Espelho de ponto pela escala do funcionário (etapa 2 do backlog 104)

**Data:** 14/10/2026. O espelho mensal (débito, hora extra a 50% e a 100%) passa a usar a jornada de cada dia na
escala vigente do funcionário, como já faz o limite de HE (decisão 90). **Parecer do `juridico` (decisão 58; textos
legais não conferidos no Planalto nesta sessão):** dia de trabalho da escala: débito = jornada do dia − (trabalhado
+ abonos) e HE 50% = trabalhado − jornada, com a tolerância de 10 min (CLT art. 58, § 1º); o descanso semanal
remunerado (DSR) trabalhado paga 100% (Lei 605/49, art. 9º; Súmula 146 do TST), salvo folga compensatória (decisão
84); outra folga da escala trabalhada (ex.: sábado na 5x2) é HE 50%; domingo que a escala marca como trabalho é dia
normal; feriado não trabalhado não é débito e trabalhado paga 100%; na 12x36, DSR e feriados já são compensados
(CLT art. 59-A, parágrafo único) e só o que passa do plantão é HE 50%. **Decisão (migration 97, painel 3.37.0):** a
escala ganha `dsr_dia` (qual folga é o DSR; o domingo quando é folga — escolhido na tela); `fn_carga_dia` dá a
jornada do dia e se é DSR; `fn_ponto_espelho_conteudo` usa isso e mostra, por dia, a jornada, a escala e o tipo de
repouso (DSR, folga, feriado), e no cabeçalho as escalas do mês. Sem escala atribuída vale a regra de antes (8 h de
segunda a sexta, 4 h no sábado, domingo de repouso), e a "Jornada padrão" atribuída na migration 94 é a mesma regra:
**setembro conferido igual para os 13 funcionários da homologação**, então ninguém perde valor hoje (risco do art.
468 da CLT apontado pelo `juridico`). Espelho já emitido não muda (conteúdo congelado). **Riscos e pendências
registrados:** escala diferente de 8 h ou 12x36 precisa de acordo escrito ou convenção por trás (a escala guarda o
instrumento no aceite, decisão 88); antes de atribuir a alguém uma escala que tire 100% ou 50% que ele recebia,
listar quem perde valor (art. 468); **revisão do `seguranca` (aplicada):** a 12x36 só é atribuída a um funcionário
(a alternância é de cada um) e com entrada que faz o plantão terminar no mesmo dia (o plantão que vira a noite ainda
é contado por dia de calendário); feriado não trabalhado não é débito, nem na 12x36; a trava da escala sai e volta
num único comando na migration. Outubro também conferido igual na homologação, com a "Jornada padrão" atribuída aos
13 funcionários. Pendências do `seguranca` (P3): aviso ao atribuir escala que reduz HE de quem a recebe (art. 468);
check no banco do DSR em folga; sábado da escala 6x1 sem marcação também é abonado enquanto
`ponto_sabado_sem_expediente_abona` estiver ligado (decisão do responsável); reemitir espelho não assinado de mês
fechado gera versão nova (o conteúdo ganhou campos); DSR fixo no revezamento; intervalo indenizado na 12x36, adicional de domingo da convenção e alerta de 7
dias seguidos sem folga ficam para depois; os Indicadores (decisão 78) ainda calculam a HE do conjunto pela regra
de antes.


## 92. Homologação com painel publicado próprio

**Data:** 14/10/2026. **Decisão do responsável:** a homologação ganha endereço público fixo, sem depender da máquina
local: https://infoxtec-escalas-homologacao.vercel.app. **Como:** segundo projeto na Vercel, no mesmo repositório
(Root Directory `web`), publicando a `main` com as variáveis da homologação. Preferido a um branch `homologacao` no
projeto da produção, que exigiria manter o branch atualizado a cada merge e desligar a proteção dos previews. **Efeitos:**
a função `documento-ocr` aceita esse endereço (e o painel local) só quando roda no projeto da homologação ou no
Supabase local — falha fechada, por sugestão do `seguranca`; o login da homologação tem o
endereço novo nas Redirect URLs. **Limites:** a homologação continua sem segredos da Evolution e da Twilio e sem o
`cron.sql` (sem WhatsApp, sem login do funcionário por código); só dados fictícios. O plano gratuito da Vercel segue
com a ressalva de uso comercial (decisão 75): demonstração a cliente entra na decisão de migrar para o Cloudflare
Pages. **Pendente:** conferir se as variáveis de **Preview** do projeto da produção apontam para a homologação (fase 1
de `docs/fluxo-de-desenvolvimento.md`); se apontarem para a produção, os previews de PR usam o banco real
(achado médio do `seguranca`, prazo: antes do próximo PR com preview). **Resolvido em 14/10:** o responsável rodou
`scripts/vercel-preview-homologacao.mjs`; no projeto `web`, as variáveis da produção ficaram só em Production e as de
Preview apontam para a homologação; o token usado foi revogado e o script saiu do repositório. **Revisão do `seguranca`:** sem achado alto;
produção sem mudança de origem; cadastro público da homologação desligado a confirmar.

## 93. Indicadores pela escala de cada funcionário (fim da etapa 2 do backlog 104)

**Data:** 14/10/2026. A aba **Indicadores** (decisão 78) contava hora extra e saldo pela jornada fixa (8 h nos dias
úteis, 4 h no sábado), enquanto o espelho (decisão 91) e o Alerta Crítico (decisão 90) já contam pela escala. Com a
carga geral da homologação, o mesmo mês dava 5.380 min de hora extra nos Indicadores e 1.521 min somando os espelhos:
o plantão de 11 h da 12x36 virava 3 h extras por dia. **Decisão (migration 98, painel 3.38.0):** os Indicadores usam a
jornada do dia na escala, com as mesmas regras do espelho (feriado não devido, salvo o plantão da 12x36; folga e DSR
inteiros; 12x36 só acima do plantão; sem escala, a regra de antes); "semanas acima de 44 h" deixa de contar a 12x36.
Ficam em minutos de relógio, sem a hora noturna reduzida — o valor a pagar é o do espelho. Conferido na homologação:
a soma por funcionário dá o total do painel e bate com o espelho, salvo 1 min de hora noturna reduzida.
**Revisão do `seguranca`:** sem achado médio ou maior; o papel leitura não vê dado novo (só agregados). Pendências P3:
`jornada.escalas` conta pelo nome (duas empregadoras com escala de mesmo nome contam 1; contar pelo id quando
`fn_carga_dia` o devolver); `fn_carga_dia` sem escala resolve a atribuição duas vezes (levar a regra padrão para
dentro dela na próxima migration da área).

## 94. WhatsApp de verdade na homologação, com instância e números de teste

**Data:** 14/10/2026. **Pedido do responsável:** testar pelo WhatsApp todas as funções na homologação — parte
crítica do sistema. Até aqui a homologação não tinha os segredos da Evolution nem o agendador, justamente para nenhum
teste mandar mensagem real. **Decisão:** a homologação ganha **instância própria** na Evolution da Oracle
(`trilha-homologacao`, outro número, em `https://163-176-68-206.sslip.io`) e agendador próprio
(`supabase/setup/cron-homologacao.sql`, as mesmas tarefas da produção). A regra passa a ser: **nunca o token da
instância da produção (`infoxtec`) nem os segredos da Twilio** na homologação, e nunca o `cron.sql` da produção.
A **chave global** da Evolution não vai para nenhum Vault (abre todas as instâncias): fica só no servidor.
**Proteções (migration 99, por achado alto do `seguranca`):** na homologação, só a lista `telefones_homologacao`
libera envio — a marca de técnico de teste deixou de liberar, porque se edita no painel e o painel da homologação é
público; `fn_evo_post` falha fechada: o caminho precisa terminar na instância configurada, a homologação só fala pela
`trilha-homologacao`, a produção nunca por ela, e na homologação mensagem sem destinatário é recusada; o
`webhook-evolution` confere a mesma regra ao baixar mídia. Ligação automática desligada (`ligacao_ativa = false`,
sem Twilio; a ligação também passa pela trava); número separado, então um engano não sai pelo número oficial.
**Revisto em 13/11 (decisão 137):** o "número separado" não se manteve. O QR da instância foi lido pelo celular do
número oficial, e a homologação recebeu dados da produção desde ao menos 13/10 (incidente de 12/11). A separação agora
é conferida pelo banco a cada evento (migration 153).
**Travas dos scripts:** a regressão recusa banco com tarefa ativa no pg_cron (na homologação, pausar o agendador
antes: o T7 trava as marcações até o fim); a demonstração aceita pg_cron só com `ambiente = homologacao`, o
`webhook_url` e a instância da homologação. **LGPD:** quem testa é da equipe e concordou; o telefone fica em
`tecnicos` e `config` da homologação; quem escrever para o número de teste deixa telefone e texto em
`webhook_eventos` (retenção do `limpeza-logs`); o número não é divulgado; ao fim dos testes os telefones voltam a ser
fictícios. **Risco aceito:** a instância de teste roda no mesmo servidor da produção (um laço de envio na homologação
pesaria nela). **Pendências P3:** comparação do token do webhook em tempo constante. **Configuração:**
`supabase/setup/homologacao-whatsapp.sql` (instância, webhook, números liberados, três funcionários da carga geral
com o telefone de quem testa) e os segredos `EVOLUTION_API_KEY` e `WEBHOOK_TOKEN` da instância de homologação no
Vault. **Achado:** o `evolution_url` da homologação ainda apontava para o servidor de terceiros `evo.vluma.com.br`
(`31.97.86.173`), de antes da Evolution própria (decisão 43); a configuração nova o substitui. O servidor é de
terceiros: não cabe a nós desligá-lo, e o aparelho da empresa já foi desconectado dele em 30/09 (backlog 073).

## 95. WhatsApp sem prévia de link

**Data:** 14/10/2026. **Problema:** na homologação, o espelho de ponto enviado para assinatura não chegou a nenhum dos
números de teste, embora a Evolution respondesse 201. Pelos avisos de entrega em `webhook_eventos`, as mensagens com
link ficaram só no aceite do servidor do WhatsApp (`SERVER_ACK`), sem `DELIVERY_ACK`; as sem link, no mesmo número e
minutos antes, chegaram e foram lidas. Teste controlado no número de quem testa: sem link, entregue e lida; com link e
prévia, não entregue; com link e `linkPreview = false`, entregue e lida. **Decisão:** `fn_evo_post`, único ponto de
saída de WhatsApp, manda todo `sendText` com `linkPreview = false`, salvo quem pedir a prévia de forma explícita
(migration 100). O link continua clicável; só some o cartão de prévia. Vale para a produção, que usa a mesma Evolution:
lá o espelho com link também corre o risco de não chegar. **Achado junto:** na homologação, `app_url` (link do app do
ponto nas mensagens) e `voz_url` apontavam para a produção; passaram a apontar para a própria homologação em 14/10, e
o `supabase/setup/homologacao-whatsapp.sql` já grava os dois.

## 96. Validação antes do fechamento da folha, fechamento num clique e logotipo no espelho

**Data:** 14/10/2026. **Pedido do responsável:** fechar a folha num clique, mas antes ver, num painel separado e por
funcionário, o que falta registrar ou justificar; e o logotipo da Infoxtec na folha de ponto. **Problema:** o
fechamento era só emitir e enviar os espelhos, sem conferência: dia sem marcação virava falta sem ninguém olhar, pedido
pendente não segurava a emissão (e o espelho assinado não se reemite), não havia registro de quem aceitou as faltas, e a
emissão de todos numa chamada passava do limite de 8 s com uns 6 funcionários. **Decisão:** `fn_ponto_folha_pendencias`
aponta, por funcionário e mês, o que **bloqueia** (pedido aguardando decisão, marcação incompleta) e o que **precisa de
confirmação** (dia devido pela escala sem marcação nem abono, que sai como falta descontada). A regra fica no banco:
`app_ponto_emitir_espelhos` recusa quem tem bloqueio e, sem `p_confirmar_faltas`, quem tem falta sem justificativa; toda
emissão grava em `ponto_folha_fechamentos` (imutável) quem fechou e quais faltas confirmou; `app_ponto_fechar_folha`
fecha um funcionário por vez por esse caminho. O papel leitura vê a validação sem o e-mail de quem fechou (revisão do
`seguranca`, dois achados médios corrigidos no mesmo pacote). O painel ganha a aba
**Fechamento da folha** (`app_ponto_validar_folha`): cartões por situação, a lista do que falta e um botão que fecha um
funcionário por chamada (cabe no limite de tempo) e envia os links no fim. A aba Folhas mensais fica para consulta,
reenvio e impressão. **Logotipo:** `empresas.logo` guarda o nome de um logotipo publicado com o painel
(`LOGOS_EMPRESA`); entra congelado no espelho, em `empregador.logo`, na emissão; a Infoxtec (CNPJ 04.309.223/0001-96)
sai com o dela nos dois ambientes pela própria migration. **Fora do escopo, para o backlog:** travar a competência
depois de fechada (hoje, ajuste depois do fechamento gera nova versão enquanto o funcionário não assinou); validação
acima de uns 100 funcionários passa de 8 s e vai precisar de paginação ou cálculo por empresa. Roteiro:
`docs/roteiro-fechamento-folha.md`.

## 97. Checagens mínimas para aprovar o fechamento da folha

**Data:** 14/10/2026. **Pedido do responsável:** antes de aprovar o fechamento, conferir (1) dia normal sem ponto,
registro faltando, intervalo mínimo e registro duplicado; (2) justificativa em aberto; (3) se abonos e HE foram
calculados devidamente; (4) dia normal sem justificativa; (5) chamar de **Falta injustificada** o dia sem registro e sem
pedido em aberto; (6) o dia de atestado sair na folha como **Abono - Atestado**; e criar regras próprias que deixem o
fechamento mais eficiente, seguro e confortável. **Decisão (migration 102, painel 3.41.0):** duas classes de pendência.
**Bloqueia** (não fecha até resolver): pedido aguardando aprovação; marcação faltando; marcação duplicada (o mesmo tipo em
seguida, ou duas a menos de 3 min). **Confirmar** (fecha com a confirmação de quem fecha, que fica registrada com as
ocorrências em `ponto_folha_fechamentos.ocorrencias_confirmadas`): falta injustificada; intervalo abaixo do mínimo ou
jornada sem intervalo; hora extra acima de 2 h no dia; descanso entre jornadas abaixo de 11 h; abono do dia inteiro em dia
com marcação (abono e trabalho somados por engano). Dia coberto por pedido em aberto não é falta injustificada: é o
pedido que bloqueia. Para o item 3, a **Prévia** mostra, antes de fechar, o espelho exatamente como será emitido (HE 50%
e 100%, noturno, débito, abonos), sem registro nem QR. **Espelho:** cada abono diz de onde vem — Atestado (todo motivo de
saúde, sem detalhe, LGPD e decisão 56), Licença legal (CLT art. 473), Convocação legal, Folga compensatória, Justificativa
aprovada ou Abono da empresa; o texto livre do gestor não vai ao espelho. O dia sem registro nem abono sai como **Falta
injustificada**. **Regras próprias:** a confirmação vale para todas as ocorrências amarelas e fica registrada; a prévia
evita reemissão; o fechamento repetido sem mudança não gera versão nova; o painel diz o que fazer em cada linha. **Revisão do
`seguranca`:** a pendência de pedido em aberto não leva o código do motivo (de saúde é dado sensível, e a validação é
aberta ao papel leitura); a confirmação leva a quantidade de ocorrências vistas e, se apareceu ocorrência nova desde a
validação, o fechamento devolve para conferir de novo. **Efeito conhecido:** o espelho ainda não assinado que tem abono
sai em versão nova no próximo fechamento (o rótulo do abono muda o conteúdo), com novo número de registro.

## 98. Token do webhook trocado pelo próprio sistema, sem trabalho manual

**Data:** 15/10/2026. **Pedido do responsável:** nem ele nem o cliente trocam token da Evolution à mão, nunca; a T09
(troca manual do token que já esteve na URL) sai da sprint. **Análise (`seguranca`):** a proposta de proxy com mTLS ou
token de minutos na frente da Evolution não se aplica — o `pg_net` não apresenta certificado, os IPs de saída do Supabase
não são fixos e um token de minutos só muda de lugar o segredo de longa duração; a outra metade da proposta (cliente nunca
vê chave, instância própria por QR no painel, chave global só no servidor) já é o modelo (decisão 94). **Decisão
(migration 103):** o banco troca o `WEBHOOK_TOKEN` sozinho. Gera o novo, guarda o atual como `WEBHOOK_TOKEN_ANTERIOR`
(aceito por 15 minutos, então nenhuma mensagem é recusada na transição), reaponta o webhook da instância com o novo no
cabeçalho pelo `fn_evo_post` e, na vigia do motor (a cada 5 minutos, sem agendamento novo), confere a resposta da
Evolution: deu certo, apaga a resposta guardada (ela repete o token) e, vencida a janela, apaga o anterior; deu errado,
volta sozinho ao token anterior, reaponta o webhook para ele e avisa o suporte, sem nova tentativa por um dia. A primeira
troca acontece na primeira passada depois da migration (é a T09) e as seguintes a cada `webhook_token_dias` (90).
Histórico em `webhook_token_trocas`, sem o valor do token. A `webhook-evolution` deixa de aceitar token na URL (T14 e
T15). **Revisão do `seguranca`** (3 médios corrigidos no mesmo pacote): trava contra duas trocas ao mesmo tempo (trava de
sessão e índice único); o anterior segue aceito enquanto a troca não é confirmada, e a janela de 15 minutos conta da
confirmação; aviso ao suporte, no máximo um por dia, quando a troca falha ou não consegue rodar, e nenhuma troca nova
enquanto uma volta ao anterior estiver falhando. Também: `fn_segredo_gravar` só grava os dois tokens do webhook,
`webhook_url` com parâmetros é recusada e a comparação é por resumo SHA-256. **Princípio:** rotação é resposta a exposição
e higiene automática, nunca tarefa de calendário de uma pessoa.
**Fora daqui:** restringir o `/manager` da Evolution no Caddy (SEG-16), no servidor da Oracle, e o token da URA na URL
pela assinatura da Twilio (SEG-05).

## 99. Um só consultor jurídico, com o método do consultor jurídico-operacional

**Data:** 15/10/2026. **Pedido do responsável:** avaliar a inclusão de uma persona de "consultor
jurídico-operacional" (trabalho, folha, eSocial, SST, LGPD e ponto). **Parecer do `po`, do `cto` e do
`seguranca`, unânime:** não criar persona nova — cerca de 70% repete o `juridico` (decisão 58), e duas
personas jurídicas dariam pareceres conflitantes sem dono para desempatar. **Decidido:** o `juridico`
(`.claude/agents/juridico.md` e `.dsh/skills/juridico/`) incorpora o método do prompt — classificação de
cada afirmação pela natureza da fonte, rótulos de pendência (dados ausentes, pendência bloqueante,
validação profissional), "preservar o fato" (não restringir, não marcar automaticamente, correção como
registro novo; GPS não prova trabalho), itens de LGPD (finalidade e prazo por dado, revisão humana de
decisão automática, prazo da ANPD em incidente) e a lista de julgamentos a acompanhar. **Papel:** o parecer
é insumo, não requisito; o `po` transforma em critério de aceite, o `cto` decide arquitetura e escopo, o
`seguranca` revisa a aplicação de LGPD e o responsável aceita o risco. **Fora do produto:** folha de
pagamento, rubricas, eSocial, DCTFWeb e FGTS Digital — o Trilha entrega espelho, AFD e AEJ à folha do
contador; módulo de folha só com cliente pedindo, com a Andreia (item 077). **Pendências levantadas:**
avaliar, antes do enquadramento como REP-P, a recusa de marcação sem localização e durante afastamento
(decisão 60) contra a regra de não restringir a marcação; roteiro de incidente com prazo da ANPD e RIPD da
localização e do cofre (`seguranca`); vigência nos valores de `ponto_motivos` e das escalas (`cto`).

## 100. Critérios de inconsistência do ponto, intervalo e hora extra com aprovação

**Data:** 16/10/2026. **Decisão do responsável**, sobre proposta revisada pelo `juridico` e pelo `po`:
1. **Registros mínimos no fechamento da folha:** até 4 h, 2 registros; de 4 a 6 h, o par de intervalo de
   15 min; acima de 6 h, o par de 1 h. Sem o par, o funcionário fica em "Ajustar antes de fechar" e o
   espelho não é emitido; a marcação do dia a dia nunca é travada. Opção por empresa "exige registro do
   intervalo" (aba Empresas), ligada na Infoxtec; desligada para quem usa pré-assinalação (CLT art. 74, §2º).
2. **O gestor nunca cria marcação, em nenhuma hipótese** (reforça a decisão 89). Ele aprova ou reprova o
   pedido de ajuste ou a justificativa enviados pelo funcionário, ou **abona o período ou o intervalo**, que
   conta como hora abonada, sem criar marcação; qualquer abono do gestor no dia libera a trava do intervalo (o gestor
   responde pelo abono, com motivo). A referência a "incluir" sai do sistema (ação morta em
   `app_ponto_ajustar` e textos). No dia seguinte, o funcionário recebe "faltou registrar o intervalo de
   DD/MM, peça o ajuste".
3. **Hora extra com aprovação do gestor:** o início de HE ou já vem programado pelo gestor na Programação,
   ou, quando o funcionário registra o início, vai na hora ao gestor para aprovar ou reprovar; aprovada, o
   funcionário recebe "HE aprovada". **Limite legal (Portaria MTP 671/2021, art. 74, III, a conferir no
   DOU):** a aprovação é da hora extra, nunca da marcação — o registro do início e do fim entra sempre, sem
   autorização prévia, e a reprovação não apaga a marcação nem o tempo trabalhado; HE reprovada aparece ao
   gestor como ocorrência no fechamento.
4. **Intervalo de 1 h** para jornada de 44 h ou 40 h semanais (acima de 6 h por dia). Registro abaixo de
   1 h gera alerta ao funcionário e ao gestor; a volta nunca é impedida. O comprovante da saída para o
   almoço informa "retorno a partir de HH:MM"; a mensagem da volta antecipada é informativa, com motivo
   opcional, sem "confirma?". Redução a 30 min só com cláusula da convenção coletiva (art. 611-A, III).
5. **Ressalva do `juridico`:** abonar o intervalo não equivale a intervalo gozado; se o funcionário
   trabalhou no intervalo, segue devida a indenização do tempo suprimido (+50%, art. 71, §4º). Validar com o
   Gabriel (item 076) o art. 74 da Portaria 671 e a convenção da Infoxtec.
**Pacote:** um, tamanho M, depois da T12 e do fechamento de maio do Renato; PR até 23/10.
6. **Prazo do abono (16/10, responsável):** o abono vale enquanto o espelho do mês não foi assinado pelo funcionário,
   no lugar do limite de 62 dias (migration 105). Estorno de abono e "desconsiderar marcação", que são contra o
   funcionário, seguem com 62 dias, ou depois disso só em mês com espelho emitido e ainda não assinado (revisão do
   `seguranca`: mês sem espelho não fica aberto para sempre). Depois da assinatura, o mês não muda (decisão 82).

7. **Hora extra com aprovação (16/10, responsável; migration 106, painel 3.44.0):** aprovação pelo WhatsApp (botões
   Aprovar e Reprovar aos supervisores da empresa) e pelo painel (aba Ajustes e pedidos); a Programação do dia que cobre
   o horário do início autoriza sozinha. HE aguardando decisão **bloqueia** o fechamento; HE não autorizada sai para
   confirmar, com o tempo trabalhado no espelho (a reprovação não apaga marcação nem hora).

## 101. Repositório fechado só para colaboradores (decisão E da sprint)

**Data:** 17/10/2026. **Decisão do responsável:** o repositório `infoxtec/infoxtec-escalas` deixa de ser público e
passa a privado, visível só aos colaboradores. **Por quê:** a documentação descreve a topologia, as defesas e as
regras do produto, que passa a ser vendido. **A mudança é do responsável** (Settings → General → Change
visibility). **Risco a conferir logo depois (CTO e infra-bd):** a publicação do painel pela Vercel no plano Hobby a
partir de repositório privado de organização; fazer um merge pequeno e ver se a Vercel publica. Se não publicar,
voltar a público na hora e decidir entre a Vercel paga e outra hospedagem (etapa 17). CI e backup no GitHub Actions
seguem funcionando (o limite de minutos do repositório privado passa a contar). Depois de fechar, rodar a varredura
de segredos no histórico.

## 102. Persona engenheiro-saas no time (decisão F da sprint)

**Data:** 17/10/2026. **Decisão do responsável**, contra a recomendação do time de adiar: o time ganha o
**engenheiro de plataforma SaaS** (`.claude/agents/engenheiro-saas.md` e `.dsh/skills/engenheiro-saas/`), com as
boas práticas para gerir um produto que vai incorporar módulos novos e servir muitas empresas. **Responde por:**
multiempresa com isolamento testado (teste de vazamento entre empresas no `regressao.sql`), módulos e planos por
cliente, configuração por empresa, entrada e saída de cliente (provisionamento, exportação, exclusão LGPD), cotas e
vizinho barulhento, custo por cliente, mudança sem parada (expandir e contrair), SLO e recuperação por cliente.
**Divisão com o CTO** (a sobreposição que motivava o adiamento): o engenheiro-saas desenha e mede a prontidão SaaS;
o CTO decide a arquitetura e registra; havendo divergência, os dois pareceres vão ao responsável. O infra-bd segue
operando e medindo. **Primeira tarefa:** apoiar o CTO na estimativa da multiempresa (decisão 76, até 30/11).

## 103. Consulta ao advogado sobre o REP-P (decisão G da sprint)

**Data:** 17/10/2026. O parecer do Gabriel (item 076) ainda não foi pedido. O Claude redigiu a consulta
(`Consulta-REP-P-Trilha-Ponto-v3.docx`, entregue ao responsável; não fica no repositório). A v1 tinha 24 perguntas; a
pedido do responsável, o `juridico` respondeu ou sugeriu o que não precisa de advogado e ficou só o vital: **6
pareceres** (V1 "uso exclusivo" do REP-P num módulo da plataforma, V2 recusas de marcação no afastamento e sem
localização, V3 responsabilidade do Atestado Técnico, V4 valor da assinatura do espelho e correção depois dela, V5
abono do intervalo pelo gestor, V6 contrato controlador e operador) e **6 confirmações de sim ou não** (canais,
código de contingência, assinaturas CAdES e PAdES, base legal da localização, CPF no comprovante, frase comercial).
**v3 (17/10), conferida no texto oficial** compilado em 21/07/2026 (`docs/legislacao/`, `legal.md` §8): saíram as
confirmações respondidas pelo texto (padrões de assinatura e CPF no comprovante) e entrou o **V7** (WhatsApp e ligação
como coletores, diante do relógio com segundos do Anexo IX, item 3); ficam 7 pareceres e 4 confirmações. Prazo
pedido: primeira resposta até 31/10, com prioridade para V1, V2 e V7. **Achados para o PO** (confirmados no texto
oficial): o comprovante legal do REP-P parece exigir PDF assinado em PAdES com hash
da marcação e número do INPI (arts. 79 e 80), o que a mensagem do WhatsApp não é; e a lei não obriga o funcionário
a assinar o espelho, o que pede revisar a base citada na decisão 84 e no aviso de privacidade.
**Consequência:** a avaliação de 30 dias (088) só ganha data com o parecer; `docs/modulo-registro-de-ponto/legal.md`
§2 aponta para a consulta.
**v4 (25/10), ainda não enviada:** atualizada com as decisões 104 a 108 e 111. No resumo, entram o espelho em PDF
assinado, o comprovante em PDF a cada marcação, o fechamento do mês em 10 dias e a plataforma com vários clientes.
V1 passa a perguntar se o mesmo registro e a mesma instalação servem a vários empregadores. V4 pergunta pelo
fechamento automático e pela correção por nova versão do espelho. V6 inclui a conta com vários CNPJs e o canal próprio
por cliente. A confirmação nova, C4, trata do aviso "CPF não encontrado" (decisão 111). Ficam 7 pareceres e 5
confirmações.

## 104. Espelho com todas as exigências do art. 84 e PDF assinado entregue ao funcionário

**Data:** 17/10/2026. **Pedido do responsável:** "inclua todas as exigências da portaria no documento que será assinado
pelo funcionário; o PDF ficará guardado no sistema como conferido e assinado, e o funcionário recebe no WhatsApp e pela
web uma cópia assinada e validada pela empresa." **Como (migration 107, Edge Function `espelho-pdf`, painel 3.45.0):**
- **Art. 84 completo** (texto conferido na compilação de 21/07/2026): CEI/CAEPF/CNO do empregador quando houver e
  endereço (I); nome, CPF, admissão e cargo/função (II); emissão e período (III); horário e jornada contratual de cada
  escala (IV); marcações registradas e tratadas, com o intervalo pré-assinalado quando a empresa não exige o registro
  (V); duração da jornada com a hora noturna reduzida (VI). Espelhos já emitidos não mudam: o conteúdo é congelado.
- **PDF no servidor**, depois da assinatura: montado do conteúdo congelado, com a assinatura desenhada, o QR e o **selo
  de validação da empresa** (registro, SHA-256 do conteúdo, selo HMAC da assinatura e conferência pública, que passa a
  mostrar o SHA-256 do PDF). Guardado em `ponto_espelho_pdfs`, imutável, com a guarda do ponto.
- **Entrega:** o PDF vai ao WhatsApp do funcionário como documento e fica para baixar no app (só o dele) e no cofre do RH
  (com a permissão e registro de acesso). **Proteção do CPF no WhatsApp (revisão do `seguranca`):** o arquivo só vai ao
  número que acabou de se provar do funcionário — a assinatura exige login com código enviado a esse WhatsApp; se o
  login foi pelo código de contingência do gestor, vai só o aviso, e o PDF fica no app. Pedido que não volta é refeito
  pela tarefa `espelho-pdf` do agendador (até 5 vezes, de 5 em 5 min). Tabela protegida também contra `truncate`; PDF de
  até 1 MB; a Edge Function limita o corpo, tem prazo nas consultas e recusa token fora do formato sem ir ao banco.
- **Limite assumido:** a validação da empresa hoje é o selo do sistema (hash e HMAC conferíveis), não a assinatura
  digital ICP-Brasil. O art. 88 pede PAdES com certificado ICP-Brasil para os documentos do REP-P; ela entra num ponto
  só da função (`assinarComCertificado`) quando a Infoxtec tiver o e-CNPJ (item 078). O comprovante de cada marcação
  (arts. 79 e 80) é outro documento e continua pendente.
- **Crescimento:** cerca de 20 a 60 KB por espelho dentro do banco (um por funcionário por mês); medir junto com o cofre
  (reunião de 17/10, infra-bd).

## 105. Comprovante de cada marcação em PDF e pedido com o tipo trocado barrado

**Data:** 17/10/2026. **Pedido do responsável** (próxima etapa depois da 104). **Comprovante (Portaria 671, arts. 79 e
80, texto conferido):** a cada marcação, o app oferece o PDF com título, NSR, empregador, local, nome e CPF completos,
data e hora com segundos, nº do INPI (vazio até o registro, item 078) e SHA-256 da marcação, para as últimas 48 horas
(migration 110, painel 3.46.0). O PDF é montado no aparelho a partir dos dados do banco; a mensagem do WhatsApp continua
sendo aviso, com o CPF mascarado. **Falta para cumprir o art. 80, I:** a assinatura PAdES do desenvolvedor (arts. 86 e
88), que pede o e-CNPJ e leva a montagem para o servidor (como a `espelho-pdf`). **Pedido com o tipo trocado:** saída ou
volta do almoço que já existe no dia é recusada com a dica do tipo certo — o erro que travou setembro do Renato no
teste de 17/10. **Revisão do `seguranca`:** o app busca só a marcação pedida; o PDF não fica no servidor e, baixado, fica
sob controle do funcionário (CPF completo por obrigação legal, art. 79; LGPD art. 7º, II); `pdf-lib` 1.17.1 sem versão
nova desde 2021, sem vulnerabilidade conhecida e carregada só sob demanda — revisar a dependência quando a assinatura
PAdES for para o servidor.

## 106. O mês fecha na assinatura ou 10 dias depois da emissão; a assinatura é ciência, não obrigação

**Data:** 17/10/2026. **Proposta da reunião de 17/10 (PO e `juridico`), executada a pedido do responsável.** O art. 84
da Portaria 671 (texto conferido) não exige a assinatura do empregado. Com a decisão 100.6 (abono até a assinatura),
o mês de quem nunca assina ficaria aberto para sempre. **Regra (migration 111):** o mês fecha na assinatura ou
`ponto_espelho_prazo_dias` (10) dias depois da emissão, o que vier primeiro; depois disso não cabe abono, estorno,
desconsideração nem decisão de HE, e a assinatura continua possível como ciência. O WhatsApp do envio avisa o prazo.
**Base legal da assinatura corrigida:** a decisão 84 citava obrigação legal (LGPD art. 7º, II), porque o registro
"precisa ser assinado"; passa a exercício regular de direitos (art. 7º, VI), para provar a ciência em processo. O aviso
de privacidade foi corrigido. A confirmação fica com o Gabriel (pergunta V4 da consulta, decisão 103). **Revisão do `seguranca`:** a mensagem traz a
data exata do fechamento; valor inválido no prazo cai no padrão. **Limite assumido:** se o conteúdo do espelho mudar
depois do prazo (escala ou feriado corrigidos), o gestor pode emitir nova versão, que reinicia o prazo — é a única forma
de corrigir o documento, e fica registrada como nova versão.

## 107. Aviso só ao supervisor da mesma empresa (revisão da decisão 69)

**Data:** 17/10/2026. **Reunião de 17/10 (prontidão SaaS), executada a pedido do responsável.** A decisão 69 deixava o
supervisor sem empresa receber os avisos de todas, "enquanto houver uma só empregadora". Com mais de um cliente, isso
vaza nome de funcionário e escala entre empresas. **Regra (migration 112):** supervisor só recebe aviso de funcionário da
própria empresa; sem empresa, não recebe aviso de funcionário de empresa (o Checklist aponta o cadastro). Funcionário
sem empresa continua avisando todos os supervisores, para nenhum alerta se perder até o cadastro ser corrigido; alerta
de sistema (motor parado) segue para todos. O responsável conferiu os supervisores da produção com empresa em 17/10.
A decisão de HE pelo botão também exige a mesma empresa: supervisor sem empresa não decide (revisão do `seguranca`).
**Também decidido:** o ponto não restringe o local à empresa — é eletrônico com geolocalização (item da ata descartado).


## 108. Multiempresa: o cliente da plataforma é `contas`

**Data:** 24/10/2026. **Decisão do responsável** ("aprovo tudo"), sobre a estimativa do engenheiro-saas revisada pelo CTO
(`docs/multiempresa-estimativa.md`; cumpre a decisão 76). O cliente da plataforma é `contas`, acima de `empresas`; a conta
pode ter várias empregadoras e a mesma pessoa pode estar em duas contas. Todo dado de cliente leva `conta_id` não nulo,
com chave estrangeira composta `(conta_id, id)`. A conta vem de `fn_conta_atual()` (sessão do painel, sessão do ponto ou
instância do WhatsApp) e é imposta em `app_exigir` — filtro nas funções, sem política de RLS; falta de escopo nega. O
isolamento é provado por um teste de vazamento entre contas gerado do catálogo, critério de merge.
**Aprovado também:** (1) canal próprio por cliente — **cada cliente terá a sua instância na Twilio e no WhatsApp**
(Evolution ou API oficial da Meta, decisão 74), nunca o número da Infoxtec; (2) o 074 (esquema privado) vem antes da
reescrita, na ordem da decisão 76; (3) até o núcleo ficar pronto, cliente externo só em instalação separada, com o
Supabase Pro repassado no preço; (4) Supabase Pro antes do 2º cliente na mesma instalação (exceções à decisão 29);
(5) o ponto fica fora do pacote externo até o parecer V1 (decisão 103) e o G6; (6) pausa de funcionalidade nova nas
`app_*` durante a reescrita (~3 semanas); (7) estabelecimento = `locais`, salvo exigência do AFD.
**Esforço:** núcleo de 9 a 13,5 semanas-pessoa (074, F0 a F6 e F8), a partir de 09/11.

## 109. Assinatura da Twilio: segue em observação

**Data:** 24/10/2026. **Decisão do responsável:** a URA continua como está — a `voz-escala` confere a assinatura da Twilio
só em modo observação, sem bloquear, protegida pelo `VOZ_TOKEN` (decisão 54 mantida; o prazo de 27/10 sai da sprint). O
risco aceito é o da decisão 54. **Revisão:** junto com a instância da Twilio por cliente (decisão 108), no rodízio do
`VOZ_TOKEN` ou se aparecer `assinatura da Twilio invalida` no log com ligações legítimas.
## 110. Homologação no Cloudflare, produção na Vercel

**Data:** 24/10/2026. **Decisão do responsável:** o painel e o app do ponto da **homologação** passam para o Cloudflare
(Worker `trilha-homologacao`, https://trilha-homologacao.david-cerqueira.workers.dev, plano gratuito); a **produção fica
na Vercel**. Revisa a fase 2 da etapa 17: a produção não migra agora, e o domínio próprio fica para depois. **Como:**
build `build:homologacao` com trava do banco, `_headers`, CORS da `documento-ocr` só com o subdomínio da nossa conta,
`app_url` da homologação no endereço novo e login do Supabase da homologação com as URLs do Worker. O projeto
`infoxtec-escalas-homologacao` da Vercel é desligado depois de uma semana sem problema. **25/10:** pausado (não apagado,
reserva para emergência) e fora das Redirect URLs do login da homologação; o CORS da `documento-ocr` aceita também as
pré-visualizações por branch do Cloudflare. Se o projeto da Vercel for apagado, o endereço dele sai do CORS no mesmo dia
(o nome fica livre para outra conta).

## 111. Pedido de código avisa CPF não encontrado, com freio por IP

**Data:** 25/10/2026. **Decisão do responsável** (teste da homologação no Cloudflare): o app do ponto avisa quando o
CPF não está na base ("CPF não encontrado. Confira os números ou fale com o seu gestor.") e quando o WhatsApp do
funcionário não foi autorizado. Revisa a resposta única da migration 55, que escondia isso para ninguém descobrir quem é
funcionário testando CPFs. **Freio:** o aviso específico vale para 3 respostas por IP por hora (IPv6 pelo bloco /64) e no máximo
30 por hora no total (`ponto_max_avisos_hora`, com alerta aos supervisores); depois, e sem IP, volta a resposta única;
o teto de 10 pedidos por IP por hora continua. **Risco aceito pelo responsável:** quem já tem um CPF pode confirmar,
dentro desse freio, se a pessoa é funcionária (vínculo de emprego, LGPD). O aviso não traz nome, empresa nem telefone.
**Também:** o formulário de ajuste diz o que falta para liberar o envio (atestado sem o último dia deixava o botão
desligado sem explicação). Migration 113, painel 3.47.0.
**Ampliada em 25/10 (migration 114):** o caminho "Recebi o código do meu gestor" dá os mesmos avisos, com o mesmo freio.

## 112. Esquema privado `interno` antes do multiempresa

**Data:** 26/10/2026. **Decisão do responsável** ("vamos executar"), primeira etapa do núcleo da decisão 108 (o 074 vem
antes, na ordem da decisão 76): tabelas, views, sequências e `fn_*` vão para o esquema `interno`, fora da API; no
`public` ficam só `app_*` e `ponto_*`. Mudança mecânica (nenhum corpo de função muda), migration 115. **Caminho de
busca** `interno, public, extensions` nas funções e no papel `postgres`, com `interno` primeiro: um `create or replace`
sem esquema substitui a função interna em vez de criar uma cópia exposta. **Produção só depois do fechamento de
outubro** (a partir de 06/11): a homologação recebe antes, pelo script, a partir da branch.

## 113. Multiempresa F1 antecipada, produção antes do fechamento

**Data:** 26/10/2026. **Decisão do responsável** (respostas da F0, `docs/multiempresa-f0.md`): a F1 não espera 09/11.
Nasce `contas` (conta 1 "Infoxtec", id fixo `00000000-0000-0000-0000-000000000001`), com `conta_membros` (cada usuário do
painel entra na conta 1 com o papel que já tem), `conta_modulos` (escala e ponto ligados) e `plataforma_admins`
(david.cerqueira@infoxtec.com.br e sergio.dorea@infoxtec.com.br). Toda tabela de cliente ganha `conta_id` não nulo com
chave para `contas` e default da conta 1 (até a F2 trazer a conta da sessão); as 6 tabelas da plataforma ficam sem.
Unicidades antigas continuam até a F6. Nenhuma tela, assinatura ou texto ao funcionário muda. Migration 116; a
`fn_ponto_registrar` foi recriada só para pôr a conta da empresa na marcação (monta a linha por posição; hash igual).
**Calendário revisto:** a regra do 06/11 vinha só de não mexer na produção durante o fechamento de outubro (31/10 a
05/11). Antecipado: 115 e 116 vão juntas à produção **depois do teste na homologação e até 29/10**, com backup do dia
conferido antes; de 30/10 a 05/11 a produção fica congelada (só correção de incidente). **Aplicado na produção em 25/10**, conferido pelo
responsável.

## 114. Multiempresa: a trava e o default "conta 1" saem juntos, com a F3

**Data:** 25/10/2026. **Mudança de escopo da F2f (revisão do `seguranca` da migration 122), sobre as decisões 108 e 113.**
A F2f virou duas partes. A **F2f-1** (migration 122) põe o motor por conta: avisos a supervisores, programação de
amanhã, documentos a vencer e o registro de alertas separados por conta, o teto do app do ponto só para a operadora e o
OCR com o papel na conta. A **F2f-2** tira o default "conta 1" em `conta_id` e a trava da 117 **na mesma migration**,
junto da F3 (usuários por conta no painel): sem a F3, nenhuma conta de cliente tem quem a opere.
**Por que juntos:** com a trava, o default não grava dado de cliente na conta errada. Se a trava sair antes do default,
toda inserção esquecida numa sessão da conta B cai calada na conta 1, vazando para a operadora e sumindo para o cliente.
**Antes da F2f-2:**
- o T57 em exigência (feito na F2e);
- `ve_saude` e `rh_folhas` em `conta_membros`;
- o painel mandando `x-conta`;
- as inserções que hoje dependem do default passando a informar a conta: o teto em `alertas_enviados` e `ponto_acessos`
  com CPF desconhecido;
- testes com duas contas da programação de amanhã, dos documentos a vencer e do motor de envio.

## 115. Time reforçado em estratégia, eficiência e infraestrutura

**Data:** 25/10/2026. **Pedido do responsável:** "falta alguém para olhar para estrutura de forma profissional,
detalhada, minuciosa, com foco em desempenho"; um especialista para ordenar os pedidos; um novo PO dividindo
funções; um novo especialista em banco. Motivo: ninguém do time apontou, por conta própria, o peso dos
conectores sem uso, as sessões longas e as rodadas perdidas com comando no lugar errado.
**Quatro papéis novos**, em `.claude/agents/` e `.dsh/skills/`:
- `arquiteto-cloud`: a estrutura fora do banco e o ambiente de trabalho, com número.
- `arquiteto-dados`: desenho e desempenho do banco; revisa toda migration ao lado do `seguranca`.
- `gestor-de-pedidos`: põe o pedido em ordem, confere o ambiente antes da etapa, cuida das sessões e mede o
  retrabalho.
- `po-plataforma`: multiempresa, desempenho, disponibilidade, custo e ambiente, com critério medível.
**Papéis ajustados:**
- o CTO passa a cuidar só da estratégia;
- o `po` vira PO de produto e divide um backlog só com o `po-plataforma`; a divisão da sprint é proposta
  pelos dois e decidida pelo responsável;
- o `infra-bd` fica com a operação do dia a dia.
**Ajuste do mesmo dia, pedido do responsável:**
- **CTO:** dá o tom do negócio e da estratégia. Conhece e se relaciona com fornecedores e fabricantes,
  mantém o radar de tecnologias e propõe virada, espera, congelamento ou avanço. Tem foco no produto tanto
  quanto os PO.
- **Ordem do backlog:** a palavra final é do PO de produto (recomendação aceita: uma pessoa só ordena). O PO
  de plataforma é dono da parte técnica, e o CTO constrói a visão com os dois e pode vetar por risco
  estratégico, com o motivo escrito.
- **Disciplinas por afinidade, sempre no recorte mínimo:** COBIT e governança com o CTO; ITIL com o PO de
  plataforma; Agile e Scrum com o Scrum Master (reforçado); PMP com o gestor de pedidos.
**Regra de parecer:** o time diz quando discorda do pedido, com argumentos curtos e de boa prática. Se o
responsável mantiver a ordem, segue-se e o risco fica registrado.
**A acompanhar:** se o PO de produto não responder ao novo recorte em duas sprints, o responsável decide
sobre o papel. O `gestor-de-pedidos` mede rodadas e retrabalho por entrega, para comparar com antes.

## 116. Produção sai da Vercel; pacote de desastre fora das plataformas; backup do Storage e da Evolution

**Data:** 25/10/2026. **Decisões do responsável** sobre a revisão de 25/10 (`docs/revisao-infra-dados-2026-10-25.md`).
- **A. Produção no Cloudflare a partir de 06/11**, depois do fechamento de outubro. Motivo: a Vercel Hobby proíbe
  uso comercial (decisões 29 e 110). A homologação já roda lá desde 24/10. A Vercel fica pausada como reserva até a
  primeira semana estável, como foi feito na homologação.
- **B. Pacote de desastre** no Google Drive e no OneDrive (mais de 4 TB livres), restaurável sem Supabase e sem
  Cloudflare: `docs/recuperacao-desastre.md`. Plano principal é o Supabase de código aberto num servidor próprio;
  contingência legal é o PostgreSQL em modo de consulta. Ensaio a cada três meses.
- **C. Backup do Storage e do banco da Evolution** entram no pacote diário (Storage completo no mensal).
**Revisão do `seguranca`: quatro P1 a decidir antes do workflow**
1. Conta dedicada só ao backup em cada nuvem (o token do OneDrive vale para o drive inteiro).
2. Banco da Evolution sem as tabelas de sessão (recomendado; a sessão é credencial do número).
3. Restauração e ensaio com o agendador desligado e em ambiente controlado.
4. Base legal da transferência de dado sensível (arts. 11 e 33): conta empresarial com contrato, nuvem com região no
   Brasil ou risco aceito no aviso, com o Gabriel, **antes do primeiro envio**.

## 117. F3 em quatro partes; conta de cliente criada só pela plataforma

**Data:** 26/10/2026. **Decisão do responsável, sobre a recomendação do time.**
- **Quem cria a conta de um cliente:** só a plataforma (os `plataforma_admins`), numa tela própria do painel, com o
  primeiro administrador da conta. O administrador de um cliente nunca vê nem cria outra conta. Alternativa recusada:
  script SQL a cada cliente, que deixaria cada entrada dependente de quem roda o script.
- **Partes da F3:** F3a, usuário por conta no banco (migration 124); F3b, seletor de conta no painel com `x-conta` em
  toda chamada e prova no Storage; F3c, tela Contas da plataforma; F3d, fim do default "conta 1" e da trava (a F2f-2b,
  decisão 114). Só depois da F3d uma conta de cliente ganha usuário.
- **`painel_usuarios` sai já na F3a** (expandir e contrair no mesmo passo): o painel nunca leu a tabela direto, e manter
  duas fontes de papel deixaria a permissão de uma conta valer na outra.

## 118. Aplicação pelo GitHub Actions, sem comando do responsável

**Data:** 26/10/2026. **Pedido do responsável:** os scripts `aplicar-*.sh` falhavam com frequência (máquina errada,
login do CLI, 502 do Supabase) e exigiam comando dele.
- **Homologação:** o merge na `main` que mexe em migrations dispara o workflow `Aplicar`: `db push` com até 3
  tentativas e `plpgsql_check` em transação desfeita. As Edge Functions da homologação são publicadas pelo Claude, pelo
  conector do Supabase, logo depois do merge.
- **Produção:** o mesmo workflow, pelo botão (destino `producao`, com `ate` e `funcoes` opcionais). Só roda depois da
  aprovação do responsável no ambiente `producao` (revisor obrigatório). A variável `CONGELADA_ATE` recusa aplicar no
  congelamento. A ordem continua do responsável: ele valida na homologação e manda; o Claude dispara; ele aprova.
- **Travas:** só da `main`; o `DB_URL` de cada ambiente é conferido contra o projeto esperado (segredo trocado não
  aplica nada).
- **Token da conta só na produção (P1 do `seguranca`):** o `SUPABASE_ACCESS_TOKEN` vale para a conta inteira, inclusive
  a produção. Num ambiente sem aprovação, um merge que mudasse o workflow publicaria na produção sem passar pelo
  responsável. Por isso ele fica só no ambiente `producao`; a homologação recebe apenas o `DB_URL` dela.

## 119. Sem "conta 1" automática: a linha nova recebe a conta da sessão

**Data:** 27/10/2026. **Ajuste da decisão 114 na F3d (migration 126).** A 114 previa tirar o default de `conta_id` das
tabelas de cliente. O default passou a ser `fn_conta_atual()`, a conta da sessão, em vez de nenhum.
- **Por quê:** o objetivo da 114 era que nada caísse calado na conta 1. Com o default da sessão, a linha gravada pelo
  painel nasce na conta de quem grava, sem reescrever cada função que insere. Sem sessão (cron, webhook, app do
  ponto), o default é nulo e o banco recusa.
- **Exceções explícitas:** o webhook e as tentativas do app do ponto sem funcionário vão para a operadora, que é dona
  do canal até a F5. O teto do app do ponto também vai para a operadora (122).
- **O que segura uma conta errada:** os gatilhos de herança põem a conta da origem e, com sessão, recusam origem de
  outra conta ("Origem de outra conta."); sem sessão, as chaves compostas da 123 recusam referência entre contas.
- **Default que não lança:** `fn_conta_padrao()` devolve nulo para quem está em duas contas sem escolher; em tabela
  filha a conta vem da origem, nas outras o `not null` recusa.
- **Custo:** o default com sessão custa cerca de 14 µs por linha (2,4 µs sem sessão). Inserção em lote pelo painel
  deve gravar a conta explícita, calculada uma vez (pendência de desempenho, `arquiteto-dados`).
- **Feriados e motivos do ponto** viram catálogo da plataforma. O feriado por local entra na F4.

## 120. O Claude faz o merge; convite de usuário por e-mail pelo painel

**Data:** 27/10/2026. **Pedidos do responsável:** tirar dele o passo do merge e acabar com a criação manual de usuário
no Supabase.
- **Merge:** o PR continua existindo, porque é o registro e passa pelo CI. Com o CI verde e as revisões obrigatórias
  liberadas, o próprio Claude faz o merge. O merge aplica sozinho na homologação (decisão 118), e o responsável só
  testa. Alternativa recusada: aplicar na homologação a partir da branch, antes do merge. A homologação ficaria com
  versões que a `main` não tem, e o `db push` da produção quebraria. A produção continua dependendo da ordem e da
  aprovação do responsável.
- **Convite:** a Edge Function `convidar-usuario` chama o convite do Supabase Auth, que manda o e-mail para criar a
  senha. Ela é chamada ao criar uma conta (o administrador da conta nova) e ao adicionar um usuário. A tela Usuários
  também tem o botão para enviar de novo. O banco decide quem pode convidar e registra tudo (migration 127). A chave de
  serviço fica só dentro da função. Quem já tem login não recebe convite: entra com a senha atual.
- **Limites do merge pelo Claude (revisão do `seguranca`):** PR que mexe em `.github/workflows` continua com merge do
  responsável. A `main` deve ter proteção de branch com o CI obrigatório e sem atalho de administrador.
- **Convite seguro:** o link volta só para o painel oficial na produção; o admin de um cliente recebe a mesma resposta
  tenha a pessoa login ou não; o registro do convite vale 90 dias.
- **Condição:** o e-mail sai pelo SMTP configurado no Auth de cada projeto. O SMTP padrão do Supabase tem limite baixo
  e pode só entregar para quem é da equipe do projeto; para clientes, um SMTP próprio (Authentication → SMTP Settings).

## 121. Consulta de CNPJ e CEP por APIs públicas gratuitas, pela Edge Function; CPF só pelo dígito

*30/10/2026 — pacote de cadastro (migration 133, painel 3.53.0).*

- **CNPJ:** dados abertos da Receita Federal pela BrasilAPI, com o CNPJ.ws público de reserva. Os dados abertos são
  mensais: o painel avisa a situação cadastral e pede conferência, e nada é gravado sem o usuário salvar. O quadro de
  sócios e os contatos não saem da função.
- **CEP:** base dos Correios pelo ViaCEP, com a BrasilAPI de reserva. Preenche rua, bairro, cidade e UF; o número fica
  com o usuário. Endereço continua em um campo só, com o CEP ao lado.
- **Pela Edge Function `consulta-cadastro`** (só com sessão do painel), não do navegador direto: troca de fornecedor e
  reserva sem publicar painel, tempo-limite e sem expor o navegador do usuário a terceiros.
- **CNPJ alfanumérico** (IN RFB 2.229/2024, emitido desde julho de 2026): aceito no painel, no banco e no AFD
  (`fn_afd_cnpj`). O leiaute do AFD com letras segue a conferir com a contadora, junto com o resto do Anexo V.
- **CPF:** só o dígito verificador (máscara e aviso ao digitar). Consulta de nome e situação na Receita é paga (Serpro)
  e pede base legal própria na LGPD: fora por ora.
- **Condição:** as APIs gratuitas não têm SLA. Se faltarem com frequência ou o volume crescer, trocar por fornecedor pago
  só dentro da função.

## 122. Exclusão definitiva de usuário, com registro que fica

*30/10/2026 — pedido do responsável (migration 134, painel 3.54.0).*

- Além de desativar, o administrador da conta pode **excluir de vez** um usuário pela tela Usuários. O vínculo com a
  conta é apagado (o histórico de convites fica, com o limite de envio); o login no Supabase Auth também, se a pessoa não for de outra conta nem da
  plataforma (Edge Function `excluir-usuario`, com a chave de serviço só dentro dela).
- Fica o registro da exclusão (e-mail, papel, autor, quando), como os outros históricos de acesso: é a prova de quem
  tirou o acesso, guardada por 5 anos (legítimo interesse, LGPD art. 7º, IX). Os registros de ação que citam o e-mail (logs, aceites, ajustes) não são apagados: são guarda legal.
- Ninguém exclui a si mesmo e o último administrador ativo não sai. O admin de um cliente não descobre se a pessoa usa
  outra conta: a resposta é a mesma.

## 123. E-mails do Auth pelo SMTP da hospedagem, em português

*30/10/2026 — SMTP testado pelo responsável na homologação e na produção.*

- **Envio:** caixa `trilha@infoxtec.com.br` da hospedagem (Uni5, cPanel), sem serviço extra. Host
  `emailssl-vip.uni5.net`, porta 587 (STARTTLS). `smtp.uni5.net` não responde ao Supabase (tempo esgotado) e
  `mail.infoxtec.com.br` aponta para o mesmo servidor, mas o certificado é `*.uni5.net` e o Auth recusa o nome. O SPF
  do domínio já inclui `_spf.uni5.net`. Limite do Auth: 30 e-mails por hora. A senha da caixa fica só no Supabase.
- **Textos:** convite e nova senha em português, com o texto do responsável, em `supabase/templates/` (valem no banco
  local pelo `config.toml`; na homologação e na produção são colados em Authentication → Emails → Templates).
- **Se a Uni5 barrar o envio** ou o volume passar do limite: trocar por um serviço de envio (Resend) só nas
  configurações do Auth, sem mudar o código.

## 124. Alerta da queda do WhatsApp por e-mail, pelo vigia do motor

*30/10/2026 — pedido do responsável depois da queda das duas instâncias da Evolution.*

- O aviso não pode depender do WhatsApp: sai por e-mail, pela caixa da hospedagem (decisão 123), para a plataforma.
- O vigia do motor (a cada 5 min) pergunta o estado da instância à Evolution; duas verificações seguidas fora do ar
  (10 min) disparam o e-mail, uma vez por queda; a volta dispara outro. Sem agendador novo: os dois ambientes já rodam
  o vigia, e cada um vigia a própria instância.
- O e-mail sai pela Edge Function `alerta-email` (o Auth do Supabase só manda os e-mails dele). A Edge Function não sai
  pela porta 587: usa a 465 (SSL). A senha da caixa fica só no segredo `ALERTA_SMTP_SENHA` da função.
- **Limite:** se o servidor da Oracle cair inteiro, o vigia vê "sem resposta" e avisa do mesmo jeito; se o Supabase
  cair, quem avisa é o monitor externo (healthchecks.io, etapa 10c), ligado pelo painel da plataforma (migration 136).

## 125. Canal de WhatsApp por conta: a conta de quem recebe decide a instância

*30/10/2026 — multiempresa F5a (migration 137, painel 3.57.0), aplicando a decisão 108.*

- Cada conta cliente tem a sua instância na Evolution, cadastrada pela plataforma na tela Contas; a chave (token da
  instância) vai para o Vault e nunca volta ao painel. A operadora continua no canal da instalação.
- O envio descobre a conta pelo funcionário que recebe (o telefone ainda é único no sistema) e sai pela instância dela.
  **Conta sem canal ativo não envia**: a mensagem é recusada com aviso no log, nunca sai pelo número da Infoxtec.
- Na homologação só existe a instância `trilha-homologacao`, que é da operadora: conta cliente não envia lá; o
  roteamento é provado pela regressão (T77).
- **Próximos passos:** F5b, a entrada pela instância (o webhook acha a conta pela instância, e o telefone passa a ser
  único por conta); F5c, fila justa e teto por conta, e o vigia da Evolution por canal.

## 126. Entrada pela instância, com token por instância; telefone único por conta

*30/10/2026 — multiempresa F5b (migration 138).*

- A conta de uma mensagem recebida é a da instância que a recebeu. Cada instância de cliente tem o seu token de webhook;
  o token da instalação só vale para a instância da operadora. Uma instância não consegue se passar por outra conta.
- O telefone do funcionário passa a ser único dentro da conta (como o CPF na F6): a mesma pessoa pode trabalhar para dois
  clientes. Quem envia diz a conta (contexto do webhook, do motor, do ponto ou a sessão do painel); sem isso, um telefone
  que está em duas contas não é adivinhado e o envio é recusado.
- **Pendência (F5c):** alertas que hoje acham a conta só pelo telefone (prazo da escala, documentos, avisos ao suporte)
  passam a dizer a conta; fila justa e teto por conta; vigia da Evolution por canal; rodízio do token das instâncias.

## 127. Fila justa por conta e vigia do WhatsApp de cada cliente

*30/10/2026 — multiempresa F5c (migration 139); fecha a F5 da estimativa (decisão 108).*

- O motor alterna entre as contas ao enviar as escalas e limita os envios de cada conta por execução: um cliente com
  muitas escalas não atrasa os outros. Com uma conta só, nada muda.
- Todo aviso enviado a uma pessoa conhecida diz a conta dela; avisos de sistema saem pela operadora.
- O vigia pergunta o estado do WhatsApp de cada cliente a cada 5 minutos e avisa a plataforma por e-mail na queda e na
  volta, como o da operadora.
  Os e-mails extras do alerta (`alerta_emails`) são só de gente da plataforma: o alerta leva o nome das contas.
- **Fica para depois:** rodízio automático do token do webhook das instâncias de cliente (hoje só o da operadora roda
  sozinho); Twilio por cliente (decisão 108), quando o primeiro cliente pedir a URA.

## 128. Recuperação da verificação em duas etapas por e-mail ou WhatsApp

*30/10/2026 — pedido do responsável depois de perder o autenticador (migration 140, painel 3.59.0).*

- Na tela do código, "Perdi meu autenticador": a pessoa já entrou com a senha e recebe um código de 6 dígitos por
  e-mail (o do login) ou pelo WhatsApp de recuperação (cadastrado pelo administrador na tela Usuários). Com o código, o
  autenticador antigo sai e o painel pede o novo.
- **Administrador da plataforma precisa dos dois códigos** (e-mail e WhatsApp): uma caixa de e-mail invadida não basta
  para uma conta com poder sobre todos os clientes.
- Código vale 10 minutos, 5 tentativas; 1 pedido por minuto por canal e 6 por dia. Toda troca avisa a pessoa e a
  plataforma por e-mail e fica registrada por 1 ano. O código não fica guardado no texto do e-mail depois do envio.
- O WhatsApp não vira o segundo fator do dia a dia: o Supabase só o aceita por SMS ou Twilio; pelo nosso canal ele é o
  caminho de emergência. O SQL de remoção do fator (usado em 30/10) fica só como contingência.
- **Risco aceito pelo responsável (30/10, opção "B, mas o número vale no momento do cadastro"):** o WhatsApp de
  recuperação é definido pelo administrador da conta e vale na hora, sem carência. Um administrador mal-intencionado (ou
  com a sessão roubada) pode cadastrar um número dele e trocar o autenticador de um usuário da conta, **inclusive para as outras contas da
  pessoa** (o autenticador é um só por login), se ela não tiver WhatsApp cadastrado em outra conta (com números em duas
  contas, se forem diferentes, o pedido pelo WhatsApp é recusado). Mitigações: a pessoa
  recebe e-mail quando o número muda e quando o autenticador é trocado, a plataforma é avisada de toda troca, e quem é
  da plataforma só recupera pelo número cadastrado na conta da operadora (o administrador de um cliente nunca o define).
  Uma carência de 72h para número novo fica no backlog, se o risco mudar.
- O código não fica guardado: o texto do e-mail some depois do envio (ou em 1 hora, ou já na hora, se o envio não estiver
  configurado), a resposta do pg_net do envio pelo WhatsApp é apagada no próximo pedido ou confirmação, e um pedido novo
  anula os códigos anteriores do mesmo canal. O código só é dado como usado depois que o Auth apaga os fatores
  (`fn_mfa_recuperacao_concluir`): se a remoção falhar, a pessoa tenta de novo com o mesmo código.

**Revisão de 10/11 (B3, cenário A do responsável; migration 151, painel 3.72.0).** A recuperação passa a depender de quem
é a pessoa (`interno.fn_mfa_recuperacao_regra`):
- **plataforma e administrador ativo de conta ativa:** e-mail **e** WhatsApp (o do administrador só das contas que ele
  administra; o da plataforma só da conta da operadora). A regra não depende do interruptor `mfa_obrigatorio_admin`;
- **quem está em 2 ou mais empresas** (contando vínculo desativado e empresa suspensa, para uma desativação temporária
  não abrir a janela): **só e-mail**;
- **os demais:** e-mail ou WhatsApp, como antes. O WhatsApp só sai de conta ativa.
O risco aceito em 30/10 fica **encerrado para quem já tem autenticador e está em mais de uma empresa ou é administrador**.
Continuam aceitos (pendências com prazo no plano): quem só tem uma empresa e depois entra numa segunda com o autenticador
trocado antes pelo WhatsApp (aviso quando isso acontecer); rebaixar, recuperar e promover de novo dentro da mesma conta
(carência de 72h para número novo e para papel de admin retirado, já no backlog); gestor ou leitura sem autenticador pode
ter um cadastrado por quem tem só a senha (aviso por e-mail quando um fator novo aparecer). A cota diária de pedidos
passou a ser por canal. Contingência de quem ficar trancado: SQL do responsável, com conferência de identidade por canal já
conhecido e os mesmos avisos.

## 129. Multiempresa F8: entrada e saída do cliente

*30/10/2026 — decisões do responsável sobre o desenho do `arquiteto-dados` (migration 141 em diante).*

- **Cinco entregas**, um PR cada: F8a entrada repetível e provisionamento; F8b encerrar e reabrir (acesso, WhatsApp,
  motor, app do ponto e URA param na hora); F8c exportação completa; F8d exclusão registrada; F8e custódia do ponto.
  Esforço revisto de 1–1,5 para 2,5–3,5 semanas: o ponto hoje recusa qualquer exclusão e a conta desativada só bloqueia
  o painel.
- **Saída:** o cliente baixa tudo e a conta é apagada **30 dias** depois do encerramento; nesse prazo a plataforma pode
  reabrir. **Custódia opcional por contrato:** o ponto fica só para leitura e cada registro é apagado sozinho ao fim da
  guarda; sem custódia, apaga tudo. A guarda é obrigação do empregador (o cliente); a Infoxtec é operadora.
- **Exportação completa:** o administrador da conta e a plataforma podem baixar quando quiserem (portabilidade, LGPD
  art. 18, V).
- **Ciclo de vida da conta** em `contas.estado`; só `ativa` opera. A suspensão manual continua sendo `ativa = false`.
- **F8b (31/10):** a conta encerrada para o painel, o WhatsApp, o motor, a URA, o app do ponto e o webhook. A suspensa
  (manual) para o painel, o WhatsApp, o motor e a URA, mas não o app do ponto nem as respostas dos técnicos: suspender não
  pode impedir o funcionário de bater o ponto (revisão do `seguranca`). Encerrar exige motivo; reabrir só antes de
  `apagar_em`, e a conta volta sem suspensão. Antes da produção, conferir se há conta suspensa que hoje ainda envia.
- **Entrada:** criar a conta de novo com os mesmos dados devolve a mesma conta (o convite que falhou é reenviado sem
  erro); dado diferente é recusado. A tela Contas mostra o que falta para cada conta operar.
- **F8c (31/10):** exportação final automática no encerramento, com o link de 7 dias por e-mail aos administradores da
  conta (confirmado pelo responsável). Dividida em F8c-1 (planilhas CSV de todas as tabelas, dicionário, leia-me e
  manifesto SHA-256) e F8c-2 (espelhos em PDF, documentos, AFD e o ZIP à parte dos anexos de saúde). O pacote fica no
  bucket privado `exportacoes`; o link do painel vale 10 minutos e é gerado só para quem pode, com duas etapas.
- **F8c-2 (03/11):** os arquivos (espelhos, documentos, AFD) entram no mesmo ZIP; a saúde vai num ZIP à parte, gerado
  só para administrador com permissão de ver saúde e baixado só por ele, nunca pela plataforma (dado sensível do cliente,
  LGPD art. 11). Cada anexo exportado e cada baixa ficam registrados. Limite de 300 MB por exportação enquanto o ZIP é
  montado em memória: acima disso, falha com aviso (medir antes do primeiro cliente grande).
- **Em aberto (antes da F8d e F8e):** prazo da custódia (proposta: cada registro até a data dele + 5 anos, CF art. 7º,
  XXIX, com retenção suspensa por processo avisado pelo cliente; base a conferir com o `juridico`); acesso na custódia
  (proposta: sem login, exportação a pedido); nome da conta apagada e
  e-mails do cliente nos registros da plataforma; backups do Supabase (dado apagado sobrevive ~7 dias, cláusula no
  contrato); apagar a instância do cliente na Evolution (conversas na Oracle) no roteiro de saída.

## 130. Convite mandado pelo nosso SMTP, não pelo Supabase Auth

*31/10/2026 — no teste da F8a o convite não chegou: o Auth tem limite de 10 s para mandar o e-mail e o SMTP da caixa
(uni5) passou disso; o Auth desfez o login sem avisar (`request_timeout` no log).*

- A Edge Function `convidar-usuario` pede ao Auth só o link (`/admin/generate_link`, tipo `invite`, que cria o login sem
  mandar e-mail) e manda o e-mail ela mesma, com o texto de `supabase/templates/convite.html`, pelo SMTP do alerta
  (`alerta_smtp_*` na config, senha no segredo `ALERTA_SMTP_SENHA`, porta 465), sem o limite de 10 s.
- Se o e-mail não sai, o login recém-criado é apagado e o painel diz que o convite pode ser repetido (com a F8a, salvar a
  conta de novo reenvia).
- O e-mail de "esqueci a senha" continua saindo pelo Auth; se o mesmo atraso aparecer nele, ganha o mesmo caminho.
- Uma pessoa pode ser administradora de mais de uma conta (mesmo e-mail em contas diferentes): é o desenho da
  multiempresa (decisão 117), não erro.

## 131. Reunião de 03/11: a sprint da auditoria revista e a matriz de acesso única

*03/11/2026 — Scrum Master, PO, CTO, `seguranca` e `arquiteto-dados` sobre a sprint 02–13/11 (auditoria de 01/11) e os
pedidos novos do responsável.*

- **Achado da reunião:** a exportação já na produção (migration 143) entregava o espelho assinado (assinatura, IP e
  aparelho de quem assinou, conteúdo) a qualquer administrador, sem `rh_folhas`, e à plataforma; a 144 somava o ASO no
  pacote comum. A causa foi a exportação por lista negra. A sprint também partia de "produção congelada até 05/11",
  quando 131 a 143 já tinham subido com o congelamento furado a pedido do responsável (30/10) — exceção que não ficou
  registrada na página da sprint; falha de processo do Claude.
- **Decisões do responsável (03/11):** (1) contenção: a migration 145 (matriz de acesso única) vai à produção junto com
  a 144; (2) D6: o encerramento fica desligado até a F8d existir (a promessa de exclusão em 30 dias sai); (3) a virada de
  infraestrutura de 06/11 passa para 10/11, com ensaio verde e a origem aceitando Vercel e Cloudflare ao mesmo tempo;
  (7) D1: MFA obrigatório para administrador antes da primeira venda.
- **Matriz de acesso única (145):** exportação por lista branca; espelho assinado só com `rh_folhas`; ASO é saúde (só com
  `ve_saude`, o papel `leitura` não vê); plataforma e encerramento só com o pacote comum; Checklist só da plataforma.
- **Fora desta sprint:** ICP-Brasil por conta (o CTO e o `seguranca` recomendam não guardar o e-CNPJ A1 de cliente;
  antes, parecer do jurídico sobre o certificado do fornecedor do REP-P), módulo contratado (11), expurgo do texto livre
  (12), URA assinada (20, URA desligada), F8d.
- **Em aberto com o responsável:** a plataforma baixar a exportação de cliente (decidido em 30/10; o `seguranca`
  recomenda proibir — por ora ela leva só o pacote comum); rever o aceite da decisão 128 para quem é membro de mais de
  uma conta; o desenho da ICP-Brasil.

## 132. Saúde protegida: download com termo, código novo e marca d'água

*03/11/2026 — pedido do responsável no teste da F8c-2; substitui a decisão de 12/10 que só permitia ver o dado de saúde.*

- O dado de saúde (ASO e exames do PCMSO) sai da exportação da conta e ganha um download próprio, só do administrador da
  conta com `ve_saude` (migration 147). A plataforma não baixa.
- Cada download exige: o termo de sigilo vigente aceito (versão e hash guardados, aceite imutável), um código novo da
  verificação em duas etapas (no máximo 5 minutos) e gera arquivos com marca d'água de quem baixou, quando e o código do
  download. No máximo 5 por 24 h; o arquivo dura 15 minutos e o link 60 s.
- O texto do termo (v1) foi redigido pelo `juridico` e precisa da aprovação do responsável antes da produção; versão nova
  do termo pede novo aceite.

## 133. Sprint 04–17/11: produção no Cloudflare e painel só com aprovação

*03/11/2026 — CTO, PO, `seguranca` e `arquiteto-cloud`; aprovada pelo responsável. Detalhe em `docs/sprint-04-17-nov.md`.*

- **Virada da produção do painel para o Cloudflare em 10/11** (confirma as decisões 116 e 131), sozinha, com a Vercel de
  reserva por uma semana e depois só redirecionando; o projeto da Vercel nunca é apagado (QR dos espelhos).
- **Origem dupla até a virada (A1):** as Edge Functions da produção aceitam o painel oficial da Vercel e o Worker
  `trilha.david-cerqueira.workers.dev`, por nome exato. Pré-visualização deixa de valer na produção (domínio que terceiros
  podem criar na Vercel; versões do Worker também não). A pré-visualização da Vercel também deixa de valer na
  homologação: essas funções se testam pelo Worker `trilha-homologacao`. O subdomínio `david-cerqueira.workers.dev` não é
  trocado enquanto as regras de origem dependerem dele (se for liberado, outra conta poderia ficar com ele); domínio
  próprio fica no backlog, como decisão do responsável.
- **Painel na produção só com aprovação:** o deploy automático da `main` na Vercel é desligado; no Cloudflare, a produção
  sai só pelo workflow Aplicar aprovado. Achado de 03/11: o painel 3.67.0 foi ao ar no merge, antes do comando do
  responsável.
- **Proposta do DeepSeek avaliada por critério** (lastro, premissa, capacidade, risco real, decisões, cobertura): 6
  cartões aprovados, 7 no backlog, corte do #13 reprovado pelo `seguranca` (retenção é LGPD).
- **Como (A2, 04/11):** o workflow Aplicar ganhou a entrada `painel` (`nao` por padrão). Com `painel = sim` e destino
  `producao`, depois da aprovação, o próprio workflow faz o build (`build:producao`) e o deploy do Worker `trilha` com o
  segredo `CLOUDFLARE_API_TOKEN` (token só com Workers Scripts: Edit), que existe só no ambiente `producao`. O Worker
  fica com **Disable builds** ligado no Cloudflare: nenhum push publica. Primeiro desenho (branch `producao` avançada
  pelo workflow) trocado na revisão do `seguranca`: a branch aceitaria push de quem tem escrita no repositório e só se
  protegeria com chave SSH. Ordem do job (segunda revisão): o painel é o último passo, depois de todo passo com
  segredo do banco; o build roda sem segredo e com `npm ci --ignore-scripts`; só o deploy recebe o token; o wrangler é
  `devDependency` exata no `package-lock` (integridade conferida pelo `npm ci`). Risco aceito (opção a do `seguranca`):
  build e deploy no mesmo job (um job separado exigiria uma segunda aprovação). O token do Cloudflare alcança todos os
  Workers da conta (o Cloudflare não restringe Workers Scripts: Edit a um Worker): validade de 90 dias, troca no plano. `painel = sim` recusa a entrada `ate` (o painel é o da ponta da `main`). A Vercel está sem
  deploy automático (`git.deploymentEnabled: false`, 04/11).
- **Achado de 04/11:** a integração GitHub do Supabase da produção tinha "Deploy to production" ligado: todo merge na
  `main` aplicava as migrations e publicava as Edge Functions do `config.toml` sem a aprovação do ambiente `producao`
  (explica o congelamento furado de 30/10). Desligado pelo responsável em 04/11. Regra: **a produção só muda pelo
  workflow Aplicar aprovado**; nenhuma integração de fornecedor publica sozinha (inventário na sprint, ação 1).
- **Reincidência (09/11):** o "Deploy to production" da mesma integração estava **ligado de novo** (o responsável
  desligou em 09/11, ~01h40). A migration 149 (duas etapas para administrador) entrou na produção no merge de 06/11 e a
  150 no merge de 09/11, sem a aprovação do ambiente `producao` e sem o aviso aos administradores; a Edge Function
  `documento-ocr` provavelmente também em 06/11. Achado pela conferência da linha 2 do inventário: o Aplicar aprovado
  de 09/11 mostrou `Remote database is up to date` em vez de `Applying migration`. Sem dano de dado (as mesmas
  migrations testadas na homologação), mas a regra falhou duas vezes sem ninguém ver. **Trava nova no Aplicar:** a tabela
  `supabase_migrations.aplicar_registro` guarda, no próprio banco, as versões do repositório presentes ao fim de cada
  Aplicar, mais a base de 09/11 (até a 150). Migration da produção fora dela **para o próximo Aplicar** antes de mexer
  em qualquer coisa (na homologação, só avisa). A trava **detecta, não impede**: a prevenção continua sendo a linha 2 do
  inventário desligada. Ela também **não cobre Edge Functions nem o painel** (pendência: conferir as funções publicadas
  no passo da produção). Liberar uma versão depois de investigar é decisão do responsável, com o comando em
  `docs/caminhos-de-producao.md`.
- **Virada antecipada (04/11):** a pedido do responsável, a A5 e o B7 foram ao ar em 04/11 sem o ensaio A4 (risco aceito).

## 135. Sábado de 4h e régua de avisos depois do envio

*09/11/2026 — pedido do responsável. Desenho revisado antes do código pelo `arquiteto-dados` e pelo `seguranca` (aprovado
com ajustes, incorporados). Migration 150.*

- **Sábado:** a escala de sábado leva só as 4h que completam as 44h semanais (08:00–12:00), pela carga do funcionário.
- **Régua** (contada da entrega da escala; lida ou não, a mesma regra): +1h lembrete pelo WhatsApp; +2h **uma** ligação
  (dia útil, 08:00–18:00); +3h último lembrete e aviso ao **gestor que criou a escala**. **Nada novo a partir das 18:00**,
  nem no dia seguinte: escala entregue depois das 15h não gera aviso ao gestor (aceito pelo responsável); o alerta de
  prazo das 16h/18h aos supervisores continua. Saem o reenvio de 30 em 30 min, a 2ª ligação e o aviso na 2ª tentativa.
- **URA:** estava ligada na produção (183 ligações em 30 dias até 06/11; o inventário de 04/11 dizia "desligada" por
  engano). Agora só da conta da operadora até existir Twilio por conta (decisão 108), nunca de escala de teste (nem pelo
  "Ligar agora"), e no máximo **20 ligações automáticas por dia** (decisão de custo do responsável, cerca de R$ 4,80/dia);
  o "Ligar agora" conta no teto, mas não é barrado por ele. Ao estourar, um aviso técnico por dia.
- **Editar com nova confirmação** (data, hora ou local) recomeça a régua do novo envio; a ligação continua uma por
  escala. A falha de entrega reenvia até 2 vezes e depois avisa, mesmo à noite (como antes).
- **Assinatura da Twilio:** o responsável manteve a observação (opção b): o risco das decisões 54 e 109 fica aceito de
  novo — quem tiver o `VOZ_TOKEN` poderia registrar confirmação ou recusa em nome do funcionário. Revisar junto com a
  Twilio por cliente.
- **LGPD:** o WhatsApp do usuário (criado para a recuperação das duas etapas, migration 140) passa a servir também ao
  aviso de programação. Finalidade nova informada na tela Usuários ("WhatsApp de recuperação e avisos"), com a opção
  "Receber avisos de programação" (ligada por padrão; desligada, o aviso vai aos supervisores). Base legal: execução do
  contrato e legítimo interesse do empregador. O conteúdo é o mesmo que o gestor da conta já vê no painel.
  O dono do número recebe e-mail quando o WhatsApp é trocado (texto com as duas finalidades) e quando os avisos são
  ligados ou desligados, com quem mudou. Pendências (`seguranca`, baixos): o próprio gestor desligar os avisos sem pedir ao
  administrador; o `VOZ_TOKEN` num cabeçalho em vez da URL e o nome do técnico fora do log de erro da ligação.

## 134. Verificação em duas etapas obrigatória para administrador

*06/11/2026 — D1 da sprint 02–13/11 e item 7 da decisão 131 (decidido pelo responsável); B2 da sprint 04–17/11. Desenho
revisado antes do código pelo `seguranca` e pelo `arquiteto-dados`.*

- **Da pessoa, não da conta:** quem é administrador ativo de qualquer conta ativa, ou da plataforma, só usa o painel com
  a sessão confirmada (aal2), em todas as contas. Uma senha roubada de admin não vale nem como gestor de outra conta.
- **Gestor e leitura** continuam pelo `mfa_obrigatorio` global (desligado).
- **Interruptor de emergência** `mfa_obrigatorio_admin`: só por migration aprovada; não alcança a plataforma.
- **No painel:** sem autenticador, o administrador cai no cadastro no próximo acesso; com autenticador e sessão aal1, no
  código. Recusa no meio do uso (código `TRMFA`) abre a tela do código na hora. Quem perdeu o autenticador recupera pela
  decisão 128; a troca de senha com duas etapas pede o código (painel 3.68.1).
- **Em aberto (revisão da decisão 128, pendência 5 do responsável):** o administrador de conta recupera por um canal só
  (e-mail ou WhatsApp); a plataforma exige os dois. O `seguranca` recomenda rever.

## 136. Webhook da Evolution: reenvio em falha de infraestrutura, sem processar duas vezes

*12/11/2026 — B4 da sprint 04–17/11 (achado #21 do `seguranca`). Desenho revisado antes do código pelo `seguranca` e
pelo `arquiteto-dados`; migration 152 e Edge `webhook-evolution`.*

- **Antes:** qualquer falha (banco fora, travado, deadlock) virava 200 para a Evolution não reenviar em loop, e a
  mensagem do técnico se perdia sem aviso.
- **Agora:** falha de **infraestrutura** responde **503** e a Evolution reenvia; erro de **regra ou de dado** continua
  200 (reenviar daria o mesmo erro). A lista de infraestrutura é uma só (`interno.fn_erro_infra`, repetida na Edge):
  conexão (08), recursos (53), serialização e deadlock (40001, 40P01), lock (55P03, 55006), desligamento (57P01–57P05),
  sistema (58), snapshot (72000) e réplica só leitura (25006). Fora: `57014` (função lenta estouraria sempre), `XX`
  (corrupção) e `54`. Sem código SQL (o banco nem respondeu) também é 503.
- **O reenvio não processa duas vezes:** cada mensagem (conta + `data.key.id`) entra uma vez no log
  (`webhook_eventos.wa_msg_id`, índice único parcial); a entrega simultânea espera a primeira e cai no conflito. Só a
  tentativa que falhou por infraestrutura solta a chave. Evento sem id ou de sistema segue como antes.
- **Limite:** na 3ª falha da mesma mensagem, ou num reenvio que chega mais de 10 min depois dela, o banco desiste,
  responde 200 e avisa o técnico pelo WhatsApp (só técnico ativo da conta; desconhecido não recebe) ("Não consegui processar sua mensagem das HH:MM. Por favor, envie de
  novo."). A 1ª entrega atrasada (celular sem rede) processa normalmente.
- **Teto por chamada:** 20 s (`statement_timeout` local na Edge) e espera por lock de 5 s (`lock_timeout`): banco
  travado vira `55P03` dentro do bloco (conta a tentativa) em vez de `57014`, que não é capturável e se perderia. A resposta nunca leva o resultado nem o erro; 503 com
  corpo fixo; payload grande demais passa de 413 para 422 (a Evolution não reenvia 4xx da lista dela).
- **Evolution:** `WEBHOOK_RETRY_MAX_ATTEMPTS=5` e `WEBHOOK_RETRY_MAX_DELAY_SECONDS=120` no compose (padrão da v2: 10
  tentativas, teto de 300 s; nomes do código-fonte da Evolution, versão sem suporte ignora). Aplicar no servidor é do
  responsável (linha 14 de `docs/caminhos-de-producao.md`).
- **Risco residual:** os reenvios ficam na memória da Evolution; se ela reiniciar durante a queda do banco, a mensagem
  se perde como antes. Retenção do log (`retencao_webhook_dias`) passa a ter mínimo de 1 dia, porque é o controle de
  reenvio.
- **Pendências (P2):** `fn_ponto_wh_ajuste` ainda engole a infraestrutura no `when others` em volta de
  `fn_ponto_justificativa_criar` (fecha a conversa e avisa o funcionário, sem reenvio; `arquiteto-dados`); item de saúde no painel separando "reprocessar" de erro de regra; log do `fn_evo_post` com o
  telefone inteiro na homologação.

## 137. Portão do webhook pelo número dono da instância, homologação só com os números de teste

*13/11/2026 — incidente de 12/11 (`docs/incidentes/2026-11-12-homologacao-no-numero-da-producao.md`) e B4.1. Desenho
revisado antes do código pelo `seguranca` e pelo `arquiteto-dados`; migration 153.*

- **Causa:** a instância `trilha-homologacao` foi pareada lendo o QR com o celular do número oficial. O
  `fn_webhook_conta` confere o nome da instância e o token, não o número conectado. Com duas instâncias no mesmo
  número, as duas recebem e respondem tudo.
- **Portão (os dois ambientes):** todo evento da Evolution v2 traz `sender`, o número dono da instância. O banco
  compara com o número esperado: `evolution_numero` na config (conta 1) e `conta_canais.numero_esperado` (outras
  contas; formato e unicidade por número canônico no próprio dado; nunca o da conta 1). Diferente, ou mensagem sem
  dono: grava só a marca (instância e 4 últimos dígitos do dono, que é o número da empresa), alerta por e-mail no
  máximo 1 vez por hora e responde 200. Na **homologação, sem número cadastrado, nada entra**; na produção, sem número
  cadastrado, segue como antes até o responsável cadastrar (conferência antes, para não recusar o número certo).
- **Homologação só com os números de teste:** mensagem e status de número fora de `telefones_homologacao`, grupo,
  status e o que o próprio número enviou a terceiros ficam só com a marca, e alerta 1 vez por dia. Outros eventos
  (contatos, conversas, presença) também. Retenção do log da homologação: 7 dias.
- **Sem md5 de telefone no log:** o espaço de números é pequeno e o md5 se reverte; continua dado pessoal.
- **B4.1:** a conversa do ponto guarda o carimbo da última mensagem do técnico que consumiu (`ponto_conversas.
  ultima_msg_em`, por gatilho, a partir do carimbo que o webhook põe na transação; nunca `now()`, nunca no futuro).
  Mensagem com carimbo anterior é ignorada nos ramos do ponto ("ponto", botão, número do menu, cancelar, localização,
  ajuste, documento); o que segue para as escalas nunca é descartado por isso.
- **Ponto sem autorização do WhatsApp (pedido do responsável, 13/11):** a tela promete "o sistema não envia nenhuma
  mensagem para este técnico", mas o ponto pelo WhatsApp respondia e registrava. Agora: silêncio total, sem resposta
  e sem marcação (o log do webhook guarda a mensagem pela retenção); o app do ponto continua valendo.
- **`fn_ponto_wh_ajuste`** sobe a falha de infraestrutura para o reenvio (pendência da 152).
- **Teste só na homologação (responsável, 13/11):** nenhum teste no ambiente de produção, nem com o celular de quem é
  técnico lá; a homologação ganha número próprio de WhatsApp.
- **Número oficial na produção:** antes do Aplicar da 153 para a produção, o responsável escolhe o caminho para gravar
  `evolution_numero` (migration 154 com o número da empresa, recomendada pelo `seguranca`, ou o `p_numero` no
  cadastro do canal) e confere o `sender` dos eventos recentes. Sem isso, a trava da produção fica desligada.
- **Pendências (P2):** vigia comparar o `ownerJid` de cada instância com o esperado; alerta na produção de mensagem
  `fromMe` que o sistema não enviou; cadastro do número esperado no painel da plataforma (`p_numero`); conferir
  `opt_in` também em `fn_wh_mensagem` (técnico sem cadastro de ponto ainda recebe resposta das escalas; o PO decide);
  na homologação, status sem número reconhecível (só LID) ainda entra (id e status); a saúde do painel contar só o
  que foi processado e avisar recusa por número errado nas últimas 24 h (`arquiteto-dados`).

## 138. Reinício do módulo de ponto antes do uso oficial (01/12/2026)

*13/11/2026 — pedido do responsável. Desenho revisado antes do código pelo `seguranca`, pelo `arquiteto-dados` e pelo
`juridico` (persona de apoio, sem OAB; o parecer do advogado, item 076, segue pendente: o risco de seguir sem ele é do
responsável, decisão 58).*

- **O quê:** todos os registros do módulo de ponto de **todas as contas** da produção são apagados, **sem cópia**:
  marcações (NSR e cadeia), ajustes, abonos, justificativas e atestados, pedidos de hora extra, espelhos e PDFs,
  fechamentos, AFDs, documentos, ciências, conversas, códigos, sessões, acessos e o cache de bairro e cidade. **Nada
  muda nas escalas; nenhum técnico é removido**; ficam motivos de ajuste e configurações das empresas.
- **Por quê é permitido:** todos eram teste. O responsável confirmou em 13/11 as quatro condições do `juridico`:
  nenhum técnico real bateu ponto em dia de trabalho real pelo sistema; nada (espelho, AFD, fechamento) entrou em
  folha ou serviu para pagar ou descontar; nenhum atestado real; nenhuma reclamação trabalhista ou fiscalização.
  Registro de teste não é registro de jornada (CLT art. 74; Portaria 671), e a LGPD indica eliminar (arts. 15 e 16).
- **Como:** função travada (migration 155) executada e removida pela 156, pelo Aplicar com aprovação do responsável,
  logo depois de um backup disparado à mão e com ninguém batendo ponto. Um `truncate` só (há ciclos de chave), com os
  gatilhos de TRUNCATE desligados e religados na mesma transação; o NSR de cada empresa recomeça em 1 (o sistema e a
  conferência do backup só aceitam cadeia nova a partir do 1).
- **Backup:** a âncora aceita a cadeia recomeçada só com o registro em `ponto_reinicios` **e** a autorização fora do
  banco (`.github/workflows/reinicios-ponto-autorizados.txt`, janela 14/11 a 01/12 UTC, merge do responsável). A restauração
  mensal pula a âncora anterior ao reinício.
- **Cópias residuais (opção do responsável: vencer pela retenção):** artefatos do backup (30 dias) e cópias no Drive e
  no OneDrive (30 diárias e 12 mensais, até cerca de 11/2027), cifradas e de acesso restrito; backup do Supabase (cerca
  de 7 dias); `webhook_eventos` e `notificacoes` com mensagens do ponto (até 30 dias); exportações de conta no bucket
  `exportacoes` até vencerem. **Restaurar backup anterior ao reinício exige repetir o reinício antes de reabrir.**
- **Depois:** AFDs, espelhos e comprovantes gerados até 30/11 são de teste e não valem (a numeração recomeça);
  todos dão nova ciência das regras do ponto no primeiro uso oficial. Ata em `docs/atas/2026-11-reinicio-do-ponto.md`.
- **Teste só na homologação** (decisão 137): nenhum teste no ambiente de produção a partir de 13/11.

## 139. AFD oficial (tipos 2 e 5 no mesmo NSR) e AEJ, pelo leiaute de 2021

*15/11/2026 — pedido do responsável ("siga pela opção 3 com o texto de 2021"). Desenho revisado antes do código pelo
`seguranca`, pelo `arquiteto-dados` e pelo `juridico` (persona de apoio, sem OAB). Migration 157, painel 3.74.0.*

- **Leiaute:** Anexos V (AFD) e VI (AEJ) da Portaria 671 na redação original. Foram revogados pela 1.486/2022 e o
  vigente está no gov.br, que a sessão não alcançava. **Conferência obrigatória contra o gov.br e pela contadora antes
  de valer:** a flag `afd_leiaute_conferido` segue `false` e os dois arquivos saem com `_CONFERENCIA` no nome.
- **AFD:** passa a ter o tipo 2 (identificação da empresa) e o tipo 5 (empregado I/A/E) no **mesmo NSR** das marcações,
  numa tabela própria e imutável (`ponto_rep_registros`) que entra na **mesma cadeia de hash** (uma trava só, de
  `ponto_nsr`, sempre na ordem empresa → `ponto_nsr`). O trailer conta os tipos 2 a 7. Opção de AFD completo, desde o
  primeiro registro (Art. 81 §2º). Tipo 6 (eventos de disponibilidade do REP-P) fica fora: não registramos quedas
  (pendência para o enquadramento).
- **Quando nascem:** o tipo 2 na **primeira marcação** de cada empresa, não na migration (a produção recomeçou o NSR em
  1, decisão 138, e o uso oficial começa em 01/12). O "I" de cada funcionário nasce **na primeira marcação dele**, antes
  do NSR da marcação: um cadastro errado (CPF de terceiro) não vira registro imutável e o técnico que nunca bateu continua
  excluível (minimização, `seguranca`; o `juridico` pode rever o momento da inclusão). **Nenhuma marcação sai sem o "I".**
  Depois, gatilhos em `tecnicos` (nome e CPF geram "A"; desativar ou sair da empresa gera "E") e em `empresas` (tipo 2
  quando muda a identificação), só nas colunas do AFD, só quando mudam e só em empresa que já tem cadeia. O desligamento
  gera "E" na rotina diária (`fn_limpeza_logs`, 06:17 UTC) do dia seguinte a `desligado_em`: no último dia o funcionário
  ainda bate o ponto.
- **CPF do responsável** (tipos 2 e 5): um por empresa, em `ponto_rep_responsaveis`, só o admin lê e grava (LGPD art.
  7º, II). Vazio sai com zeros e a geração avisa. Com mais de um admin, o certo será o CPF de quem mudou (pendência).
  **Retenção:** a tabela guarda o CPF enquanto a pessoa for a responsável (a troca sobrescreve, sem histórico); a cópia
  congelada nos tipos 2 e 5 fica o prazo das marcações (5 anos, Portaria 671). Quem tem o CPF cadastrado é avisado antes.
- **AEJ** (`app_ponto_aej`, até 31 dias, só admin): vínculos, horário contratual da escala (um par entrada/saída: a
  escala não marca a hora do intervalo), marcações originais (desconsiderada sai `D` com fonte `O` e motivo, nunca some)
  e incluídas pelo gestor (`I` com motivo, do catálogo quando houver; motivo de saúde sai só "Atestado", LGPD art. 11;
  o texto livre do gestor sai como escrito, risco conhecido), ausências **só de mês fechado** (`1` DSR e folga
  por domingo trabalhado, `2` só falta confirmada no fechamento, `4` folga de feriado; mês aberto sai parcial, com aviso),
  o PTRP e o trailer. Fora: tipo 06 (um vínculo por funcionário) e banco de horas (o Trilha não tem).
- **Assinatura CAdES fora do painel** (Assinador do ITI/Serpro sobre o arquivo baixado; o painel mostra o SHA-256):
  nenhum código do painel toca o certificado enquanto a CSP não valer de fato (B1 da decisão 133). Pelo Art. 86 §1º o
  AFD e o comprovante são assinados pelo **desenvolvedor**: o e-CNPJ da Infoxtec serve também para clientes de fora
  (correção do `juridico`, 15/11); o AEJ pode ser do desenvolvedor ou do empregador (§2º).
- **Backup:** âncora, conferência da restauração e âncora anterior percorrem marcações e registros do REP juntos, com
  cópia da fórmula `fn_ponto_rep_hash` e o md5 dela; funcionam também sem a tabela (antes da 157).
- **Limpeza diária:** a `fn_limpeza_logs` da homologação tinha perdido as limpezas do ponto da migration 55 (códigos de
  login 24 h, sessões 90 dias, acessos 30 dias; achado do `arquiteto-dados`). A 157 as devolve e acrescenta o "E" do
  desligamento num bloco próprio (falha nele não desfaz a limpeza). Conferir na produção depois do Aplicar.
- **Pendências (antes do uso por cliente externo ou da conferência):** o hash do comprovante (cadeia do banco) difere
  do hash do tipo 7 no AFD — o `juridico` recomenda um só (entrega seguinte); Atestado Técnico (Art. 89 §4º, item
  079); comprovante em PDF com PAdES (Arts. 80 e 88 §1º); número do INPI (item 078).

## 140. Relógio do app; afastado continua bloqueado; aviso ao gestor na marcação sem localização

*16/11/2026 — respostas do responsável sobre o Atestado Técnico (decisão 139, `docs/legislacao/conformidade-rep-p.md`).*

- **Relógio no app do ponto** (Anexo IX, item 3): a tela da marcação mostra horas, minutos e segundos da **hora do
  servidor**, a mesma que grava a marcação (`ponto_hora`, migration 158, painel 3.75.0). O app desconta metade do tempo
  de ida e volta e acerta a cada 5 minutos. WhatsApp e URA continuam pendentes (matriz, quadro 2, item 3).
- **Afastado por atestado continua sem marcar** (decisão 60 mantida). O `juridico` apontou que o bloqueio pode
  contrariar os Arts. 74 e 98 da Portaria 671 (risco alto: apreensão, prova da jornada); o responsável aceita o risco
  (decisão 58).
- **Marcação sem localização:** o funcionário é informado de que o gestor será avisado imediatamente, e o gestor é
  avisado por e-mail e por WhatsApp. (Implementação na próxima entrega.)
- **Sem filial:** o NSR por empresa atende ao "por estabelecimento" do Anexo IX.
- **INPI:** pedido previsto para janeiro de 2027. Até o certificado não há Atestado Técnico (Art. 89 §4º): o uso
  oficial como REP-P depende dele.

## 141. Aviso de programação fora do envio automático

*07/12/2026 — pedido do responsável: quem programa fora do envio automático é avisado e faz o envio forçado.*

- O motor só envia entre `janela_envio_inicio` e `janela_envio_fim` (hoje 06:00 às 21:00, `vw_acoes_pendentes`).
  Programação criada ou liberada fora desse horário fica parada até a janela abrir.
- O painel avisa quem programa (nova programação, importação, liberar envio e o detalhe de uma programação agendada
  ainda não enviada): a mensagem só sai na próxima abertura ("amanhã às 06:00") e, se o técnico precisa receber
  antes, o envio é forçado por **Reenviar WhatsApp** no detalhe da programação (`app_reenviar_escala`, que não depende
  da janela). Nada é enviado sozinho fora da janela.
- Se a programação começa **antes** de a janela abrir, a mensagem **nunca** sai sozinha (o motor só envia escala que
  ainda não começou): o aviso diz isso e pede o envio forçado.
- A regra fica no banco: `interno.fn_janela_envio(agora, inicio)` (as mesmas comparações do motor, testadas com horário
  fixo) e `app_janela_envio(p_inicio)` (admin e gestor) — migration 159, painel 3.76.0. A confirmação do reenvio fora da
  janela diz que o técnico receberá a mensagem fora do horário. Pendências do `seguranca`: registrar `fora_da_janela`
  no evento do reenvio e decidir, com o `juridico`, se o envio forçado noturno fica só para admin.

## 142. Caminho A para o uso oficial; marcação sem localização vale e avisa o gestor

*09/12/2026 — decisões do responsável: "siga com o caminho A e gravar + avisar".*

- **Caminho A:** o uso oficial do Trilha como REP-P fica para depois do certificado do INPI (pedido em janeiro de 2027)
  e do Atestado Técnico assinado (Portaria 671, art. 89 §4º). Até lá vale o controle atual (registro manual, CLT
  art. 74 §2º; trabalho externo, §3º) e o Trilha como auxiliar. Enquanto o bloqueio do afastado existir (decisão 140),
  a linha 1 da matriz (`docs/legislacao/conformidade-rep-p.md`) fica "Falta" e o Atestado não pode ser assinado como
  está: a decisão sobre ele, com o parecer do advogado (item 076), vem antes de janeiro.
- **Marcação sem localização** (implementa a decisão 140; migration 160, painel 3.77.0): o app e o WhatsApp deixam de
  recusar. No app, quando a localização falha, aparece **Registrar … sem localização** ("O ponto vale normalmente. Como
  vai sem localização, o seu gestor recebe um aviso na hora."). No WhatsApp, com o pedido de localização aberto, a frase
  explícita **sem localização** (também "sem local", "sem gps", "não consigo mandar/enviar a localização") registra; frase
  solta ("não consigo") ou resposta citando outra mensagem não marcam. A hora é a do recebimento da frase.
- **Aviso ao gestor**, na mesma transação e por último (falha no aviso não desfaz a marcação, com `lock_timeout` de 1 s
  e rastro em `alertas_enviados`): WhatsApp aos supervisores da empresa e aos admins/gestores da conta com WhatsApp e
  "Receber avisos de programação e de ponto" ligado, sem repetir número e nunca ao próprio funcionário; e-mail aos
  admins/gestores com avisos ligados, sensível (o texto sai da fila em 1 h) e com assunto sem nome. Texto mínimo
  (primeiro nome, tipo, data e hora, canal, NSR), neutro, sem presumir fraude (`juridico`). **Limite** (`seguranca`, contra
  laço e banimento do número): no máximo um aviso enviado a cada 10 min e 6 avisos enviados por dia por funcionário
  (conta o que saiu de fato: aviso que falhou ou sem destinatário não segura o seguinte, e "já foi avisado" é sempre
  verdade); além disso a marcação vale e aparece no painel com o selo "sem localização". O comprovante só diz "o seu gestor foi avisado" quando houve
  destinatário; senão, "Avise o seu gestor".
- **Não muda:** a URA (canal sem GPS, sem aviso por marcação); o afastado continua bloqueado (decisão 140). O aviso e o
  selo nunca geram falta, desconto ou ocorrência sozinhos.
- **Limite conhecido** (`seguranca`): o app aceita a coordenada que o aparelho informa; quem quiser fraudar manda a
  coordenada do local e não dispara aviso. O aviso pega a falta de localização, não a falsa.
- Pendências (`seguranca`): ~~antes da produção, o aviso de privacidade cita o aviso ao gestor~~ — feito em 30/12 (aviso
  v6, painel 3.78.0, que também troca o "ponto oficial em 01/12" pela fase de implantação do caminho A; texto do
  `juridico` em `docs/modulo-registro-de-ponto/aviso-de-privacidade.md`); ~~até 31/12, a limpeza do texto
  sensível de `alertas_email` vai para o cron~~ — feito em 31/12 (migration 161: o vigia do motor limpa a cada 5 minutos);
  ~~sem prazo: contagem de marcações sem localização por funcionário no painel (30 dias)~~ — feito em 31/12 (migration
  162, painel 3.79.0).
