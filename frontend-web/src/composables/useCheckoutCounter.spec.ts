import { describe, expect, it } from 'vitest'
import { counterValueRequired, installationCounterPhotoRequired, partsIncludeToner, shouldConfirmMissingToner } from './useCheckoutCounter'

describe('partsIncludeToner', () => {
  it('detecta tóner entre las piezas', () => {
    expect(partsIncludeToner([{ category: 'Repuesto' }, { category: 'Toner' }])).toBe(true)
  })
  it('sin tóner o sin piezas es false', () => {
    expect(partsIncludeToner([{ category: 'Repuesto' }, { category: 'Revelador' }, { category: 'ConsumibleBase' }])).toBe(false)
    expect(partsIncludeToner([])).toBe(false)
  })
})

describe('counterValueRequired', () => {
  it('ticket resuelto: solo con tóner', () => {
    expect(counterValueRequired(true, false, false, true)).toBe(true)
    expect(counterValueRequired(true, false, false, false)).toBe(false)
  })
  it('orden e instalación resueltas: siempre', () => {
    expect(counterValueRequired(true, false, true, false)).toBe(true)
    expect(counterValueRequired(true, true, false, false)).toBe(true)
  })
  it('pausa: nunca', () => {
    expect(counterValueRequired(false, true, true, true)).toBe(false)
  })
})

describe('installationCounterPhotoRequired', () => {
  it('solo instalación resuelta', () => {
    expect(installationCounterPhotoRequired(true, true)).toBe(true)
    expect(installationCounterPhotoRequired(false, true)).toBe(false)
    expect(installationCounterPhotoRequired(true, false)).toBe(false)
  })
})

describe('shouldConfirmMissingToner', () => {
  const base = { resolved: true, isTicket: true, hasParts: false, description: 'El usuario pide que se le cambie el tóner', notes: '' }

  it('pregunta si el ticket habla de tóner y no hay piezas', () => {
    expect(shouldConfirmMissingToner(base)).toBe(true)
    expect(shouldConfirmMissingToner({ ...base, description: 'Falla', notes: 'Se cambia toner en sitio' })).toBe(true)
  })

  it('no pregunta si ya hay piezas, si no se resuelve, si no es ticket o si no habla de tóner', () => {
    expect(shouldConfirmMissingToner({ ...base, hasParts: true })).toBe(false)
    expect(shouldConfirmMissingToner({ ...base, resolved: false })).toBe(false)
    expect(shouldConfirmMissingToner({ ...base, isTicket: false })).toBe(false)
    expect(shouldConfirmMissingToner({ ...base, description: 'La impresora atasca el papel' })).toBe(false)
  })
})
