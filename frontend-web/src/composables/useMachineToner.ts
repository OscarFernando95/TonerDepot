// Texto del "último tóner" de una máquina: cuándo fue y si lo cambió el técnico o se dejó al usuario para que lo cambie.
export interface MachineTonerInfo {
  lastTonerAt: string | null
  lastTonerCounter: number | null
  tonerUnitsLast90Days: number
  lastTonerDeliveredToUser: boolean | null
  lastTonerItemName: string | null
}

const dateFormatter = new Intl.DateTimeFormat('es-CO', { day: 'numeric', month: 'short', year: 'numeric' })

export function tonerDeliveryLabel(deliveredToUser: boolean | null): string {
  return deliveredToUser ? 'Se dejó al usuario para que lo cambie' : 'Lo cambió el técnico'
}

export function tonerDateLabel(lastTonerAt: string | null): string | null {
  return lastTonerAt ? dateFormatter.format(new Date(lastTonerAt)) : null
}

// Una línea para tablas: "12 dic 2026 · lo cambió el técnico · contador 9000 · 3 en 90 días".
export function tonerSummaryLine(a: MachineTonerInfo): string {
  const date = tonerDateLabel(a.lastTonerAt)
  if (!date) return 'Sin tóner registrado'
  const parts = [date, tonerDeliveryLabel(a.lastTonerDeliveredToUser).toLowerCase()]
  if (a.lastTonerCounter != null) parts.push(`contador ${a.lastTonerCounter}`)
  parts.push(`${a.tonerUnitsLast90Days} en 90 días`)
  return parts.join(' · ')
}
