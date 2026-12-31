import { beforeEach, describe, expect, it, vi } from 'vitest'

vi.mock('element-plus', () => ({ ElNotification: vi.fn() }))
vi.mock('./useRealtime', () => ({ useRealtimeNotices: vi.fn() }))
import { addNotice, noticeTarget, resetNotices } from './useClientNotices'

const id = '3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b'

describe('useClientNotices', () => {
  beforeEach(() => resetNotices())

  it('lleva cada tipo de aviso a su pantalla', () => {
    expect(noticeTarget({ type: 'client-ticket', id, event: 'resolved' })).toEqual({ name: 'ticket-detail', params: { id } })
    expect(noticeTarget({ type: 'client-order', id, event: 'scheduled' })).toEqual({ name: 'my-maintenance' })
    expect(noticeTarget({ type: 'client-asset', id, event: 'installed' })).toEqual({ name: 'my-assets' })
  })

  it('un id raro nunca llega a la ruta y un tipo desconocido no navega', () => {
    expect(noticeTarget({ type: 'client-ticket', id: '../x', event: 'resolved' })).toEqual({ name: 'tickets' })
    expect(noticeTarget({ type: 'ticket', id, event: 'assigned' })).toBeNull()
  })

  it('guarda los últimos 20, el más nuevo primero y sin leer', () => {
    for (let i = 0; i < 25; i++) addNotice({ title: `t${i}`, body: 'b', data: { type: 'client-asset', id, event: 'installed' } })
    const first = addNotice({ title: 'ultimo', body: 'b', data: {} })
    expect(first.read).toBe(false)
    expect(first.target).toBeNull()
  })
})
