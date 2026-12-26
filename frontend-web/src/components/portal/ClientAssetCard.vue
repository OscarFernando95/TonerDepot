<script setup lang="ts">
import { computed } from 'vue'
import { Clock, Location, Odometer, OfficeBuilding, Printer } from '@element-plus/icons-vue'
import { AssetLifecycleStatusLabels, AssetTypeLabels, type AssetDto } from '../../api/types'
import { useStatusTag } from '../../composables/useStatusTag'

// Un equipo del cliente: qué es, dónde está y cuánto marca. Si todavía no lo instalan, lo dice y no muestra el contador.
const props = defineProps<{ asset: AssetDto; pending?: boolean }>()

const { tagType } = useStatusTag('asset')
const counterFormat = new Intl.NumberFormat('es-CO')
const counter = computed(() => (props.asset.lastMeterReading != null ? counterFormat.format(props.asset.lastMeterReading) : null))
const place = computed(() => [props.asset.currentClientLocationName, props.asset.cityName].filter(Boolean).join(' — '))
const type = computed(() => AssetTypeLabels[props.asset.type as keyof typeof AssetTypeLabels] ?? props.asset.type)
const statusLabel = computed(() =>
  props.pending ? 'Pendiente de instalar' : AssetLifecycleStatusLabels[props.asset.lifecycleStatus as keyof typeof AssetLifecycleStatusLabels]
)
</script>

<template>
  <article class="asset" :class="{ pending }">
    <header class="asset-head">
      <span class="asset-badge" aria-hidden="true"><el-icon size="22"><component :is="pending ? Clock : Printer" /></el-icon></span>
      <div class="asset-title">
        <h3>{{ asset.assetBrandName }} {{ asset.model }}</h3>
        <span class="asset-serial">Serie {{ asset.serialNumber }} · {{ type }}</span>
      </div>
      <el-tag :type="tagType(asset.lifecycleStatus)" size="small">{{ statusLabel }}</el-tag>
    </header>

    <ul class="asset-lines">
      <li v-if="place"><el-icon><OfficeBuilding /></el-icon><span>{{ place }}</span></li>
      <li v-if="asset.area"><el-icon><Location /></el-icon><span>Área {{ asset.area }}</span></li>
    </ul>

    <p v-if="pending" class="asset-note">Un técnico instalará este equipo próximamente.</p>
    <div v-else class="asset-counter">
      <el-icon size="16"><Odometer /></el-icon>
      <span class="asset-counter-label">Último contador</span>
      <strong>{{ counter ?? 'Sin lecturas' }}</strong>
    </div>
  </article>
</template>

<style scoped>
.asset {
  display: flex; flex-direction: column; gap: 0.8rem; padding: 1.1rem; background: var(--board-panel);
  border: 1px solid var(--board-seam-soft); border-radius: 14px; transition: border-color 0.15s ease, transform 0.15s ease;
}
.asset:hover { border-color: var(--signal-blue-bright); transform: translateY(-1px); }
.asset.pending { border-left: 4px solid var(--signal-amber); }

.asset-head { display: flex; align-items: center; gap: 0.75rem; }
.asset-badge {
  flex: none; display: grid; place-items: center; width: 44px; height: 44px; border-radius: 12px;
  background: var(--signal-blue-wash); color: var(--signal-blue-bright);
}
.asset.pending .asset-badge { background: var(--signal-amber-wash); color: var(--signal-amber); }
.asset-title { flex: 1; min-width: 0; }
.asset-title h3 { margin: 0; font-size: 1.05rem; line-height: 1.25; overflow-wrap: anywhere; }
.asset-serial { font-size: 0.78rem; color: var(--el-text-color-secondary); }

.asset-lines { list-style: none; margin: 0; padding: 0; display: grid; gap: 0.3rem; font-size: 0.85rem; color: var(--el-text-color-secondary); }
.asset-lines li { display: flex; align-items: center; gap: 0.5rem; }

.asset-counter {
  display: flex; align-items: center; gap: 0.5rem; padding: 0.6rem 0.8rem; border-radius: 10px;
  background: var(--board-panel-raised); font-variant-numeric: tabular-nums;
}
.asset-counter-label { flex: 1; font-size: 0.8rem; color: var(--el-text-color-secondary); }
.asset-counter strong { font-size: 1.1rem; }
.asset-note { margin: 0; padding: 0.6rem 0.8rem; border-radius: 10px; background: var(--signal-amber-wash); font-size: 0.85rem; }
</style>
