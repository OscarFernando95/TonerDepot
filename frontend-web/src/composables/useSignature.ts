// Lógica pura de la firma del cliente en el cierre de una visita (sin DOM, para poder probarla).

export interface SignaturePoint {
  x: number
  y: number
}

// Recorrido mínimo (px CSS) para que un trazo cuente como firma: un toque suelto o un punto no lo logra.
export const MIN_STROKE_LENGTH = 12

export function strokeLength(stroke: SignaturePoint[]): number {
  let total = 0
  for (let i = 1; i < stroke.length; i++) {
    total += Math.hypot(stroke[i].x - stroke[i - 1].x, stroke[i].y - stroke[i - 1].y)
  }
  return total
}

// Firmada = hay al menos un trazo con recorrido suficiente (sin trazos o solo puntos = vacía).
export function isSignatureEmpty(strokes: SignaturePoint[][]): boolean {
  return !strokes.some((s) => strokeLength(s) >= MIN_STROKE_LENGTH)
}

// La firma es obligatoria con la misma condición que la foto "después": al resolver un ticket u orden.
// Las pausas y las instalaciones no la llevan.
export function signatureRequired(resolved: boolean, isTicketOrOrder: boolean): boolean {
  return resolved && isTicketOrOrder
}
