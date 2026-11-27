import { describe, expect, it } from 'vitest'
import { MIN_STROKE_LENGTH, isSignatureEmpty, signatureRequired, strokeLength } from './useSignature'

describe('strokeLength', () => {
  it('suma la distancia entre puntos consecutivos', () => {
    expect(strokeLength([{ x: 0, y: 0 }, { x: 3, y: 4 }, { x: 3, y: 10 }])).toBe(11)
  })

  it('es 0 con uno o ningún punto', () => {
    expect(strokeLength([])).toBe(0)
    expect(strokeLength([{ x: 5, y: 5 }])).toBe(0)
  })
})

describe('isSignatureEmpty', () => {
  it('sin trazos está vacía', () => {
    expect(isSignatureEmpty([])).toBe(true)
  })

  it('un solo punto no cuenta como firma', () => {
    expect(isSignatureEmpty([[{ x: 10, y: 10 }]])).toBe(true)
  })

  it('un trazo diminuto no cuenta', () => {
    expect(isSignatureEmpty([[{ x: 0, y: 0 }, { x: 1, y: 1 }]])).toBe(true)
  })

  it('un trazo con recorrido suficiente cuenta', () => {
    expect(isSignatureEmpty([[{ x: 0, y: 0 }, { x: MIN_STROKE_LENGTH, y: 0 }]])).toBe(false)
  })

  it('basta con un trazo válido entre varios puntos sueltos', () => {
    expect(isSignatureEmpty([[{ x: 1, y: 1 }], [{ x: 0, y: 0 }, { x: 30, y: 20 }]])).toBe(false)
  })
})

describe('signatureRequired', () => {
  it('obligatoria al resolver un ticket u orden', () => {
    expect(signatureRequired(true, true)).toBe(true)
  })

  it('no aplica a pausas ni a instalaciones', () => {
    expect(signatureRequired(false, true)).toBe(false)
    expect(signatureRequired(true, false)).toBe(false)
    expect(signatureRequired(false, false)).toBe(false)
  })
})
