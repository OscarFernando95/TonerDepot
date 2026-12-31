<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import { ArrowLeft, Box } from '@element-plus/icons-vue'
import * as ticketsApi from '../../api/tickets'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import EvidenceGallery from '../../components/EvidenceGallery.vue'
import MachineInfoPanel from '../../components/MachineInfoPanel.vue'
import RequiredPartsEditor from '../../components/inventory/RequiredPartsEditor.vue'
import * as techniciansApi from '../../api/technicians'
import { useAuthStore } from '../../stores/auth'
import {
  RoleNames,
  ServiceTicketAllowedTransitions,
  ServiceTicketStatusLabels,
  type AssignmentHistoryDto,
  type ServiceTicketDto
} from '../../api/types'
import { apiErrorMessage } from '../../utils/apiError'

const route = useRoute()
const router = useRouter()
const auth = useAuthStore()
const isStaff = auth.hasRole(RoleNames.Administrador, RoleNames.Coordinador)
const ticketId = route.params.id as string

const ticket = ref<ServiceTicketDto | null>(null)
const history = ref<AssignmentHistoryDto[]>([])
const technicians = ref<techniciansApi.TechnicianDto[]>([])
const loading = ref(false)

const assignDialogVisible = ref(false)
const savingAssign = ref(false)
const assignForm = reactive({ technicianId: '', reason: '' })

const changingStatus = ref(false)

const requiredParts = ref<{ itemId: string; itemName: string; quantity: number }[]>([])
const savingRequired = ref(false)
const ticketIsOpen = computed(() => !!ticket.value && !['Resuelto', 'Cerrado', 'Cancelado'].includes(ticket.value.status))

// Cada cambio (agregar, quitar, cantidad) se guarda solo; la cantidad espera un instante para no guardar en cada clic.
let saveTimer: ReturnType<typeof setTimeout> | undefined
function onRequiredChange(value: { itemId: string; itemName: string; quantity: number }[]) {
  requiredParts.value = value
  clearTimeout(saveTimer)
  saveTimer = setTimeout(() => void saveRequiredParts(), 500)
}

async function saveRequiredParts() {
  savingRequired.value = true
  try {
    const { data } = await ticketsApi.setTicketRequiredParts(
      ticketId,
      requiredParts.value.map((p) => ({ itemId: p.itemId, quantity: p.quantity }))
    )
    ticket.value = data
    ElMessage({ type: 'success', message: 'Piezas obligatorias guardadas.', duration: 1200 })
  } catch (err: any) {
    console.error('saveRequiredParts failed', err)
    const detail = Object.values(err.response?.data?.errors ?? {}).flat().join(' ')
    ElMessage.error(detail || err.response?.data?.title || 'No se pudieron guardar las piezas obligatorias.')
    // La lista vuelve a lo que sí quedó guardado en el servidor.
    requiredParts.value = (ticket.value?.requiredParts ?? []).map((p) => ({ ...p }))
  } finally {
    savingRequired.value = false
  }
}

const availableTransitions = computed(() => (ticket.value ? ServiceTicketAllowedTransitions[ticket.value.status] : []))
const canAssign = computed(
  () => ticket.value && ['Abierto', 'SinAsignar', 'Asignado'].includes(ticket.value.status)
)

async function loadAll() {
  loading.value = true
  try {
    const promises: Promise<any>[] = [ticketsApi.getTicket(ticketId)]
    if (isStaff) {
      promises.push(ticketsApi.getTicketAssignmentHistory(ticketId), techniciansApi.listTechnicians())
    }
    const results = await Promise.all(promises)
    ticket.value = results[0].data
    requiredParts.value = (ticket.value?.requiredParts ?? []).map((p) => ({ ...p }))
    if (isStaff) {
      history.value = results[1].data
      technicians.value = results[2].data
    }
  } catch (err: any) {
    console.error('TicketDetailView: no se pudo cargar el ticket', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cargar el ticket.'))
  } finally {
    loading.value = false
  }
}

function openAssignDialog() {
  assignForm.technicianId = ticket.value?.technicianId ?? ''
  assignForm.reason = ''
  assignDialogVisible.value = true
}

async function saveAssign() {
  savingAssign.value = true
  try {
    const { data } = await ticketsApi.assignTicket(ticketId, {
      technicianId: assignForm.technicianId,
      reason: assignForm.reason || null
    })
    ticket.value = data
    ElMessage.success('Ticket asignado.')
    assignDialogVisible.value = false
    const { data: historyData } = await ticketsApi.getTicketAssignmentHistory(ticketId)
    history.value = historyData
  } catch (err: any) {
    console.error('TicketDetailView: no se pudo asignar el ticket', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo asignar el ticket.'))
  } finally {
    savingAssign.value = false
  }
}

// Devolver un ticket resuelto a "En proceso" es reabrirlo: el técnico necesita saber qué faltó.
async function askReopenReason(): Promise<string | null> {
  try {
    const { value } = await ElMessageBox.prompt('El técnico verá este mensaje en el ticket.', 'Reabrir ticket', {
      inputType: 'textarea',
      inputPlaceholder: '¿Qué faltó?',
      inputValidator: (v: string) => (!!v?.trim() && v.trim().length <= 500) || 'Escribe el motivo (máximo 500 caracteres).',
      confirmButtonText: 'Reabrir',
      cancelButtonText: 'Cancelar'
    })
    return value.trim()
  } catch (action) {
    if (action !== 'cancel' && action !== 'close') console.error('TicketDetailView: no se pudo pedir el motivo', action)
    return null
  }
}

async function changeStatus(status: string) {
  let reason: string | undefined
  if (ticket.value?.status === 'Resuelto' && status === 'EnProceso') {
    const answer = await askReopenReason()
    if (answer === null) return
    reason = answer
  }
  changingStatus.value = true
  try {
    const { data } = await ticketsApi.setTicketStatus(ticketId, status, reason)
    ticket.value = data
    ElMessage.success('Estado actualizado.')
  } catch (err: any) {
    console.error('TicketDetailView: no se pudo cambiar el estado', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cambiar el estado.'))
  } finally {
    changingStatus.value = false
  }
}

// Minutos → "2 h 15 min" / "45 min" / "Menos de 1 min".
function formatDuration(totalMinutes: number) {
  if (totalMinutes < 1) return 'Menos de 1 min'
  const hours = Math.floor(totalMinutes / 60)
  const minutes = totalMinutes % 60
  if (hours === 0) return `${minutes} min`
  return minutes === 0 ? `${hours} h` : `${hours} h ${minutes} min`
}

function statusLabel(status: string) {
  return ServiceTicketStatusLabels[status] ?? status
}

onMounted(loadAll)

// Reasignación, check-in/out o cierre desde otra pantalla actualizan este detalle solos.
useRealtimeUpdates(['Ticket', 'MeterReading'], (event) => {
  if (event.action === 'resync' || event.id === ticketId) loadAll()
})
</script>

<template>
  <div v-loading="loading">
    <template v-if="ticket">
      <div class="page-header">
        <el-button :icon="ArrowLeft" circle title="Volver a Tickets" @click="router.push({ name: 'tickets' })" />
        <h1>{{ ticket.clientName }} — {{ ticket.clientLocationName }}</h1>
        <el-tag size="large">{{ statusLabel(ticket.status) }}</el-tag>
      </div>

      <el-card class="section-card">
        <template #header>Detalle del ticket</template>
        <MachineInfoPanel
          class="machine-panel"
          :client-name="ticket.clientName"
          :location-name="ticket.clientLocationName"
          :city-name="ticket.cityName"
          :area="ticket.assetArea"
          :last-meter-reading="ticket.lastMeterReading"
          :show-counter="!!ticket.assetId"
        />
        <el-alert
          v-if="ticket.reopenReason"
          type="warning"
          :closable="false"
          show-icon
          title="Motivo de reapertura"
          :description="ticket.reopenReason"
        />
        <dl class="detail-grid">
          <dt>Descripción</dt>
          <dd>{{ ticket.description }}</dd>
          <dt>Prioridad</dt>
          <dd>{{ ticket.priority }}</dd>
          <dt>Activo reportado</dt>
          <dd>
            <span v-if="ticket.assetSerialNumber">
              {{ ticket.assetBrandName }} {{ ticket.assetModel }} — {{ ticket.assetSerialNumber }}
            </span>
            <span v-else-if="ticket.externalAssetBrand || ticket.externalAssetModel || ticket.externalAssetCounter != null">
              {{ ticket.externalAssetBrand ?? '—' }} {{ ticket.externalAssetModel ?? '' }}
              <span v-if="ticket.externalAssetCounter != null"> — Contador: {{ ticket.externalAssetCounter }}</span>
              <span class="muted"> (equipo del cliente, sin catalogar)</span>
            </span>
            <span v-else>—</span>
          </dd>
          <dt>Reportado por</dt>
          <dd>{{ ticket.reportedByUserName }}</dd>
          <dt>Técnico asignado</dt>
          <dd>{{ ticket.technicianName ?? '—' }}</dd>
          <dt>Creado</dt>
          <dd>{{ new Date(ticket.createdAt).toLocaleString() }}</dd>
          <template v-if="ticket.resolvedAt">
            <dt>Resuelto</dt>
            <dd>{{ new Date(ticket.resolvedAt).toLocaleString() }}</dd>
            <template v-if="ticket.resolutionDurationMinutes != null">
              <dt>Tiempo de resolución</dt>
              <dd>{{ formatDuration(ticket.resolutionDurationMinutes) }}</dd>
            </template>
          </template>
          <template v-if="ticket.closedAt">
            <dt>Cerrado</dt>
            <dd>{{ new Date(ticket.closedAt).toLocaleString() }}</dd>
          </template>
        </dl>

        <div v-if="isStaff" class="section-actions">
          <el-button v-if="canAssign" @click="openAssignDialog">
            {{ ticket.technicianId ? 'Reasignar técnico' : 'Asignar técnico' }}
          </el-button>
          <el-select
            v-if="availableTransitions.length > 0"
            placeholder="Cambiar estado a..."
            style="width: 220px"
            :disabled="changingStatus"
            @change="changeStatus"
          >
            <el-option v-for="s in availableTransitions" :key="s" :label="statusLabel(s)" :value="s" />
          </el-select>
        </div>
      </el-card>

      <el-card v-if="isStaff" class="section-card">
        <template #header>Piezas obligatorias</template>
        <p v-if="!ticket.requiredParts?.length" class="hint">Este ticket no tiene piezas obligatorias.</p>
        <div v-else class="hint"><strong>Marcadas como obligatorias:</strong>
          <ul style="margin: 0.25rem 0 0; padding-left: 1.2rem; list-style: disc">
            <li v-for="p in ticket.requiredParts" :key="p.itemId">{{ p.quantity > 1 ? `${p.itemName} (x${p.quantity})` : p.itemName }}</li>
          </ul>
        </div>
        <p class="hint">El técnico no podrá resolver el ticket sin registrar estas piezas. Solo el personal puede quitarlas.</p>
        <RequiredPartsEditor :model-value="requiredParts" @update:model-value="onRequiredChange" :asset-id="ticket.assetId" :client-location-id="ticket.clientLocationId" :disabled="!ticketIsOpen" />
      </el-card>

      <el-card v-if="isStaff" class="section-card">
        <template #header>Evidencia y resolución</template>
        <div class="evidence-resolution">
          <section>
            <h3 class="column-title">Evidencia fotográfica</h3>
            <EvidenceGallery :ticket-id="ticketId" />
          </section>
          <section>
            <h3 class="column-title">Descripción de la resolución</h3>
            <p v-if="ticket.resolutionNotes" class="resolution-notes">{{ ticket.resolutionNotes }}</p>
            <p v-else class="muted">
              {{ ticket.resolvedAt ? 'El técnico no dejó descripción.' : 'Aún no se ha resuelto el ticket.' }}
            </p>
          </section>
        </div>

        <section class="consumed">
          <h3 class="column-title">Piezas descargadas del inventario</h3>
          <p v-if="!ticket.consumedParts?.length" class="muted">No se ha descargado ninguna pieza en este ticket.</p>
          <ul v-else class="consumed-list">
            <li v-for="(part, index) in ticket.consumedParts" :key="index">
              <el-icon class="consumed-icon"><Box /></el-icon>
              <div class="consumed-info">
                <strong>{{ part.itemName }}</strong>
                <span class="muted">
                  De {{ part.sourceName }}<template v-if="part.registeredByName"> · {{ part.registeredByName }}</template>
                  · {{ new Date(part.occurredAt).toLocaleString() }}<template v-if="part.deliveredToUser"> · Dejado al usuario</template>
                </span>
              </div>
              <strong class="consumed-qty">{{ part.unit ? `${part.quantity} ${part.unit}` : `x${part.quantity}` }}</strong>
            </li>
          </ul>
        </section>
      </el-card>

      <el-card v-if="isStaff" class="section-card">
        <template #header>Historial de asignación</template>
        <el-table :data="history" stripe>
          <el-table-column prop="technicianName" label="Técnico" />
          <el-table-column label="Tipo" width="120">
            <template #default="{ row }">
              <el-tag size="small" :type="row.assignmentType === 'Manual' ? 'info' : 'primary'">
                {{ row.assignmentType }}
              </el-tag>
            </template>
          </el-table-column>
          <el-table-column prop="assignedByUserName" label="Asignado por" width="180">
            <template #default="{ row }">{{ row.assignedByUserName ?? 'Sistema (automático)' }}</template>
          </el-table-column>
          <el-table-column label="Fecha" width="180">
            <template #default="{ row }">{{ new Date(row.assignedAt).toLocaleString() }}</template>
          </el-table-column>
          <el-table-column prop="reason" label="Motivo" />
        </el-table>
      </el-card>
    </template>

    <el-dialog v-model="assignDialogVisible" title="Asignar técnico" width="420px">
      <el-form :model="assignForm" label-position="top">
        <el-form-item label="Técnico">
          <el-select v-model="assignForm.technicianId" style="width: 100%" filterable placeholder="Selecciona un técnico">
            <el-option v-for="t in technicians" :key="t.id" :label="t.fullName" :value="t.id" />
          </el-select>
        </el-form-item>
        <el-form-item label="Motivo (opcional)">
          <el-input v-model="assignForm.reason" type="textarea" :rows="2" />
        </el-form-item>
      </el-form>
      <template #footer>
        <el-button @click="assignDialogVisible = false">Cancelar</el-button>
        <el-button type="primary" :loading="savingAssign" @click="saveAssign">Confirmar</el-button>
      </template>
    </el-dialog>
  </div>
</template>

<style scoped>
.hint { margin: 0 0 0.5rem; font-size: 0.8rem; color: var(--el-text-color-secondary); }
.machine-panel {
  margin-bottom: 16px;
}
.page-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  margin-bottom: 1rem;
}

.section-card {
  margin-bottom: 1.5rem;
}

.detail-grid {
  display: grid;
  grid-template-columns: 160px 1fr;
  row-gap: 0.5rem;
  margin: 0;
}

.detail-grid dt {
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
}

.detail-grid dd {
  margin: 0;
}

.muted {
  color: #9ca3af;
  font-size: 0.85rem;
}

/* Evidencia a la izquierda, descripción de la resolución a la derecha; en pantallas angostas se apilan. */
.evidence-resolution {
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 1.5rem;
}

@media (max-width: 900px) {
  .evidence-resolution {
    grid-template-columns: 1fr;
  }
}

.consumed {
  margin-top: 1.5rem;
  border-top: 1px solid var(--el-border-color-light);
  padding-top: 1rem;
}

.consumed-list {
  list-style: none;
  margin: 0;
  padding: 0;
}

.consumed-list li {
  display: flex;
  align-items: center;
  gap: 0.75rem;
  padding: 0.5rem 0;
}

.consumed-icon {
  color: var(--el-color-primary);
  font-size: 1.3rem;
}

.consumed-info {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
}

.consumed-info .muted {
  font-size: 0.8rem;
}

.column-title {
  margin: 0 0 0.75rem;
  font-size: 0.95rem;
  color: var(--el-text-color-secondary);
}

.resolution-notes {
  margin: 0;
  white-space: pre-wrap;
}

.section-actions {
  display: flex;
  gap: 0.75rem;
  margin-top: 1.25rem;
}
</style>
