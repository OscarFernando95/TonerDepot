import { describe, expect, it } from 'vitest'
import { dateInputToIso } from './dates'

describe('dateInputToIso', () => {
  it('toma el día elegido como día local, no como medianoche UTC', () => {
    const iso = dateInputToIso('2026-12-25')
    const back = new Date(iso)
    // Vuelto a leer en la zona de quien lo eligió, sigue siendo el 25 a las 00:00.
    expect([back.getFullYear(), back.getMonth() + 1, back.getDate(), back.getHours()]).toEqual([2026, 12, 25, 0])
  })
})
