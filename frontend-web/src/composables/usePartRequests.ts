// Pedidos de repuestos y tóner: el técnico los envía desde donde ve el saldo; Administrador y Coordinador los ven en
// el menú y en "Técnicos" y los marcan como atendidos.
import { ref } from 'vue'
import { ElMessage } from 'element-plus'
import * as inventoryApi from '../api/inventory'
import type { PartRequestDto } from '../api/inventory'
import { apiErrorMessage } from '../utils/apiError'

export type PartRequestState = 'available' | 'sent' | 'none'

// ── Técnico ───────────────────────────────────────────────────────────────────────────────────────

export function usePartRequestSender() {
  // Por ítem y no por fila: el mismo repuesto puede verse a la vez en el kit, en los agregados y en el buscador.
  const sent = ref(new Set<string>())
  const sending = ref(new Set<string>())

  function stateOf(item: { itemId: string; canRequest: boolean; requested: boolean }): PartRequestState {
    if (item.requested || sent.value.has(item.itemId)) return 'sent'
    return item.canRequest ? 'available' : 'none'
  }

  const isSending = (itemId: string) => sending.value.has(itemId)

  async function send(request: { itemId: string; assetId?: string | null; clientLocationId?: string | null; inventoryLocationId?: string | null }) {
    if (sending.value.has(request.itemId)) return
    sending.value.add(request.itemId)
    try {
      await inventoryApi.createPartRequest(request)
      sent.value.add(request.itemId)
    } catch (err) {
      console.error('usePartRequestSender.send failed', err)
      ElMessage.error(apiErrorMessage(err, 'No se pudo enviar el pedido.'))
    } finally {
      sending.value.delete(request.itemId)
    }
  }

  // Al volver a pedir los saldos, manda lo que diga el servidor (el pedido pudo haberse atendido).
  const reset = () => sent.value.clear()

  return { stateOf, isSending, send, reset }
}

// ── Staff ─────────────────────────────────────────────────────────────────────────────────────────

const PAGE_SIZE = 200
const MAX_PAGES = 10

// Estado a nivel de módulo: el punto del menú y la vista de Técnicos muestran la misma lista.
const requests = ref<PartRequestDto[]>([])
const loadFailed = ref(false)
const attending = ref(new Set<string>())
let latestLoad = 0

async function refresh() {
  const load = ++latestLoad
  try {
    const all: PartRequestDto[] = []
    for (let page = 1; page <= MAX_PAGES; page++) {
      const { data } = await inventoryApi.listPartRequests({ page, pageSize: PAGE_SIZE })
      all.push(...data.items)
      if (!data.hasMore) break
    }
    if (load !== latestLoad) return // hay una recarga más nueva: esta respuesta ya está vieja
    requests.value = all
    loadFailed.value = false
  } catch (err) {
    console.error('useOpenPartRequests.refresh failed', err)
    if (load === latestLoad) loadFailed.value = true
  }
}

// Devuelve el mensaje de error para mostrar, o null si quedó atendido.
async function attend(id: string): Promise<string | null> {
  attending.value.add(id)
  try {
    await inventoryApi.attendPartRequest(id)
    requests.value = requests.value.filter((r) => r.id !== id)
    void refresh() // descarta además cualquier recarga en vuelo que todavía lo traiga
    return null
  } catch (err) {
    console.error('useOpenPartRequests.attend failed', err)
    return apiErrorMessage(err, 'No se pudo marcar el pedido como atendido.')
  } finally {
    attending.value.delete(id)
  }
}

export function useOpenPartRequests() {
  return { requests, loadFailed, refresh, attend, isAttending: (id: string) => attending.value.has(id) }
}

// Reparte los pedidos entre los técnicos que se están mostrando; los demás van aparte para que no se pierdan.
export function splitPartRequests(list: PartRequestDto[], listedTechnicianIds: string[]) {
  const listed = new Set(listedTechnicianIds)
  const byTechnician = new Map<string, PartRequestDto[]>()
  const unlisted: PartRequestDto[] = []
  for (const request of list) {
    if (!listed.has(request.technicianId)) {
      unlisted.push(request)
      continue
    }
    const mine = byTechnician.get(request.technicianId)
    if (mine) mine.push(request)
    else byTechnician.set(request.technicianId, [request])
  }
  return { byTechnician, unlisted }
}
