import { describe, expect, it } from 'vitest'
import { tonerDeliveryLabel, tonerSummaryLine } from './useMachineToner'

const base = {
  lastTonerAt: '2026-12-12T15:00:00Z',
  lastTonerCounter: 9000,
  tonerUnitsLast90Days: 3,
  lastTonerDeliveredToUser: false,
  lastTonerItemName: 'Toner MP2552'
}

describe('useMachineToner', () => {
  it('distingue lo que cambió el técnico de lo que se dejó al usuario', () => {
    expect(tonerDeliveryLabel(false)).toBe('Lo cambió el técnico')
    expect(tonerDeliveryLabel(null)).toBe('Lo cambió el técnico')
    expect(tonerDeliveryLabel(true)).toBe('Se dejó al usuario para que lo cambie')
  })

  it('arma la línea con fecha, quién lo cambió, contador y unidades', () => {
    const line = tonerSummaryLine(base)
    expect(line).toContain('2026')
    expect(line).toContain('lo cambió el técnico')
    expect(line).toContain('contador 9000')
    expect(line).toContain('3 en 90 días')
    expect(tonerSummaryLine({ ...base, lastTonerDeliveredToUser: true })).toContain('se dejó al usuario')
  })

  it('sin tóner registrado', () => {
    expect(tonerSummaryLine({ ...base, lastTonerAt: null })).toBe('Sin tóner registrado')
  })
})
