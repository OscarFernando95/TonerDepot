<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import { Search } from '@element-plus/icons-vue'
import EmptyState from '../../components/EmptyState.vue'
import ViewToggle from '../../components/ViewToggle.vue'
import WorkCard from '../../components/technicians/WorkCard.vue'
import MovementCard from '../../components/inventory/MovementCard.vue'
import GramsModeSwitch from '../../components/inventory/GramsModeSwitch.vue'
import { useViewMode } from '../../composables/useViewMode'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { formatQuantity } from '../../composables/useGramsDisplay'
import {
  InventoryCategoryLabels,
  listMyZoneLocations,
  listMyZoneMovements,
  listMyZoneStock,
  type InventoryLocationDto,
  type InventoryMovementDto,
  type StockRowDto
} from '../../api/inventory'
import { apiErrorMessage } from '../../utils/apiError'

// Inventario del técnico: lo que hay en las bodegas de sus zonas, lo que ha llegado o salido y en qué se gastó. Solo lectura.
type Tab = 'stock' | 'transfers' | 'consumption'
const PAGE_SIZE = 24

const tab = ref<Tab>('stock')
const viewMode = useViewMode('my-inventory')
const locations = ref<InventoryLocationDto[]>([])
const locationsLoaded = ref(false)
const filter = reactive({ locationId: '', search: '' })

const stock = ref<StockRowDto[]>([])
const stockPage = ref(1)
const stockTotal = ref(0)
const movements = ref<InventoryMovementDto[]>([])
const cursor = ref<string | null>(null)
const loading = ref(false)
let request = 0

const emptyText = computed(() => {
  if (filter.search) return 'Nada coincide con la búsqueda.'
  if (tab.value === 'stock') return 'Todavía no hay existencias en tu zona.'
  return tab.value === 'transfers' ? 'Todavía no han llegado envíos a tu zona.' : 'Todavía no se ha gastado nada en tu zona.'
})

async function load(more = false, silent = false) {
  const current = ++request
  if (!silent) loading.value = true
  const params = { locationId: filter.locationId || undefined, search: filter.search.trim() || undefined }
  try {
    if (tab.value === 'stock') {
      const { data } = await listMyZoneStock({ ...params, page: stockPage.value, pageSize: PAGE_SIZE })
      if (current !== request) return
      stock.value = data.items
      stockTotal.value = data.totalCount ?? data.items.length
    } else {
      const { data } = await listMyZoneMovements({ ...params, consumption: tab.value === 'consumption', cursor: more ? cursor.value ?? undefined : undefined, pageSize: PAGE_SIZE })
      if (current !== request) return
      movements.value = more ? [...movements.value, ...data.items] : data.items
      cursor.value = data.hasMore ? data.nextCursor ?? null : null
    }
  } catch (err: any) {
    console.error('MyInventoryView.load failed', err)
    if (current === request) ElMessage.error(apiErrorMessage(err, 'No se pudo cargar el inventario.'))
  } finally {
    if (current === request) loading.value = false
  }
}

function reload() {
  stockPage.value = 1
  stock.value = []
  movements.value = []
  cursor.value = null
  void load()
}

async function loadLocations() {
  try {
    locations.value = (await listMyZoneLocations()).data
    locationsLoaded.value = true
  } catch (err: any) {
    console.error('MyInventoryView.loadLocations failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar tus zonas.'))
  }
}

let timer: ReturnType<typeof setTimeout> | undefined
watch(() => filter.search, () => {
  clearTimeout(timer)
  timer = setTimeout(reload, 350)
})
watch([tab, () => filter.locationId], reload)
onMounted(() => {
  void loadLocations()
  void load()
})
useRealtimeUpdates(['Inventory', 'Zone'], () => {
  void loadLocations()
  if (tab.value === 'stock') void load(false, true)
  else void load()
})
</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }">
    <div class="page-header">
      <div>
        <h1>Inventario de mi zona</h1>
        <p class="muted">{{ locations.length ? locations.map((l) => l.name).join(' · ') : 'Lo que hay, lo que te enviaron y en qué se gastó.' }}</p>
      </div>
      <div class="view-options">
        <GramsModeSwitch />
        <ViewToggle v-model="viewMode" />
      </div>
    </div>

    <EmptyState v-if="locationsLoaded && !locations.length">No tienes zonas asignadas todavía. Pídele al coordinador que te asigne una.</EmptyState>
    <template v-else>
      <el-tabs v-model="tab">
        <el-tab-pane label="Existencias" name="stock" />
        <el-tab-pane label="Traspasos y ajustes" name="transfers" />
        <el-tab-pane label="Consumos" name="consumption" />
      </el-tabs>

      <div class="toolbar">
        <el-input v-model="filter.search" clearable placeholder="Buscar ítem" :prefix-icon="Search" style="width: 240px" />
        <el-select v-if="locations.length > 1" v-model="filter.locationId" clearable placeholder="Todas mis zonas" style="width: 220px">
          <el-option v-for="l in locations" :key="l.id" :label="l.name" :value="l.id" />
        </el-select>
      </div>

      <div v-loading="loading" class="record-grid">
        <template v-if="tab === 'stock'">
          <WorkCard
            v-for="row in stock"
            :key="`${row.itemId}-${row.locationId}`"
            kind="item"
            :title="row.itemName"
            :subtitle="InventoryCategoryLabels[row.category]"
            :status-label="row.isLow ? 'Stock bajo' : 'En stock'"
            :status-type="row.isLow ? 'danger' : 'success'"
            :accent-color="row.isLow ? 'var(--signal-red)' : undefined"
            :lines="[{ icon: 'place', text: row.locationName }]"
            :metric="{ label: 'Saldo', value: formatQuantity(row.quantity, row.gramsPerBag) }"
          />
          <EmptyState v-if="!loading && !stock.length">{{ emptyText }}</EmptyState>
        </template>
        <template v-else>
          <MovementCard v-for="m in movements" :key="m.id" :movement="m" />
          <EmptyState v-if="!loading && !movements.length">{{ emptyText }}</EmptyState>
        </template>
      </div>

      <el-pagination v-if="tab === 'stock'" v-model:current-page="stockPage" class="pager" layout="prev, pager, next" :page-size="PAGE_SIZE" :total="stockTotal" @current-change="load()" />
      <div v-else-if="cursor" class="more">
        <el-button :loading="loading" @click="load(true)">Cargar más</el-button>
      </div>
    </template>
  </div>
</template>

<style scoped>
.page-header { display: flex; flex-wrap: wrap; align-items: flex-start; justify-content: space-between; gap: 0.75rem; }
.page-header h1 { margin: 0 0 0.25rem; }
.page-header p { margin: 0 0 1rem; }
.view-options { display: flex; flex-wrap: wrap; align-items: center; gap: 0.75rem; }
.toolbar { display: flex; flex-wrap: wrap; gap: 0.75rem; margin-bottom: 1rem; }
.record-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(300px, 100%), 1fr)); gap: 0.9rem; min-height: 3rem; }
.pager { margin-top: 1rem; justify-content: flex-end; }
.more { text-align: center; margin-top: 1rem; }
</style>
