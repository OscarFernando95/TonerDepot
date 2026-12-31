// Reglas puras del contador en el cierre de una visita (sin DOM, para poder probarlas).

// ¿Alguna de las piezas elegidas es tóner? (categoría de inventario 'Toner').
export function partsIncludeToner(parts: { category: string }[]): boolean {
  return parts.some((p) => p.category === 'Toner')
}

// Contador obligatorio al resolver: instalaciones y órdenes siempre; tickets solo si entre las piezas hay tóner
// (cambio o entrega de tóner). Pausar (resolved=false) no pide nada.
export function counterValueRequired(resolved: boolean, isInstallation: boolean, isOrder: boolean, hasToner: boolean): boolean {
  return resolved && (isInstallation || isOrder || hasToner)
}

// La foto del contador es obligatoria en la instalación al resolver (va con el activo como evidencia 'Contador').
export function installationCounterPhotoRequired(resolved: boolean, isInstallation: boolean): boolean {
  return resolved && isInstallation
}

// ¿El texto habla de un cambio de tóner? (la descripción del ticket o lo que escribió el técnico en las notas.)
export function mentionsToner(...texts: (string | null | undefined)[]): boolean {
  return texts.some((t) => !!t && /t[oó]ner|cartucho/i.test(t))
}

// Al resolver un ticket que habla de tóner sin ninguna pieza, se pregunta antes de cerrar: es el olvido más común y,
// sin la pieza, el cambio no entra al inventario, al BI ni al historial del equipo.
export function shouldConfirmMissingToner(opts: {
  resolved: boolean
  isTicket: boolean
  hasParts: boolean
  description?: string | null
  notes?: string | null
}): boolean {
  return opts.resolved && opts.isTicket && !opts.hasParts && mentionsToner(opts.description, opts.notes)
}
