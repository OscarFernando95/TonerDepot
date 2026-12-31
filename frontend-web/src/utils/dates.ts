// Una fecha elegida en un selector ("YYYY-MM-DD") es un día del calendario de quien la eligió. `new Date('2026-12-25')`
// la interpreta como medianoche UTC, que en Colombia es el 24 a las 7 p. m.: la lectura quedaba un día corrida.
// Aquí se toma como medianoche LOCAL (igual que hace la app) y se convierte a ISO.
export function dateInputToIso(value: string): string {
  return new Date(`${value}T00:00:00`).toISOString()
}
