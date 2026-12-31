<script setup lang="ts">
import { computed } from 'vue'
import { AssetLifecycleStatusLabels, type AssetDto } from '../../api/types'
import { statusTagType } from '../../composables/useStatusTag'
import WorkCard, { type WorkLine } from '../technicians/WorkCard.vue'
import RentalRetirementTag from './RentalRetirementTag.vue'

// Tarjeta de un activo para el personal: qué equipo es, en qué estado está, dónde y cuánto marca.
const props = defineProps<{ asset: AssetDto }>()
defineEmits<{ open: [] }>()

const counterFormatter = new Intl.NumberFormat('es-CO')

const status = computed(() =>
  props.asset.installingTechnicianName
    ? { label: 'Instalando', type: 'warning' as const }
    : { label: AssetLifecycleStatusLabels[props.asset.lifecycleStatus], type: statusTagType('asset', props.asset.lifecycleStatus) }
)

// La franja repite el color del estado, para recorrer la lista de un vistazo.
const ACCENTS = {
  primary: 'var(--signal-blue-bright)',
  success: 'var(--signal-blue-bright)',
  warning: 'var(--signal-amber)',
  danger: 'var(--signal-red)',
  info: 'var(--board-seam)'
}

const lines = computed<WorkLine[]>(() => {
  const a = props.asset
  const result: WorkLine[] = [
    { icon: 'client', text: a.currentClientLocationName ? `${a.currentClientName} — ${a.currentClientLocationName}` : 'Sin ubicación asignada' }
  ]
  const where = [a.cityName, a.area].filter(Boolean).join(' · ')
  if (where) result.push({ icon: 'place', text: where })
  if (a.installingTechnicianName) result.push({ icon: 'person', text: `Instalación en curso: ${a.installingTechnicianName}` })
  return result
})
</script>

<template>
  <WorkCard
    class="asset-card"
    kind="asset"
    :title="`${asset.assetBrandName} ${asset.model}`"
    :subtitle="`Serie ${asset.serialNumber} · ${asset.type}`"
    :status-label="status.label"
    :status-type="status.type"
    :accent-color="ACCENTS[status.type]"
    :lines="lines"
    :metric="{ label: 'Último contador', value: asset.lastMeterReading != null ? counterFormatter.format(asset.lastMeterReading) : 'Sin lecturas' }"
    @click="$emit('open')"
  >
    <RentalRetirementTag :subject="asset" />
    <template #actions>
      <el-button class="tap-btn" @click.stop="$emit('open')">Ver detalle</el-button>
    </template>
  </WorkCard>
</template>

<style scoped>
.asset-card {
  cursor: pointer;
}
</style>
