// Avisos del servicio para el usuario Cliente en la web: los mismos textos que le llegan como notificación a la app.
// Se muestran como mensaje emergente y quedan en la campanita de la barra superior mientras la sesión esté abierta.
import { computed, ref } from 'vue'
import { ElNotification } from 'element-plus'
import { useRealtimeNotices, type ServerNotice } from './useRealtime'

export interface ClientNotice {
  id: number
  title: string
  body: string
  target: { name: string; params?: Record<string, string> } | null
  at: Date
  read: boolean
}

const MAX_NOTICES = 20
const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i

// A qué pantalla lleva un aviso. Solo identificadores válidos llegan a la ruta; cualquier otra cosa cae a la lista.
export function noticeTarget(data: Record<string, string>): ClientNotice['target'] {
  switch (data.type) {
    case 'client-ticket':
      return data.id && uuidPattern.test(data.id) ? { name: 'ticket-detail', params: { id: data.id } } : { name: 'tickets' }
    case 'client-order':
      return { name: 'my-maintenance' }
    case 'client-asset':
      return { name: 'my-assets' }
    default:
      return null
  }
}

// Estado a nivel de módulo: la campanita y el mensaje emergente comparten la misma lista.
const notices = ref<ClientNotice[]>([])
let nextId = 1

export function addNotice(notice: ServerNotice): ClientNotice {
  const entry: ClientNotice = {
    id: nextId++,
    title: notice.title,
    body: notice.body,
    target: noticeTarget(notice.data ?? {}),
    at: new Date(),
    read: false
  }
  notices.value = [entry, ...notices.value].slice(0, MAX_NOTICES)
  return entry
}

export function resetNotices() {
  notices.value = []
}

export function useClientNotices(onOpen: (target: NonNullable<ClientNotice['target']>) => void) {
  useRealtimeNotices((notice) => {
    const entry = addNotice(notice)
    ElNotification({
      title: entry.title,
      message: entry.body,
      type: 'info',
      duration: 8000,
      onClick: () => {
        markRead(entry.id)
        if (entry.target) onOpen(entry.target)
      }
    })
  })

  const unread = computed(() => notices.value.filter((n) => !n.read).length)
  return { notices, unread, markRead, markAllRead, open: (n: ClientNotice) => { markRead(n.id); if (n.target) onOpen(n.target) } }
}

function markRead(id: number) {
  notices.value = notices.value.map((n) => (n.id === id ? { ...n, read: true } : n))
}

function markAllRead() {
  notices.value = notices.value.map((n) => ({ ...n, read: true }))
}
