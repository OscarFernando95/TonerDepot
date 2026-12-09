import { describe, expect, it } from 'vitest'
import { counterError, isCounterBelowLast, lastCounterText } from './useCounterLimit'

describe('useCounterLimit', () => {
  it('solo marca un valor menor al último', () => {
    expect(isCounterBelowLast(99, 100)).toBe(true)
    expect(isCounterBelowLast(100, 100)).toBe(false)
    expect(isCounterBelowLast(5, null)).toBe(false)
    expect(isCounterBelowLast(undefined, 100)).toBe(false)
  })

  it('arma los textos', () => {
    expect(lastCounterText(100)).toBe('Último contador registrado: 100')
    expect(lastCounterText(null)).toBe('Sin contador registrado')
    expect(counterError(99, 100)).toContain('100')
    expect(counterError(101, 100)).toBe('')
  })
})
