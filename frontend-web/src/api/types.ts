export const RoleNames = {
  Administrador: 'Administrador',
  Coordinador: 'Coordinador',
  Tecnico: 'Tecnico',
  Cliente: 'Cliente',
  Ventas: 'Ventas'
} as const

export type RoleName = (typeof RoleNames)[keyof typeof RoleNames]

export interface CurrentUser {
  id: string
  cedula: string
  email: string | null
  fullName: string
  role: RoleName
  clientId: string | null
  technicianId: string | null
  mustChangePassword: boolean
}

export interface LoginResult {
  succeeded: boolean
  token: string | null
  expiresAtUtc: string | null
  user: CurrentUser | null
}

export interface UserDto {
  id: string
  cedula: string
  email: string | null
  fullName: string
  phone: string | null
  address: string | null
  cityId: string | null
  cityName: string | null
  roleName: RoleName
  isActive: boolean
  mustChangePassword: boolean
  clientId: string | null
  technicianId: string | null
  // Solo usuarios Cliente: si el administrador limitó el acceso a algunas sedes de su empresa.
  // allowedLocationIds viene vacío cuando no hay restricción (ve todas las sedes).
  restrictedToLocations: boolean
  allowedLocationIds: string[]
  createdAt: string
}

// Solo la devuelven crear/resetear (nunca listar/actualizar): la contraseña generada, en claro, para
// mostrarla una vez en pantalla al Administrador (SECURITY_AUDIT.md hallazgo #3).
export interface UserWithGeneratedPasswordDto extends UserDto {
  generatedPassword: string
}

export interface CreateUserRequest {
  cedula: string
  email?: string | null
  fullName: string
  phone: string
  address: string
  cityId: string
  roleName: RoleName
  clientId?: string | null
  // Solo con roleName='Cliente'. null/ausente = todas las sedes de su empresa; si se envía, mínimo 1.
  allowedLocationIds?: string[] | null
}

// Rol y cliente no son editables acá — ver comentario en UpdateUserRequest.cs del backend.
export interface UpdateUserRequest {
  cedula: string
  email?: string | null
  fullName: string
  phone: string
  address: string
  cityId: string
}

export interface CityDto {
  id: string
  name: string
  stateOrProvince: string
}

export type SupportCoverage = 'HorarioOficina' | 'Continuo24x7'

export const SupportCoverageLabels: Record<SupportCoverage, string> = {
  HorarioOficina: 'Horario de oficina',
  Continuo24x7: '24/7'
}

export interface ClientDto {
  id: string
  name: string
  taxId: string | null
  contactName: string | null
  contactEmail: string | null
  contactPhone: string | null
  isActive: boolean
  // true: cliente con contrato de alquiler (sus tickets se ligan a un Asset real). false: cliente
  // externo que pide servicio sobre equipos propios, a veces ni catalogados.
  isContractClient: boolean
  // HorarioOficina: SLA en horas hábiles y solo técnicos en horario. Continuo24x7: horas corridas y
  // asignación sin importar el horario del técnico (sí sus permisos).
  supportCoverage: SupportCoverage
  locationCount: number
  cityNames: string[]
  createdAt: string
}

export interface CreateClientRequest {
  name: string
  taxId?: string | null
  contactName?: string | null
  contactEmail?: string | null
  contactPhone?: string | null
  isContractClient: boolean
  supportCoverage: SupportCoverage
  // Al menos una sede es obligatoria — garantiza que todo cliente nace con dónde prestarle servicio.
  locations: CreateClientLocationRequest[]
}

// A propósito NO es `= CreateClientRequest`: a diferencia de crear, editar los datos de un cliente
// nunca toca sus sedes (eso sigue siendo un flujo aparte desde el detalle del cliente).
export interface UpdateClientRequest {
  name: string
  taxId?: string | null
  contactName?: string | null
  contactEmail?: string | null
  contactPhone?: string | null
  isContractClient: boolean
  supportCoverage: SupportCoverage
}

export interface ClientLocationDto {
  id: string
  clientId: string
  clientName: string
  cityId: string
  cityName: string
  name: string
  address: string
  contactName: string | null
  contactPhone: string | null
  // Coordenadas WGS84 de la sede (para verificar que el técnico llegó); null si aún no se cargaron.
  latitude: number | null
  longitude: number | null
  isActive: boolean
  createdAt: string
}

export interface CreateClientLocationRequest {
  cityId: string
  name: string
  address: string
  contactName?: string | null
  contactPhone?: string | null
  latitude?: number | null
  longitude?: number | null
}

export type UpdateClientLocationRequest = CreateClientLocationRequest

export const AssetTypes = {
  Impresora: 'Impresora',
  ComputoEquipo: 'ComputoEquipo'
} as const

export type AssetTypeName = (typeof AssetTypes)[keyof typeof AssetTypes]

export const AssetTypeLabels: Record<AssetTypeName, string> = {
  Impresora: 'Impresora',
  ComputoEquipo: 'Equipo de cómputo'
}

export const AssetLifecycleStatuses = {
  EnBodega: 'EnBodega',
  Instalado: 'Instalado',
  EnMantenimiento: 'EnMantenimiento',
  DadoDeBaja: 'DadoDeBaja',
  PendienteInstalacion: 'PendienteInstalacion'
} as const

export type AssetLifecycleStatusName = (typeof AssetLifecycleStatuses)[keyof typeof AssetLifecycleStatuses]

export const AssetLifecycleStatusLabels: Record<AssetLifecycleStatusName, string> = {
  EnBodega: 'En bodega',
  Instalado: 'Instalado',
  EnMantenimiento: 'En mantenimiento',
  DadoDeBaja: 'Dado de baja',
  PendienteInstalacion: 'Pendiente de instalar'
}

// Transiciones válidas espejo de AssetService.AllowedTransitions en el backend — solo para
// habilitar/deshabilitar opciones en el selector; el backend sigue siendo la autoridad real.
// PendienteInstalacion solo se alcanza automáticamente al vincular un activo a un contrato — el
// selector de "Cambiar estado" del frontend la excluye a propósito de las opciones manuales.
export const AssetAllowedTransitions: Record<AssetLifecycleStatusName, AssetLifecycleStatusName[]> = {
  EnBodega: ['Instalado', 'PendienteInstalacion', 'DadoDeBaja'],
  Instalado: ['EnMantenimiento', 'EnBodega', 'DadoDeBaja'],
  EnMantenimiento: ['Instalado', 'EnBodega', 'DadoDeBaja'],
  PendienteInstalacion: ['Instalado', 'EnBodega'],
  DadoDeBaja: []
}

export interface AssetBrandDto {
  id: string
  name: string
}

export interface CreateAssetBrandRequest {
  name: string
}

// Umbrales de mantenimiento del modelo: constantes por marca+modelo, editables a demanda. Reemplazan
// la antigua política por AssetType.
export interface AssetModelDto {
  id: string
  assetBrandId: string
  name: string
  generalPrintThreshold: number
  generalMonthsInterval: number
  unitsPrintThreshold: number
  unitsMonthsInterval: number
  consumablesPrintThreshold: number
  // Límite de impresiones (contador total del equipo) al que sale de alquiler y pasa a venta; null = sin límite.
  rentalRetirementPrintThreshold: number | null
  // Se avisa (solo informativo) cuando faltan estas impresiones o menos. Por defecto 50.000.
  rentalRetirementWarningPrints: number
}

// El update es reemplazo completo: ambos campos de retiro se reenvían siempre.
export interface CreateAssetModelRequest {
  name: string
  generalPrintThreshold: number
  generalMonthsInterval: number
  unitsPrintThreshold: number
  unitsMonthsInterval: number
  consumablesPrintThreshold: number
  rentalRetirementPrintThreshold: number | null
  rentalRetirementWarningPrints: number
}

export type UpdateAssetModelRequest = CreateAssetModelRequest

// Estado informativo del retiro de alquiler de un equipo; null = sin límite, sin lecturas o rol Cliente.
export type RentalRetirementStatus = 'Proxima' | 'Superada'

// Campos de retiro de alquiler que comparten AssetDto y MeterReadingAssetDto. Al rol Cliente siempre llegan null.
export interface RentalRetirementInfoFields {
  rentalRetirementPrintThreshold: number | null
  rentalRetirementWarningPrints: number | null
  // Impresiones que faltan; negativo = cuánto se pasó. null si no hay límite o lecturas.
  printsUntilRetirement: number | null
  rentalRetirementStatus: RentalRetirementStatus | null
}

export interface AssetDto extends RentalRetirementInfoFields {
  installingTechnicianName?: string | null
  id: string
  assetModelId: string
  assetBrandName: string
  model: string
  serialNumber: string
  type: AssetTypeName
  lifecycleStatus: AssetLifecycleStatusName
  area: string | null
  currentClientLocationId: string | null
  currentClientLocationName: string | null
  currentClientId: string | null
  currentClientName: string | null
  cityName: string | null
  lastMeterReading: number | null
  activeContractId: string | null
  createdAt: string
}

export interface CreateAssetRequest {
  assetModelId: string
  serialNumber: string
  type: AssetTypeName
}

export type UpdateAssetRequest = CreateAssetRequest

export interface ChangeAssetStatusRequest {
  newStatus: AssetLifecycleStatusName
  clientLocationId?: string | null
  area?: string | null
  notes?: string | null
}

export interface AssetStatusLogDto {
  id: string
  previousStatus: AssetLifecycleStatusName
  newStatus: AssetLifecycleStatusName
  changedAt: string
  changedByUserName: string | null
  notes: string | null
}

export interface MeterReadingDto {
  id: string
  assetId: string
  readingDate: string
  counterValue: number
  registeredByUserName: string | null
}

export interface CreateMeterReadingRequest {
  readingDate?: string | null
  counterValue: number
}

export const ContractStatuses = {
  Activo: 'Activo',
  Vencido: 'Vencido',
  Cancelado: 'Cancelado'
} as const

export type ContractStatusName = (typeof ContractStatuses)[keyof typeof ContractStatuses]

export interface ContractDto {
  id: string
  clientId: string
  clientName: string
  startDate: string
  endDate: string | null
  status: ContractStatusName
  includedPrintsPerMonth: number | null
  pricePerExtraPage: number | null
  notes: string | null
  assetCount: number
  cityNames: string[]
  createdAt: string
}

export interface CreateContractRequest {
  clientId: string
  startDate: string
  endDate?: string | null
  includedPrintsPerMonth?: number | null
  pricePerExtraPage?: number | null
  notes?: string | null
}

export interface UpdateContractRequest {
  startDate: string
  endDate?: string | null
  includedPrintsPerMonth?: number | null
  pricePerExtraPage?: number | null
  notes?: string | null
}

export interface ContractAssetDto {
  id: string
  contractId: string
  assetId: string
  assetBrandName: string
  assetModel: string
  assetSerialNumber: string
  startDate: string
  endDate: string | null
  area: string | null
  lastMeterReading: number | null
  averageMonthlyPrints: number | null
}

export interface AddContractAssetRequest {
  assetId: string
  clientLocationId: string
  startDate?: string | null
}

// newAssetStatus: solo 'EnBodega' | 'DadoDeBaja' — ver EndContractAssetRequestValidator, backend.
export interface EndContractAssetRequest {
  reason: string
  newAssetStatus: AssetLifecycleStatusName
}

export const MaintenanceOrderStatusLabels: Record<string, string> = {
  Pendiente: 'Pendiente',
  Asignada: 'Asignada',
  EnProceso: 'En proceso',
  Completada: 'Completada',
  Cancelada: 'Cancelada'
}

// Un cronograma por activo, con tres sub-reglas independientes: mantenimiento general y mantenimiento
// de unidades (ambas híbridas contador/tiempo) y cambio de insumos (puro contador), evaluadas contra los
// umbrales de AssetModel (marca+modelo del activo). Se crea automáticamente al instalar un activo bajo
// un contrato — ver TechnicianSelfServiceController check-out de instalación.
export interface MaintenanceScheduleDto {
  id: string
  assetId: string
  assetBrandName: string
  assetModel: string
  assetSerialNumber: string

  contractId: string
  clientId: string
  clientName: string
  clientLocationName: string | null
  cityName: string | null
  area: string | null

  isActive: boolean
  lastKnownCounter: number | null

  // Resumen del mantenimiento más reciente (fecha + glosas MG/MU/CI de lo que se hizo en esa fecha).
  lastMaintenanceAt: string | null
  lastMaintenanceCodes: string[]

  // Predicción de "qué sigue" — fecha estimada (null si la regla líder es solo insumos, que es puro
  // contador), contador estimado, y glosas de qué incluiría.
  nextMaintenanceAt: string | null
  nextMaintenanceCounter: number
  nextMaintenanceCodes: string[]

  // Campos granulares por sub-regla — ya no se muestran como columnas, solo alimentan el tooltip.
  lastGeneralMaintenanceAt: string | null
  lastGeneralMaintenanceCounter: number | null
  nextGeneralDueAt: string
  nextGeneralDueCounter: number

  lastUnitsMaintenanceAt: string | null
  lastUnitsMaintenanceCounter: number | null
  nextUnitsDueAt: string
  nextUnitsDueCounter: number

  lastConsumablesChangeAt: string | null
  lastConsumablesChangeCounter: number | null
  nextConsumablesDueCounter: number

  createdAt: string
}

export interface CompleteMaintenanceOrderRequest {
  counterValue: number
  readingDate?: string | null
}

export interface MaintenanceOrderDto {
  attendingTechnicianName?: string | null
  id: string
  maintenanceScheduleId: string
  assetId: string
  assetBrandName: string
  assetModel: string
  assetSerialNumber: string
  status: string
  technicianId: string | null
  technicianName: string | null
  clientName: string | null
  clientLocationName: string | null
  cityName: string | null
  assetArea: string | null
  includesGeneral: boolean
  includesUnits: boolean
  includesConsumables: boolean
  // Pedida a demanda por el staff (no por umbral del cronograma), con el motivo que dio.
  isManual: boolean
  // La inició el propio técnico asignado (no el staff): es la única que él puede cancelar, y solo mientras siga Asignada.
  isSelfStarted: boolean
  reason: string | null
  // Qué se debe hacer y por qué se generó (tiempo, contador o a demanda).
  description: string | null
  // Notas que dejó el técnico al cerrar su última visita a la orden.
  resolutionNotes: string | null
  // Última lectura de contador registrada del activo.
  lastMeterReading: number | null
  lastMeterReadingDate: string | null
  scheduledDate: string
  // Cuándo planea hacerlo el técnico asignado (ISO UTC); null mientras no haya programado una fecha.
  plannedAt: string | null
  // Última entrada del hilo de comentarios/programación y cuántas hay (el hilo se pide aparte).
  lastCommentAt: string | null
  commentCount: number
  completedAt: string | null
  createdAt: string
}

export type MaintenanceCommentKind = 'Comentario' | 'Programacion'
export type MaintenanceCommentAuthorRole = 'Cliente' | 'Tecnico' | 'Administrador' | 'Coordinador'

// Entrada del hilo compartido entre cliente, técnico y staff. 'Programacion' es el evento "el técnico fijó la fecha".
export interface MaintenanceOrderCommentDto {
  id: string
  maintenanceOrderId: string
  kind: MaintenanceCommentKind
  body: string
  // Solo en 'Programacion'.
  plannedAt: string | null
  authorUserId: string
  authorName: string
  authorRole: MaintenanceCommentAuthorRole
  createdAt: string
}

export interface CreateManualMaintenanceOrderRequest {
  assetId: string
  includesGeneral: boolean
  includesUnits: boolean
  includesConsumables: boolean
  reason?: string | null
  // Solo técnico (POST /technicians/me/maintenance-orders): ISO UTC. Si viene, la orden nace ya programada.
  plannedAt?: string | null
}

export interface MeterReadingAssetDto extends RentalRetirementInfoFields {
  assetId: string
  assetBrandName: string
  model: string
  serialNumber: string
  clientId: string | null
  clientName: string | null
  clientLocationName: string | null
  area: string | null
  cityName: string | null
  lastMeterReading: number | null
  // Último tóner entregado o cambiado en la máquina y unidades de los últimos 90 días.
  lastTonerAt: string | null
  lastTonerCounter: number | null
  tonerUnitsLast90Days: number
  // true = se dejó al usuario para que lo cambie; false = lo cambió el técnico.
  lastTonerDeliveredToUser: boolean | null
  lastTonerItemName: string | null
}

export const ServiceTicketStatuses = {
  Abierto: 'Abierto',
  SinAsignar: 'SinAsignar',
  Asignado: 'Asignado',
  EnProceso: 'EnProceso',
  Resuelto: 'Resuelto',
  Cerrado: 'Cerrado',
  Cancelado: 'Cancelado'
} as const

export type ServiceTicketStatusName = (typeof ServiceTicketStatuses)[keyof typeof ServiceTicketStatuses]

export const ServiceTicketStatusLabels: Record<string, string> = {
  Abierto: 'Abierto',
  SinAsignar: 'Sin asignar',
  Asignado: 'Asignado',
  EnProceso: 'En proceso',
  Resuelto: 'Resuelto',
  Cerrado: 'Cerrado',
  Cancelado: 'Cancelado'
}

// Espejo de ServiceTicketService.AllowedTransitions en el backend (Asignado se alcanza solo vía /assign).
export const ServiceTicketAllowedTransitions: Record<string, ServiceTicketStatusName[]> = {
  Abierto: ['Cancelado'],
  SinAsignar: ['Cancelado'],
  Asignado: ['EnProceso', 'Cancelado'],
  EnProceso: ['Resuelto', 'Cancelado'],
  Resuelto: ['Cerrado', 'EnProceso'],
  Cerrado: [],
  Cancelado: []
}

export const ServiceTicketPriorities = {
  Baja: 'Baja',
  Media: 'Media',
  Alta: 'Alta',
  Critica: 'Critica'
} as const

export type ServiceTicketPriorityName = (typeof ServiceTicketPriorities)[keyof typeof ServiceTicketPriorities]

export interface TicketRequiredPartDto {
  itemId: string
  itemName: string
  quantity: number
}

export interface TicketConsumedPartDto {
  itemName: string
  quantity: number
  unit: string | null
  sourceName: string
  registeredByName: string | null
  deliveredToUser: boolean | null
  occurredAt: string
}

export interface ServiceTicketDto {
  // Piezas que el personal exige registrar para poder resolver el ticket.
  requiredParts?: TicketRequiredPartDto[]
  attendingTechnicianName?: string | null
  id: string
  clientLocationId: string
  clientLocationName: string
  clientId: string
  clientName: string
  cityName: string | null
  assetId: string | null
  assetBrandName: string | null
  assetModel: string | null
  assetSerialNumber: string | null
  assetArea: string | null
  // Última lectura de contador del activo (null si nunca se registró una).
  lastMeterReading: number | null
  // El activo tiene hoy un contrato vigente: la foto del contador es obligatoria solo en ese caso.
  assetUnderContract: boolean
  // Solo aplican cuando assetId es null (cliente externo, equipo sin catalogar) — las llena el técnico
  // de forma opcional al cerrar el ticket.
  externalAssetBrand: string | null
  externalAssetModel: string | null
  externalAssetCounter: number | null
  reportedByUserId: string
  reportedByUserName: string
  description: string
  status: ServiceTicketStatusName
  priority: ServiceTicketPriorityName
  technicianId: string | null
  technicianName: string | null
  resolvedAt: string | null
  closedAt: string | null
  // Qué faltó cuando el personal reabrió el ticket (nunca llega al cliente).
  reopenReason?: string | null
  reopenedAt?: string | null
  assetHasCounter?: boolean
  // Solo llega al personal, en el detalle: lo que salió del inventario en las visitas del ticket.
  consumedParts?: TicketConsumedPartDto[]
  // Solo vienen en el detalle y solo para staff/técnico (ver ServiceTicketDto.cs).
  resolutionNotes?: string | null
  resolutionDurationMinutes?: number | null
  createdAt: string
}

export interface CreateServiceTicketRequest {
  clientLocationId: string
  assetId?: string | null
  description: string
  priority?: ServiceTicketPriorityName | null
  requiredParts?: { itemId: string; quantity: number }[]
}

export interface AssignTicketRequest {
  technicianId: string
  reason?: string | null
}

export interface AssignmentHistoryDto {
  id: string
  technicianId: string | null
  technicianName: string | null
  assignedByUserName: string | null
  assignmentType: string
  reason: string | null
  assignedAt: string
}

export interface ProblemDetails {
  title: string
  status: number
  errors: Record<string, string[]> | null
}

// Inicio del Cliente (GET /client-portal/home): el estado de SU servicio de un solo llamado. Sin nada de contratos ni
// de límites de alquiler (el backend no los envía).
export interface ClientHomeTicketDto {
  id: string
  equipment: string
  locationName: string | null
  description: string
  status: ServiceTicketStatusName
  priority: ServiceTicketPriorityName
  technicianName: string | null
  createdAt: string
}

export interface ClientHomeMaintenanceDto {
  id: string
  equipment: string
  locationName: string | null
  status: string
  scheduledDate: string | null
  plannedAt: string | null
  technicianName: string | null
  commentCount: number
}

export interface ClientHomeInstallationDto {
  assetId: string
  equipment: string
  locationName: string | null
  inProgress: boolean
}

export interface ClientHomeDto {
  clientName: string
  locationCount: number
  openTickets: number
  ticketsInProgress: number
  openMaintenance: number
  maintenanceScheduled: number
  maintenanceInProgress: number
  maintenanceWithoutVisitDate: number
  pendingInstallations: number
  installationsInProgress: number
  installedAssets: number
  assetsInMaintenance: number
  assetsWithOpenTicket: number
  recentTickets: ClientHomeTicketDto[]
  upcomingMaintenance: ClientHomeMaintenanceDto[]
  installations: ClientHomeInstallationDto[]
}
