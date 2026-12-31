<script setup lang="ts">
import ViewToggle from '../../components/ViewToggle.vue'
import { useViewMode } from '../../composables/useViewMode'
import EmptyState from '../../components/EmptyState.vue'
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import * as ordersApi from '../../api/maintenanceOrders'
import { MaintenanceOrderStatusLabels, type MaintenanceOrderDto } from '../../api/types'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { usePagedList } from '../../composables/usePagedList'
import { useStatusTag } from '../../composables/useStatusTag'
import { plannedAtLabel } from '../../composables/useMaintenanceSchedule'
import WorkCard, { type WorkLine } from '../../components/technicians/WorkCard.vue'
import MaintenanceOrderThreadDialog from '../../components/maintenance/MaintenanceOrderThreadDialog.vue'
import {
  formatPlace,
  formatScheduledDate,
  maintenanceIncludesLabels,
  maintenanceStatusLabel
} from '../../composables/useMaintenanceOrderInfo'
import { apiErrorMessage } from '../../utils/apiError'

// Vista de solo lectura: el Cliente ve los mantenimientos de SU empresa (el backend lo acota), sin acciones.
const PAGE_SIZE = 25
const filters = reactive({ status: '', search: '' })
const {
  items: orders,
  total,
  page,
  loading,
  reload: loadOrders
} = usePagedList<MaintenanceOrderDto, typeof filters>((params) => ordersApi.listMaintenanceOrdersPaged(params).then((r) => r.data), {
  filters,
  pageSize: PAGE_SIZE,
  label: 'MyMaintenanceView',
  onError: (err: any) => ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar los mantenimientos.'))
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
const hasFilters = computed(() => !!(filters.status || filters.search))

function clearFilters() {
  searchText.value = ''
  Object.assign(filters, { status: '', search: '' })
}

const { tagType: statusTagType } = useStatusTag('maintenanceOrder')

function cardStatusType(status: string): 'primary' | 'success' | 'warning' | 'info' | 'danger' {
  const t = statusTagType(status) as string
  return (['success', 'warning', 'info', 'danger'].includes(t) ? t : 'primary') as 'primary' | 'success' | 'warning' | 'info' | 'danger'
}

// Qué ve el cliente de cada mantenimiento: dónde es, cuándo se hace la visita, quién va y qué se hizo.
function orderLines(o: MaintenanceOrderDto): WorkLine[] {
  const lines: WorkLine[] = []
  const place = formatPlace(o.clientLocationName, o.cityName)
  if (place) lines.push({ icon: 'client', text: place })
  lines.push({ icon: 'calendar', text: `Visita: ${plannedAtLabel(o.plannedAt, o.status)}` })
  lines.push({ icon: 'clock', text: `Fecha objetivo: ${formatScheduledDate(o.scheduledDate)}` })
  if (o.status === 'Completada' && o.completedAt) lines.push({ icon: 'clock', text: `Realizada: ${formatScheduledDate(o.completedAt)}` })
  lines.push({ icon: 'person', text: o.technicianName ? `Técnico: ${o.technicianName}` : 'Técnico por asignar' })
  return lines
}

// Hilo con el técnico y el equipo: el cliente ve la fecha que programó el técnico y puede pedir que la cambien.
const threadOrder = ref<MaintenanceOrderDto | null>(null)
const threadVisible = ref(false)
function openThread(order: MaintenanceOrderDto) {
  threadOrder.value = order
  threadVisible.value = true
}
// Estado de la orden abierta en el diálogo: se toma de la lista recargada, no de la copia con la que se abrió.
const threadStatus = computed(() => orders.value.find((o) => o.id === threadOrder.value?.id)?.status ?? threadOrder.value?.status ?? '')

// Se actualiza sola cuando el equipo técnico programa, asigna o completa un mantenimiento (o tras un corte de red).
useRealtimeUpdates(['MaintenanceOrder'], () => loadOrders())

const viewMode = useViewMode('my-maintenance')

</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }">
    <h1>Mantenimientos</h1>
    <div class="view-bar"><ViewToggle v-model="viewMode" /></div>
    <p class="hint">Mantenimientos programados de tus equipos y su avance.</p>

    <div class="filters-bar">
      <el-input v-model="searchText" clearable placeholder="Buscar por serie, modelo o marca" style="width: 300px" />
      <el-select v-model="filters.status" clearable placeholder="Estado" style="width: 170px">
        <el-option v-for="o in statusOptions" :key="o.value" :label="o.label" :value="o.value" />
      </el-select>
      <el-button v-if="hasFilters" link @click="clearFilters">Limpiar filtros</el-button>
      <span class="results-count">{{ total }} {{ total === 1 ? 'resultado' : 'resultados' }}</span>
    </div>

    <div v-loading="loading" class="work-grid">
      <WorkCard
        v-for="row in orders"
        :key="row.id"
        kind="order"
        :title="`${row.assetBrandName} ${row.assetModel}`"
        :subtitle="`Serie ${row.assetSerialNumber}`"
        :status-label="maintenanceStatusLabel(row.status)"
        :status-type="cardStatusType(row.status)"
        :lines="orderLines(row)"
      >
        <div v-if="maintenanceIncludesLabels(row).length" class="includes">
          <el-tag v-for="label in maintenanceIncludesLabels(row)" :key="label" size="small" type="info">{{ label }}</el-tag>
        </div>
        <template #actions>
          <el-button class="tap-btn" @click="openThread(row)">
            Comentarios<template v-if="row.commentCount > 0"> ({{ row.commentCount }})</template>
          </el-button>
        </template>
      </WorkCard>
      <EmptyState v-if="!loading && orders.length === 0">
        <template v-if="hasFilters">Ningún mantenimiento coincide con los filtros.</template>
        <template v-else>
          Todavía no hay mantenimientos programados. Cuando el equipo técnico agende una visita a uno de tus equipos,
          la verás aquí.
        </template>
      </EmptyState>
    </div>

    <MaintenanceOrderThreadDialog
      v-model="threadVisible"
      :order-id="threadOrder?.id ?? null"
      :order-status="threadStatus"
      title="Comentarios del mantenimiento"
      help-text="Si la fecha no te sirve, cuéntanos y reprogramamos."
      @sent="loadOrders"
    />

    <el-pagination
      v-if="total > PAGE_SIZE"
      v-model:current-page="page"
      class="pager"
      layout="prev, pager, next"
      :page-size="PAGE_SIZE"
      :total="total"
      background
    />
  </div>
</template>

<style scoped>
.view-bar {
  display: flex;
  justify-content: flex-end;
  margin-bottom: 0.75rem;
}

.work-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(340px, 1fr));
  gap: 0.9rem;
  min-height: 3rem;
}

.includes {
  display: flex;
  flex-wrap: wrap;
  gap: 0.35rem;
}

.empty {
  grid-column: 1 / -1;
  text-align: center;
  padding: 2rem 0;
  color: var(--el-text-color-secondary);
}

.done-at {
  font-size: 0.8rem;
  color: var(--el-text-color-secondary);
}
.hint {
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
  margin: 0 0 1rem;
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

.cell-stack {
  display: flex;
  flex-direction: column;
  gap: 0.1rem;
}

.cell-main {
  color: var(--flap-ink);
  font-weight: 600;
}

.cell-sub {
  color: var(--el-text-color-secondary);
  font-size: var(--text-sm);
}

.planned {
  color: var(--flap-ink);
  font-weight: 600;
}

.planned-none {
  color: var(--el-text-color-secondary);
}

.tap-btn {
  min-height: 40px;
}

.includes {
  display: inline-flex;
  flex-wrap: wrap;
  gap: 0.3rem;
}

.empty {
  margin: 0;
  padding: 1rem 0;
  color: var(--el-text-color-secondary);
}

.pager {
  margin-top: 1rem;
  justify-content: flex-end;
}
</style>
