import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { PartRequestDto } from '../api/inventory'

vi.mock('element-plus', () => ({ ElMessage: { error: vi.fn() } }))
vi.mock('../api/inventory', () => ({
  createPartRequest: vi.fn(),
  listPartRequests: vi.fn(),
  attendPartRequest: vi.fn()
}))

import { ElMessage } from 'element-plus'
import * as inventoryApi from '../api/inventory'
import { splitPartRequests, useOpenPartRequests, usePartRequestSender } from './usePartRequests'

function request(id: string, technicianId = 't1'): PartRequestDto {
  return { id, technicianId, technicianName: 'Ana', itemId: 'i1', itemName: 'Tóner', locationName: 'Norte', stockAtRequest: 0, createdAt: '2026-12-08T10:00:00Z' }
}
const page = (items: PartRequestDto[], hasMore = false) => ({ data: { items, hasMore, pageSize: 200 } }) as any

beforeEach(() => {
  vi.resetAllMocks()
  vi.spyOn(console, 'error').mockImplementation(() => {})
})

describe('usePartRequestSender', () => {
  const item = { itemId: 'i1', canRequest: true, requested: false }

  it('estado según lo que diga el servidor', () => {
    const s = usePartRequestSender()
    expect(s.stateOf(item)).toBe('available')
    expect(s.stateOf({ ...item, canRequest: false, requested: true })).toBe('sent')
    expect(s.stateOf({ ...item, canRequest: false })).toBe('none')
  })

  it('tras enviar queda como enviado, con el mismo activo y sede, hasta reiniciar', async () => {
    vi.mocked(inventoryApi.createPartRequest).mockResolvedValue({} as any)
    const s = usePartRequestSender()
    await s.send({ itemId: 'i1', assetId: 'a1', clientLocationId: null })
    expect(inventoryApi.createPartRequest).toHaveBeenCalledWith({ itemId: 'i1', assetId: 'a1', clientLocationId: null })
    expect(s.stateOf(item)).toBe('sent')
    expect(s.isSending('i1')).toBe(false)
    s.reset()
    expect(s.stateOf(item)).toBe('available')
  })

  it('un doble clic no envía dos veces', async () => {
    vi.mocked(inventoryApi.createPartRequest).mockResolvedValue({} as any)
    const s = usePartRequestSender()
    await Promise.all([s.send({ itemId: 'i1' }), s.send({ itemId: 'i1' })])
    expect(inventoryApi.createPartRequest).toHaveBeenCalledTimes(1)
  })

  it('si falla muestra el mensaje del servidor, lo registra y permite reintentar', async () => {
    const err = { response: { status: 409, data: { title: 'No hace falta pedirlo.' } } }
    vi.mocked(inventoryApi.createPartRequest).mockRejectedValue(err)
    const s = usePartRequestSender()
    await s.send({ itemId: 'i1' })
    expect(ElMessage.error).toHaveBeenCalledWith('No hace falta pedirlo.')
    expect(console.error).toHaveBeenCalledWith(expect.any(String), err)
    expect(s.stateOf(item)).toBe('available')
  })
})

describe('useOpenPartRequests', () => {
  it('recorre todas las páginas', async () => {
    vi.mocked(inventoryApi.listPartRequests).mockResolvedValueOnce(page([request('a')], true)).mockResolvedValueOnce(page([request('b')]))
    const s = useOpenPartRequests()
    await s.refresh()
    expect(s.requests.value.map((r) => r.id)).toEqual(['a', 'b'])
  })

  it('una respuesta vieja no pisa a una más nueva', async () => {
    let resolveOld!: (v: any) => void
    vi.mocked(inventoryApi.listPartRequests)
      .mockReturnValueOnce(new Promise((r) => (resolveOld = r)))
      .mockResolvedValueOnce(page([request('nuevo')]))
    const s = useOpenPartRequests()
    const old = s.refresh()
    await s.refresh()
    resolveOld(page([request('viejo')]))
    await old
    expect(s.requests.value.map((r) => r.id)).toEqual(['nuevo'])
  })

  it('al atender quita el pedido; si falla lo conserva y devuelve el mensaje', async () => {
    vi.mocked(inventoryApi.listPartRequests).mockResolvedValueOnce(page([request('a'), request('b')])).mockResolvedValue(page([request('b')]))
    const s = useOpenPartRequests()
    await s.refresh()
    vi.mocked(inventoryApi.attendPartRequest).mockResolvedValueOnce({} as any)
    expect(await s.attend('a')).toBeNull()
    expect(s.requests.value.map((r) => r.id)).toEqual(['b'])

    vi.mocked(inventoryApi.attendPartRequest).mockRejectedValueOnce(new Error('red'))
    expect(await s.attend('b')).toBe('No se pudo marcar el pedido como atendido.')
    expect(s.requests.value.map((r) => r.id)).toEqual(['b'])
  })
})

describe('splitPartRequests', () => {
  it('agrupa varios por técnico y separa los de técnicos que no se muestran', () => {
    const { byTechnician, unlisted } = splitPartRequests([request('a'), request('b', 't2'), request('c')], ['t1'])
    expect(byTechnician.get('t1')?.map((r) => r.id)).toEqual(['a', 'c'])
    expect(unlisted.map((r) => r.id)).toEqual(['b'])
  })
})
