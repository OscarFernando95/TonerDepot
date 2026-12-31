<script setup lang="ts">
import ViewToggle from '../../components/ViewToggle.vue'
import { useViewMode } from '../../composables/useViewMode'
import EmptyState from '../../components/EmptyState.vue'
import { dateInputToIso } from '../../utils/dates'
import { counterError, isCounterBelowLast, lastCounterText } from '../../composables/useCounterLimit'
import { computed, nextTick, onMounted, reactive, ref } from 'vue'
import { useRoute } from 'vue-router'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { ElMessage, ElMessageBox } from 'element-plus'
import { Calendar, Printer, Tickets, Tools, Box, Camera, EditPen, Finished, Location, Monitor, Odometer, SetUp, Stamp } from '@element-plus/icons-vue'
import * as selfApi from '../../api/technicianSelf'
import * as ticketsApi from '../../api/tickets'
import * as ordersApi from '../../api/maintenanceOrders'
import { ServiceTicketStatusLabels, type ServiceTicketDto } from '../../api/types'
import { MaintenanceOrderStatusLabels, type MaintenanceOrderDto, type MaintenanceScheduleDto } from '../../api/types'
import MaintenanceOrderThreadDialog from '../../components/maintenance/MaintenanceOrderThreadDialog.vue'
import MaintenanceScheduleDialog from '../../components/maintenance/MaintenanceScheduleDialog.vue'
import { canScheduleOrder, formatPlannedAt } from '../../composables/useMaintenanceSchedule'
import { orderHasNewComments } from '../../composables/useMaintenanceThread'
import MachineInfoPanel from '../../components/MachineInfoPanel.vue'
import PhotoPicker from '../../components/technicians/PhotoPicker.vue'
import CheckoutSection from '../../components/technicians/CheckoutSection.vue'
import CheckInDialog from '../../components/technicians/CheckInDialog.vue'
import type { CheckInTarget } from '../../components/technicians/checkInTarget'
import WorkCard, { type WorkLine } from '../../components/technicians/WorkCard.vue'
import SignaturePad from '../../components/technicians/SignaturePad.vue'
import { SIGNER_NAME_MAX, SIGNER_ROLE_MAX, isSignerValid, signatureRequired } from '../../composables/useSignature'
import { counterValueRequired, installationCounterPhotoRequired, shouldConfirmMissingToner } from '../../composables/useCheckoutCounter'
import VisitPartsPicker from '../../components/inventory/VisitPartsPicker.vue'
import { getCurrentPosition } from '../../composables/useGeolocation'
import { useCoalescedLoad } from '../../composables/useCoalescedLoad'
import { MY_WORK_PARTS, myWorkPartsFor, type MyWorkPart } from '../../composables/useMyWorkScope'
import { apiErrorMessage } from '../../utils/apiError'
import { createUploadCache, useCheckoutLeaveGuard } from '../../composables/useCheckoutGuard'

// Foto "antes" del check-in: se pide en un diálogo y el flujo espera a que el técnico la confirme o cancele.
const checkInTarget = ref<CheckInTarget | null>(null)

// Foto "después" del check-out (obligatoria al resolver un ticket u orden).
const afterPhoto = ref<File | null>(null)
// Foto del contador: obligatoria cuando el cierre de un ticket u orden de un equipo bajo contrato registra una
// lectura (la respalda); opcional en tickets de clientes sin contrato (equipo sin catalogar).
const counterPhoto = ref<File | null>(null)
// Lo reporta VisitPartsPicker: hay un ítem de categoría Toner entre las piezas marcadas.
const partsHaveToner = ref(false)
// También de VisitPartsPicker: motivo por el que lo marcado no alcanza con el saldo (bloquea el check-out).
const partsShortage = ref<string | null>(null)
const partsPicker = ref<InstanceType<typeof VisitPartsPicker> | null>(null)
// Firma del cliente (obligatoria con la misma condición que la foto "después"): el pad avisa si ya hay trazos.
const signaturePad = ref<InstanceType<typeof SignaturePad> | null>(null)
const signatureSigned = ref(false)
const signerName = ref('')
const signerRole = ref('')
// Piezas usadas en la visita (kit marcado + repuestos): descuentan del inventario de la zona del equipo.
const usedParts = ref<{ itemId: string; quantity: number }[]>([])
const visitAssetId = computed(() => activeTicket.value?.assetId ?? activeOrder.value?.assetId ?? null)
// Respaldo cuando el ticket es de un equipo no catalogado (sin visitAssetId): su sede sigue conociéndose,
// así que el saldo se resuelve por esa zona en vez de caer directo a la bodega principal.
const visitClientLocationId = computed(() => (visitAssetId.value ? null : (activeTicket.value?.clientLocationId ?? null)))

const status = ref<selfApi.TechnicianSelfStatusDto | null>(null)
const tickets = ref<ServiceTicketDto[]>([])
const coverageTickets = ref<ServiceTicketDto[]>([])
// Tickets pendientes de mis máquinas vinculadas que atiende otro técnico o nadie (solo lectura).
const machineTickets = ref<ServiceTicketDto[]>([])
const orders = ref<MaintenanceOrderDto[]>([])
const coverageOrders = ref<MaintenanceOrderDto[]>([])
const pendingInstallations = ref<selfApi.PendingInstallationDto[]>([])
const coverageSchedules = ref<MaintenanceScheduleDto[]>([])
const loading = ref(false)
const claiming = ref<string | null>(null)
const checkingOut = ref(false)

const ticketsTab = ref('mine')
const ordersTab = ref('mine')

const checkoutForm = reactive({
  resolved: true,
  notes: '',
  area: '',
  initialCounterValue: undefined as number | undefined,
  initialCounterDate: '',
  generalMaintenanceDone: false,
  // true: "mantenimiento de unidades realizado" (revela existingConsumablesPrints). false: "insumos
  // nuevos" — mutuamente excluyentes.
  unitsMaintenanceDone: undefined as boolean | undefined,
  existingConsumablesPrints: undefined as number | undefined,
  // Solo tienen efecto cerrando un ticket sin activo asociado (cliente externo) — de forma opcional.
  externalAssetBrand: '',
  externalAssetModel: '',
  externalAssetCounter: undefined as number | undefined
})

const installationFilter = reactive({ clientId: '' })

// ¿Hay algo llenado en el check-out que se perdería al salir de la página?
const checkoutDirty = computed(
  () =>
    (!!activeTicket.value || !!activeOrder.value || !!activeInstallation.value) &&
    (!!checkoutForm.notes.trim() ||
      !!checkoutForm.area.trim() ||
      checkoutForm.initialCounterValue != null ||
      !!checkoutForm.externalAssetBrand.trim() ||
      !!checkoutForm.externalAssetModel.trim() ||
      checkoutForm.externalAssetCounter != null ||
      !!afterPhoto.value ||
      !!counterPhoto.value ||
      usedParts.value.length > 0 ||
      signatureSigned.value ||
      !!signerName.value.trim())
)
useCheckoutLeaveGuard(checkoutDirty)

// Fotos ya subidas en un intento de check-out que falló: se reutilizan al reintentar.
const afterUploads = createUploadCache<Awaited<ReturnType<typeof selfApi.uploadEvidence>>>()
const counterUploads = createUploadCache<Awaited<ReturnType<typeof selfApi.uploadEvidence>>>()

const isBusy = computed(() => status.value?.status === 'Ocupado')

const activeTicket = computed(() =>
  status.value?.activeServiceTicketId ? tickets.value.find((t) => t.id === status.value!.activeServiceTicketId) : null
)
const activeOrder = computed(() =>
  status.value?.activeMaintenanceOrderId
    ? orders.value.find((o) => o.id === status.value!.activeMaintenanceOrderId)
    : null
)
const activeInstallation = computed(() =>
  status.value?.activeAssetInstallationId
    ? pendingInstallations.value.find((i) => i.assetId === status.value!.activeAssetInstallationId)
    : null
)

// Último contador registrado de la máquina del servicio en curso (instalación, orden o ticket). Se muestra como texto de
// ayuda dentro del campo "Contador" (se borra al escribir); no se precarga, así el técnico siempre digita la lectura real.
const lastCounter = computed(
  () => activeInstallation.value?.lastMeterReading ?? activeOrder.value?.lastMeterReading ?? activeTicket.value?.lastMeterReading
)
const lastCounterHint = computed(() => lastCounterText(lastCounter.value))

// Ticket de un cliente externo (sin Asset catalogado) — habilita los campos opcionales del equipo.
const isExternalTicket = computed(() => !!activeTicket.value && !activeTicket.value.assetId)
// Equipo sin catalogar: hay un solo campo de contador (el del equipo del cliente) y sirve también de lectura.
const counterReading = computed(() => (isExternalTicket.value ? checkoutForm.externalAssetCounter : checkoutForm.initialCounterValue))

// ── Datos de las tarjetas ───────────────────────────────────────────────────────────────────────────────────────
const ticketTitle = (t: ServiceTicketDto) => (t.assetBrandName ? `${t.assetBrandName} ${t.assetModel ?? ''}`.trim() : 'Equipo del cliente')

function requiredPartsList(parts?: { itemName: string; quantity: number }[]) {
  return (parts ?? []).map((p) => (p.quantity > 1 ? `${p.itemName} (x${p.quantity})` : p.itemName))
}

function ticketLines(t: ServiceTicketDto, withAssignee = false): WorkLine[] {
  const lines: WorkLine[] = [{ icon: 'client', text: `${t.clientName} — ${t.clientLocationName}` }]
  const where = [t.cityName, t.assetArea].filter(Boolean).join(' · ')
  if (where) lines.push({ icon: 'place', text: where })
  if (t.assetSerialNumber) lines.push({ icon: 'machine', text: `Serie ${t.assetSerialNumber}` })
  if (withAssignee) lines.push({ icon: 'person', text: t.technicianName ? `Lo atiende ${t.technicianName}` : 'Sin asignar' })
  return lines
}

function orderLines(o: MaintenanceOrderDto, mode: 'mine' | 'zone'): WorkLine[] {
  const lines: WorkLine[] = []
  const place = [o.clientName, o.clientLocationName].filter(Boolean).join(' — ')
  if (place) lines.push({ icon: 'client', text: place })
  if (o.cityName) lines.push({ icon: 'place', text: o.cityName })
  if (mode === 'mine') lines.push({ icon: 'calendar', text: o.plannedAt ? `Visita: ${formatPlannedAt(o.plannedAt)}` : 'Visita sin programar' })
  else lines.push({ icon: 'person', text: o.technicianName ? `Lo atiende ${o.technicianName}` : 'Sin técnico' })
  return lines
}

function installationLines(i: selfApi.PendingInstallationDto): WorkLine[] {
  const lines: WorkLine[] = [{ icon: 'client', text: `${i.clientName} — ${i.clientLocationName}` }]
  if (i.cityName) lines.push({ icon: 'place', text: i.area ? `${i.cityName} · ${i.area}` : i.cityName })
  return lines
}

function scheduleLines(r: MaintenanceScheduleDto): WorkLine[] {
  const date = (d: string) => new Date(d).toLocaleDateString()
  return [
    { icon: 'place', text: `${r.cityName ?? '—'} · ${r.clientName}` },
    { icon: 'counter', text: `Último contador: ${r.lastKnownCounter ?? '—'}` },
    { icon: 'calendar', text: `General: ${date(r.nextGeneralDueAt)} / ${r.nextGeneralDueCounter}` },
    { icon: 'calendar', text: `Unidades: ${date(r.nextUnitsDueAt)} / ${r.nextUnitsDueCounter}` },
    { icon: 'counter', text: `Insumos: ${r.nextConsumablesDueCounter}` }
  ]
}

const checkInableTickets = computed(() =>
  tickets.value.filter((t) => t.status === 'Asignado' || t.status === 'EnProceso')
)
const checkInableOrders = computed(() =>
  orders.value.filter((o) => o.status === 'Asignada' || o.status === 'EnProceso')
)

// EnProceso significa que otro técnico ya está trabajando en ello — ahí ya no se puede tomar, solo
// queda como información. Cualquier otro estado activo (Abierto/SinAsignar/Asignado/Pendiente) sí.
function isClaimable(itemStatus: string) {
  return itemStatus !== 'EnProceso'
}

const installationClients = computed(() => {
  const seen = new Map<string, string>()
  for (const i of pendingInstallations.value) {
    seen.set(i.clientId, i.clientName)
  }
  return [...seen.entries()].map(([id, name]) => ({ id, name })).sort((a, b) => a.name.localeCompare(b.name))
})

const filteredInstallations = computed(() =>
  pendingInstallations.value.filter((i) => !installationFilter.clientId || i.clientId === installationFilter.clientId)
)

// Restringe el selector de fecha a la vigencia del contrato cuando se conoce (instalaciones) — evita
// que el técnico elija una fecha que el backend va a rechazar de todos modos (ver
// TechnicianCheckInService.EnsureCounterDateWithinContractAsync). Comparación por día calendario local,
// no por instante, para que no dependa de a qué hora del día se abra el selector.
function toDayNumber(d: Date) {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime()
}

const counterDateBounds = computed(() => {
  const inst = activeInstallation.value
  if (!inst?.contractStartDate) return null
  return {
    start: new Date(inst.contractStartDate),
    end: inst.contractEndDate ? new Date(inst.contractEndDate) : null
  }
})

function isCounterDateDisabled(date: Date) {
  const bounds = counterDateBounds.value
  if (!bounds) return false
  const day = toDayNumber(date)
  if (day < toDayNumber(bounds.start)) return true
  if (bounds.end && day > toDayNumber(bounds.end)) return true
  return false
}

// Contador obligatorio al resolver: instalaciones y órdenes siempre; tickets solo si entre las piezas hay tóner
// (cambio/entrega de tóner). Pausar no pide nada. El servidor aplica la misma regla.
const revisitCounter = computed(() => checkoutForm.resolved && isRevisit.value && !!activeTicket.value?.assetHasCounter)

const counterNeeded = computed(() =>
  revisitCounter.value ||
  counterValueRequired(checkoutForm.resolved, !!activeInstallation.value, !!activeOrder.value, !!activeTicket.value && partsHaveToner.value)
)

// Instalación resuelta: la foto del contador es siempre obligatoria (cuelga del activo, como la firma).
const installationCounterPhotoNeeded = computed(() => installationCounterPhotoRequired(checkoutForm.resolved, !!activeInstallation.value))

// Obligatoria con equipo bajo contrato: órdenes siempre; tickets solo si el activo tiene contrato vigente;
// instalaciones resueltas siempre.
const counterPhotoRequired = computed(
  () =>
    installationCounterPhotoNeeded.value ||
    revisitCounter.value ||
    ((!!activeOrder.value || !!activeTicket.value?.assetUnderContract) &&
      (checkoutForm.resolved || !!activeTicket.value) &&
      checkoutForm.initialCounterValue != null)
)

// Ticket de cliente sin contrato (equipo sin catalogar, o catalogado sin contrato vigente): la foto es opcional.
const counterPhotoOptional = computed(() => !!activeTicket.value && !activeTicket.value.assetUnderContract)

// Ticket reabierto: no repite fotos ni firma; solo el contador y su foto si el equipo lleva contador (igual que el servidor).
const isRevisit = computed(() => !!activeTicket.value?.reopenedAt)

const signatureNeeded = computed(
  () => !isRevisit.value && signatureRequired(checkoutForm.resolved, !!activeTicket.value || !!activeOrder.value, !!activeInstallation.value)
)

const resultPhotoNeeded = computed(() => checkoutForm.resolved && !isRevisit.value && (!!activeTicket.value || !!activeOrder.value))

// Lo que todavía falta para cerrar; vacío = listo. Se muestra junto al botón.
const missingItems = computed(() => {
  const noCounterPhoto = counterPhotoRequired.value && !counterPhoto.value
  const missing: string[] = []
  // La foto del contador se exige también en un cierre parcial (equipo con contrato y lectura).
  if (!checkoutForm.resolved) return noCounterPhoto ? ['foto del contador'] : missing
  if (activeInstallation.value && !checkoutForm.area.trim()) missing.push('área')
  if (counterNeeded.value && counterReading.value == null) missing.push('lectura del contador')
  if (isCounterBelowLast(checkoutForm.initialCounterValue, lastCounter.value)) missing.push('una lectura válida')
  if (noCounterPhoto) missing.push('foto del contador')
  if (resultPhotoNeeded.value && !afterPhoto.value) missing.push('foto del resultado')
  if (activeInstallation.value && checkoutForm.unitsMaintenanceDone === undefined) missing.push('unidades o insumos')
  if (signatureNeeded.value && !(signatureSigned.value && isSignerValid(signerName.value, signerRole.value))) {
    missing.push('firma, nombre y cargo de quien firma')
  }
  return missing
})

const checkoutShortage = computed(() => !!(activeTicket.value || activeOrder.value) && partsShortage.value)
const checkoutFormValid = computed(() => !checkoutShortage.value && missingItems.value.length === 0)

// Cómo se pide y dónde se guarda cada parte de la vista.
const loaders: Record<MyWorkPart, () => Promise<() => void>> = {
  status: () => selfApi.getMyStatus().then((r) => () => (status.value = r.data)),
  tickets: () => ticketsApi.listTickets().then((r) => () => (tickets.value = r.data)),
  coverageTickets: () => selfApi.listCoverageTickets().then((r) => () => (coverageTickets.value = r.data)),
  machineTickets: () =>
    selfApi
      .listMachineTickets()
      .catch((err) => {
        console.error('MyWorkView: no se pudieron cargar los tickets de mis máquinas', err)
        return { data: [] as ServiceTicketDto[] }
      })
      .then((r) => () => (machineTickets.value = r.data)),
  orders: () => ordersApi.listMaintenanceOrders().then((r) => () => (orders.value = r.data)),
  coverageOrders: () => selfApi.listCoverageMaintenanceOrders().then((r) => () => (coverageOrders.value = r.data)),
  installations: () => selfApi.listPendingInstallations().then((r) => () => (pendingInstallations.value = r.data)),
  schedules: () => selfApi.listCoverageSchedules().then((r) => () => (coverageSchedules.value = r.data))
}

async function fetchParts(parts: ReadonlySet<MyWorkPart>, silent: boolean) {
  if (!silent) loading.value = true
  try {
    // Se aplica todo junto: la vista no queda a medias si una de las peticiones falla.
    const apply = await Promise.all([...parts].map((part) => loaders[part]()))
    for (const commit of apply) commit()
  } catch (err: any) {
    console.error('MyWorkView: no se pudo cargar tu trabajo', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cargar tu trabajo.'))
  } finally {
    loading.value = false
  }
}

const loadAll = useCoalescedLoad(MY_WORK_PARTS, fetchParts)

// Todo check-in pasa por la misma ventana de confirmación. Registra foto "antes" (cuando aplica) y ubicación, que
// se guarda y se alerta si falta o está lejos de la sede, pero no bloquea.
async function registerCheckIn(target: { ticketId?: string; orderId?: string; assetId?: string }, photo: File | null) {
  const { assetId, ...visit } = target
  const [evidence, position] = await Promise.all([photo ? selfApi.uploadEvidence(photo, 'Antes', visit) : null, getCurrentPosition()])
  await selfApi.checkIn({
    serviceTicketId: target.ticketId ?? null,
    maintenanceOrderId: target.orderId ?? null,
    assetId: assetId ?? null,
    beforeEvidenceId: evidence?.data.id ?? null,
    latitude: position?.latitude ?? null,
    longitude: position?.longitude ?? null,
    accuracyMeters: position?.accuracyMeters ?? null
  })
  ElMessage.success(position ? 'Check-in registrado.' : 'Check-in registrado sin ubicación (permiso o GPS no disponible).')
  await loadAll()
}

function checkInTicket(ticket: ServiceTicketDto) {
  checkInTarget.value = {
    kind: 'Ticket',
    title: ticket.assetModel ? `${ticket.assetBrandName} ${ticket.assetModel}` : 'Equipo del cliente',
    serialNumber: ticket.assetSerialNumber,
    clientName: ticket.clientName,
    locationName: ticket.clientLocationName,
    cityName: ticket.cityName,
    area: ticket.assetArea,
    detail: ticket.description,
    reopenReason: ticket.reopenedAt ? ticket.reopenReason : null,
    // Un ticket reabierto ya tiene las fotos de la primera visita.
    requiresPhoto: !ticket.reopenedAt,
    submit: (photo) => registerCheckIn({ ticketId: ticket.id }, photo)
  }
}

function checkInOrder(order: MaintenanceOrderDto) {
  checkInTarget.value = {
    kind: 'Mantenimiento',
    title: `${order.assetBrandName} ${order.assetModel}`,
    serialNumber: order.assetSerialNumber,
    clientName: order.clientName ?? 'Sin cliente',
    locationName: order.clientLocationName,
    cityName: order.cityName,
    area: order.assetArea,
    detail: order.description,
    requiresPhoto: true,
    submit: (photo) => registerCheckIn({ orderId: order.id }, photo)
  }
}

function checkInInstallation(installation: selfApi.PendingInstallationDto) {
  checkInTarget.value = {
    kind: 'Instalación',
    title: `${installation.assetBrandName} ${installation.model}`,
    serialNumber: installation.serialNumber,
    clientName: installation.clientName,
    locationName: installation.clientLocationName,
    cityName: installation.cityName,
    area: installation.area,
    requiresPhoto: false,
    submit: () => registerCheckIn({ assetId: installation.assetId }, null)
  }
}

async function claimTicketRow(ticket: ServiceTicketDto) {
  claiming.value = ticket.id
  try {
    await selfApi.claimTicket(ticket.id)
    ElMessage.success('Ticket tomado — ya está asignado a ti.')
    ticketsTab.value = 'mine'
    await loadAll()
  } catch (err: any) {
    console.error('MyWorkView: no se pudo tomar el ticket', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo tomar el ticket.'))
  } finally {
    claiming.value = null
  }
}

// El técnico puede arrepentirse de un mantenimiento que inició él mismo mientras no haya hecho check-in.
const cancelingOrder = ref<string | null>(null)

function canCancelStarted(order: MaintenanceOrderDto) {
  return order.isSelfStarted && order.status === 'Asignada'
}

async function cancelStartedOrder(order: MaintenanceOrderDto) {
  try {
    await ElMessageBox.confirm(
      `${order.assetBrandName} ${order.assetModel} — ${order.assetSerialNumber}. El equipo queda libre y el cronograma sigue como estaba.`,
      '¿Cancelar el mantenimiento?',
      { confirmButtonText: 'Cancelar mantenimiento', cancelButtonText: 'Volver', type: 'warning' }
    )
  } catch {
    return // cerró el diálogo: no es un error
  }

  cancelingOrder.value = order.id
  try {
    await selfApi.cancelStartedMaintenance(order.id)
    ElMessage.success('Mantenimiento cancelado.')
    await loadAll()
  } catch (err: any) {
    console.error('No se pudo cancelar el mantenimiento:', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cancelar el mantenimiento.'))
  } finally {
    cancelingOrder.value = null
  }
}

// Programación y conversación con el cliente: el técnico fija cuándo hará la visita y puede responderle al cliente.
const scheduleOrder = ref<MaintenanceOrderDto | null>(null)
const scheduleVisible = ref(false)
function openSchedule(order: MaintenanceOrderDto) {
  scheduleOrder.value = order
  scheduleVisible.value = true
}

const threadOrderId = ref<string | null>(null)
const threadVisible = ref(false)
function openThread(order: MaintenanceOrderDto) {
  threadOrderId.value = order.id
  threadVisible.value = true
}
// Estado de la orden abierta en el diálogo: sale de la lista recargada, para que pase a solo lectura si cambia.
const threadStatus = computed(() => orders.value.find((o) => o.id === threadOrderId.value)?.status ?? '')

async function claimOrderRow(order: MaintenanceOrderDto) {
  claiming.value = order.id
  try {
    await selfApi.claimMaintenanceOrder(order.id)
    ElMessage.success('Orden tomada — ya está asignada a ti.')
    ordersTab.value = 'mine'
    await loadAll()
  } catch (err: any) {
    console.error('MyWorkView: no se pudo tomar la orden', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo tomar la orden.'))
  } finally {
    claiming.value = null
  }
}

async function doCheckOut() {
  if (!checkoutFormValid.value) {
    ElMessage.warning('Completa los campos obligatorios para cerrar la visita.')
    return
  }

  // Ticket de tóner sin ninguna pieza: se pregunta antes de cerrar (es lo más fácil de olvidar).
  if (
    shouldConfirmMissingToner({
      resolved: checkoutForm.resolved,
      isTicket: !!activeTicket.value,
      hasParts: usedParts.value.length > 0,
      description: activeTicket.value?.description,
      notes: checkoutForm.notes
    })
  ) {
    try {
      await ElMessageBox.confirm(
        'Este ticket habla de un cambio de tóner, pero no agregaste ninguna pieza. Sin la pieza, el cambio no queda en el inventario, en el BI de tóner ni en el historial del equipo.',
        '¿No cambiaste ningún tóner?',
        { confirmButtonText: 'Cerrar sin pieza', cancelButtonText: 'Volver y agregarla', type: 'warning' }
      )
    } catch {
      return
    }
  }

  checkingOut.value = true
  try {
    // Foto "después" (solo al resolver un ticket u orden) + ubicación (se registra, no bloquea).
    const visitTarget = activeTicket.value ? { ticketId: activeTicket.value.id } : activeOrder.value ? { orderId: activeOrder.value.id } : null
    // La firma se exporta antes de subir nada: si falla, no quedan evidencias a medias.
    const signatureFile = signatureNeeded.value ? await signaturePad.value?.toFile() : null
    if (signatureNeeded.value && !signatureFile) {
      ElMessage.warning('Debes recoger la firma del cliente antes de continuar.')
      return
    }
    const [evidence, position] = await Promise.all([
      checkoutForm.resolved && visitTarget && afterPhoto.value
        ? afterUploads.once(afterPhoto.value, () => selfApi.uploadEvidence(afterPhoto.value!, 'Despues', visitTarget))
        : null,
      getCurrentPosition()
    ])
    // En instalaciones la firma cuelga del activo (no hay ticket ni orden).
    const signatureTarget = visitTarget ?? (activeInstallation.value ? { assetId: activeInstallation.value.assetId } : null)
    const signatureEvidence =
      signatureFile && signatureTarget
        ? await selfApi.uploadEvidence(signatureFile, 'Firma', signatureTarget, {
            name: signerName.value.trim(),
            role: signerRole.value.trim()
          })
        : null
    // Instalación: la foto del contador cuelga del activo (sin firmante), igual que su firma.
    const counterTarget = visitTarget ?? (activeInstallation.value ? { assetId: activeInstallation.value.assetId } : null)
    const counterEvidence =
      (counterPhotoRequired.value || counterPhotoOptional.value) && counterTarget && counterPhoto.value
        ? await counterUploads.once(counterPhoto.value, () => selfApi.uploadEvidence(counterPhoto.value!, 'Contador', counterTarget))
        : null
    await selfApi.checkOut({
      afterEvidenceId: evidence?.data.id ?? null,
      parts: activeInstallation.value ? [] : usedParts.value,
      counterEvidenceId: counterEvidence?.data.id ?? null,
      signatureEvidenceId: signatureEvidence?.data.id ?? null,
      latitude: position?.latitude ?? null,
      longitude: position?.longitude ?? null,
      accuracyMeters: position?.accuracyMeters ?? null,
      resolved: checkoutForm.resolved,
      notes: checkoutForm.notes || null,
      area: activeInstallation.value ? checkoutForm.area || null : null,
      initialCounterValue: counterReading.value ?? null,
      initialCounterDate: checkoutForm.initialCounterDate ? dateInputToIso(checkoutForm.initialCounterDate) : null,
      generalMaintenanceDone: activeInstallation.value ? checkoutForm.generalMaintenanceDone : null,
      unitsMaintenanceDone: activeInstallation.value ? checkoutForm.unitsMaintenanceDone ?? null : null,
      existingConsumablesPrints:
        activeInstallation.value && checkoutForm.unitsMaintenanceDone ? checkoutForm.existingConsumablesPrints ?? null : null,
      externalAssetBrand: isExternalTicket.value ? checkoutForm.externalAssetBrand.trim() || null : null,
      externalAssetModel: isExternalTicket.value ? checkoutForm.externalAssetModel.trim() || null : null,
      externalAssetCounter: isExternalTicket.value ? checkoutForm.externalAssetCounter ?? null : null
    })
    ElMessage.success(
      checkoutForm.resolved ? 'Check-out registrado. Trabajo marcado como resuelto.' : 'Check-out registrado. Puedes retomarlo más tarde.'
    )
    usedParts.value = []
    checkoutForm.notes = ''
    checkoutForm.resolved = true
    checkoutForm.area = ''
    checkoutForm.initialCounterValue = undefined
    checkoutForm.initialCounterDate = ''
    checkoutForm.generalMaintenanceDone = false
    checkoutForm.unitsMaintenanceDone = undefined
    checkoutForm.existingConsumablesPrints = undefined
    checkoutForm.externalAssetBrand = ''
    checkoutForm.externalAssetModel = ''
    checkoutForm.externalAssetCounter = undefined
    afterPhoto.value = null
    counterPhoto.value = null
    afterUploads.clear()
    counterUploads.clear()
    partsHaveToner.value = false
    partsShortage.value = null
    signaturePad.value?.clear()
    signatureSigned.value = false
    signerName.value = ''
    signerRole.value = ''
    await loadAll()
  } catch (err: any) {
    console.error('MyWorkView.doCheckOut failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo hacer check-out.'))
    // Otro pudo consumir el saldo mientras tanto: se vuelve a pedir para señalar qué pieza ya no alcanza.
    if (err.response?.status === 409) void partsPicker.value?.refreshStock()
  } finally {
    checkingOut.value = false
  }
}

// "Iniciar" en el Inicio llega con ?job=<id>: se baja hasta esa tarjeta y se resalta.
const route = useRoute()
async function focusRequestedJob() {
  const id = route.query.job
  if (typeof id !== 'string') return
  await nextTick()
  const card = document.querySelector<HTMLElement>(`[data-job="${CSS.escape(id)}"]`)
  card?.classList.add('is-focused')
  card?.scrollIntoView({ block: 'center', behavior: 'smooth' })
}

onMounted(async () => {
  await loadAll()
  await focusRequestedJob()
})
useRealtimeUpdates(['Ticket', 'MaintenanceOrder', 'Visit', 'Technician', 'TechnicianAsset', 'Asset', 'Zone', 'MeterReading'], (event) => loadAll(true, myWorkPartsFor(event)))

const viewMode = useViewMode('my-work')

</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }" class="my-work-page" v-loading="loading">
    <h1>Mi trabajo</h1>
    <div class="view-bar"><ViewToggle v-model="viewMode" /></div>

    <el-card v-if="isBusy" class="section-card status-card busy">
      <template #header>Visita en curso</template>
      <template v-if="activeTicket">
        <p>
          <strong>Ticket:</strong> {{ activeTicket.description }}
          <template v-if="activeTicket.assetId"><br />{{ activeTicket.assetBrandName }} {{ activeTicket.assetModel }} — {{ activeTicket.assetSerialNumber }}</template>
        </p>
        <MachineInfoPanel
          class="visit-machine"
          :client-name="activeTicket.clientName"
          :location-name="activeTicket.clientLocationName"
          :city-name="activeTicket.cityName"
          :area="activeTicket.assetArea"
          :last-meter-reading="activeTicket.lastMeterReading"
          :show-counter="!!activeTicket.assetId"
        />
      </template>
      <template v-else-if="activeOrder">
        <p>
          <strong>Mantenimiento:</strong> {{ activeOrder.assetBrandName }} {{ activeOrder.assetModel }} —
          {{ activeOrder.assetSerialNumber }}
          <template v-if="activeOrder.description"><br />{{ activeOrder.description }}</template>
        </p>
        <MachineInfoPanel
          class="visit-machine"
          :client-name="activeOrder.clientName"
          :location-name="activeOrder.clientLocationName"
          :city-name="activeOrder.cityName"
          :area="activeOrder.assetArea"
          :last-meter-reading="activeOrder.lastMeterReading"
        />
      </template>
      <template v-else-if="activeInstallation">
        <p>
          <strong>Instalación:</strong> {{ activeInstallation.assetBrandName }} {{ activeInstallation.model }} —
          {{ activeInstallation.serialNumber }}
        </p>
        <MachineInfoPanel
          class="visit-machine"
          :client-name="activeInstallation.clientName"
          :location-name="activeInstallation.clientLocationName"
          :city-name="activeInstallation.cityName"
          :area="activeInstallation.area"
          :last-meter-reading="activeInstallation.lastMeterReading"
        />
      </template>
      <p class="checked-in-since" v-if="status?.checkedInAt">
        Desde {{ new Date(status.checkedInAt).toLocaleString() }}
      </p>

      <el-form label-position="top" class="checkout-form">
        <el-alert v-if="isRevisit" type="warning" :closable="false" show-icon title="Ticket reabierto" class="co-alert">
          Faltó: {{ activeTicket?.reopenReason }}<br />Esta visita no pide foto del resultado ni firma.
        </el-alert>

        <CheckoutSection :icon="Finished" title="¿Quedó terminado?">
          <el-radio-group v-model="checkoutForm.resolved" class="co-choice">
            <el-radio-button :value="true">Sí, terminado</el-radio-button>
            <el-radio-button :value="false">No, solo pausar</el-radio-button>
          </el-radio-group>
          <p class="co-note">{{ checkoutForm.resolved ? 'Se marcará como resuelto/completado.' : 'Cierre parcial: puedes retomarlo más tarde.' }}</p>
        </CheckoutSection>

        <CheckoutSection v-if="activeInstallation && checkoutForm.resolved" :icon="Location" title="Área donde quedó instalado" required :done="!!checkoutForm.area.trim()">
          <el-input v-model="checkoutForm.area" maxlength="150" placeholder="Ej: Recepción" />
        </CheckoutSection>

        <CheckoutSection
          v-if="!isExternalTicket && (checkoutForm.resolved || counterPhotoRequired)"
          :icon="Odometer"
          title="Contador"
          :required="counterNeeded || counterPhotoRequired"
          :done="checkoutForm.initialCounterValue != null && !isCounterBelowLast(checkoutForm.initialCounterValue, lastCounter) && (!counterPhotoRequired || !!counterPhoto)"
        >
          <template v-if="checkoutForm.resolved">
            <el-form-item :label="counterNeeded ? 'Lectura *' : 'Lectura (opcional)'" :error="counterError(checkoutForm.initialCounterValue, lastCounter)">
              <el-input-number
                v-model="checkoutForm.initialCounterValue"
                :min="0"
                :controls="false"
                size="large"
                style="width: 100%"
              />
              <p class="co-note">{{ lastCounterHint }}</p>
            </el-form-item>
            <el-form-item label="Fecha de la lectura (opcional, hoy por defecto)">
              <el-date-picker
                v-model="checkoutForm.initialCounterDate"
                type="date"
                style="width: 100%"
                value-format="YYYY-MM-DD"
                :disabled-date="isCounterDateDisabled"
              />
              <div v-if="counterDateBounds" class="hint" style="margin: 0.35rem 0 0">
                Debe estar
                {{
                  counterDateBounds.end
                    ? `entre ${counterDateBounds.start.toLocaleDateString()} y ${counterDateBounds.end.toLocaleDateString()}`
                    : `a partir del ${counterDateBounds.start.toLocaleDateString()}`
                }}
                (vigencia del contrato).
              </div>
            </el-form-item>
          </template>
          <el-form-item v-if="counterPhotoRequired" label="Foto del contador *">
            <PhotoPicker v-model="counterPhoto" />
          </el-form-item>
          <el-form-item v-else-if="counterPhotoOptional" label="Foto del contador (opcional)">
            <PhotoPicker v-model="counterPhoto" />
          </el-form-item>
        </CheckoutSection>

        <CheckoutSection v-if="activeInstallation && checkoutForm.resolved" :icon="SetUp" title="Estado del equipo" required :done="checkoutForm.unitsMaintenanceDone !== undefined">
          <el-form-item label="Mantenimiento general">
            <el-checkbox v-model="checkoutForm.generalMaintenanceDone">Realizado</el-checkbox>
          </el-form-item>
          <el-form-item label="Unidades / insumos *">
            <el-radio-group v-model="checkoutForm.unitsMaintenanceDone">
              <el-radio :value="false">Insumos nuevos</el-radio>
              <el-radio :value="true">Mantenimiento de unidades realizado</el-radio>
            </el-radio-group>
          </el-form-item>
          <el-form-item v-if="checkoutForm.unitsMaintenanceDone" label="Impresiones actuales de los insumos instalados">
            <el-input-number v-model="checkoutForm.existingConsumablesPrints" :min="0" style="width: 100%" />
          </el-form-item>
        </CheckoutSection>

        <CheckoutSection
          v-if="isExternalTicket && checkoutForm.resolved"
          :icon="Monitor"
          :title="counterNeeded ? 'Equipo del cliente' : 'Equipo del cliente (opcional)'"
          :required="counterNeeded"
          :done="counterNeeded && checkoutForm.externalAssetCounter != null"
        >
          <p class="hint">Cliente sin contrato: el equipo no está catalogado. Anota lo que identificaste.</p>
          <el-form-item label="Marca">
            <el-input v-model="checkoutForm.externalAssetBrand" maxlength="100" placeholder="Ej: Epson" />
          </el-form-item>
          <el-form-item label="Modelo">
            <el-input v-model="checkoutForm.externalAssetModel" maxlength="150" placeholder="Ej: L3250" />
          </el-form-item>
          <el-form-item :label="counterNeeded ? 'Contador *' : 'Contador'">
            <el-input-number v-model="checkoutForm.externalAssetCounter" :min="0" style="width: 100%" />
            <p v-if="counterNeeded" class="co-note">Se pide porque estás entregando tóner.</p>
          </el-form-item>
          <el-form-item label="Foto del contador (opcional)">
            <PhotoPicker v-model="counterPhoto" />
          </el-form-item>
        </CheckoutSection>

        <CheckoutSection v-if="activeTicket || activeOrder" :icon="Box" title="Piezas cambiadas">
          <el-alert
            v-if="checkoutForm.resolved && activeTicket?.requiredParts?.length"
            type="warning"
            :closable="false"
            show-icon
            title="Piezas obligatorias de este ticket"
            class="co-alert"
          >
            <ul class="required-list">
              <li v-for="item in requiredPartsList(activeTicket.requiredParts)" :key="item">{{ item }}</li>
            </ul>
          </el-alert>
          <VisitPartsPicker
            ref="partsPicker"
            v-model="usedParts"
            v-model:shortage="partsShortage"
            v-model:has-toner="partsHaveToner"
            :asset-id="visitAssetId"
            :client-location-id="visitClientLocationId"
            :include-kit="!!activeOrder?.includesConsumables"
            :required="checkoutForm.resolved ? (activeTicket?.requiredParts ?? []) : []"
          />
        </CheckoutSection>

        <CheckoutSection v-if="resultPhotoNeeded" :icon="Camera" title="Foto del resultado" required :done="!!afterPhoto">
          <PhotoPicker v-model="afterPhoto" />
        </CheckoutSection>

        <CheckoutSection :icon="EditPen" title="Notas (opcional)">
          <el-input v-model="checkoutForm.notes" type="textarea" :rows="3" maxlength="1000" show-word-limit placeholder="¿Qué hiciste en la visita?" />
        </CheckoutSection>

        <CheckoutSection v-if="signatureNeeded" :icon="Stamp" title="Firma del cliente" required :done="signatureSigned && isSignerValid(signerName, signerRole)">
          <SignaturePad ref="signaturePad" @update:signed="signatureSigned = $event" />
          <el-form-item label="Nombre de quien firma *" class="co-signer">
            <el-input v-model="signerName" :maxlength="SIGNER_NAME_MAX" />
          </el-form-item>
          <el-form-item label="Cargo *">
            <el-input v-model="signerRole" :maxlength="SIGNER_ROLE_MAX" />
          </el-form-item>
        </CheckoutSection>

        <div class="co-footer" aria-live="polite">
          <p v-if="checkoutShortage" class="co-missing is-error">Sin stock suficiente de alguna pieza: quítala, baja la cantidad o espera a que repongan.</p>
          <p v-else-if="missingItems.length" class="co-missing">Falta: {{ missingItems.join(', ') }}.</p>
          <el-button type="primary" class="tap-btn co-submit" :loading="checkingOut" :disabled="!checkoutFormValid" @click="doCheckOut">
            Confirmar check-out
          </el-button>
        </div>
      </el-form>
    </el-card>

    <template v-else>
      <p class="hint">Estás disponible. Elige un ticket, orden o instalación pendiente para hacer check-in.</p>

      <el-card class="section-card">
        <template #header>
          <div class="section-header">
            <el-icon><Tickets /></el-icon>
            <span>Tickets</span>
          </div>
        </template>
        <el-tabs v-model="ticketsTab">
          <el-tab-pane :label="`Mis tickets (${checkInableTickets.length})`" name="mine">
            <div v-if="checkInableTickets.length > 0" class="work-grid">
              <WorkCard
                v-for="row in checkInableTickets"
                :key="row.id"
                :data-job="row.id"
                :reopen-reason="row.status === 'EnProceso' || row.status === 'Asignado' ? row.reopenReason : null"
                kind="ticket"
                :title="ticketTitle(row)"
                :subtitle="row.clientName"
                :status-label="ServiceTicketStatusLabels[row.status] ?? row.status"
                :priority="row.priority"
                :lines="ticketLines(row)"
                :description="row.description"
                :required-items="requiredPartsList(row.requiredParts)"
              >
                <template #actions>
                  <el-button type="primary" class="tap-btn" @click="checkInTicket(row)">
                    Check-in
                  </el-button>
                </template>
              </WorkCard>
            </div>
            <EmptyState v-else compact>No tienes tickets asignados pendientes.</EmptyState>
          </el-tab-pane>

          <el-tab-pane :label="`De mis máquinas (${machineTickets.length})`" name="machines">
            <p class="hint">Pendientes de las máquinas que tienes vinculadas y que atiende otra persona (o nadie todavía). Solo para que estés al tanto.</p>
            <div v-if="machineTickets.length > 0" class="work-grid">
              <WorkCard
                v-for="row in machineTickets"
                :key="row.id"
                :data-job="row.id"
                :reopen-reason="row.status === 'EnProceso' || row.status === 'Asignado' ? row.reopenReason : null"
                kind="ticket"
                :title="ticketTitle(row)"
                :subtitle="row.clientName"
                :status-label="ServiceTicketStatusLabels[row.status] ?? row.status"
                :priority="row.priority"
                :lines="ticketLines(row, true)"
                :description="row.description"
                :required-items="requiredPartsList(row.requiredParts)"
              />
            </div>
            <EmptyState v-else compact>Tus máquinas no tienen tickets pendientes.</EmptyState>
          </el-tab-pane>

          <el-tab-pane :label="`En mi zona (${coverageTickets.length})`" name="coverage">
            <p class="hint">De otros técnicos en ciudades que también cubres. Puedes tomar los que aún no arrancó nadie.</p>
            <div v-if="coverageTickets.length > 0" class="work-grid">
              <WorkCard
                v-for="row in coverageTickets"
                :key="row.id"
                kind="ticket"
                :title="ticketTitle(row)"
                :subtitle="row.clientName"
                :status-label="ServiceTicketStatusLabels[row.status] ?? row.status"
                :priority="row.priority"
                :lines="ticketLines(row, true)"
                :description="row.description"
                :required-items="requiredPartsList(row.requiredParts)"
              >
                <template #actions>
                  <el-tag v-if="!isClaimable(row.status)" type="info" size="small">En curso</el-tag>
                  <el-button v-else class="tap-btn" :loading="claiming === row.id" @click="claimTicketRow(row)">
                    Tomar
                  </el-button>
                </template>
              </WorkCard>
            </div>
            <EmptyState v-else compact>No hay tickets de otros técnicos en tu zona.</EmptyState>
          </el-tab-pane>
        </el-tabs>
      </el-card>

      <el-card class="section-card">
        <template #header>
          <div class="section-header">
            <el-icon><Tools /></el-icon>
            <span>Mantenimientos</span>
          </div>
        </template>
        <el-tabs v-model="ordersTab">
          <el-tab-pane :label="`Mis mantenimientos (${checkInableOrders.length})`" name="mine">
            <div v-if="checkInableOrders.length > 0" class="work-grid">
              <WorkCard
                v-for="row in checkInableOrders"
                :key="row.id"
                :data-job="row.id"
                kind="order"
                :title="`${row.assetBrandName} ${row.assetModel}`"
                :subtitle="`Serie ${row.assetSerialNumber}`"
                :status-label="MaintenanceOrderStatusLabels[row.status] ?? row.status"
                :lines="orderLines(row, 'mine')"
              >
                <template #actions>
                  <el-button v-if="canScheduleOrder(row)" class="tap-btn" @click="openSchedule(row)">
                    {{ row.plannedAt ? 'Reprogramar' : 'Programar' }}
                  </el-button>
                  <el-badge :is-dot="orderHasNewComments(row)" class="thread-badge">
                    <el-button class="tap-btn" @click="openThread(row)">
                      Comentarios<template v-if="row.commentCount > 0"> ({{ row.commentCount }})</template>
                    </el-button>
                  </el-badge>
                  <el-button v-if="canCancelStarted(row)" class="tap-btn" :loading="cancelingOrder === row.id" @click="cancelStartedOrder(row)">
                    Cancelar
                  </el-button>
                  <el-button type="primary" class="tap-btn" @click="checkInOrder(row)">
                    Check-in
                  </el-button>
                </template>
              </WorkCard>
            </div>
            <EmptyState v-else compact>No tienes órdenes de mantenimiento pendientes.</EmptyState>
          </el-tab-pane>

          <el-tab-pane :label="`En mi zona (${coverageOrders.length})`" name="coverage">
            <p class="hint">De otros técnicos en ciudades que también cubres. Puedes tomar las que aún no arrancó nadie.</p>
            <div v-if="coverageOrders.length > 0" class="work-grid">
              <WorkCard
                v-for="row in coverageOrders"
                :key="row.id"
                kind="order"
                :title="`${row.assetBrandName} ${row.assetModel}`"
                :subtitle="`Serie ${row.assetSerialNumber}`"
                :status-label="MaintenanceOrderStatusLabels[row.status] ?? row.status"
                :lines="orderLines(row, 'zone')"
              >
                <template #actions>
                  <el-tag v-if="!isClaimable(row.status)" type="info" size="small">En curso</el-tag>
                  <el-button v-else class="tap-btn" :loading="claiming === row.id" @click="claimOrderRow(row)">
                    Tomar
                  </el-button>
                </template>
              </WorkCard>
            </div>
            <EmptyState v-else compact>No hay mantenimientos de otros técnicos en tu zona.</EmptyState>
          </el-tab-pane>
        </el-tabs>
      </el-card>

      <el-card class="section-card">
        <template #header>
          <div class="section-header installations-header">
            <div class="section-header-title">
              <el-icon><Printer /></el-icon>
              <span>Instalaciones pendientes ({{ pendingInstallations.length }})</span>
            </div>
            <el-select
              v-model="installationFilter.clientId"
              clearable
              filterable
              placeholder="Filtrar por cliente"
              style="width: 220px"
            >
              <el-option v-for="c in installationClients" :key="c.id" :label="c.name" :value="c.id" />
            </el-select>
          </div>
        </template>
        <div v-if="filteredInstallations.length > 0" class="work-grid">
          <WorkCard
            v-for="row in filteredInstallations"
            :key="row.assetId"
                :data-job="row.assetId"
            kind="install"
            :title="`${row.assetBrandName} ${row.model}`"
            :subtitle="`Serie ${row.serialNumber}`"
            :lines="installationLines(row)"
          >
            <template #actions>
              <el-tag v-if="row.takenByAnotherTechnician" type="info" size="small">Tomada por otro técnico</el-tag>
              <el-tooltip v-else-if="!row.canStartNow" content="Fuera de tu horario laboral, festivo o en permiso" placement="left">
                <el-tag type="warning" size="small">Fuera de horario</el-tag>
              </el-tooltip>
              <el-button
                v-else
                type="primary"
                class="tap-btn"
               
                @click="checkInInstallation(row)"
              >
                Check-in
              </el-button>
            </template>
          </WorkCard>
        </div>
        <p v-else class="muted">
          {{ installationFilter.clientId ? 'No hay instalaciones pendientes para ese cliente.' : 'No hay instalaciones pendientes.' }}
        </p>
      </el-card>

      <el-card class="section-card">
        <template #header>
          <div class="section-header">
            <el-icon><Calendar /></el-icon>
            <span>Cronograma en mi zona ({{ coverageSchedules.length }})</span>
          </div>
        </template>
        <div v-if="coverageSchedules.length > 0" class="work-grid">
          <WorkCard
            v-for="row in coverageSchedules"
            :key="row.id"
            kind="schedule"
            :title="`${row.assetBrandName} ${row.assetModel}`"
            :subtitle="`Serie ${row.assetSerialNumber}`"
            :lines="scheduleLines(row)"
          />
        </div>
        <EmptyState v-else compact>No hay cronogramas de activos en tu zona.</EmptyState>
      </el-card>
    </template>

    <CheckInDialog :target="checkInTarget" @close="checkInTarget = null" />

    <MaintenanceScheduleDialog v-model="scheduleVisible" :order="scheduleOrder" @scheduled="loadAll(true)" />
    <MaintenanceOrderThreadDialog
      v-model="threadVisible"
      :order-id="threadOrderId"
      :order-status="threadStatus"
      :read-only="threadStatus === 'EnProceso'"
      title="Conversación con el cliente"
      @sent="loadAll(true)"
    />
  </div>
</template>

<style scoped>
.view-bar {
  display: flex;
  justify-content: flex-end;
  margin-bottom: 0.75rem;
}

.required-list { margin: 0.25rem 0 0; padding-left: 1.2rem; list-style: disc; }
.work-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(340px, 1fr));
  gap: 0.9rem;
}

.visit-machine {
  margin: 12px 0;
}
.my-work-page {
  max-width: 1200px;
}

.my-work-page h1 {
  margin-bottom: 1.25rem;
}

.hint {
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
  margin: 0 0 1rem;
}

.planned-at {
  color: var(--flap-ink);
  font-weight: 600;
}

.thread-badge {
  margin-left: 0.5rem;
}

.muted {
  color: #9ca3af;
  padding: 0.5rem 0.25rem;
}

.section-card {
  margin-bottom: 1.75rem;
}

.section-card :deep(.el-card__header) {
  background-color: var(--el-fill-color-light);
  padding: 1rem 1.5rem;
}

.section-card :deep(.el-card__body) {
  padding: 1.5rem;
}

.section-header {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  font-weight: 600;
  font-size: 1.05rem;
}

.installations-header {
  justify-content: space-between;
}

.section-header-title {
  display: flex;
  align-items: center;
  gap: 0.5rem;
}

.status-card.busy {
  border-color: var(--el-color-warning);
}

.checked-in-since {
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
}

.checkout-form {
  margin-top: 1rem;
  max-width: 640px;
}

.co-alert {
  margin-bottom: 0.9rem;
}

.co-choice {
  display: flex;
}

.co-choice :deep(.el-radio-button) {
  flex: 1;
}

.co-choice :deep(.el-radio-button__inner) {
  width: 100%;
  padding: 0.95rem 0.5rem;
}

.co-note {
  margin: 0.5rem 0 0;
  color: var(--el-text-color-secondary);
  font-size: 0.8rem;
}

.co-signer {
  margin-top: 0.75rem;
}

.co-footer {
  position: sticky;
  bottom: 0;
  z-index: 2;
  padding: 0.75rem 0;
  background: var(--el-bg-color);
}

.co-missing {
  margin: 0 0 0.5rem;
  text-align: center;
  font-size: 0.82rem;
  font-weight: 600;
  color: var(--el-text-color-secondary);
}

.co-missing.is-error {
  color: var(--el-color-danger);
}

.co-submit {
  width: 100%;
}

/* This screen is used almost exclusively on a phone, in the field — every primary
   action needs a real touch target (min 44px), not the compact table-row default. */
.tap-btn {
  min-height: 44px;
  padding: 0 1.1rem;
}
</style>
