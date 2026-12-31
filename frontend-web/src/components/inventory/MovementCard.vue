<script setup lang="ts">
import { computed } from 'vue'
import WorkCard, { type WorkLine } from '../technicians/WorkCard.vue'
import { formatQuantity } from '../../composables/useGramsDisplay'
import { MovementTypeLabels, type InventoryMovementDto } from '../../api/inventory'

const props = defineProps<{ movement: InventoryMovementDto }>()

const dateFormat = new Intl.DateTimeFormat('es-CO', { dateStyle: 'medium', timeStyle: 'short' })
const outgoing = computed(() => props.movement.delta < 0)

const lines = computed<WorkLine[]>(() => {
  const m = props.movement
  const result: WorkLine[] = [{ icon: 'clock', text: dateFormat.format(new Date(m.occurredAt)) }]
  // En un consumo, quién entregó ya va en el detalle.
  if (m.createdByUserName && !(m.type === 'Consumo' && m.detail)) result.push({ icon: 'person', text: `${m.type.startsWith('Traspaso') ? 'Envió' : 'Registró'}: ${m.createdByUserName}` })
  return result
})
</script>

<template>
  <WorkCard
    kind="movement"
    :title="movement.itemName"
    :subtitle="`${MovementTypeLabels[movement.type]} · ${movement.locationName}`"
    :status-label="`${movement.delta > 0 ? '+' : ''}${formatQuantity(movement.delta, movement.gramsPerBag)}`"
    :status-type="outgoing ? 'danger' : 'success'"
    :accent-color="outgoing ? 'var(--signal-red)' : 'var(--signal-blue-bright)'"
    :lines="lines"
  >
    <p v-if="movement.detail" class="movement-detail">{{ movement.detail }}</p>
    <p v-if="movement.notes" class="movement-notes"><strong>Nota:</strong> {{ movement.notes }}</p>
  </WorkCard>
</template>

<style scoped>
.movement-detail { margin: 0; padding: 0.55rem 0.75rem; border-radius: 8px; background: var(--board-panel-raised); font-size: 0.85rem; line-height: 1.45; overflow-wrap: anywhere; white-space: pre-line; }
.movement-notes { margin: 0; font-size: 0.82rem; color: var(--el-text-color-secondary); overflow-wrap: anywhere; }
</style>
