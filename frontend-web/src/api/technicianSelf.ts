import { getList } from './paging'
import { http } from './http'
import type {
  CreateManualMaintenanceOrderRequest,
  MaintenanceOrderDto,
  MaintenanceScheduleDto,
  ServiceTicketDto
} from './types'

export interface TechnicianSelfStatusDto {
  technicianId: string
  status: string
  activeServiceTicketId: string | null
  activeMaintenanceOrderId: string | null
  activeAssetInstallationId: string | null
  checkedInAt: string | null
  // Siempre vacío (el inventario ya no queda en negativo); se conserva por compatibilidad del contrato.
  stockWarnings: string[]
}

export interface CheckInRequest {
  serviceTicketId?: string | null
  maintenanceOrderId?: string | null
  assetId?: string | null
  // Ubicación del técnico (opcional: si falta, el servidor la registra como "sin ubicación" y alerta).
  latitude?: number | null
  longitude?: number | null
  accuracyMeters?: number | null
  // Foto "antes" ya subida con uploadEvidence — obligatoria para tickets y órdenes.
  beforeEvidenceId?: string | null
}

export interface CheckOutRequest {
  latitude?: number | null
  longitude?: number | null
  accuracyMeters?: number | null
  // Foto "después" — obligatoria al resolver un ticket u orden.
  afterEvidenceId?: string | null
  // Evidencia kind Firma (firma del cliente); obligatoria al resolver un ticket u orden.
  signatureEvidenceId?: string | null
  // Foto del contador — obligatoria cuando el cierre de un ticket u orden registra una lectura.
  counterEvidenceId?: string | null
  // Piezas usadas (kit marcado + repuestos): salen del inventario de la zona del equipo. Solo tickets y órdenes.
  parts?: { itemId: string; quantity: number }[]
  resolved?: boolean
  notes?: string | null
  area?: string | null
  // Obligatorio al cerrar una instalación o una orden de mantenimiento; opcional al cerrar un ticket.
  initialCounterValue?: number | null
  initialCounterDate?: string | null
  // Obligatorios solo al cerrar una instalación. unitsMaintenanceDone e "insumos nuevos" son mutuamente
  // excluyentes: false implica insumos nuevos (offset 0); true revela existingConsumablesPrints.
  generalMaintenanceDone?: boolean | null
  unitsMaintenanceDone?: boolean | null
  existingConsumablesPrints?: number | null

  // Totalmente opcionales: solo tienen efecto al cerrar un ticket sin Asset asociado (cliente externo).
  externalAssetBrand?: string | null
  externalAssetModel?: string | null
  externalAssetCounter?: number | null
}

export interface PendingInstallationDto {
  assetId: string
  assetBrandName: string
  model: string
  serialNumber: string
  clientId: string
  clientName: string
  clientLocationId: string
  clientLocationName: string
  cityName: string | null
  // Área de la máquina dentro de la sede, si ya se conoce.
  area: string | null
  contractId: string | null
  // Última lectura de contador del activo: precarga el contador inicial del check-out.
  lastMeterReading: number | null
  // Vigencia del contrato activo del activo (null si no tiene contrato vinculado) — solo para
  // restringir el selector de fecha del check-out en la UI; la validación real vive en el backend.
  contractStartDate: string | null
  contractEndDate: string | null
  takenByAnotherTechnician: boolean
  // false si ahora mismo no puede iniciarla por horario (fuera de jornada, festivo o permiso); el backend lo exige igual.
  canStartNow: boolean
}

export function getMyStatus() {
  return http.get<TechnicianSelfStatusDto>('/technicians/me/status')
}

export function checkIn(request: CheckInRequest) {
  return http.post<TechnicianSelfStatusDto>('/technicians/me/check-in', request)
}

export function checkOut(request: CheckOutRequest) {
  return http.post<TechnicianSelfStatusDto>('/technicians/me/check-out', request)
}

export function listPendingInstallations() {
  return getList<PendingInstallationDto>('/technicians/me/pending-installations')
}

export function listCoverageMaintenanceOrders() {
  return getList<MaintenanceOrderDto>('/technicians/me/coverage-maintenance-orders')
}

export function listCoverageSchedules() {
  return getList<MaintenanceScheduleDto>('/technicians/me/coverage-schedules')
}

// Tickets pendientes de mis máquinas vinculadas que atiende otro técnico (o nadie): solo lectura.
export function listMachineTickets() {
  return getList<ServiceTicketDto>('/technicians/me/machine-tickets')
}

export function listCoverageTickets() {
  return getList<ServiceTicketDto>('/technicians/me/coverage-tickets')
}

export function claimMaintenanceOrder(id: string) {
  return http.post<MaintenanceOrderDto>(`/technicians/me/maintenance-orders/${id}/claim`)
}

export function claimTicket(id: string) {
  return http.post<ServiceTicketDto>(`/technicians/me/tickets/${id}/claim`)
}

export interface EvidenceDto {
  id: string
  kind: 'Antes' | 'Despues' | 'Contador' | 'Firma'
  contentType: string
  sizeBytes: number
  uploadedAt: string
  serviceTicketId: string | null
  maintenanceOrderId: string | null
  timeLogId: string | null
  assetId?: string | null
  signerName?: string | null
  signerRole?: string | null
}

// Sube la foto de evidencia (antes / después) de un ticket u orden asignado; devuelve el id que se envía en el check-in/out.
export function uploadEvidence(
  file: File,
  kind: 'Antes' | 'Despues' | 'Contador' | 'Firma',
  // Exactamente un destino; assetId es solo para la firma de una instalación.
  target: { ticketId?: string; orderId?: string; assetId?: string },
  signer?: { name?: string; role?: string }
) {
  const form = new FormData()
  form.append('file', file)
  form.append('kind', kind)
  if (target.ticketId) form.append('ticketId', target.ticketId)
  if (target.orderId) form.append('orderId', target.orderId)
  if (target.assetId) form.append('assetId', target.assetId)
  if (signer?.name) form.append('signerName', signer.name)
  if (signer?.role) form.append('signerRole', signer.role)
  return http.post<EvidenceDto>('/technicians/me/evidence', form, { timeout: 60000 })
}

// ── Inicio del técnico ────────────────────────────────────────────────────────────────────────────

export interface HomeJobDto {
  kind: 'Ticket' | 'Orden' | 'Instalación'
  id: string
  title: string
  summary: string | null
  clientName: string | null
  locationName: string | null
  cityName: string | null
  address: string | null
  latitude: number | null
  longitude: number | null
  priority: 'Baja' | 'Media' | 'Alta' | 'Critica'
  status: string
  inProgress: boolean
  since: string
}

export interface HomeLowStockDto {
  itemId: string
  locationId: string
  canRequest: boolean
  requested: boolean
  itemName: string
  locationName: string
  quantity: number
  minimumStock: number
}

export interface TechnicianHomeDto {
  zoneNames: string[]
  isWorkingNow: boolean
  timeOffUntil: string | null
  todayShift: string | null
  visitsClosedToday: number
  minutesWorkedToday: number
  activeVisit: HomeJobDto | null
  activeVisitStartedAt: string | null
  agenda: HomeJobDto[]
  lowStock: HomeLowStockDto[]
}

export function getMyHome() {
  return http.get<TechnicianHomeDto>('/technicians/me/home')
}

// El técnico inicia por su cuenta un mantenimiento a demanda de un equipo de su zona (o vinculado a él): la orden
// nace asignada a él y se atiende con el check-in de siempre. El servidor valida alcance, horario y orden abierta.
// `request.plannedAt` (ISO UTC, opcional) la deja ya PROGRAMADA: el servidor exige fecha futura y a no más de 365 días,
// y el cliente verá la fecha. Sin ella, la orden nace sin fecha, como siempre.
export function startMaintenance(request: CreateManualMaintenanceOrderRequest) {
  return http.post<MaintenanceOrderDto>('/technicians/me/maintenance-orders', request)
}

// Se arrepiente de un mantenimiento que inició él mismo y todavía no empezó (sin check-in).
export function cancelStartedMaintenance(orderId: string) {
  return http.post<MaintenanceOrderDto>(`/technicians/me/maintenance-orders/${orderId}/cancel`)
}

// El técnico asignado fija (o cambia, volviendo a llamarlo) cuándo hará el mantenimiento. `plannedAt` es ISO UTC; el
// servidor exige orden Asignada (sin iniciar), fecha futura y a no más de 365 días.
export function scheduleMaintenanceOrder(orderId: string, plannedAtIso: string) {
  return http.post<MaintenanceOrderDto>(`/technicians/me/maintenance-orders/${orderId}/schedule`, { plannedAt: plannedAtIso })
}
