import { useEffect, useState } from 'react'
import { Clock } from 'lucide-react'
import { api } from '../lib/api'
import type { JanelaEnvio } from '../lib/types'

// Programação fora do envio automático (decisão 141): o motor só envia entre o início e o fim da janela
// (app_janela_envio). Fora dela, a programação fica parada até a janela abrir; se o técnico precisa receber antes,
// quem programa faz o envio forçado no detalhe da programação ("Reenviar WhatsApp", que não depende da janela).
// inicio: data e hora local da escala ("AAAA-MM-DDTHH:MM"), para saber se a mensagem sairia antes de a escala começar
export function useJanelaEnvio(ativo = true, inicio: string | null = null): JanelaEnvio | null {
  const [j, setJ] = useState<JanelaEnvio | null>(null)
  useEffect(() => {
    if (!ativo) return
    let vivo = true
    const ler = () => { api.janelaEnvio(inicio).then(r => { if (vivo) setJ(r) }).catch(() => { /* sem aviso se não conseguir ler */ }) }
    ler()
    const t = setInterval(ler, 60 * 1000)
    return () => { vivo = false; clearInterval(t) }
  }, [ativo, inicio])
  return j
}

export default function AvisoForaDoEnvio({ janela, contexto }: { janela: JanelaEnvio | null; contexto: 'criar' | 'detalhe' }) {
  if (!janela || janela.dentro) return null
  return (
    <div className="flex items-start gap-2 rounded-md border border-amber-300 bg-amber-50 p-3 text-xs text-amber-900 dark:border-amber-800 dark:bg-amber-900/20 dark:text-amber-200">
      <Clock className="mt-0.5 h-4 w-4 shrink-0" />
      <span>
        <strong>Fora do horário de envio automático</strong> ({janela.inicio} às {janela.fim}).
        {janela.sai_antes_do_inicio === false
          ? <> A programação começa antes de o envio automático voltar ({janela.proxima_abertura_texto ?? 'a janela não abre'}):
            <strong> a mensagem não sai sozinha</strong>. {contexto === 'criar' ? 'Depois de criar, abra a programação e use' : 'Use'}{' '}
            <strong>Reenviar WhatsApp</strong> (envio forçado) para o técnico receber.</>
          : contexto === 'criar'
          ? <> A programação será salva, mas a mensagem só sai <strong>{janela.proxima_abertura_texto ?? 'quando o envio automático voltar'}</strong>.
            Se o técnico precisa receber antes, depois de criar abra a programação e use <strong>Reenviar WhatsApp</strong> (envio forçado).</>
          : <> Esta programação só seria enviada <strong>{janela.proxima_abertura_texto ?? 'quando o envio automático voltar'}</strong>.
            Para o técnico receber agora, use <strong>Reenviar WhatsApp</strong> (envio forçado).</>}
      </span>
    </div>
  )
}
