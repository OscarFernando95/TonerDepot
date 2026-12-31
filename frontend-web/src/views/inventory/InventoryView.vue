<script setup lang="ts">
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import { Search } from '@element-plus/icons-vue'
import * as inventoryApi from '../../api/inventory'
import * as citiesApi from '../../api/cities'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import ViewToggle from '../../components/ViewToggle.vue'
import EmptyState from '../../components/EmptyState.vue'
import WorkCard, { type WorkLine } from '../../components/technicians/WorkCard.vue'
import MovementCard from '../../components/inventory/MovementCard.vue'
import TransferDialog from '../../components/inventory/TransferDialog.vue'
import ItemDrawer, { type InventoryPiece } from '../../components/inventory/ItemDrawer.vue'
import { useViewMode } from '../../composables/useViewMode'
import { formatGrams, formatQuantity } from '../../composables/useGramsDisplay'
import GramsModeSwitch from '../../components/inventory/GramsModeSwitch.vue'
import ModelFilter from '../../components/inventory/ModelFilter.vue'
import { useAuthStore } from '../../stores/auth'
import {
  InventoryCategories,
  InventoryCategoryLabels,
  type InventoryItemDto,
  type InventoryLocationDto,
  type InventoryMovementDto,
  type StockRowDto
} from '../../api/inventory'
import { RoleNames, type CityDto } from '../../api/types'
import { apiErrorMessage } from '../../utils/apiError'

const auth = useAuthStore()
const isAdmin = computed(() => auth.hasRole(RoleNames.Administrador))

const tab = ref('stock')
const viewMode = useViewMode('inventory')
const piece = ref<InventoryPiece | null>(null)
const locations = ref<InventoryLocationDto[]>([])
const cities = ref<CityDto[]>([])

// ── Existencias ────────────────────────────────────────────────────────────────────────────────
const stock = ref<StockRowDto[]>([])
const stockTotal = ref(0)
const stockPage = ref(1)
const stockPageSize = 20
const stockLoading = ref(false)
const stockFilter = reactive({ locationId: '', category: '', onlyLow: false, modelId: '', search: '' })

let stockRequest = 0
async function loadStock(silent = false) {
  const current = ++stockRequest
  if (!silent) stockLoading.value = true
  try {
    const { data } = await inventoryApi.listStock({
      locationId: stockFilter.locationId || undefined,
      category: stockFilter.category || undefined,
      onlyLow: stockFilter.onlyLow || undefined,
      modelId: stockFilter.modelId || undefined,
      search: stockFilter.search || undefined,
      page: stockPage.value,
      pageSize: stockPageSize
    })
    if (current !== stockRequest) return
    stock.value = data.items
    stockTotal.value = data.totalCount ?? data.items.length
  } catch (err: any) {
    console.error('InventoryView.loadStock failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar las existencias.'))
  } finally {
    if (current === stockRequest) stockLoading.value = false
  }
}

// ── Movimientos ────────────────────────────────────────────────────────────────────────────────
const movements = ref<InventoryMovementDto[]>([])
const movementsCursor = ref<string | null>(null)
const movementsLoading = ref(false)
const movementFilter = reactive({ locationId: '', search: '' })

let movementsRequest = 0
async function loadMovements(more = false) {
  const current = ++movementsRequest
  movementsLoading.value = true
  try {
    const { data } = await inventoryApi.listMovements({
      locationId: movementFilter.locationId || undefined,
      search: movementFilter.search || undefined,
      cursor: more ? movementsCursor.value ?? undefined : undefined,
      pageSize: 24
    })
    if (current !== movementsRequest) return
    movements.value = more ? [...movements.value, ...data.items] : data.items
    movementsCursor.value = data.hasMore ? data.nextCursor ?? null : null
  } catch (err: any) {
    console.error('InventoryView.loadMovements failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar los movimientos.'))
  } finally {
    if (current === movementsRequest) movementsLoading.value = false
  }
}

// ── Catálogo ───────────────────────────────────────────────────────────────────────────────────
const items = ref<InventoryItemDto[]>([])
const itemsTotal = ref(0)
const itemsPage = ref(1)
const itemsLoading = ref(false)
const itemFilter = reactive({ search: '', category: '', modelId: '' })

let itemsRequest = 0
async function loadItems() {
  const current = ++itemsRequest
  itemsLoading.value = true
  try {
    const { data } = await inventoryApi.listItems({
      search: itemFilter.search || undefined,
      category: itemFilter.category || undefined,
      modelId: itemFilter.modelId || undefined,
      page: itemsPage.value,
      pageSize: 20
    })
    if (current !== itemsRequest) return
    items.value = data.items
    itemsTotal.value = data.totalCount ?? data.items.length
  } catch (err: any) {
    console.error('InventoryView.loadItems failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cargar el catálogo.'))
  } finally {
    if (current === itemsRequest) itemsLoading.value = false
  }
}

const itemDialogVisible = ref(false)
const editingItemId = ref<string | null>(null)
const savingItem = ref(false)
// Sin precio unitario por ahora (decisión de negocio): el campo existe en la base pero no se captura ni se muestra.
const itemForm = reactive({ name: '', category: 'ConsumibleBase' as inventoryApi.InventoryCategory, unit: '', gramsPerBag: undefined as number | undefined, minimumStock: 0, isActive: true, isUniversal: false, compatibleModelIds: [] as string[] })

const compatibilityModels = ref<inventoryApi.CompatibilityModelDto[]>([])
const modelsByBrand = computed(() => {
  const groups = new Map<string, { brandId: string; brandName: string; models: inventoryApi.CompatibilityModelDto[] }>()
  for (const m of compatibilityModels.value) {
    const group = groups.get(m.brandId) ?? { brandId: m.brandId, brandName: m.brandName, models: [] }
    group.models.push(m)
    groups.set(m.brandId, group)
  }
  return [...groups.values()]
})

async function loadCompatibilityModels() {
  try {
    compatibilityModels.value = (await inventoryApi.listCompatibilityModels()).data
  } catch (err) {
    console.error('InventoryView.loadCompatibilityModels failed', err)
    ElMessage.error('No se pudieron cargar los modelos.')
  }
}

function selectBrand(models: inventoryApi.CompatibilityModelDto[]) {
  itemForm.compatibleModelIds = [...new Set([...itemForm.compatibleModelIds, ...models.map((m) => m.id)])]
}

const isRevealerForm = computed(() => itemForm.category === 'Revelador')

// Al elegir Revelador la unidad queda fija en gramos y aparece el tamaño de bolsa; al salir de ahí se limpia.
watch(() => itemForm.category, (category, previous) => {
  if (category === 'Revelador') itemForm.unit = 'g'
  else if (previous === 'Revelador') {
    itemForm.unit = ''
    itemForm.gramsPerBag = undefined
  }
})

function openItemDialog(item: InventoryItemDto | null) {
  editingItemId.value = item?.id ?? null
  itemForm.name = item?.name ?? ''
  itemForm.category = item?.category ?? 'ConsumibleBase'
  itemForm.unit = item ? item.unit ?? '' : 'und'
  itemForm.gramsPerBag = item?.gramsPerBag ?? undefined
  itemForm.minimumStock = item?.minimumStock ?? 0
  itemForm.isActive = item?.isActive ?? true
  itemForm.isUniversal = item?.isUniversal ?? false
  itemForm.compatibleModelIds = [...(item?.compatibleModelIds ?? [])]
  itemDialogVisible.value = true
  void loadCompatibilityModels()
}

const itemFormValid = computed(() => !isRevealerForm.value || (!!itemForm.gramsPerBag && itemForm.gramsPerBag >= 1))

async function saveItem() {
  if (!itemForm.name.trim() || !itemFormValid.value) return
  savingItem.value = true
  const request = {
    name: itemForm.name.trim(),
    category: itemForm.category,
    unit: isRevealerForm.value ? 'g' : itemForm.unit.trim() || null,
    gramsPerBag: isRevealerForm.value ? itemForm.gramsPerBag ?? null : null,
    minimumStock: itemForm.minimumStock,
    isActive: itemForm.isActive,
    isUniversal: itemForm.isUniversal,
    compatibleModelIds: itemForm.isUniversal ? [] : itemForm.compatibleModelIds
  }
  try {
    if (editingItemId.value) await inventoryApi.updateItem(editingItemId.value, request)
    else await inventoryApi.createItem(request)
    ElMessage.success('Ítem guardado.')
    itemDialogVisible.value = false
    await loadItems()
  } catch (err: any) {
    console.error('InventoryView.saveItem failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo guardar el ítem.'))
  } finally {
    savingItem.value = false
  }
}

// ── Traspaso (varios ítems) ────────────────────────────────────────────────────────────────────
const transferVisible = ref(false)
const transferFrom = ref('')

function openTransfer() {
  transferFrom.value = stockFilter.locationId || mainLocation.value?.id || ''
  transferVisible.value = true
}

function onTransferred() {
  void loadStock(true)
  void loadMovements()
}

// ── Operaciones de stock (entrada / ajuste) ─────────────────────────────────────────
type Operation = 'entry' | 'adjust'
const opDialogVisible = ref(false)
const opKind = ref<Operation>('entry')
const savingOp = ref(false)
const opForm = reactive({ itemId: '', locationId: '', quantity: 1, delta: 1, notes: '' })
const itemOptions = ref<InventoryItemDto[]>([])
const searchingItems = ref(false)

const opItem = computed(() => itemOptions.value.find((i) => i.id === opForm.itemId) ?? null)
const opGramsPerBag = computed(() => opItem.value?.gramsPerBag ?? null)
const opQuantityLabel = computed(() => {
  if (!opGramsPerBag.value) return 'Cantidad'
  return opKind.value === 'entry' ? 'Bolsas compradas' : 'Cantidad (gramos)'
})
const opEntryGramsHint = computed(() =>
  opKind.value === 'entry' && opGramsPerBag.value ? `${opForm.quantity} bolsa(s) × ${opGramsPerBag.value} g = ${formatGrams(opForm.quantity * opGramsPerBag.value, opGramsPerBag.value, 'g')}` : ''
)

const opTitle = computed(() => ({ entry: 'Registrar entrada', adjust: 'Ajustar saldo' })[opKind.value])
const opValid = computed(() => {
  if (!opForm.itemId || !opForm.locationId) return false
  if (opKind.value === 'adjust') return opForm.delta !== 0 && !!opForm.notes.trim()
  return opForm.quantity >= 1
})

async function searchItems(query: string) {
  searchingItems.value = true
  try {
    const { data } = await inventoryApi.listItems({ search: query || undefined, activeOnly: true, pageSize: 20 })
    itemOptions.value = data.items
  } catch (err) {
    console.error('InventoryView.searchItems failed', err)
  } finally {
    searchingItems.value = false
  }
}

function openOperation(kind: Operation) {
  opKind.value = kind
  opForm.itemId = ''
  opForm.locationId = kind === 'entry' ? locations.value.find((l) => l.kind === 'Principal')?.id ?? '' : stockFilter.locationId
  opForm.quantity = 1
  opForm.delta = 1
  opForm.notes = ''
  void searchItems('')
  opDialogVisible.value = true
}

async function saveOperation() {
  if (!opValid.value) return
  savingOp.value = true
  try {
    if (opKind.value === 'entry') {
      await inventoryApi.registerEntry({ locationId: opForm.locationId, itemId: opForm.itemId, quantity: opForm.quantity, notes: opForm.notes || null })
    } else {
      await inventoryApi.adjust({ locationId: opForm.locationId, itemId: opForm.itemId, delta: opForm.delta, notes: opForm.notes.trim() })
    }
    ElMessage.success('Movimiento registrado.')
    opDialogVisible.value = false
    await Promise.all([loadStock(true), loadMovements()])
  } catch (err: any) {
    console.error('InventoryView.saveOperation failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo registrar el movimiento.'))
  } finally {
    savingOp.value = false
  }
}

// ── Ubicaciones ────────────────────────────────────────────────────────────────────────────────
const mainLocation = computed(() => locations.value.find((l) => l.kind === 'Principal') ?? null)
const zoneLocations = computed(() => locations.value.filter((l) => l.kind === 'Zona'))
const mainForm = reactive({ name: '', address: '', cityId: '' })
const savingMain = ref(false)

function syncMainForm() {
  mainForm.name = mainLocation.value?.name ?? ''
  mainForm.address = mainLocation.value?.address ?? ''
  mainForm.cityId = mainLocation.value?.cityId ?? ''
}

async function saveMain() {
  if (!mainForm.name.trim()) return
  savingMain.value = true
  try {
    await inventoryApi.updateMainLocation({ name: mainForm.name.trim(), address: mainForm.address.trim() || null, cityId: mainForm.cityId || null })
    ElMessage.success('Sede principal actualizada.')
    await loadLocations()
  } catch (err: any) {
    console.error('InventoryView.saveMain failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo actualizar la sede principal.'))
  } finally {
    savingMain.value = false
  }
}

async function loadLocations() {
  try {
    const [locRes, cityRes] = await Promise.all([inventoryApi.listLocations(), cities.value.length ? Promise.resolve(null) : citiesApi.listCities()])
    locations.value = locRes.data
    if (cityRes) cities.value = cityRes.data
    syncMainForm()
  } catch (err: any) {
    console.error('InventoryView.loadLocations failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar las ubicaciones.'))
  }
}

// ── Tarjetas ───────────────────────────────────────────────────────────────────────────────────
function openStockPiece(row: StockRowDto) {
  piece.value = { id: row.itemId, name: row.itemName, category: row.category, gramsPerBag: row.gramsPerBag, minimumStock: row.minimumStock }
}

function openPiece(item: InventoryItemDto) {
  piece.value = { id: item.id, name: item.name, category: item.category, gramsPerBag: item.gramsPerBag, minimumStock: item.minimumStock }
}

function stockLines(row: StockRowDto): WorkLine[] {
  return [
    { icon: 'place', text: row.locationName },
    { icon: 'counter', text: `Mínimo: ${formatQuantity(row.minimumStock, row.gramsPerBag)}` }
  ]
}

function itemLines(item: InventoryItemDto): WorkLine[] {
  const compatibility = item.needsCompatibility
    ? 'Compatibilidad sin configurar'
    : item.isUniversal
      ? 'Sirve para cualquier equipo'
      : item.compatibleModelIds.length
        ? `Compatible con ${item.compatibleModelIds.length} modelo(s)`
        : 'Compatible según el kit base'
  const lines: WorkLine[] = [
    { icon: 'machine', text: compatibility },
    { icon: 'counter', text: `Mínimo: ${formatQuantity(item.minimumStock, item.gramsPerBag)}` }
  ]
  if (item.gramsPerBag) lines.push({ icon: 'calendar', text: `Bolsa de ${item.gramsPerBag} g` })
  return lines
}

const stockEmptyText = computed(() => {
  if (stockFilter.modelId) return 'No hay existencias compatibles con ese modelo.'
  return stockFilter.search || stockFilter.locationId || stockFilter.category || stockFilter.onlyLow
    ? 'Nada coincide con los filtros.'
    : 'Sin existencias registradas todavía. Registra una entrada para empezar.'
})
const itemsEmptyText = computed(() => {
  if (itemFilter.modelId) return 'No hay ítems compatibles con ese modelo.'
  return itemFilter.search || itemFilter.category ? 'Nada coincide con los filtros.' : 'El catálogo está vacío.'
})

function showZoneStock(locationId: string) {
  stockFilter.locationId = locationId
  tab.value = 'stock'
}

// El texto se escribe de a poco: se espera una pausa antes de consultar.
function debounced(run: () => void) {
  let timer: ReturnType<typeof setTimeout> | undefined
  return () => {
    clearTimeout(timer)
    timer = setTimeout(run, 350)
  }
}

watch(() => stockFilter.search, debounced(() => {
  stockPage.value = 1
  void loadStock()
}))
watch(() => movementFilter.search, debounced(() => void loadMovements()))
watch(() => itemFilter.search, debounced(() => {
  itemsPage.value = 1
  void loadItems()
}))

watch(() => [stockFilter.locationId, stockFilter.category, stockFilter.onlyLow, stockFilter.modelId], () => {
  stockPage.value = 1
  void loadStock()
})
watch(() => movementFilter.locationId, () => void loadMovements())
watch(() => [itemFilter.category, itemFilter.modelId], () => {
  itemsPage.value = 1
  void loadItems()
})

onMounted(async () => {
  void loadCompatibilityModels()
  await loadLocations()
  await Promise.all([loadStock(), loadMovements(), loadItems()])
})

useRealtimeUpdates(['Inventory', 'Zone'], () => {
  void loadLocations()
  void loadStock(true)
  void loadMovements()
  void loadItems()
})
</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }">
    <div class="page-header">
      <div>
        <h1>Inventario</h1>
        <p class="muted">Bodega principal e inventario por zona. Las compras entran a la principal y se traspasan a las zonas; lo que se consuma en un municipio descuenta de su zona.</p>
      </div>
      <div class="view-options">
        <GramsModeSwitch />
        <ViewToggle v-model="viewMode" />
      </div>
    </div>

    <el-tabs v-model="tab">
      <el-tab-pane label="Existencias" name="stock">
        <div class="toolbar actions">
          <el-button type="primary" @click="openOperation('entry')">Registrar entrada</el-button>
          <el-button @click="openTransfer">Traspasar</el-button>
          <el-button @click="openOperation('adjust')">Ajustar</el-button>
          <el-switch v-model="stockFilter.onlyLow" active-text="Solo stock bajo" />
        </div>
        <div class="toolbar">
          <el-input v-model="stockFilter.search" clearable placeholder="Buscar ítem" :prefix-icon="Search" style="width: 240px" />
          <el-select v-model="stockFilter.locationId" clearable placeholder="Todas las ubicaciones" style="width: 220px">
            <el-option v-for="l in locations" :key="l.id" :label="l.name" :value="l.id" />
          </el-select>
          <el-select v-model="stockFilter.category" clearable placeholder="Toda categoría" style="width: 180px">
            <el-option v-for="c in InventoryCategories" :key="c" :label="InventoryCategoryLabels[c]" :value="c" />
          </el-select>
          <ModelFilter v-model="stockFilter.modelId" :models="compatibilityModels" />
        </div>
        <div v-loading="stockLoading" class="record-grid">
          <WorkCard
            v-for="row in stock"
            :key="`${row.itemId}-${row.locationId}`"
            class="record-card"
            kind="item"
            :title="row.itemName"
            :subtitle="InventoryCategoryLabels[row.category]"
            :status-label="row.quantity < 0 ? 'Negativo' : row.isLow ? 'Stock bajo' : 'En stock'"
            :status-type="row.isLow ? 'danger' : 'success'"
            :accent-color="row.isLow ? 'var(--signal-red)' : undefined"
            :lines="stockLines(row)"
            :metric="{ label: 'Saldo', value: formatQuantity(row.quantity, row.gramsPerBag) }"
            @click="openStockPiece(row)"
          >
            <template #actions>
              <el-button class="tap-btn" @click.stop="openStockPiece(row)">Ver historial</el-button>
            </template>
          </WorkCard>
          <EmptyState v-if="!stockLoading && stock.length === 0">{{ stockEmptyText }}</EmptyState>
        </div>
        <el-pagination v-model:current-page="stockPage" class="pager" layout="prev, pager, next" :page-size="stockPageSize" :total="stockTotal" @current-change="loadStock()" />
      </el-tab-pane>

      <el-tab-pane label="Movimientos" name="movements">
        <div class="toolbar">
          <el-input v-model="movementFilter.search" clearable placeholder="Buscar ítem" :prefix-icon="Search" style="width: 240px" />
          <el-select v-model="movementFilter.locationId" clearable placeholder="Todas las ubicaciones" style="width: 220px">
            <el-option v-for="l in locations" :key="l.id" :label="l.name" :value="l.id" />
          </el-select>
        </div>
        <div v-loading="movementsLoading && movements.length === 0" class="record-grid">
          <MovementCard v-for="m in movements" :key="m.id" :movement="m" />
          <EmptyState v-if="!movementsLoading && movements.length === 0">{{ movementFilter.search || movementFilter.locationId ? 'Ningún movimiento coincide con los filtros.' : 'Sin movimientos.' }}</EmptyState>
        </div>
        <div v-if="movementsCursor" class="more">
          <el-button :loading="movementsLoading" @click="loadMovements(true)">Cargar más</el-button>
        </div>
      </el-tab-pane>

      <el-tab-pane label="Catálogo" name="items">
        <div class="toolbar actions">
          <el-button type="primary" @click="openItemDialog(null)">Nuevo ítem</el-button>
        </div>
        <div class="toolbar">
          <el-input v-model="itemFilter.search" clearable placeholder="Buscar ítem" :prefix-icon="Search" style="width: 240px" />
          <el-select v-model="itemFilter.category" clearable placeholder="Toda categoría" style="width: 180px">
            <el-option v-for="c in InventoryCategories" :key="c" :label="InventoryCategoryLabels[c]" :value="c" />
          </el-select>
          <ModelFilter v-model="itemFilter.modelId" :models="compatibilityModels" />
        </div>
        <div v-loading="itemsLoading" class="record-grid">
          <WorkCard
            v-for="item in items"
            :key="item.id"
            class="record-card"
            kind="item"
            :title="item.name"
            :subtitle="[InventoryCategoryLabels[item.category], item.unit].filter(Boolean).join(' · ')"
            :status-label="item.isActive ? 'Activo' : 'Inactivo'"
            :status-type="item.isActive ? 'success' : 'info'"
            :accent-color="item.needsCompatibility ? 'var(--signal-amber)' : undefined"
            :lines="itemLines(item)"
            @click="openPiece(item)"
          >
            <template #actions>
              <el-button class="tap-btn" @click.stop="openPiece(item)">Ver historial</el-button>
              <el-button class="tap-btn" @click.stop="openItemDialog(item)">Editar</el-button>
            </template>
          </WorkCard>
          <EmptyState v-if="!itemsLoading && items.length === 0">{{ itemsEmptyText }}</EmptyState>
        </div>
        <el-pagination v-model:current-page="itemsPage" class="pager" layout="prev, pager, next" :page-size="20" :total="itemsTotal" @current-change="loadItems" />
      </el-tab-pane>

      <el-tab-pane label="Ubicaciones" name="locations">
        <el-card class="main-card">
          <template #header>Sede principal y bodega principal</template>
          <el-form label-position="top" :disabled="!isAdmin">
            <el-form-item label="Nombre"><el-input v-model="mainForm.name" maxlength="150" /></el-form-item>
            <el-form-item label="Dirección"><el-input v-model="mainForm.address" maxlength="300" /></el-form-item>
            <el-form-item label="Municipio">
              <el-select v-model="mainForm.cityId" filterable clearable placeholder="Selecciona" style="width: 100%">
                <el-option v-for="c in cities" :key="c.id" :label="`${c.name} (${c.stateOrProvince})`" :value="c.id" />
              </el-select>
            </el-form-item>
          </el-form>
          <el-button v-if="isAdmin" type="primary" :loading="savingMain" :disabled="!mainForm.name.trim()" @click="saveMain">Guardar</el-button>
          <p v-else class="muted">Solo el Administrador puede cambiar la sede principal.</p>
        </el-card>
        <h3>Inventario por zona</h3>
        <p class="muted">Cada zona tiene su inventario, creado con la zona. Se gestiona desde la sección Zonas.</p>
        <div class="record-grid">
          <WorkCard v-for="zone in zoneLocations" :key="zone.id" class="record-card" kind="location" :title="zone.name" subtitle="Inventario de zona" @click="showZoneStock(zone.id)">
            <template #actions>
              <el-button class="tap-btn" @click.stop="showZoneStock(zone.id)">Ver existencias</el-button>
            </template>
          </WorkCard>
          <EmptyState v-if="zoneLocations.length === 0">Todavía no hay zonas.</EmptyState>
        </div>
      </el-tab-pane>
    </el-tabs>

    <TransferDialog v-model="transferVisible" :locations="locations" :initial-from="transferFrom" @sent="onTransferred" />

    <ItemDrawer :piece="piece" @close="piece = null" />

    <el-dialog v-model="opDialogVisible" :title="opTitle" width="480px">
      <el-form label-position="top">
        <el-form-item label="Ítem">
          <el-select v-model="opForm.itemId" filterable remote :remote-method="searchItems" :loading="searchingItems" placeholder="Busca un ítem" style="width: 100%">
            <el-option v-for="i in itemOptions" :key="i.id" :label="i.name" :value="i.id" />
          </el-select>
        </el-form-item>
        <el-form-item label="Ubicación">
          <el-select v-model="opForm.locationId" style="width: 100%">
            <el-option v-for="l in locations" :key="l.id" :label="l.name" :value="l.id" />
          </el-select>
        </el-form-item>
        <el-form-item v-if="opKind !== 'adjust'" :label="opQuantityLabel">
          <el-input-number v-model="opForm.quantity" :min="1" :max="opKind === 'entry' && opGramsPerBag ? 1000 : 100000" style="width: 100%" />
          <div v-if="opEntryGramsHint" class="op-hint">{{ opEntryGramsHint }}</div>
        </el-form-item>
        <el-form-item v-else :label="opGramsPerBag ? 'Ajuste en gramos (+ suma, − resta)' : 'Ajuste (+ suma, − resta)'">
          <el-input-number v-model="opForm.delta" :min="-100000" :max="100000" style="width: 100%" />
        </el-form-item>
        <el-form-item :label="opKind === 'adjust' ? 'Motivo (obligatorio)' : 'Notas (opcional)'">
          <el-input v-model="opForm.notes" type="textarea" :rows="2" maxlength="500" />
        </el-form-item>
      </el-form>
      <template #footer>
        <el-button @click="opDialogVisible = false">Cancelar</el-button>
        <el-button type="primary" :disabled="!opValid" :loading="savingOp" @click="saveOperation">Registrar</el-button>
      </template>
    </el-dialog>

    <el-dialog v-model="itemDialogVisible" :title="editingItemId ? 'Editar ítem' : 'Nuevo ítem'" width="480px">
      <el-form label-position="top">
        <el-form-item label="Nombre"><el-input v-model="itemForm.name" maxlength="150" placeholder="Ej: Fusor" /></el-form-item>
        <el-form-item label="Categoría">
          <el-select v-model="itemForm.category" style="width: 100%">
            <el-option v-for="c in InventoryCategories" :key="c" :label="InventoryCategoryLabels[c]" :value="c" />
          </el-select>
        </el-form-item>
        <div class="form-grid">
          <el-form-item label="Unidad de medida"><el-input v-model="itemForm.unit" maxlength="30" placeholder="und" :disabled="isRevealerForm" /></el-form-item>
          <el-form-item v-if="isRevealerForm" label="Gramos por bolsa"><el-input-number v-model="itemForm.gramsPerBag" :min="1" :max="100000" :step="100" placeholder="500" style="width: 100%" /></el-form-item>
          <el-form-item :label="isRevealerForm ? 'Stock mínimo en gramos (0 = sin alerta)' : 'Stock mínimo (0 = sin alerta)'"><el-input-number v-model="itemForm.minimumStock" :min="0" style="width: 100%" /></el-form-item>
          <el-form-item v-if="editingItemId" label="Activo"><el-switch v-model="itemForm.isActive" /></el-form-item>
        </div>
        <el-form-item label="Sirve para cualquier equipo"><el-switch v-model="itemForm.isUniversal" /></el-form-item>
        <el-form-item v-if="!itemForm.isUniversal" label="Modelos compatibles">
          <el-select v-model="itemForm.compatibleModelIds" multiple filterable placeholder="Elige uno o varios modelos" style="width: 100%">
            <el-option-group v-for="g in modelsByBrand" :key="g.brandId" :label="g.brandName">
              <el-option v-for="m in g.models" :key="m.id" :label="`${g.brandName} ${m.name}`" :value="m.id" />
            </el-option-group>
          </el-select>
          <div class="brand-shortcuts">
            <el-button v-for="g in modelsByBrand" :key="g.brandId" size="small" @click="selectBrand(g.models)">Todos {{ g.brandName }}</el-button>
          </div>
          <p class="op-hint">Los equipos cuyo kit base incluye el ítem ya cuentan como compatibles. Sin modelos ni kit, no aparece en ningún equipo catalogado.</p>
        </el-form-item>
        <p v-if="isRevealerForm" class="op-hint">El revelador se maneja en gramos: las compras entran en bolsas y se convierten con este tamaño; el kit de cada modelo define los gramos por cambio.</p>
      </el-form>
      <template #footer>
        <el-button @click="itemDialogVisible = false">Cancelar</el-button>
        <el-button type="primary" :disabled="!itemForm.name.trim() || !itemFormValid" :loading="savingItem" @click="saveItem">Guardar</el-button>
      </template>
    </el-dialog>
  </div>
</template>

<style scoped>
.page-header { display: flex; flex-wrap: wrap; align-items: flex-start; justify-content: space-between; gap: 0.75rem; }
.view-options { display: flex; flex-wrap: wrap; align-items: center; gap: 0.75rem; }
.record-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(300px, 100%), 1fr)); gap: 0.9rem; min-height: 3rem; }
.record-card { cursor: pointer; }
.page-header h1 { margin: 0 0 0.25rem; }
.page-header p { margin: 0 0 1rem; }
.toolbar { display: flex; flex-wrap: wrap; gap: 0.75rem; align-items: center; margin-bottom: 1rem; }
.actions .el-button + .el-button { margin-left: 0; }
.pager { margin-top: 1rem; justify-content: flex-end; }
.more { text-align: center; margin-top: 1rem; }
.main-card { max-width: 560px; margin-bottom: 1.5rem; }
.op-hint { margin-top: 0.25rem; font-size: 0.8rem; color: var(--el-text-color-secondary); }
.brand-shortcuts { display: flex; flex-wrap: wrap; gap: 0.5rem; margin-top: 0.5rem; }
.brand-shortcuts .el-button + .el-button { margin-left: 0; }
.form-grid { display: grid; grid-template-columns: 1fr 1fr; gap: 0 1rem; }
</style>
