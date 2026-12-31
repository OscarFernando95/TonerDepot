<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import { Search } from '@element-plus/icons-vue'
import EmptyState from '../EmptyState.vue'
import { formatQuantity } from '../../composables/useGramsDisplay'
import { InventoryCategoryLabels, listStock, transfer, type InventoryLocationDto, type StockRowDto } from '../../api/inventory'
import { apiErrorMessage } from '../../utils/apiError'

// Envío de varios ítems a la vez: se elige origen y destino y se anota cuánto va de cada cosa que hay en el origen.
const props = defineProps<{ locations: InventoryLocationDto[]; initialFrom: string }>()
const visible = defineModel<boolean>({ required: true })
const emit = defineEmits<{ sent: [] }>()

const MAX_LINES = 100
const fromId = ref('')
const toId = ref('')
const notes = ref('')
const search = ref('')
const rows = ref<StockRowDto[]>([])
const quantities = ref<Record<string, number | undefined>>({})
const loading = ref(false)
const loadFailed = ref(false)
const saving = ref(false)
let request = 0

const filteredRows = computed(() => {
  const term = search.value.trim().toLowerCase()
  return term ? rows.value.filter((r) => r.itemName.toLowerCase().includes(term)) : rows.value
})
const lines = computed(() =>
  rows.value.flatMap((r) => {
    const quantity = quantities.value[r.itemId]
    return quantity ? [{ itemId: r.itemId, quantity }] : []
  })
)
const summary = computed(() => {
  if (!lines.value.length) return 'Anota la cantidad en lo que quieras enviar.'
  if (lines.value.length > MAX_LINES) return `Máximo ${MAX_LINES} ítems por envío.`
  return `${lines.value.length} ${lines.value.length === 1 ? 'ítem listo' : 'ítems listos'} para enviar.`
})
const valid = computed(() => !!fromId.value && !!toId.value && lines.value.length > 0 && lines.value.length <= MAX_LINES)

async function loadOrigin() {
  const current = ++request
  rows.value = []
  quantities.value = {}
  loadFailed.value = false
  if (!fromId.value) return
  loading.value = true
  try {
    const all: StockRowDto[] = []
    for (let page = 1; ; page++) {
      const { data } = await listStock({ locationId: fromId.value, page, pageSize: 100 })
      if (current !== request) return
      all.push(...data.items)
      if (!data.hasMore) break
    }
    rows.value = all.filter((r) => r.quantity > 0)
  } catch (err: any) {
    console.error('TransferDialog.loadOrigin failed', err)
    if (current === request) loadFailed.value = true
  } finally {
    if (current === request) loading.value = false
  }
}

watch(visible, (open) => {
  if (!open) return
  toId.value = ''
  notes.value = ''
  search.value = ''
  const changed = fromId.value !== props.initialFrom
  fromId.value = props.initialFrom
  // Si el origen es el mismo de la vez pasada el watch no dispara: se recargan los saldos igual.
  if (!changed) void loadOrigin()
})
watch(fromId, () => {
  if (toId.value === fromId.value) toId.value = ''
  void loadOrigin()
})

async function send() {
  if (!valid.value) return
  saving.value = true
  try {
    await transfer({ fromLocationId: fromId.value, toLocationId: toId.value, items: lines.value, notes: notes.value.trim() || null })
    ElMessage.success('Traspaso registrado.')
    visible.value = false
    emit('sent')
  } catch (err: any) {
    console.error('TransferDialog.send failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo registrar el traspaso.'))
  } finally {
    saving.value = false
  }
}
</script>

<template>
  <el-dialog v-model="visible" title="Traspasar entre ubicaciones" width="min(640px, 94vw)">
    <el-form label-position="top">
      <div class="route">
        <el-form-item label="Desde">
          <el-select v-model="fromId" placeholder="Origen" style="width: 100%">
            <el-option v-for="l in locations" :key="l.id" :label="l.name" :value="l.id" />
          </el-select>
        </el-form-item>
        <el-form-item label="Hacia">
          <el-select v-model="toId" placeholder="Destino" style="width: 100%">
            <el-option v-for="l in locations.filter((x) => x.id !== fromId)" :key="l.id" :label="l.name" :value="l.id" />
          </el-select>
        </el-form-item>
      </div>

      <el-input v-model="search" clearable placeholder="Buscar ítem" :prefix-icon="Search" />
      <ul v-loading="loading" class="lines">
        <li v-for="row in filteredRows" :key="row.itemId" :class="{ picked: quantities[row.itemId] }">
          <div class="line-info">
            <strong>{{ row.itemName }}</strong>
            <span>{{ InventoryCategoryLabels[row.category] }} · Hay {{ formatQuantity(row.quantity, row.gramsPerBag) }}</span>
          </div>
          <el-input-number
            v-model="quantities[row.itemId]"
            :min="0"
            :max="row.quantity"
            :precision="0"
            :placeholder="row.gramsPerBag ? 'gramos' : '0'"
            :aria-label="`Cantidad a enviar de ${row.itemName}`"
          />
        </li>
      </ul>
      <EmptyState v-if="loadFailed" compact>
        No se pudo consultar el origen.
        <template #action><el-button @click="loadOrigin">Reintentar</el-button></template>
      </EmptyState>
      <EmptyState v-else-if="!loading && !filteredRows.length" compact>
        {{ !fromId ? 'Elige de dónde sale.' : search ? 'Nada coincide con la búsqueda.' : 'No hay existencias en el origen.' }}
      </EmptyState>

      <el-form-item label="Notas (opcional)">
        <el-input v-model="notes" type="textarea" :rows="2" maxlength="500" />
      </el-form-item>
    </el-form>
    <template #footer>
      <div class="footer">
        <span class="summary">{{ summary }}</span>
        <el-button @click="visible = false">Cancelar</el-button>
        <el-button type="primary" :disabled="!valid" :loading="saving" @click="send">Enviar</el-button>
      </div>
    </template>
  </el-dialog>
</template>

<style scoped>
.route { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 0 1rem; }
.lines { list-style: none; margin: 0.75rem 0 1rem; padding: 0; max-height: 40vh; overflow-y: auto; }
.lines li { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 0.5rem 1rem; padding: 0.55rem 0.6rem; border-bottom: 1px solid var(--board-seam-soft); }
.lines li.picked { background: var(--signal-blue-wash); border-radius: 8px; }
.line-info { flex: 1; min-width: 180px; display: flex; flex-direction: column; overflow-wrap: anywhere; }
.line-info span { font-size: 0.8rem; color: var(--el-text-color-secondary); }
.footer { display: flex; flex-wrap: wrap; align-items: center; justify-content: flex-end; gap: 0.5rem; }
.summary { flex: 1; text-align: left; font-size: 0.85rem; color: var(--el-text-color-secondary); }
.footer .el-button + .el-button { margin-left: 0; }
</style>
