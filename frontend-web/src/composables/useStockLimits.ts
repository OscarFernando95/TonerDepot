// Reglas de saldo al consumir inventario (piezas de una visita y tóner). El inventario nunca queda en negativo: el
// servidor rechaza con 409 lo que no alcance, y la interfaz no deja llegar hasta ahí.
import { formatQuantity } from './useGramsDisplay'

export const MAX_PER_PART = 100

export interface StockLine {
  itemId: string
  name: string
  quantity: number
  stock: number
  // Solo Revelador: la cantidad y el saldo son gramos y el gramaje es fijo.
  gramsPerBag?: number | null
}

// ¿Se puede elegir? El revelador exige todos los gramos del kit; lo demás, al menos una unidad.
export function canUse(line: { stock: number; quantity: number; gramsPerBag?: number | null }): boolean {
  return line.gramsPerBag ? line.stock >= line.quantity : line.stock > 0
}

export function capQuantity(quantity: number, stock: number): number {
  return stock > 0 ? Math.min(quantity, stock) : quantity
}

// Tope del campo de cantidad. Nunca baja de la cantidad actual: si el saldo cae por debajo de lo ya elegido, el campo
// no la recorta en silencio — se bloquea el envío y se avisa.
export function quantityMax(stock: number, current: number): number {
  return Math.max(current, Math.min(MAX_PER_PART, stock), 1)
}

// Mensaje de bloqueo, o null si todo alcanza. El mismo ítem en varias líneas se suma, como hace el servidor.
export function shortageMessage(lines: StockLine[]): string | null {
  const totals = new Map<string, StockLine>()
  for (const line of lines) {
    const total = totals.get(line.itemId)
    if (total) total.quantity += line.quantity
    else totals.set(line.itemId, { ...line })
  }
  const missing = [...totals.values()]
    .filter((l) => l.quantity > l.stock)
    .map((l) => `${l.name} (hay ${formatQuantity(l.stock, l.gramsPerBag ?? null)}, necesitas ${formatQuantity(l.quantity, l.gramsPerBag ?? null)})`)
  return missing.length
    ? `Stock insuficiente: ${missing.join('; ')}. Quita o reduce esas piezas, o espera a que repongan el inventario.`
    : null
}
