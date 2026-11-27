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

// La firma es obligatoria al resolver (cerrar) un ticket, una orden o una instalación. Las pausas no la llevan.
export function signatureRequired(resolved: boolean, isTicketOrOrder: boolean, isInstallation = false): boolean {
  return resolved && (isTicketOrOrder || isInstallation)
}

export const SIGNER_NAME_MAX = 150
export const SIGNER_ROLE_MAX = 100

// Quien firma debe identificarse: nombre y cargo no vacíos tras recortar, y dentro del límite del servidor.
export function isSignerValid(name: string, role: string): boolean {
  const n = name.trim()
  const r = role.trim()
  return n.length > 0 && n.length <= SIGNER_NAME_MAX && r.length > 0 && r.length <= SIGNER_ROLE_MAX
}
