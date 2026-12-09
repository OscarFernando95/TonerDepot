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
