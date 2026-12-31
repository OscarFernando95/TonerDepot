import { describe, expect, it } from 'vitest'
import { formatOrderDescription } from './useOrderDescription'

describe('formatOrderDescription', () => {
  it('pone cada regla en su renglón sin partir fechas ni cifras', () => {
    const text = 'Mantenimiento general: por tiempo (vence el 01/02/2027). Cambio de insumos: por contador (contador actual 1.200).'
    expect(formatOrderDescription(text)).toBe(
      'Mantenimiento general: por tiempo (vence el 01/02/2027).\nCambio de insumos: por contador (contador actual 1.200).'
    )
  })

  it('separa el motivo de un mantenimiento pedido a demanda', () => {
    expect(formatOrderDescription('Pedida a demanda: cambio de insumos. Motivo: manchas')).toBe('Pedida a demanda: cambio de insumos.\nMotivo: manchas')
  })
})
