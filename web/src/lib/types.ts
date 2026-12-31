export type Semaforo = 'verde' | 'ambar' | 'vermelho' | 'cinza'
export type Prioridade = 'baixa' | 'normal' | 'urgente'
export type Papel = 'admin' | 'gestor' | 'leitura'
export type StatusEscala =
  | 'rascunho' | 'agendada' | 'notificada' | 'confirmada' | 'recusada'
  | 'reagendada' | 'em_execucao' | 'concluida' | 'cancelada'

export interface ContaDoUsuario { id: string; nome: string; papel: Papel }
export interface Acesso {
  email: string | null; papel: Papel | null; nome: string | null; ve_saude?: boolean; rh_folhas?: boolean; mfa_obrigatorio?: boolean
  conta?: string | null; contas?: ContaDoUsuario[]; plataforma?: boolean
}
export interface ContaPlataforma {
  id: string; nome: string; ativa: boolean; criada_em: string; membros: number; admins: string[]; modulos: string[]
  uf: string | null; municipio: string | null   // sede da conta: define os feriados (migration 131)
  // ciclo de vida e o que falta para operar (F8a, migration 141); opcionais até a migration chegar ao banco
  estado?: 'ativa' | 'encerrada' | 'apagando' | 'custodia' | 'apagada'
  encerrada_em?: string | null; apagar_em?: string | null   // F8b, migration 142
  provisionamento?: { item: 'admin' | 'login' | 'sede' | 'canal' | 'empresa' | 'equipe'; ok: boolean; detalhe: string }[]
}

export interface Feriado {
  id: number; data: string; nome: string; abrangencia: 'nacional' | 'estadual' | 'municipal' | 'facultativo'
  uf: string | null; municipio: string | null
}

export interface EscalaPainel {
  id: string
  data_servico: string
  hora_inicio: string
  tecnico: string
  telefone: string
  local: string
  endereco: string
  link_maps: string | null
  descricao_tarefa: string
  status: StatusEscala
  prioridade: Prioridade
  ultimo_envio_tipo: string | null
  tentativa: number | null
  status_envio: string | null
  enviada_em: string | null
  entregue_em: string | null
  lida_em: string | null
  resposta: string | null
  respondida_em: string | null
  supervisor_avisado_em: string | null
  semaforo: Semaforo
  pode_remover: boolean
  teste: boolean
  perfil_teste: boolean
  turno: Turno | null
  hora_fim_prevista: string | null
  duracao_prevista_min: number | null
  intervalo_min: number | null
  minutos_noturnos: number | null
}

export type Turno = 'diurno' | 'noturno' | 'misto'

export interface Jornada {
  turno: Turno; trabalho_min: number; intervalo_min: number; minutos_noturnos: number; hora_fim: string
}

export interface Pendencias {
  data: string
  total_tecnicos: number
  sem_escala: { id: string; nome: string; funcao: string }[]
  rascunhos: number
  prazo: string
  exige_escala: boolean
  feriado?: string | null; afastados?: number
}

export interface Resumo {
  total: number; confirmadas: number; recusadas: number; aguardando: number
  nao_enviadas: number; criticas: number; pct_confirmacao: number
}

export interface LinhaTempo {
  escala_id: string; created_at: string; evento: string
  status_anterior: string | null; status_novo: string | null; ator: string | null
}

export interface Tecnico {
  id: string; nome: string; telefone_e164: string; funcao: string; equipe: string | null
  is_supervisor: boolean; opt_in: boolean; opt_in_em: string | null; ativo: boolean
  perfil_teste: boolean; desligado_em: string | null; created_at: string
  cpf: string | null; matricula: string | null; admissao: string | null; empresa_id: string | null
}

export interface Local {
  id: string; nome: string; cliente: string | null; endereco: string | null; cep?: string | null; cidade: string | null; uf: string | null
  referencia: string | null; link_maps: string | null; contato_local: string | null
  telefone_contato: string | null; ativo: boolean; created_at: string
  latitude: number | null; longitude: number | null; raio_m: number; cliente_empresa_id: string | null
}

export interface Empresa {
  id: string; cnpj: string; razao_social: string; nome_fantasia: string | null; endereco: string | null; cep?: string | null
  cidade: string; uf: string; fuso: string; empregadora: boolean; ativo: boolean; created_at: string
  logo?: string | null
  exige_registro_intervalo?: boolean   // decisão 100: sem o par de intervalo, o fechamento bloqueia
  cei_caepf_cno?: string | null        // Portaria 671, art. 84, I (migration 107)
}

// Logotipos publicados com o painel (web/public), escolhidos no cadastro da empresa e congelados no espelho (decisão 96)
export const LOGOS_EMPRESA: Record<string, { nome: string; src: string }> = {
  infoxtec: { nome: 'Infoxtec', src: '/logo-infoxtec.png' },
}
/** Logotipo pelo nome gravado na empresa; só os do mapa (nada herdado do protótipo, como "constructor"). */
export const logoEmpresa = (id: string | null | undefined) => id && Object.prototype.hasOwnProperty.call(LOGOS_EMPRESA, id) ? LOGOS_EMPRESA[id] : null

// Dígitos verificadores: a mesma regra de fn_cpf_valido / fn_cnpj_valido no banco
export function cpfValido(v: string): boolean {
  const c = v.replace(/\D/g, '')
  if (!/^\d{11}$/.test(c) || /^(\d)\1{10}$/.test(c)) return false
  const dv = (n: number) => { let s = 0; for (let i = 0; i < n; i++) s += +c[i] * (n + 1 - i); const r = (s * 10) % 11; return r === 10 ? 0 : r }
  return dv(9) === +c[9] && dv(10) === +c[10]
}
// CNPJ alfanumérico (IN RFB 2.229/2024, desde julho de 2026): 12 posições com letras ou dígitos e 2 dígitos
// verificadores; cada caractere vale o código ASCII menos 48 (A = 17), o mesmo cálculo de antes para os só com números
export const limparCnpj = (v: string) => v.toUpperCase().replace(/[^0-9A-Z]/g, '')
export function cnpjValido(v: string): boolean {
  const c = limparCnpj(v)
  if (!/^[0-9A-Z]{12}\d{2}$/.test(c) || /^(.)\1{13}$/.test(c)) return false
  const dv = (n: number) => { const p = n === 12 ? [5,4,3,2,9,8,7,6,5,4,3,2] : [6,5,4,3,2,9,8,7,6,5,4,3,2]; let s = 0; for (let i = 0; i < n; i++) s += (c.charCodeAt(i) - 48) * p[i]; const r = s % 11; return r < 2 ? 0 : 11 - r }
  return dv(12) === +c[12] && dv(13) === +c[13]
}
export function formatCpf(v: string | null): string {
  if (!v) return ''
  const c = v.replace(/[^\d*]/g, '')
  return c.length === 11 ? `${c.slice(0, 3)}.${c.slice(3, 6)}.${c.slice(6, 9)}-${c.slice(9)}` : v
}
export function formatCnpj(v: string): string {
  const c = limparCnpj(v)
  return c.length === 14 ? `${c.slice(0, 2)}.${c.slice(2, 5)}.${c.slice(5, 8)}/${c.slice(8, 12)}-${c.slice(12)}` : v
}
// Máscaras enquanto digita (o banco guarda só os caracteres)
export function mascaraCpf(v: string): string {
  const c = v.replace(/\D/g, '').slice(0, 11)
  return c.replace(/^(\d{3})(\d)/, '$1.$2').replace(/^(\d{3})\.(\d{3})(\d)/, '$1.$2.$3').replace(/\.(\d{3})(\d{1,2})$/, '.$1-$2')
}
export function mascaraCnpj(v: string): string {
  const c = limparCnpj(v).slice(0, 14)
  return [c.slice(0, 2), c.slice(2, 5), c.slice(5, 8)].filter(Boolean).join('.') + (c.length > 8 ? '/' + c.slice(8, 12) : '') + (c.length > 12 ? '-' + c.slice(12) : '')
}
export function mascaraCep(v: string): string {
  const c = v.replace(/\D/g, '').slice(0, 8)
  return c.length > 5 ? `${c.slice(0, 5)}-${c.slice(5)}` : c
}
// Coordenadas a partir do link do Google Maps (formatos "@lat,lng" e "?q=lat,lng")
export function coordenadasDoLink(link: string): { latitude: number; longitude: number } | null {
  const m = link.match(/@(-?\d+\.\d+),(-?\d+\.\d+)/) ?? link.match(/[?&](?:q|query|ll)=(-?\d+\.\d+),\s*(-?\d+\.\d+)/)
  return m ? { latitude: +(+m[1]).toFixed(6), longitude: +(+m[2]).toFixed(6) } : null
}

export interface UsuarioPainel {
  email: string; nome: string | null; papel: Papel; ativo: boolean
  criado_por: string | null; created_at: string; ve_saude: boolean; rh_folhas?: boolean
  telefone_e164?: string | null   // WhatsApp de recuperação das duas etapas (migration 140) e dos avisos de programação (150)
  recebe_avisos?: boolean         // aviso de programação sem confirmação, para quem criou (migration 150)
}

/** Janela do envio automático agora (app_janela_envio, decisão 141). */
export interface JanelaEnvio {
  dentro: boolean; inicio: string | null; fim: string | null; proxima_abertura: string | null; proxima_abertura_texto: string | null
  /** null sem escala ou dentro da janela; false: a escala começa antes de a janela abrir e a mensagem não sai sozinha */
  sai_antes_do_inicio: boolean | null
}
export interface ResultadoLote { tecnico_id: string; tecnico: string | null; escala_id: string | null; resultado: string }

export function formatDate(d: string): string {
  const [y, m, dd] = d.split('-')
  return `${dd}/${m}/${y}`
}
export function formatTime(t: string): string { return t?.slice(0, 5) ?? '' }
export function formatDateTime(iso: string | null): string {
  if (!iso) return '—'
  return new Date(iso).toLocaleString('pt-BR', {
    timeZone: 'America/Bahia', day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit',
  })
}
/** Número do item do backlog com três dígitos: 7 -> '007'. Atribuído pelo banco (migration 43). */
export function numeroBacklog(n: number | null): string { return n === null ? '' : String(n).padStart(3, '0') }
export function hojeBahia(): string { return new Date().toLocaleDateString('en-CA', { timeZone: 'America/Bahia' }) }
export function addDays(d: string, n: number): string {
  const x = new Date(d + 'T12:00:00')
  x.setDate(x.getDate() + n)
  return x.toLocaleDateString('en-CA')
}
export type Nivel = 'basico' | 'intermediario' | 'avancado'

export interface Habilidade {
  id: string; nome: string; categoria: 'tecnica' | 'seguranca' | 'habilitacao' | 'outra'
  descricao: string | null; ativo: boolean
}

/** Documento com validade: NR, CNH, ASO. Separado de habilidade desde a migration 36. */
export interface TipoDocumento {
  id: string; nome: string; descricao: string | null
  palavras_chave: string[]; ativo: boolean; ordem: number
}
export type SituacaoDocumento = 'valido' | 'vencendo' | 'vencido' | 'sem_data'
export interface DocumentoDoTecnico {
  tipo_documento_id: string; documento: string; validade: string | null
  situacao: SituacaoDocumento; documento_id: string | null; arquivos: number
}
export interface TecnicoDocumentos {
  tecnico_id: string; tecnico: string; funcao: string; ativo: boolean; perfil_teste: boolean
  vencidos: number; vencendo: number; sem_data: number
  documentos: DocumentoDoTecnico[]
}
export const SITUACAO_DOC: Record<SituacaoDocumento, { label: string; classe: string }> = {
  valido:   { label: 'Válido',        classe: 'bg-green-100 text-green-800 dark:bg-green-900/30 dark:text-green-300' },
  vencendo: { label: 'Vence em breve', classe: 'bg-amber-100 text-amber-800 dark:bg-amber-900/30 dark:text-amber-300' },
  vencido:  { label: 'Vencido',        classe: 'bg-red-100 text-red-800 dark:bg-red-900/30 dark:text-red-300' },
  sem_data: { label: 'Sem data',       classe: 'bg-red-100 text-red-800 dark:bg-red-900/30 dark:text-red-300' },
}
export interface TecnicoHabilidade {
  tecnico_id: string; tecnico: string; tecnico_ativo: boolean; funcao: string
  habilidade_id: string; habilidade: string; categoria: string
  nivel: Nivel; nivel_valor: number; observacao: string | null; atualizado_em: string
}
export interface RequisitoTipo { habilidade_id: string; habilidade: string; nivel_minimo: Nivel }
export interface RequisitoDocumento { tipo_documento_id: string; documento: string }
export interface TipoAtividade {
  id: string; nome: string; descricao: string | null; ativo: boolean
  requisitos: RequisitoTipo[]; documentos: RequisitoDocumento[]
}
export interface Aptidao { tecnico_id: string; nome: string; apto: boolean; faltando: string[] }

export interface TecnicoNoLocal {
  escala_id: string; tecnico: string; telefone: string; hora: string; fim: string | null
  status: StatusEscala; status_envio: string | null; tarefa: string; tipo: string | null
}
/** Situação do motor de envio (migration 44). */
export interface IndicadoresResposta {
  dias: number; respostas: number; mediana_resposta_min: number | null
  recusas: { motivo: string; rotulo: string; total: number }[]
}

export interface EscalaEdicao {
  id: string; tecnico_id: string; data_servico: string; hora_inicio: string
  local_id: string | null; descricao_tarefa: string; status: StatusEscala
}

export type EstadoSaude = 'ok' | 'atencao' | 'falha' | 'info'
export interface ItemSaude { grupo: string; item: string; estado: EstadoSaude; detalhe: string }
export interface ChecklistSaude { gerado_em: string; itens: ItemSaude[] }

export interface EstadoMotor {
  ultima_execucao_ok: string; minutos: number; limite_min: number; em_dia: boolean
  alerta_ativo: boolean; motor_agendado: boolean; vigia_agendado: boolean
}
export interface PainelLocal {
  local_id: string | null; local: string; endereco: string | null; link_maps: string | null
  primeira_hora: string | null; total: number; confirmadas: number; aguardando: number
  recusadas: number; em_execucao: number; concluidas: number; criticas: number
  pct_aceite: number; pct_conclusao: number; tecnicos: TecnicoNoLocal[]
}

export const NIVEL_LABEL: Record<Nivel, string> = {
  basico: 'Básico', intermediario: 'Intermediário', avancado: 'Avançado',
}
export function diasAte(data: string | null): number | null {
  if (!data) return null
  const hoje = new Date(new Date().toLocaleDateString('en-CA', { timeZone: 'America/Bahia' }) + 'T12:00:00')
  const alvo = new Date(data + 'T12:00:00')
  return Math.round((alvo.getTime() - hoje.getTime()) / 86400000)
}

export interface Ligacao {
  id: string; tentativa: number; digito: string | null; duracao_seg: number | null
  criada_em: string; erro: string | null
  status: 'criada' | 'discando' | 'atendida' | 'sem_resposta' | 'ocupado' | 'falha' | 'encerrada'
}
export const LIGACAO_LABEL: Record<Ligacao['status'], string> = {
  criada: 'preparando', discando: 'discando', atendida: 'atendida',
  sem_resposta: 'não atendeu', ocupado: 'ocupado', falha: 'falhou', encerrada: 'encerrada',
}

/** Grupos do Roadmap. Qualquer valor fora desta lista cai no grupo "Outros" em vez de quebrar. */
export type GrupoBacklog = 'backlog' | 'entrega' | 'divida' | 'seguranca' | 'saas' | string
export const GRUPO_BACKLOG: Record<string, { titulo: string; tag: string; classe: string }> = {
  backlog:   { titulo: 'Backlog — funcionalidades', tag: 'Backlog',   classe: 'bg-primary/10 text-primary' },
  entrega:   { titulo: 'Já implantado',             tag: 'Entrega',   classe: 'bg-green-100 text-green-800 dark:bg-green-900/30 dark:text-green-300' },
  divida:    { titulo: 'Dívidas técnicas',          tag: 'Dívida',    classe: 'bg-amber-100 text-amber-800 dark:bg-amber-900/30 dark:text-amber-300' },
  seguranca: { titulo: 'Segurança e homologação',   tag: 'Segurança', classe: 'bg-red-100 text-red-800 dark:bg-red-900/30 dark:text-red-300' },
  saas:      { titulo: 'Transformação em SaaS',     tag: 'SaaS',      classe: 'bg-indigo-100 text-indigo-800 dark:bg-indigo-900/30 dark:text-indigo-300' },
}
export const GRUPO_PADRAO = { titulo: 'Outros', tag: 'Outro', classe: 'bg-muted text-muted-foreground' }
export const grupoDe = (tipo: string) => GRUPO_BACKLOG[tipo] ?? GRUPO_PADRAO

export type StatusBacklog = 'concluido' | 'parcial' | 'em_andamento' | 'bloqueado' | 'planejado'
export interface ItemBacklog {
  id: string; numero: number | null; tipo: GrupoBacklog
  titulo: string; descricao: string | null; status: StatusBacklog
  esforco: 'P' | 'M' | 'G' | null; depende_de: string | null; observacao: string | null
  entregue_em: string | null; ordem: number; updated_at: string
  coluna: ColunaKanban; posicao: number
}
export type ColunaKanban = 'backlog' | 'a_fazer' | 'fazendo' | 'revisao' | 'feito'
export const COLUNAS_KANBAN: { id: ColunaKanban; titulo: string; dica: string }[] = [
  { id: 'backlog',  titulo: 'Backlog',  dica: 'Ideias e itens sem data' },
  { id: 'a_fazer',  titulo: 'A fazer',  dica: 'Priorizado para a próxima rodada' },
  { id: 'fazendo',  titulo: 'Fazendo',  dica: 'Em desenvolvimento agora' },
  { id: 'revisao',  titulo: 'Revisão',  dica: 'Construído, aguardando teste ou deploy' },
  { id: 'feito',    titulo: 'Feito',    dica: 'Em produção' },
]
export const STATUS_BACKLOG: Record<StatusBacklog, { label: string; classe: string; barra: string }> = {
  concluido:    { label: 'Concluído',   classe: 'bg-green-100 text-green-800 dark:bg-green-900/30 dark:text-green-300', barra: 'bg-green-500' },
  parcial:      { label: 'Parcial',     classe: 'bg-blue-100 text-blue-800 dark:bg-blue-900/30 dark:text-blue-300',    barra: 'bg-blue-500' },
  em_andamento: { label: 'Em andamento', classe: 'bg-amber-100 text-amber-800 dark:bg-amber-900/30 dark:text-amber-300', barra: 'bg-amber-500' },
  bloqueado:    { label: 'Bloqueado',   classe: 'bg-red-100 text-red-800 dark:bg-red-900/30 dark:text-red-300',        barra: 'bg-red-500' },
  planejado:    { label: 'Planejado',   classe: 'bg-gray-100 text-gray-600 dark:bg-gray-800 dark:text-gray-400',       barra: 'bg-gray-400' },
}
export const ESFORCO_LABEL: Record<string, string> = { P: 'até 3 dias', M: '1 a 2 semanas', G: '3 semanas ou mais' }

export interface Documento {
  id: string; tecnico_id: string; tecnico: string
  tipo_documento_id: string | null; documento: string | null
  caminho: string | null; nome_arquivo: string; mime: string | null; tamanho_bytes: number | null
  validade: string | null; ocr_em: string | null; enviado_por: string; created_at: string
  restrito?: boolean   // documento de saúde (ASO) para quem não tem ve_saude: sem caminho (migration 145)
}

export const CATEGORIA_LABEL: Record<string, string> = {
  tecnica: 'Técnica', seguranca: 'Segurança', habilitacao: 'Habilitação', outra: 'Outra',
}

export function fmtDuracao(min: number | null | undefined): string {
  if (!min || min <= 0) return '—'
  const h = Math.floor(min / 60), m = min % 60
  return m === 0 ? `${h}h` : `${h}h${String(m).padStart(2, '0')}`
}
export const TURNO_LABEL: Record<Turno, string> = { diurno: 'Diurna', noturno: 'Noturna', misto: 'Mista' }
export function descricaoJornada(turno: Turno | null, trabalho: number | null, intervalo: number | null): string {
  if (!turno || !trabalho) return '—'
  const base = turno === 'diurno' ? `${fmtDuracao(trabalho)} de trabalho` : `8h CLT (${fmtDuracao(trabalho)} de relógio)`
  return `${TURNO_LABEL[turno]} · ${base}${intervalo ? ` + ${fmtDuracao(intervalo)} de intervalo` : ''}`
}

export function telefoneValido(t: string): boolean { return /^[1-9]\d{9,14}$/.test(t.replace(/\D/g, '')) }

export const SEMAFORO_CLASSES: Record<Semaforo, string> = {
  verde: 'bg-green-100 text-green-800 dark:bg-green-900/30 dark:text-green-300',
  ambar: 'bg-amber-100 text-amber-800 dark:bg-amber-900/30 dark:text-amber-300',
  vermelho: 'bg-red-100 text-red-800 dark:bg-red-900/30 dark:text-red-300',
  cinza: 'bg-gray-100 text-gray-600 dark:bg-gray-800 dark:text-gray-400',
}
export const SEMAFORO_DOT: Record<Semaforo, string> = {
  verde: 'bg-green-500', ambar: 'bg-amber-500', vermelho: 'bg-red-500', cinza: 'bg-gray-400',
}
export const STATUS_LABEL: Record<StatusEscala, string> = {
  rascunho: 'Rascunho', agendada: 'Agendada', notificada: 'Notificada', confirmada: 'Confirmada',
  recusada: 'Recusada', reagendada: 'Reagendada', em_execucao: 'Em execução',
  concluida: 'Concluída', cancelada: 'Cancelada',
}
export const PRIORIDADE_LABEL: Record<Prioridade, string> = { baixa: 'Baixa', normal: 'Normal', urgente: 'Urgente' }
export const PAPEL_LABEL: Record<Papel, string> = { admin: 'Administrador', gestor: 'Gestor', leitura: 'Somente leitura' }
export const ENVIO_LABEL: Record<string, string> = {
  enfileirada: 'enviando', enviada: 'enviada', entregue: 'entregue', lida: 'lida', falha: 'falha',
}

// Módulo Registro de Ponto: app do funcionário (/ponto)
export type PontoTipo = 'entrada' | 'saida_almoco' | 'volta_almoco' | 'saida' | 'inicio_he' | 'fim_he'
export interface PontoEu {
  nome: string; empresa: string; ciente: boolean
  hoje: { nsr: number; tipo: PontoTipo; hora: string; dentro_area: boolean | null }[]
  afastado_ate?: string | null
}
export interface PontoMarcacao {
  nsr: number; data: string; hora: string; tipo: PontoTipo; canal: string; local: string | null
  dentro_area: boolean | null; autenticacao: string
}
export interface PontoComprovante {
  marcacao_id: string; nsr: number; empresa: string; cnpj: string; trabalhador: string; cpf: string
  data: string; hora: string; tipo: PontoTipo; canal: string; local: string | null
  dentro_area: boolean | null; distancia_m: number | null; autenticacao: string
  login_origem: 'whatsapp' | 'gestor' | null
  avisos?: string[]   // avisos de jornada (intervalo, hora extra, interjornada) — a marcação vale
  sem_localizacao?: boolean   // app ou WhatsApp sem coordenada (migration 160)
  aviso_gestor?: 'avisado' | 'limitado' | 'sem_destinatario' | 'falhou'
  aviso_gestor_texto?: string   // texto ao funcionário, montado no banco
}

// Painel: acompanhamento do ponto pelo gestor (backlog 090, migration 56)
export const PONTO_ROTULO: Record<string, string> = {
  entrada: 'Entrada', saida_almoco: 'Saída almoço', volta_almoco: 'Volta almoço',
  saida: 'Saída', inicio_he: 'Início HE', fim_he: 'Fim HE',
}
export interface PontoHoje {
  tecnico_id: string; tecnico: string; empresa: string; escala_hora: string | null; escala_local: string | null
  marcacoes: number; ultima_tipo: string | null; ultima_hora: string | null; fora_area: number
  situacao: 'com_marcacao' | 'sem_entrada' | 'sem_marcacao'
}
// Marcações sem localização por funcionário nos últimos dias (migration 162; só admin e gestor)
export interface PontoSemLocal { tecnico_id: string; quantidade: number; ultima: string }
export interface PontoAcompanhamento {
  id: string; nsr: number; empresa: string; tecnico_id: string; tecnico: string; momento: string
  data: string; hora: string; tipo: string; canal: string; local: string | null; distancia_m: number | null
  dentro_area: boolean | null; login_origem: string | null; gestor: string | null; autenticacao: string
  latitude: number | null; longitude: number | null; ajustada: boolean
}
export interface PontoGeo { id: string; bairro: string | null; cidade: string | null; uf: string | null; geo_status: 'pendente' | 'enviado' | 'ok' | 'erro' }
// Espelho de jornada (backlog 084, migration 61)
export interface PontoEspelho {
  tecnico_id: string; tecnico: string; data: string; escala_hora: string | null
  entrada: string | null; saida_almoco: string | null; volta_almoco: string | null; saida: string | null
  trabalhado_min: number | null; intervalo_min: number | null; he_min: number | null
  atraso_min: number | null; interjornada_min: number | null; alertas: string[]; ajustes: number; abono: string | null
}
// Pedido de ajuste do funcionário (084 entrega 3, migration 66); leitura recebe observação e resposta nulas
export interface PontoJustificativa {
  id: string; numero: number; tecnico_id: string; tecnico: string; motivo: string; motivo_nome: string; grupo: string
  data: string; detalhe: string; tipo_marcacao: string | null; hora: string | null; hora_ini: string | null; hora_fim: string | null
  observacao: string | null; canal: 'app' | 'whatsapp'; status: 'pendente' | 'aprovada' | 'negada' | 'cancelada'
  decidido_por: string | null; decidido_em: string | null; resposta: string | null; criado_em: string; abono_estornado: boolean
  data_fim: string | null; restrito: boolean; pode_decidir: boolean; anexos: number; alerta_limite: string | null; fora_prazo: boolean
  ponto_30d: number | null; dias_uteis_espera: number | null
}
// Métrica dos pedidos no período (migration 72, E3)
export interface PontoMetricas { recebidos: number; decididos: number; no_prazo: number; pendentes: number; parados: number; inclusoes_manuais: number }
export interface PontoAbono {
  id: string; tecnico_id: string; tecnico: string; data: string; detalhe: string; pedido: number | null
  estornado: boolean; motivo: string | null; autor: string | null; criado_em: string
}
// App do funcionário: meus pedidos
export interface PontoMeuPedido { numero: number; motivo: string; data: string; detalhe: string; status: PontoJustificativa['status']; resposta: string | null; criado_em: string; alerta: string | null }
// Ajuste de ponto com justificativa (backlog 084 entrega 2, migration 65); leitura recebe motivo e autor nulos
export interface PontoAjuste {
  id: string; tecnico_id: string; tecnico: string; data: string; hora: string
  acao: 'incluir' | 'desconsiderar'; tipo: string; marcacao_nsr: number | null
  desfaz_inclusao: boolean; desconsiderado: boolean
  motivo: string | null; autor: string | null; criado_em: string
}
export const ALERTA_JORNADA: Record<string, string> = {
  intervalo_curto: 'Intervalo abaixo do mínimo', intervalo_longo: 'Intervalo acima de 2 h',
  sem_intervalo: 'Sem intervalo', he_acima_limite: 'HE acima de 2 h', interjornada_curta: 'Interjornada < 11 h',
  atraso: 'Atraso', incompleta: 'Marcação faltando', falta: 'Falta', falta_abonada: 'Falta abonada', atraso_abonado: 'Atraso abonado',
}
export function minutosHm(m: number | null | undefined): string {
  if (m == null) return '—'
  return `${Math.floor(m / 60)}h${String(m % 60).padStart(2, '0')}`
}

// Documento aberto no cofre, com os dados do timbre (migration 71, decisão 62)
export interface PontoDocumento {
  tipo: string; conteudo: string; visto_por: string; em: string
  registro: string | null; codigo: string | null; empresa: string; pedido: number
  recebido_em: string | null; canal: string; sha256: string; integro: boolean
}

// Conferência do QR do documento
export type PontoVerificacao = { encontrado: false } | {
  encontrado: true; registro: string; empresa: string; pedido: number; tecnico: string; motivo: string
  periodo: string; recebido_em: string; canal: string; status: string; decidido_por: string | null
  decidido_em: string | null; sha256: string; integro: boolean | null; descartado: boolean; descartado_em: string | null
}

/** Painel gerencial de aderência (migration 85, backlog 099): só números agregados, sem nome. */
export interface PainelGerencial {
  de: string; ate: string; apurado_ate: string
  escala: {
    enviadas: number; respondidas_whatsapp: number; respondidas_ura: number; sem_resposta: number
    precisaram_ura: number; confirmadas: number; recusadas: number; mediana_resposta_min: number | null
    ligacoes: number; ligacoes_atendidas: number
  }
  ponto: {
    funcionarios: number; dias_apurados: number; dias_trabalhados: number; marcacoes: number; ajustes: number
    dias_abonados: number; minutos_abonados: number; minutos_hora_extra: number; saldo_min: number
    alertas: Record<string, number>; semanas: number; semanas_acima_44h: number; semanas_abaixo_esperado: number
    jornada: { dia_util_min: number; sabado_min: number; sabado_sem_expediente_abona: boolean; pela_escala?: boolean; escalas?: number; semana_max_min: number
               tolerancia_dia_min: number }
  }
}

/** Dossiê de conformidade por local (migration 86, backlog 100): situação dos documentos na data do serviço. */
export type SituacaoDossie = 'valido' | 'vencendo' | 'vencido' | 'sem_data' | 'nao_cadastrado'
export interface DossieLocal {
  registro: number; gerado_em: string; gerado_por: string; data: string; aviso_dias: number
  local: { nome: string; cliente: string | null; endereco: string | null; cidade: string | null }
  tecnicos: {
    tecnico: string; funcao: string | null; hora: string; atividades: string | null; sem_atividade: boolean; apto: boolean
    documentos: { documento: string; validade: string | null; situacao: SituacaoDossie }[]
  }[]
}

/** AFD do REP-P, versão de conferência (migration 87, backlog 085): texto ISO 8859-1 com CR LF. */
export interface PontoAfd { nome: string; conteudo: string; marcacoes: number; registros: number; de: string; sha256: string; conferencia: boolean; aviso: string }
/** Arquivo Eletrônico de Jornada (Art. 83, decisão 139). */
export interface PontoAej {
  nome: string; conteudo: string; sha256: string; conferencia: boolean; aviso: string
  contagens: { vinculos: number; horarios: number; marcacoes: number; ausencias: number }
}

/** Espelho mensal congelado (migration 88, decisão 82). */
/** Folha assinada no cofre de RH (decisão 86). */
export interface FolhaCofre {
  id: string; tecnico_id: string; tecnico: string; empresa: string; competencia: string; registro: number; versao: number
  codigo: string; assinado_em: string; acessos: number
}
export interface PontoEspelhoEmitido {
  id: string; tecnico_id: string; tecnico: string; empresa: string; versao: number; registro: number; codigo: string
  emitido_em: string; enviado_em: string | null; assinado_em: string | null
}
/** Conferência pública do QR: sem dado pessoal. */
export interface ConferenciaEspelho {
  encontrado: boolean; registro?: number; versao?: number; empresa?: string; cnpj?: string; competencia?: string
  emitido_em?: string; substituido?: boolean; integro?: boolean; assinado_em?: string | null
  assinatura_integra?: boolean | null; assinatura_chave_indisponivel?: boolean; sha256?: string
  pdf_sha256?: string | null; pdf_gerado_em?: string | null   // PDF assinado entregue ao funcionário (migration 107)
}

/** Conteúdo congelado do espelho mensal (fn_ponto_espelho_conteudo, Portaria 671 Art. 84). */
export interface EspelhoConteudo {
  documento?: string   // título do art. 84 (migration 107)
  empregador: { razao_social: string; cnpj: string; logo?: string; cei_caepf_cno?: string | null; endereco?: string | null }
  trabalhador: { nome: string; cpf: string; admissao: string | null; funcao: string | null }
  competencia: string; de: string; ate: string
  jornada: {
    dia_util_min: number; sabado_min: number; intervalo_min: number; pre_assinalado?: boolean
    // horário e jornada contratual de cada escala do mês (art. 84, IV; migration 107)
    escalas?: { escala: string; de: string; ate: string; tipo?: string; entrada?: string | null; intervalo_min?: number | null
                semanal_min?: number | null; plantao_min?: number | null }[]
  }
  dias: ({ data: string } & Partial<Omit<PontoEspelho, 'alertas'>> & {
    alertas?: string[]; abonado_min?: number
    // a partir da migration 90 (decisão 83); espelhos emitidos antes não têm
    previsto_min?: number; he50_min?: number; he100_min?: number; noturno_min?: number; debito_min?: number
    duracao_min?: number   // com a hora noturna reduzida (art. 84, VI; migration 107)
    feriado?: string | null
    folga_de?: string | null; compensado_em?: string | null   // folga compensatória (decisão 84)
    abono_motivo?: string   // de onde vem o abono, sem o motivo de saúde (decisão 97)
  })[]
  ajustes: { acao: 'incluir' | 'desconsiderar'; data: string; hora: string; tipo: string; motivo: string }[]
  totais: { trabalhado_min: number; he_min: number; faltas: number; atrasos: number; dias_abonados: number }
  resumo?: EspelhoResumo
  avisos?: string[]
}
/** Resumo de horas do espelho: o que será pago e o que será descontado (decisão 83). Tudo em minutos. */
export interface EspelhoResumo {
  a_pagar: { he50_min: number; he100_min: number; noturno_reduzidas_min: number; intervalo_nao_concedido_min: number }
  a_descontar: { debito_min: number; dias_sem_registro: number; semanas_com_falta: number }
  informativo: {
    previsto_min: number; trabalhado_min: number; noturno_relogio_min: number; abonado_justificado_min: number
    abonado_empresa_min: number; sabados_sem_expediente: number; dias_abonados_justificados: number
    folgas_compensatorias?: number; domingos_feriados_compensados?: number; dias_trabalhados: number
    dias_he_acima_2h: number; interjornada_curta: number; registros: number; feriados: string[]
  }
}
/** Espelho emitido com o conteúdo e a assinatura (app do funcionário e painel do gestor). */
export interface EspelhoCompleto {
  id: string; registro: number; versao: number; codigo: string; sha256: string; emitido_em: string
  substituido: boolean; conteudo: EspelhoConteudo | null; assinado_em: string | null; assinatura_png: string | null
}

/** Escala / Carga Horária (decisão 88): item de validação da CLT. */
export interface ItemValidacao { codigo: string; texto: string }
export interface ValidacaoCarga {
  semanal_min: number; bloqueios: ItemValidacao[]; riscos: ItemValidacao[]; avisos: ItemValidacao[]
  /** Texto exato do termo de aceite, montado pelo banco (sem a hora, que entra ao salvar). */
  termo?: string | null
}
export type TipoCarga = 'semanal' | 'revezamento' | '12x36'
export interface ModeloCarga { nome: string; tipo: TipoCarga; minutos?: number[]; plantao_min?: number; intervalo_min: number; dsr_dia?: number }
export interface CargaHoraria {
  id: string; empresa_id: string; empresa: string; nome: string; tipo: TipoCarga; minutos: number[] | null
  plantao_min: number | null; intervalo_min: number; entrada: string | null; semanal_min: number; riscos: ItemValidacao[]
  ativo: boolean; criado_por: string | null; created_at: string; atribuicoes: number
  aceite_nome: string | null; aceite_em: string | null; aceite_texto: string | null; aceite_sha256: string | null
  dsr_dia: number | null
}
export type AlvoCarga = 'empresa' | 'time' | 'tecnico'
export interface CargaAtribuicao {
  id: string; carga_id: string; carga: string; empresa_id: string; empresa: string; alvo: AlvoCarga; alvo_id: string
  alvo_nome: string; inicio: string; fim: string; situacao: 'vigente' | 'futura' | 'encerrada' | 'cancelada'; criado_por: string | null
}
export interface CargaFuncionario {
  tecnico_id: string; tecnico: string; empresa: string | null; time_nome: string | null; carga: string
  origem: 'funcionário' | 'time' | 'empresa' | 'padrão'; semanal_min: number
}
export interface TimeEquipe { id: string; empresa_id: string; empresa: string; nome: string; ativo: boolean; membros: number }

/** Limite de 2 h extras no dia pela escala (decisão 90): previsão do dia com a Programação nova. */
export interface ProgramacaoLimite {
  tecnico_id: string; tecnico: string; previsto_min: number; contratual_min: number; limite_min: number
  excedente_min: number; termo: string | null
}
export type MotivoExcesso = 'forca_maior' | 'servico_inadiavel' | 'prejuizo_evidente' | 'outro'
/** Aceite da empresa enviado com a Programação que passa do limite. vistos: excesso mostrado por técnico. */
export interface AceiteProgramacao { aceito: boolean; motivo: MotivoExcesso; justificativa: string; vistos: Record<string, number> }
export interface AceiteProgramacaoAssinado {
  id: string; data: string; tecnico: string; previsto_min: number; contratual_min: number; excedente_min: number
  motivo: string; justificativa: string; nome: string; aceito_em: string; texto: string; sha256: string
}
/** Alerta Crítico: funcionário com carga horária excedida (app_carga_excedida). */
export interface CargaExcedida {
  mes: string; apurado_ate?: string; limite_dia_min: number; hoje: number; mes_total: number; aceites_mes?: number | null
  funcionarios: {
    tecnico_id: string; tecnico: string; empresa: string; dias_acima: number; maior_he_min: number; he_mes_min: number
    limite_mes_min: number; hoje_he_min: number; hoje_acima: boolean; ultimo_dia: string | null; aceites: number | null
  }[]
}

// Validação e fechamento da folha mensal (migrations 101 e 102, decisões 96 e 97)
type DiaPendencia = { data: string; bloqueia: boolean; nivel: 'bloqueia' | 'confirmar' }
export type PendenciaFolha = DiaPendencia & (
  | { tipo: 'pedido_pendente'; numero: number }
  | { tipo: 'marcacao_incompleta' | 'marcacao_duplicada' | 'abono_em_dia_trabalhado'; marcacoes: number }
  | { tipo: 'sem_registro'; minutos: number }
  | { tipo: 'intervalo_nao_registrado'; trabalhado_min: number | null }
  | { tipo: 'he_pendente' | 'he_reprovada'; numero: number; hora: string }
  | { tipo: 'intervalo_curto' | 'sem_intervalo' | 'he_acima_limite' | 'interjornada_curta'; intervalo_min: number | null; he_min: number | null; interjornada_min: number | null })
export interface FuncionarioFolha {
  tecnico_id: string; nome: string; empresa: string; pendencias: PendenciaFolha[]
  bloqueios: number; a_confirmar: number; sem_registro: number; com_ponto: boolean
  espelho: { id: string; versao: number; registro: number; emitido_em: string; enviado_em: string | null; assinado_em: string | null } | null
  fechado: { fechado_por: string | null; fechado_em: string; ocorrencias_confirmadas: number } | null
}
export interface ValidacaoFolha { competencia: string; funcionarios: FuncionarioFolha[] }
export type FechamentoFolha =
  | { situacao: 'pendente'; pendencias: PendenciaFolha[] }
  | { situacao: 'confirmar'; ocorrencias: PendenciaFolha[] }
  | { situacao: 'sem_dados' }
  | { situacao: 'fechado' | 'sem_mudanca' | 'ja_assinado'; espelho: string; ocorrencias_confirmadas: number }
export interface PreviaFolha { conteudo: EspelhoConteudo; pendencias: PendenciaFolha[] }

// Hora extra iniciada pelo funcionário e a decisão (migration 106, decisão 100 parte 2)
export interface PontoHeAutorizacao {
  id: string; numero: number; tecnico_id: string; nome: string; data: string; hora: string
  origem: 'programada' | 'pedido'; status: 'pendente' | 'aprovada' | 'reprovada'
  decidido_em: string | null; canal: 'programacao' | 'whatsapp' | 'painel' | null; decidido_por: string | null
}

/** PDF do espelho assinado, guardado no sistema (migration 107). Sem PDF ainda: pronto = false. */
export interface EspelhoPdf { pronto: boolean; pdf?: string; sha256?: string; nome?: string }
/** Baixa o PDF do espelho assinado que veio do banco em base64. */
export function baixarPdf(p: EspelhoPdf) {
  if (!p.pdf) return
  const bytes = Uint8Array.from(atob(p.pdf), c => c.charCodeAt(0))
  const url = URL.createObjectURL(new Blob([bytes], { type: 'application/pdf' }))
  const a = document.createElement('a')
  a.href = url
  a.download = p.nome ?? 'espelho-de-ponto.pdf'
  a.click()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

/** Comprovante de registro de ponto (Portaria 671, art. 79; migration 110), das últimas 48 horas. */
export interface ComprovanteRegistro {
  titulo: string; nsr: number; tipo: string; canal: string; empregador: string; cnpj: string; cei_caepf_cno: string | null
  local: string | null; trabalhador: string; cpf: string; data: string; hora: string; fuso: string; inpi: string | null; sha256: string
}

/** Resposta da Edge Function consulta-cadastro (CNPJ na Receita, CEP nos Correios). */
export interface ConsultaCadastro {
  ok: boolean; erro?: string; fonte?: string
  razao_social?: string | null; nome_fantasia?: string | null; situacao?: string | null
  logradouro?: string | null; numero?: string | null; complemento?: string | null; bairro?: string | null
  cidade?: string | null; uf?: string | null; cep?: string | null
}
/** Endereço numa linha a partir da consulta: "Rua X, 10, Sala 2 - Bairro". */
export function enderecoDaConsulta(r: ConsultaCadastro): string {
  const rua = [r.logradouro, r.numero, r.complemento].filter(Boolean).join(', ')
  return [rua, r.bairro].filter(Boolean).join(' - ')
}

// exportação completa da conta (F8c, migration 143)
export interface Exportacao {
  id: string; origem: 'admin' | 'plataforma' | 'encerramento'; estado: 'pendente' | 'gerando' | 'pronta' | 'falhou' | 'expirando' | 'expirada'
  pedido_por: string; criado_em: string; concluido_em: string | null; expira_em: string | null; tamanho: number | null
  manifesto_sha256: string | null; erro: string | null
  saude?: boolean; tamanho_saude?: number | null; baixas?: number   // F8c-2, migration 144
  pode_baixar?: boolean   // pacote com o espelho assinado: só quem tem acesso às folhas (migration 145)
}
