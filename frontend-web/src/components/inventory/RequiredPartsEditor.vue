<script setup lang="ts">
import EmptyState from '../../components/EmptyState.vue'
import { reactive, ref, watch } from 'vue'
import { ElMessage } from 'element-plus'
import * as inventoryApi from '../../api/inventory'
import type { PartOptionDto } from '../../api/inventory'

// Piezas que el personal exige cambiar en un ticket: el técnico no podrá resolverlo sin registrarlas.
// assetId / clientLocationId acotan la búsqueda a las piezas compatibles con el equipo.
const props = defineProps<{ assetId?: string | null; clientLocationId?: string | null; disabled?: boolean }>()
const parts = defineModel<{ itemId: string; itemName: string; quantity: number }[]>({ default: () => [] })

const options = ref<PartOptionDto[]>([])
const searching = ref(false)
const picked = reactive({ itemId: '' })

async function search(query: string) {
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
    console.error('RequiredPartsEditor.search failed', err)
  } finally {
    searching.value = false
  }
}

// Elegir una pieza de la lista la agrega de una vez (cantidad 1; se ajusta en su fila). No se repiten piezas.
watch(
  () => picked.itemId,
  (itemId) => {
    if (!itemId) return
    const option = options.value.find((o) => o.itemId === itemId)
    picked.itemId = ''
    if (!option) return
    if (parts.value.some((p) => p.itemId === option.itemId)) {
      ElMessage.warning(`${option.name} ya está en la lista: ajusta su cantidad.`)
      return
    }
    parts.value = [...parts.value, { itemId: option.itemId, itemName: option.name, quantity: 1 }]
  }
)

function remove(itemId: string) {
  parts.value = parts.value.filter((p) => p.itemId !== itemId)
}

function setQuantity(itemId: string, quantity: number | undefined) {
  parts.value = parts.value.map((p) => (p.itemId === itemId ? { ...p, quantity: quantity ?? 1 } : p))
}

void search('')
</script>

<template>
  <div class="required-parts">
    <div v-for="p in parts" :key="p.itemId" class="row">
      <span class="name">{{ p.itemName }}</span>
      <el-input-number :model-value="p.quantity" :min="1" :max="1000" size="small" :disabled="disabled" @update:model-value="setQuantity(p.itemId, $event)" />
      <el-button link type="danger" size="small" :disabled="disabled" @click="remove(p.itemId)">Quitar</el-button>
    </div>
    <EmptyState v-if="!parts.length" compact>Sin piezas obligatorias: el técnico decide qué registra.</EmptyState>
    <div class="add-row">
      <el-select v-model="picked.itemId" filterable remote :remote-method="search" :loading="searching" :disabled="disabled" placeholder="Elige una pieza con stock en la zona para exigirla" style="flex: 1">
        <el-option v-for="o in options" :key="o.itemId" :label="o.name" :value="o.itemId" :disabled="o.stock <= 0 || parts.some((p) => p.itemId === o.itemId)">
          <div class="option-line">
            <span class="option-name">{{ o.name }}</span>
            <span class="option-stock" :class="{ low: o.stock <= 0 }">{{ o.stock > 0 ? `stock ${o.stock}` : 'Sin stock' }}</span>
          </div>
        </el-option>
      </el-select>
    </div>
  </div>
</template>

<style scoped>
.required-parts { width: 100%; }
.row { display: flex; align-items: center; gap: 0.75rem; padding: 0.15rem 0; }
.row .name { flex: 1; }
.option-line { display: flex; align-items: center; gap: 0.5rem; }
.option-name { flex: 1; overflow: hidden; text-overflow: ellipsis; }
.option-stock { font-size: 0.75rem; color: var(--el-text-color-secondary); }
.option-stock.low { color: var(--el-color-danger); }
.muted { margin: 0 0 0.5rem; font-size: 0.8rem; color: var(--el-text-color-secondary); }
.add-row { display: flex; gap: 0.5rem; align-items: center; margin-top: 0.25rem; }
</style>
