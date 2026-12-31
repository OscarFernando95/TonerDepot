<script setup lang="ts">
import { formatOrderDescription } from '../../composables/useOrderDescription'
import ViewToggle from '../../components/ViewToggle.vue'
import { useViewMode } from '../../composables/useViewMode'
import WorkCard, { type WorkLine } from '../../components/technicians/WorkCard.vue'
import EmptyState from '../../components/EmptyState.vue'
import { dateInputToIso } from '../../utils/dates'
import { counterError, isCounterBelowLast, lastCounterText } from '../../composables/useCounterLimit'
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import * as ordersApi from '../../api/maintenanceOrders'
import { formatPlannedAt } from '../../composables/useMaintenanceSchedule'
import { MaintenanceOrderStatusLabels, type MaintenanceOrderDto } from '../../api/types'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { usePagedList } from '../../composables/usePagedList'
import * as clientsApi from '../../api/clients'
import type { ClientDto } from '../../api/types'
import { useStatusTag } from '../../composables/useStatusTag'
import { apiErrorMessage } from '../../utils/apiError'

const router = useRouter()


const completeDialogVisible = ref(false)
const completing = ref(false)
const completingOrder = ref<MaintenanceOrderDto | null>(null)
const completeForm = reactive({ counterValue: undefined as number | undefined, readingDate: '' })

function orderComboLabel(order: MaintenanceOrderDto) {
  const parts: string[] = []
  if (order.includesGeneral) parts.push('General')
  if (order.includesUnits) parts.push('Unidades')
  if (order.includesConsumables) parts.push('Insumos')
  return parts.join(' + ')
}

// Listado paginado y filtrado EN EL SERVIDOR (AUDIT.md H-11): antes se traían hasta 200 órdenes de golpe.
const PAGE_SIZE = 25
const filters = reactive({ status: '', clientId: '', search: '' })
const {
  items: orders,
  total,
  page,
  loading,
  reload: loadOrders
} = usePagedList<MaintenanceOrderDto, typeof filters>((params) => ordersApi.listMaintenanceOrdersPaged(params).then((r) => r.data), {
  filters,
  pageSize: PAGE_SIZE,
  label: 'MaintenanceOrdersView',
  onError: (err: any) => ElMessage.error(err.response?.data?.title ?? 'No se pudieron cargar las órdenes.')
})

// La búsqueda por texto espera a que se deje de escribir: sin esto cada tecla sería una petición.
const searchText = ref('')
let searchTimer: ReturnType<typeof setTimeout> | undefined
watch(searchText, (value) => {
  clearTimeout(searchTimer)
  searchTimer = setTimeout(() => (filters.search = value.trim()), 350)
})
onBeforeUnmount(() => clearTimeout(searchTimer))

const statusOptions = Object.entries(MaintenanceOrderStatusLabels).map(([value, label]) => ({ value, label }))
const hasFilters = computed(() => !!(filters.status || filters.clientId || filters.search))
const clientFilterOptions = ref<ClientDto[]>([])
clientsApi
  .listClients()
  .then(({ data }) => (clientFilterOptions.value = data))
  .catch((err) => console.error('MaintenanceOrdersView: no se pudieron cargar los clientes del filtro', err))

function clearFilters() {
  searchText.value = ''
  Object.assign(filters, { status: '', clientId: '', search: '' })
}

function openCompleteDialog(order: MaintenanceOrderDto) {
  completingOrder.value = order
  completeForm.counterValue = order.lastMeterReading ?? undefined
  completeForm.readingDate = ''
  completeDialogVisible.value = true
}

async function confirmComplete() {
  if (!completingOrder.value || completeForm.counterValue === undefined) return
  completing.value = true
  try {
    await ordersApi.completeMaintenanceOrder(completingOrder.value.id, {
      counterValue: completeForm.counterValue,
      readingDate: completeForm.readingDate ? dateInputToIso(completeForm.readingDate) : null
    })
    ElMessage.success('Orden completada. El cronograma recalculó su próximo vencimiento.')
    completeDialogVisible.value = false
    await loadOrders()
  } catch (err: any) {
    console.error('MaintenanceOrdersView: no se pudo completar la orden', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo completar la orden.'))
  } finally {
    completing.value = false
  }
}

async function cancel(order: MaintenanceOrderDto) {
  await ElMessageBox.confirm(
    `¿Cancelar la orden de ${order.assetBrandName} ${order.assetModel} (${order.assetSerialNumber})?`,
    'Confirmar',
    { type: 'warning' }
  )
  await ordersApi.cancelMaintenanceOrder(order.id)
  ElMessage.success('Orden cancelada.')
  await loadOrders()
}

const { tagType: statusTagType } = useStatusTag('maintenanceOrder')

function goToDetail(order: MaintenanceOrderDto) {
  router.push({ name: 'maintenance-order-detail', params: { id: order.id } })
}

useRealtimeUpdates(['MaintenanceOrder', 'Visit', 'MeterReading'], () => loadOrders())

const viewMode = useViewMode('maintenance-orders')


const orderStatus = (o: MaintenanceOrderDto) =>
  o.attendingTechnicianName
    ? { label: 'En curso', type: 'warning' as const }
    : { label: MaintenanceOrderStatusLabels[o.status] ?? o.status, type: statusTagType(o.status) }

function orderLines(o: MaintenanceOrderDto): WorkLine[] {
  const person = o.attendingTechnicianName ?? o.technicianName
  const lines: WorkLine[] = [
    { icon: 'person', text: person ? `Técnico: ${person}` : 'Sin técnico asignado' },
    { icon: 'calendar', text: `Programada ${new Date(o.scheduledDate).toLocaleDateString()}` }
  ]
  if (o.plannedAt) lines.push({ icon: 'clock', text: `Visita ${formatPlannedAt(o.plannedAt)}` })
  if (o.commentCount > 0) lines.push({ icon: 'person', text: `${o.commentCount} ${o.commentCount === 1 ? 'mensaje' : 'mensajes'}` })
  return lines
}
</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }">
    <h1>Órdenes de mantenimiento</h1>
    <p class="hint">Generadas automáticamente por el cronograma, con anticipación, a medida que se registran contadores.</p>

    <div class="filters-bar">
      <el-input v-model="searchText" clearable placeholder="Buscar por serie, modelo o marca" style="width: 300px" />
      <el-select v-model="filters.status" clearable placeholder="Estado" style="width: 170px">
        <el-option v-for="o in statusOptions" :key="o.value" :label="o.label" :value="o.value" />
      </el-select>
      <el-select v-model="filters.clientId" clearable filterable placeholder="Cliente" style="width: 220px">
        <el-option v-for="c in clientFilterOptions" :key="c.id" :label="c.name" :value="c.id" />
      </el-select>
      <el-button v-if="hasFilters" link @click="clearFilters">Limpiar filtros</el-button>
      <span class="results-count">{{ total }} {{ total === 1 ? 'resultado' : 'resultados' }}</span>
      <ViewToggle v-model="viewMode" />
    </div>

    <!-- Sin columnas ordenables: con paginación del servidor solo reordenarían la página visible. -->
    <div v-loading="loading" class="record-grid">
      <WorkCard
        v-for="row in orders"
        :key="row.id"
        class="record-card"
        kind="order"
        :title="`${row.assetBrandName} ${row.assetModel}`"
        :subtitle="`Serie ${row.assetSerialNumber} · ${orderComboLabel(row)}${row.isManual ? ' · Manual' : ''}`"
        :status-label="orderStatus(row).label"
        :status-type="orderStatus(row).type"
        :lines="orderLines(row)"
        :description="row.description ? formatOrderDescription(row.description) : undefined"
        :metric="{ label: 'Último contador', value: row.lastMeterReading?.toLocaleString('es-CO') ?? 'Sin lecturas' }"
        @click="goToDetail(row)"
      >
        <template #actions>
          <template v-if="row.status === 'Pendiente' || row.status === 'Asignada'">
            <el-button class="tap-btn" @click.stop="openCompleteDialog(row)">Completar</el-button>
            <el-button class="tap-btn" @click.stop="cancel(row)">Cancelar</el-button>
          </template>
          <el-button class="tap-btn" @click.stop="goToDetail(row)">Ver detalle</el-button>
        </template>
      </WorkCard>
      <EmptyState v-if="!loading && orders.length === 0">{{ hasFilters ? 'Ninguna orden coincide con los filtros.' : 'No hay órdenes de mantenimiento registradas.' }}</EmptyState>
    </div>

    <el-pagination
      v-if="total > PAGE_SIZE"
      v-model:current-page="page"
      class="pager"
      layout="prev, pager, next"
      :page-size="PAGE_SIZE"
      :total="total"
      background
    />

    <el-dialog v-model="completeDialogVisible" title="Completar orden" width="420px">
      <el-form label-position="top">
        <el-form-item label="Contador" :error="counterError(completeForm.counterValue, completingOrder?.lastMeterReading)">
          <el-input-number v-model="completeForm.counterValue" :min="0" :placeholder="lastCounterText(completingOrder?.lastMeterReading)" style="width: 100%" />
        </el-form-item>
        <el-form-item label="Fecha de la lectura (opcional, hoy por defecto)">
          <el-date-picker v-model="completeForm.readingDate" type="date" style="width: 100%" value-format="YYYY-MM-DD" />
        </el-form-item>
      </el-form>
      <template #footer>
        <el-button @click="completeDialogVisible = false">Cancelar</el-button>
        <el-button
          type="primary"
          :loading="completing"
          :disabled="completeForm.counterValue === undefined || isCounterBelowLast(completeForm.counterValue, completingOrder?.lastMeterReading)"
          @click="confirmComplete"
        >
          Completar
        </el-button>
      </template>
    </el-dialog>
  </div>
</template>

<style scoped>
.record-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(min(320px, 100%), 1fr));
  gap: 0.9rem;
  min-height: 3rem;
}

.record-card {
  cursor: pointer;
}

.attending-tag {
  height: auto;
  white-space: normal;
  line-height: 1.4;
  padding-block: 0.15rem;
}

.filters-bar {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 0.75rem;
  margin-bottom: 1rem;
}

.results-count {
  margin-left: auto;
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
}

.pager {
  margin-top: 1rem;
  justify-content: flex-end;
}

.hint {
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
  margin: 0 0 1rem;
}

.clickable-rows :deep(tbody tr) {
  cursor: pointer;
}
</style>
