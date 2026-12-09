// Regla única del contador: una lectura nueva nunca puede ser menor a la última registrada de la máquina.
// El servidor la vuelve a validar; aquí solo se avisa y se bloquea el botón antes de enviar.

export function isCounterBelowLast(value: number | null | undefined, last: number | null | undefined): boolean {
  return value != null && last != null && value < last
}

export function lastCounterText(last: number | null | undefined): string {
  return last != null ? `Último contador registrado: ${last}` : 'Sin contador registrado'
}

export function counterError(value: number | null | undefined, last: number | null | undefined): string {
  return isCounterBelowLast(value, last) ? `No puede ser menor al último contador registrado (${last}).` : ''
}
