// Qué partes de "Mi trabajo" cambian con cada aviso en vivo. Ante la duda (aviso desconocido o canal recién
// reconectado) se pide todo: recargar de más es barato comparado con mostrar datos viejos.
export const MY_WORK_PARTS = [
  'status',
  'tickets',
  'coverageTickets',
  'machineTickets',
  'orders',
  'coverageOrders',
  'installations',
  'schedules'
] as const

export type MyWorkPart = (typeof MY_WORK_PARTS)[number]

const VISIT_PARTS: MyWorkPart[] = ['status', 'tickets', 'coverageTickets', 'machineTickets', 'orders', 'coverageOrders', 'installations']

const PARTS_BY_ENTITY: Record<string, readonly MyWorkPart[]> = {
  Ticket: ['status', 'tickets', 'coverageTickets', 'machineTickets'],
  MaintenanceOrder: ['status', 'orders', 'coverageOrders', 'schedules'],
  Visit: VISIT_PARTS,
  // La última lectura se muestra en tickets, órdenes, instalaciones y cronogramas.
  MeterReading: ['tickets', 'coverageTickets', 'machineTickets', 'orders', 'coverageOrders', 'installations', 'schedules']
}

export function myWorkPartsFor(event: { entity: string; action: string }): readonly MyWorkPart[] {
  if (event.action === 'resync') return MY_WORK_PARTS
  return PARTS_BY_ENTITY[event.entity] ?? MY_WORK_PARTS
}
