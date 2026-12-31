import { describe, expect, it } from 'vitest'
import { useCoalescedLoad } from './useCoalescedLoad'

function setup() {
  const calls: boolean[] = []
  const pending: Array<() => void> = []
  const parts: string[][] = []
  const load = useCoalescedLoad(['a', 'b', 'c'], (wanted, silent) => {
    parts.push([...wanted].sort())
    calls.push(silent)
    return new Promise<void>((resolve) => pending.push(resolve))
  })
  const finishOne = async () => {
    pending.shift()!()
    await new Promise((r) => setTimeout(r, 0))
  }
  return { load, calls, parts, finishOne }
}

describe('useCoalescedLoad', () => {
  it('junta en una sola repetición las recargas pedidas mientras hay una en curso', async () => {
    const { load, calls, finishOne } = setup()
    void load()
    void load(true)
    void load(true)
    void load(true)
    expect(calls).toEqual([false])

    await finishOne()
    expect(calls).toEqual([false, true])

    await finishOne()
    expect(calls).toHaveLength(2)
  })

  it('quien espera recibe la carga pedida después de su llamada', async () => {
    const { load, finishOne } = setup()
    void load()
    let done = false
    void load().then(() => (done = true))

    await finishOne()
    expect(done).toBe(false)
    await finishOne()
    expect(done).toBe(true)
  })

  it('si una de las llamadas en espera no es silenciosa, la repetición muestra la carga', async () => {
    const { load, calls, finishOne } = setup()
    void load(true)
    void load(true)
    void load(false)
    await finishOne()
    expect(calls).toEqual([true, false])
  })

  it('pide solo lo indicado y une los alcances que quedan en espera', async () => {
    const { load, parts, finishOne } = setup()
    void load(true, ['a'])
    void load(true, ['b'])
    void load(true, ['c', 'b'])
    await finishOne()
    expect(parts).toEqual([['a'], ['b', 'c']])
  })

  it('sin alcance pide todo', () => {
    const { load, parts } = setup()
    void load()
    expect(parts).toEqual([['a', 'b', 'c']])
  })
})
