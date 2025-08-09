import { z } from 'zod'
import { tool } from 'ai'
import { supabaseServer } from '../utils/supabaseServerClient'

export const getPalletCountsByStatus = tool({
  description: 'Count active pallets per status using v_pallets_completos',
  parameters: z.object({}),
  execute: async () => {
    const { data, error } = await supabaseServer
      .from('v_pallets_completos' as any)
      .select('estado, activo, codigo_pallet')

    if (error) throw error
    const counts = (data || [])
      .filter((p: any) => p.activo)
      .reduce((acc: Record<string, number>, p: any) => {
        const estado = p.estado || 'desconocido'
        acc[estado] = (acc[estado] || 0) + 1
        return acc
      }, {})
    return counts
  }
})

export const getDashboardMetrics = tool({
  description: 'Fetch dashboard metrics via obtener_metricas_dashboard RPC',
  parameters: z.object({}),
  execute: async () => {
    const { data, error } = await (supabaseServer as any)
      .rpc('obtener_metricas_dashboard')
      .single()
    if (error) throw error
    return data
  }
})
