import { describe, expect, it } from 'vitest'
import { canUse, capQuantity, quantityMax, shortageMessage } from './useStockLimits'

const line = { itemId: 'i1', name: 'Fusor', quantity: 2, stock: 2 }

describe('canUse', () => {
  it('sin saldo no se puede elegir', () => {
    expect(canUse({ stock: 0, quantity: 1 })).toBe(false)
    expect(canUse({ stock: -3, quantity: 1 })).toBe(false)
    expect(canUse({ stock: 1, quantity: 5 })).toBe(true)
  })
  it('el revelador exige todos los gramos del kit', () => {
    expect(canUse({ stock: 99, quantity: 100, gramsPerBag: 500 })).toBe(false)
    expect(canUse({ stock: 100, quantity: 100, gramsPerBag: 500 })).toBe(true)
  })
})

describe('cantidades', () => {
  it('se recortan al saldo; sin saldo se dejan para que se vea el faltante', () => {
    expect(capQuantity(5, 3)).toBe(3)
    expect(capQuantity(2, 3)).toBe(2)
    expect(capQuantity(2, 0)).toBe(2)
  })
  it('el tope es el saldo, sin pasar de 100 ni recortar lo ya elegido', () => {
    expect(quantityMax(3, 1)).toBe(3)
    expect(quantityMax(500, 1)).toBe(100)
    expect(quantityMax(1, 4)).toBe(4)
    expect(quantityMax(0, 0)).toBe(1)
  })
})

describe('shortageMessage', () => {
  it('sin piezas o con saldo suficiente no bloquea', () => {
    expect(shortageMessage([])).toBeNull()
    expect(shortageMessage([line])).toBeNull()
  })
  it('bloquea y nombra la pieza cuando el saldo cae por debajo de lo elegido', () => {
    expect(shortageMessage([{ ...line, stock: 1 }])).toContain('Fusor (hay 1, necesitas 2)')
  })
  it('suma el mismo ítem en varias líneas sin modificar las originales', () => {
    const lines = [{ ...line, quantity: 2 }, { ...line, quantity: 1 }]
    expect(shortageMessage(lines)).toContain('necesitas 3')
    expect(lines[0].quantity).toBe(2)
  })
})
