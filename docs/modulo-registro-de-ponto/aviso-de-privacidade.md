# Aviso de privacidade — Registro de ponto (Trilha Ponto)

**Rascunho de 06/10/2026, para revisão do advogado (Gabriel Pirolli).** Será exibido no primeiro
acesso ao app e no primeiro contato pelo WhatsApp, com registro de que o trabalhador tomou ciência.
Os campos entre colchetes são preenchidos por empresa.

---

A **[Razão social do empregador], CNPJ [00.000.000/0000-00]** (controladora) registra a sua jornada
de trabalho para cumprir a obrigação legal do **art. 74 da CLT** e da **Portaria MTP 671/2021**
(LGPD, art. 7º, II).

**O que coletamos em cada marcação:** nome, CPF, matrícula, data e hora (do servidor, na hora legal
brasileira), tipo da marcação, canal utilizado (app, WhatsApp ou telefone) e **a sua localização no
momento da marcação**.

**Localização:** coletada **somente quando você bate o ponto**, nunca de forma contínua. Serve para
confirmar o local de trabalho e prevenir fraude (LGPD, art. 7º, IX — legítimo interesse, com
avaliação registrada). Não coletamos foto, biometria nem dados do seu aparelho além do necessário
para o registro. Para mostrar ao gestor o **bairro e a cidade** da marcação, a localização
**arredondada (cerca de 100 metros)**, sem o seu nome, CPF ou qualquer dado que identifique você, é
consultada no serviço público do OpenStreetMap (Nominatim), que fica fora do Brasil (Reino Unido).

**Segurança do acesso:** o endereço de internet (IP) de cada pedido de código e de cada tentativa de
entrada no app fica guardado por 30 dias, só para impedir tentativas de invasão.

**Por quanto tempo:** 5 anos, prazo da prescrição trabalhista; depois os dados são eliminados.

**Quem opera o sistema:** a **Infoxtec Tecnologia e Serviços Ltda**, CNPJ 04.309.223/0001-96, em nome
do seu empregador (operadora).

**Seus direitos:** você pode pedir acesso, correção e informações sobre o uso dos seus dados pelo
canal **[e-mail do encarregado de dados]**. Suas marcações e comprovantes ficam disponíveis para você
no app.

## Versão v4 (11/10/2026): justificativas com documento

Acrescentado ao aviso do app (`VERSAO_AVISO = 'v4-2026-10-11'`; todo funcionário dá ciência de novo):

> **Justificativas com documento.** Se você pedir um ajuste por falta (atestado, certidão, convocação), o
> documento que você enviar fica guardado **criptografado**, para cumprir a lei trabalhista e permitir a
> defesa de direitos (LGPD art. 11, II, a e d). Só as pessoas autorizadas pelo seu empregador para ver
> atestados abrem o documento, sem baixar, e cada abertura fica registrada. Não precisa informar a doença
> nem o CID. A foto é reduzida no seu celular antes do envio, o que tira dela a localização.

Guarda: 5 anos (prescrição trabalhista); descarte do documento enviado por engano ou a pedido do titular
pelo painel (`app_ponto_anexo_descartar`). Revisão jurídica: persona `juridico` (decisão 58); parecer do
advogado (076) quando disponível.


## Assinatura do espelho mensal (decisão 82)

Quando o empregador envia o espelho de ponto do mês, o funcionário confere no app e, se concordar, assina
desenhando com o dedo. Ficam guardados com o espelho: o desenho da assinatura, a data, a hora, o endereço de
internet (IP) e o tipo de aparelho, para comprovar a ciência do funcionário. A assinatura não é obrigatória
(a Portaria MTP 671/2021, art. 84, não a exige): sem ela, o mês fecha 10 dias depois da emissão do espelho, na data informada na mensagem do WhatsApp e no app. Base legal:
exercício regular de direitos em processo judicial ou administrativo (LGPD art. 7º, VI), para provar a ciência do
espelho, pelo mesmo prazo do ponto (5 anos). A folha assinada só é aberta no painel por quem faz o RH (permissão dada por nome), e cada abertura fica registrada (decisão 86). A cópia da folha e a prova da assinatura podem ser extraídas para a defesa em processo judicial ou administrativo (LGPD art. 7º, VI); cada extração também fica registrada. A conferência pública do QR do espelho não mostra o desenho, o nome nem o CPF. A
informação é dada na própria tela de assinatura.

## Versão v6 (30/12/2026): fase de implantação e marcação sem localização

Texto do app trocado (`VERSAO_AVISO = 'v6-2026-12-30'`, painel 3.78.0; todo funcionário dá ciência de novo). Redação do
`juridico`; pendente o parecer do advogado (item 076) sobre o controle em paralelo no caminho A.

- **1º parágrafo:** sai a Portaria 671 (pelo caminho A, decisão 142, o Trilha ainda não é o REP-P da empresa): "registra
  a sua jornada de trabalho para cumprir a obrigação legal de controle de ponto (CLT, art. 74)".
- **Sai** "O registro de ponto oficial começa em 01/12/2026"; **entra**:
  > **Fase de implantação.** O Trilha ainda está concluindo o registro e o atestado técnico exigidos para o ponto
  > eletrônico. Até lá, o controle de ponto da empresa continua sendo o atual, e o Trilha funciona como apoio. As suas
  > marcações aqui registram a sua jornada e ficam guardadas: marque normalmente e siga as orientações da empresa sobre o
  > controle atual. Os registros de teste feitos até 13/11/2026 foram apagados.
- **Localização:** "quando o celular envia" (deixou de ser obrigatória, decisão 140) e sai "prevenir fraude" (não
  presumir má-fé, decisão 142).
- **Novo:**
  > **Marcação sem localização.** Se o celular não conseguir enviar a localização, você pode marcar mesmo assim, pelo app
  > ou pelo WhatsApp, e o ponto vale normalmente. Nesse caso, o seu gestor recebe na hora um aviso por WhatsApp e por
  > e-mail com o seu primeiro nome, o tipo da marcação, a data e a hora, o canal e o número da marcação (NSR). O aviso não
  > leva o seu CPF e, sozinho, não gera falta nem desconto.

Base legal do aviso ao gestor: obrigação legal de controle de jornada (LGPD art. 7º, II) com legítimo interesse na
integridade do registro (art. 7º, IX), a confirmar pelo `seguranca`.
