<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import MovementCard from './MovementCard.vue'
import EmptyState from '../EmptyState.vue'
import { formatQuantity } from '../../composables/useGramsDisplay'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { InventoryCategoryLabels, listMovements, listStock, type InventoryCategory, type InventoryMovementDto, type StockRowDto } from '../../api/inventory'
import { apiErrorMessage } from '../../utils/apiError'

// Ficha de una pieza: cuánto hay en cada ubicación y su historial de cargues y descargues.
export type InventoryPiece = {
  id: string
  name: string
  category: InventoryCategory
  gramsPerBag: number | null
  minimumStock: number
}

const props = defineProps<{ piece: InventoryPiece | null }>()
const emit = defineEmits<{ close: [] }>()

const stock = ref<StockRowDto[]>([])
const movements = ref<InventoryMovementDto[]>([])
const cursor = ref<string | null>(null)
const loading = ref(false)
const loadingMore = ref(false)
let request = 0

const total = computed(() => stock.value.reduce((sum, row) => sum + row.quantity, 0))

async function load() {
  const piece = props.piece
  if (!piece) return
  const current = ++request
  loading.value = true
  try {
    const [stockRes, movementRes] = await Promise.all([listStock({ itemId: piece.id, pageSize: 100 }), listMovements({ itemId: piece.id, pageSize: 20 })])
    if (current !== request) return
    stock.value = stockRes.data.items
    movements.value = movementRes.data.items
    cursor.value = movementRes.data.hasMore ? movementRes.data.nextCursor ?? null : null
  } catch (err: any) {
    console.error('ItemDrawer.load failed', err)
    if (current === request) ElMessage.error(apiErrorMessage(err, 'No se pudo cargar la pieza.'))
  } finally {
    if (current === request) loading.value = false
  }
}

async function loadMore() {
  if (!props.piece || !cursor.value) return
  const current = request
  loadingMore.value = true
  try {
    const { data } = await listMovements({ itemId: props.piece.id, cursor: cursor.value, pageSize: 20 })
    if (current !== request) return
    movements.value = [...movements.value, ...data.items]
    cursor.value = data.hasMore ? data.nextCursor ?? null : null
  } catch (err: any) {
    console.error('ItemDrawer.loadMore failed', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cargar el historial.'))
  } finally {
    loadingMore.value = false
  }
}

watch(
  () => props.piece?.id,
  () => {
    stock.value = []
    movements.value = []
    cursor.value = null
    void load()
  }
)
useRealtimeUpdates(['Inventory'], () => void load())
</script>

<template>
  <el-drawer :model-value="!!piece" :title="piece?.name" size="min(560px, 100%)" @close="emit('close')">
    <div v-if="piece" v-loading="loading" class="piece">
      <dl class="facts">
        <div><dt>Categoría</dt><dd>{{ InventoryCategoryLabels[piece.category] }}</dd></div>
        <div><dt>Total en inventario</dt><dd>{{ formatQuantity(total, piece.gramsPerBag) }}</dd></div>
        <div><dt>Mínimo por ubicación</dt><dd>{{ formatQuantity(piece.minimumStock, piece.gramsPerBag) }}</dd></div>
      </dl>

      <h3>Existencias por ubicación</h3>
      <ul v-if="stock.length" class="balances">
        <li v-for="row in stock" :key="row.locationId">
          <span>{{ row.locationName }}</span>
          <el-tag :type="row.isLow ? 'danger' : 'success'" size="small">{{ formatQuantity(row.quantity, row.gramsPerBag) }}</el-tag>
        </li>
      </ul>
      <EmptyState v-else-if="!loading" compact>Esta pieza todavía no tiene existencias.</EmptyState>

      <h3>Historial</h3>
      <div class="history">
        <MovementCard v-for="m in movements" :key="m.id" :movement="m" />
        <EmptyState v-if="!loading && movements.length === 0" compact>Sin cargues ni descargues todavía.</EmptyState>
      </div>
      <div v-if="cursor" class="more">
        <el-button :loading="loadingMore" @click="loadMore">Cargar más</el-button>
      </div>
    </div>
  </el-drawer>
</template>

<style scoped>
.piece { min-height: 8rem; }
.facts { display: grid; grid-template-columns: repeat(auto-fit, minmax(140px, 1fr)); gap: 0.6rem; margin: 0 0 1.25rem; }
.facts div { padding: 0.6rem 0.75rem; border-radius: 10px; background: var(--board-panel-raised); }
.facts dt { font-size: 0.75rem; color: var(--el-text-color-secondary); }
.facts dd { margin: 0.15rem 0 0; font-weight: 700; font-variant-numeric: tabular-nums; }
h3 { margin: 0 0 0.6rem; font-size: 0.95rem; }
.balances { list-style: none; margin: 0 0 1.25rem; padding: 0; }
.balances li { display: flex; justify-content: space-between; gap: 0.75rem; padding: 0.5rem 0; border-bottom: 1px solid var(--board-seam-soft); }
.history { display: grid; gap: 0.75rem; }
.more { text-align: center; margin-top: 1rem; }
</style>
