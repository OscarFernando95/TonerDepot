import { describe, expect, it, vi } from 'vitest'

vi.mock('vue-router', () => ({ onBeforeRouteLeave: vi.fn() }))
vi.mock('element-plus', () => ({ ElMessageBox: { confirm: vi.fn() } }))

import { createUploadCache } from './useCheckoutGuard'

describe('createUploadCache', () => {
  it('sube cada archivo una sola vez aunque se reintente', async () => {
    const cache = createUploadCache<string>()
    const file = new File(['a'], 'a.jpg')
    const upload = vi.fn().mockResolvedValue('id-1')

    expect(await cache.once(file, upload)).toBe('id-1')
    expect(await cache.once(file, upload)).toBe('id-1')
    expect(upload).toHaveBeenCalledTimes(1)
  })

  it('un archivo distinto sí se sube, y limpiar olvida lo anterior', async () => {
    const cache = createUploadCache<string>()
    const a = new File(['a'], 'a.jpg')
    const b = new File(['b'], 'b.jpg')
    const upload = vi.fn().mockResolvedValueOnce('id-a').mockResolvedValueOnce('id-b').mockResolvedValueOnce('id-a2')

    expect(await cache.once(a, upload)).toBe('id-a')
    expect(await cache.once(b, upload)).toBe('id-b')
    cache.clear()
    expect(await cache.once(a, upload)).toBe('id-a2')
  })
})
