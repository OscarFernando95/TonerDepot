<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import * as inventoryApi from '../../api/inventory'
import type { PartOptionDto, VisitKitDto } from '../../api/inventory'
import { formatGrams, formatQuantity } from '../../composables/useGramsDisplay'
import { partsIncludeToner } from '../../composables/useCheckoutCounter'
import { usePartRequestSender } from '../../composables/usePartRequests'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { canUse, capQuantity, quantityMax, shortageMessage } from '../../composables/useStockLimits'
import GramsModeSwitch from './GramsModeSwitch.vue'
import PartRequestButton from './PartRequestButton.vue'
import { apiErrorMessage } from '../../utils/apiError'

// Piezas cambiadas en una visita. En una orden que incluye cambio de consumibles muestra el kit base del modelo
// (marcado por defecto lo que tiene saldo; desmarcar = no se cambió) y, en cualquier ticket u orden, permite agregar
// repuestos del inventario de la zona. Sin saldo una pieza no se puede elegir; si el saldo cae por debajo de lo ya
// elegido, `shortage` trae el motivo y quien lo usa bloquea el cierre. Sin piezas elegidas no bloquea nada.
// clientLocationId: respaldo cuando assetId es null (ticket de equipo no catalogado) — ver getVisitKit, api/inventory.ts.
// required: piezas que el personal exigió en el ticket; quedan marcadas y bloqueadas (no se pueden quitar ni bajar de cantidad).
const props = defineProps<{
  assetId: string | null
  clientLocationId?: string | null
  includeKit: boolean
  required?: { itemId: string; itemName: string; quantity: number }[]
}>()
const parts = defineModel<{ itemId: string; quantity: number }[]>({ default: () => [] })
// true si entre las piezas marcadas hay un ítem de categoría Toner (el contador pasa a ser obligatorio al resolver).
const hasToner = defineModel<boolean>('hasToner', { default: false })
const shortage = defineModel<string | null>('shortage', { default: null })

interface Row {
  itemId: string
  name: string
  groupName: string
  quantity: number
  stock: number
  // Solo Revelador: la cantidad son gramos fijados por el kit del modelo (el técnico no los ajusta).
  gramsPerBag: number | null
  checked: boolean
  fromKit: boolean
  category: string
  canRequest: boolean
  requested: boolean
  // Cantidad que pide el kit, para avisar cuando el saldo obligó a recortarla.
  kitQuantity?: number
  // Cantidad mínima exigida por el personal en el ticket: la fila queda marcada y bloqueada.
  requiredQty?: number
}

const kit = ref<VisitKitDto | null>(null)
const rows = ref<Row[]>([])
const loading = ref(false)

const options = ref<PartOptionDto[]>([])
const searching = ref(false)
const picked = reactive({ itemId: '', quantity: 1 })
const partRequests = usePartRequestSender()
const requestPart = (itemId: string) => partRequests.send({ itemId, assetId: props.assetId, clientLocationId: props.clientLocationId })

const groups = computed(() => {
  const map = new Map<string, Row[]>()
  for (const r of rows.value.filter((x) => x.fromKit)) {
    if (!map.has(r.groupName)) map.set(r.groupName, [])
    map.get(r.groupName)!.push(r)
  }
  return [...map.entries()]
})
const extras = computed(() => rows.value.filter((r) => !r.fromKit))
const locationName = computed(() => kit.value?.locationName ?? '')
const hasRevealer = computed(() => rows.value.some((r) => r.gramsPerBag))
const shortageText = computed(() => shortageMessage(rows.value.filter((r) => r.checked)))
watch(shortageText, (value) => (shortage.value = value), { immediate: true })

// Cuánto más se puede agregar del ítem elegido en el buscador, descontando lo que ya está marcado.
const pickedRemaining = computed(() => {
  const option = options.value.find((o) => o.itemId === picked.itemId)
  if (!option) return 0
  const used = rows.value.filter((r) => r.checked && r.itemId === option.itemId).reduce((sum, r) => sum + r.quantity, 0)
  return option.stock - used
})

async function load() {
  rows.value = []
  kit.value = null
  partRequests.reset()
  if (!props.includeKit || !props.assetId) {
    sync()
    return
  }
  loading.value = true
  try {
    const { data } = await inventoryApi.getVisitKit(props.assetId, props.clientLocationId)
    kit.value = data
    rows.value = data.items.map((i) => ({
      itemId: i.itemId, name: i.itemName, groupName: i.groupName, quantity: i.gramsPerBag ? i.quantity : capQuantity(i.quantity, i.stock),
      kitQuantity: i.quantity, stock: i.stock, gramsPerBag: i.gramsPerBag, checked: canUse(i), fromKit: true, category: i.category,
      canRequest: i.canRequest, requested: i.requested
    }))
  } catch (err: any) {
    console.error('VisitPartsPicker.load failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cargar el kit de consumibles.'))
  } finally {
    loading.value = false
    await applyRequired()
    sync()
  }
}

// Marca (o agrega) las piezas obligatorias del ticket. Si no alcanza el saldo, `shortage` bloquea el cierre.
async function applyRequired() {
  for (const row of rows.value) row.requiredQty = undefined
  for (const req of props.required ?? []) {
    let row = rows.value.find((x) => x.itemId === req.itemId)
    if (!row) {
      let option: PartOptionDto | undefined
      try {
        const { data } = await inventoryApi.searchParts({
          assetId: props.assetId, clientLocationId: props.clientLocationId, search: req.itemName, pageSize: 200
        })
        option = data.items.find((o) => o.itemId === req.itemId)
      } catch (err) {
        console.error('VisitPartsPicker.applyRequired failed', err)
      }
      row = {
        itemId: req.itemId, name: req.itemName, groupName: '', quantity: req.quantity, stock: option?.stock ?? 0, gramsPerBag: null,
        checked: true, fromKit: false, category: option?.category ?? 'Repuesto', canRequest: option?.canRequest ?? false,
        requested: option?.requested ?? false
      }
      rows.value.push(row)
    }
    row.checked = true
    row.requiredQty = req.quantity
    row.quantity = Math.max(row.quantity, req.quantity)
  }
}

let lastQuery = ''
async function searchParts(query: string) {
  lastQuery = query
  searching.value = true
  try {
    const { data } = await inventoryApi.searchParts({
      assetId: props.assetId,
      clientLocationId: props.clientLocationId,
      search: query || undefined,
      pageSize: 20
    })
    options.value = data.items
  } catch (err) {
    console.error('VisitPartsPicker.searchParts failed', err)
  } finally {
    searching.value = false
  }
}

// El inventario cambió (o el cierre fue rechazado): se actualizan los saldos sin tocar lo que el técnico marcó.
async function refreshStock() {
  try {
    const kitRows = rows.value.filter((r) => r.fromKit)
    const [kitResponse, found] = await Promise.all([
      kitRows.length ? inventoryApi.getVisitKit(props.assetId, props.clientLocationId) : null,
      // No hay consulta por id: cada repuesto agregado se busca por su nombre.
      Promise.all(
        extras.value.map(async (row) => {
          const { data } = await inventoryApi.searchParts({
            assetId: props.assetId, clientLocationId: props.clientLocationId, search: row.name, pageSize: 200
          })
          return { row, option: data.items.find((o) => o.itemId === row.itemId) }
        })
      ),
      searchParts(lastQuery)
    ])
    for (const row of kitRows) {
      const item = kitResponse?.data.items.find((i) => i.itemId === row.itemId && i.groupName === row.groupName)
      if (item) Object.assign(row, { stock: item.stock, canRequest: item.canRequest, requested: item.requested })
    }
    for (const { row, option } of found) {
      // Si ya no aparece (desactivado) el servidor lo rechazaría: cuenta como sin saldo.
      Object.assign(row, { stock: option?.stock ?? 0, canRequest: option?.canRequest ?? false, requested: option?.requested ?? false })
    }
    partRequests.reset()
  } catch (err) {
    console.error('VisitPartsPicker.refreshStock failed', err)
  }
}

function toggle(row: Row) {
  if (row.checked && !row.gramsPerBag) row.quantity = capQuantity(row.quantity, row.stock)
  sync()
}

function addExtra() {
  const option = options.value.find((o) => o.itemId === picked.itemId)
  if (!option || pickedRemaining.value <= 0) return
  const existing = rows.value.find((r) => r.itemId === option.itemId)
  if (existing) {
    existing.checked = true
    existing.stock = option.stock
    existing.quantity = capQuantity(existing.quantity + picked.quantity, option.stock)
  } else {
    rows.value.push({ itemId: option.itemId, name: option.name, groupName: '', quantity: capQuantity(picked.quantity, option.stock), stock: option.stock, gramsPerBag: null, checked: true, fromKit: false, category: option.category, canRequest: option.canRequest, requested: option.requested })
  }
  picked.itemId = ''
  picked.quantity = 1
  sync()
}

function removeExtra(row: Row) {
  if (row.requiredQty) return
  rows.value = rows.value.filter((r) => r !== row)
  sync()
}

function sync() {
  const used = rows.value.filter((r) => r.checked && r.quantity > 0)
  parts.value = used.map((r) => ({ itemId: r.itemId, quantity: r.quantity }))
  hasToner.value = partsIncludeToner(used)
}

watch(() => [props.assetId, props.includeKit], load, { immediate: true })
watch(() => JSON.stringify(props.required ?? []), async () => { await applyRequired(); sync() })
void searchParts('')
useRealtimeUpdates(['Inventory', 'PartRequest'], () => void refreshStock())

defineExpose({ refreshStock })
</script>

<template>
  <div v-loading="loading" class="parts-picker">
    <template v-if="includeKit && assetId">
      <p v-if="kit" class="hint">
        Se descuenta de: <strong>{{ locationName }}</strong>
        <span v-if="kit.usesMainWarehouse"> (el municipio del equipo no tiene zona: bodega principal)</span>
      </p>
      <div v-if="hasRevealer" class="switch-row"><GramsModeSwitch /></div>
      <p v-if="kit && kit.items.length === 0" class="muted">Este modelo no tiene kit base definido (ni la marca).</p>
      <div v-for="[group, items] in groups" :key="group" class="group">
        <div class="group-title">{{ group }}</div>
        <div v-for="row in items" :key="row.itemId" class="row">
          <el-checkbox v-model="row.checked" :disabled="!!row.requiredQty || (!row.checked && !canUse(row))" @change="toggle(row)">{{ row.name }}</el-checkbox>
          <span v-if="row.gramsPerBag" class="fixed-grams" title="Gramos fijados por el kit del modelo">{{ formatGrams(row.quantity, row.gramsPerBag, 'g') }}</span>
          <el-input-number v-else v-model="row.quantity" :min="row.requiredQty ?? 1" :max="quantityMax(row.stock, row.quantity)" size="small" :disabled="!row.checked" @change="sync" />
          <el-tag size="small" :type="row.stock < row.quantity ? 'danger' : 'info'">stock {{ formatQuantity(row.stock, row.gramsPerBag) }}</el-tag>
          <span v-if="!canUse(row)" class="no-stock">{{ row.stock > 0 ? 'Stock insuficiente' : 'Sin stock' }}</span>
          <span v-else-if="!row.gramsPerBag && row.stock < (row.kitQuantity ?? 0)" class="no-stock">El kit pide {{ row.kitQuantity }}</span>
          <PartRequestButton :state="partRequests.stateOf(row)" :loading="partRequests.isSending(row.itemId)" @request="requestPart(row.itemId)" />
        </div>
      </div>
    </template>

    <div v-if="extras.length" class="group">
      <div class="group-title">Repuestos agregados y obligatorios</div>
      <div v-for="row in extras" :key="row.itemId" class="row">
        <span class="name">{{ row.name }}</span>
        <el-tag v-if="row.requiredQty" size="small" type="warning">Obligatoria</el-tag>
        <el-input-number v-model="row.quantity" :min="row.requiredQty ?? 1" :max="quantityMax(row.stock, row.quantity)" size="small" @change="sync" />
        <el-tag size="small" :type="row.stock < row.quantity ? 'danger' : 'info'">stock {{ row.stock }}</el-tag>
        <span v-if="row.stock <= 0" class="no-stock">Sin stock</span>
        <PartRequestButton :state="partRequests.stateOf(row)" :loading="partRequests.isSending(row.itemId)" @request="requestPart(row.itemId)" />
        <el-button v-if="!row.requiredQty" link type="danger" size="small" @click="removeExtra(row)">Quitar</el-button>
      </div>
    </div>

    <div class="add-row">
      <el-select v-model="picked.itemId" filterable remote :remote-method="searchParts" :loading="searching" placeholder="Agregar repuesto (busca en el inventario)" style="flex: 1">
        <el-option v-for="o in options" :key="o.itemId" :label="o.name" :value="o.itemId" :disabled="o.stock <= 0">
          <div class="option-line">
            <span class="option-name">{{ o.name }}</span>
            <PartRequestButton :state="partRequests.stateOf(o)" :loading="partRequests.isSending(o.itemId)" @request="requestPart(o.itemId)" />
            <span class="option-stock" :class="{ low: o.stock <= 0 }">{{ o.stock > 0 ? `stock ${o.stock}` : 'Sin stock' }}</span>
          </div>
        </el-option>
      </el-select>
      <el-input-number v-model="picked.quantity" :min="1" :max="quantityMax(pickedRemaining, 0)" />
      <el-button :disabled="!picked.itemId || pickedRemaining <= 0" @click="addExtra">Agregar</el-button>
    </div>
    <p v-if="picked.itemId && pickedRemaining <= 0" class="no-stock">No queda más stock de esta pieza.</p>
    <el-alert v-if="shortageText" type="error" :closable="false" :title="shortageText" />
    <p class="hint">Solo se pueden registrar piezas con stock en la zona.</p>
  </div>
</template>

<style scoped>
.parts-picker { width: 100%; }
.hint { margin: 0.25rem 0 0.5rem; font-size: 0.8rem; color: var(--el-text-color-secondary); }
.muted { color: var(--el-text-color-secondary); }
.group { margin-bottom: 0.75rem; }
.group-title { font-weight: 600; margin-bottom: 0.25rem; }
.row { display: flex; flex-wrap: wrap; align-items: center; gap: 0.75rem; padding: 0.15rem 0; }
.row .name { flex: 1; }
.row :deep(.el-checkbox) { flex: 1; }
.no-stock { font-size: 0.75rem; color: var(--el-color-danger); }
.switch-row { margin: 0.25rem 0 0.5rem; }
.fixed-grams { min-width: 90px; text-align: center; font-weight: 600; font-variant-numeric: tabular-nums; }
.add-row { display: flex; gap: 0.5rem; align-items: center; margin-top: 0.5rem; }
.option-line { display: flex; align-items: center; gap: 0.5rem; }
.option-name { flex: 1; overflow: hidden; text-overflow: ellipsis; }
.option-stock { font-size: 0.75rem; color: var(--el-text-color-secondary); }
.option-stock.low { color: var(--el-color-danger); }
</style>
