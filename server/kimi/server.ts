import express from 'express'
import cors from 'cors'
import { json } from 'body-parser'
import { z } from 'zod'
import { streamText, tool } from 'ai'
import { openai } from '@ai-sdk/openai'
import { getPalletCountsByStatus, getDashboardMetrics } from './tools'

// Environment
const PORT = process.env.KIMI_PORT ? Number(process.env.KIMI_PORT) : 3002
const OPENAI_API_KEY = process.env.OPENAI_API_KEY || ''
const KIMI_MODEL = process.env.KIMI_MODEL || 'gpt-5-nano'
const KIMI_SAFE_MODE = process.env.KIMI_SAFE_MODE === '0' ? false : true

if (!OPENAI_API_KEY) {
  console.warn('[Kimi] OPENAI_API_KEY not set. Set it to enable chat.')
}

const openPrintLabels = tool({
  description: 'Open print labels UI for given entity IDs. This is a UI-only action; never writes data.',
  parameters: z.object({
    type: z.enum(['lote','pallet']),
    ids: z.array(z.string()).min(1)
  }),
  execute: async ({ type, ids }) => {
    return { uiAction: 'OPEN_PRINT_LABELS', payload: { type, ids } }
  }
})

const app = express()
app.use(cors())
app.use(json({ limit: '1mb' }))

app.get('/api/kimi/health', (_req, res) => {
  res.json({ ok: true, model: KIMI_MODEL, safeMode: KIMI_SAFE_MODE })
})

app.post('/api/kimi/chat', async (req, res) => {
  try {
    const { messages } = req.body || {}

    const result = await streamText({
      model: openai(KIMI_MODEL, { apiKey: OPENAI_API_KEY }),
      system: `Eres Kimi, un asistente colaborador, proactivo y no intrusivo para trazabilidad agrícola (SAG). Responde en español con claridad y brevedad. Siempre solicita confirmación explícita antes de cualquier operación con impacto y prioriza lecturas y acciones de UI.`,
      messages,
      tools: {
        getPalletCountsByStatus,
        getDashboardMetrics,
        openPrintLabels,
      },
    })

    res.setHeader('Content-Type', 'text/event-stream')
    for await (const chunk of result.toAIStream()) {
      res.write(chunk)
    }
    res.end()
  } catch (error: any) {
    console.error('[Kimi] chat error', error)
    res.status(500).json({ error: error?.message || 'Internal error' })
  }
})

app.listen(PORT, () => {
  console.log(`[Kimi] server running on http://localhost:${PORT}`)
})
