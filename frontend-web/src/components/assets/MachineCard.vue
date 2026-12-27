<script setup lang="ts">
import { computed } from 'vue'
import { Odometer, OfficeBuilding, Location, Printer, Box, Tools, Edit } from '@element-plus/icons-vue'
import type { MeterReadingAssetDto } from '../../api/types'
import RentalRetirementTag from './RentalRetirementTag.vue'
import { tonerDateLabel, tonerDeliveryLabel } from '../../composables/useMachineToner'

// Tarjeta de una máquina del técnico: quién es, dónde está, cuánto marca y qué pasó con su último tóner, con las tres
// acciones a la mano (registrar contador, entregar tóner, pedir mantenimiento).
const props = withDefaults(defineProps<{ asset: MeterReadingAssetDto; showMaintenance?: boolean }>(), { showMaintenance: true })
defineEmits<{ register: []; toner: []; maintenance: [] }>()

const counterFormatter = new Intl.NumberFormat('es-CO')
const counter = computed(() => (props.asset.lastMeterReading != null ? counterFormatter.format(props.asset.lastMeterReading) : null))
const place = computed(() => {
  const parts = [props.asset.clientName ?? 'Sin cliente', props.asset.clientLocationName].filter(Boolean)
  return parts.join(' — ')
})
const dateLabel = computed(() => tonerDateLabel(props.asset.lastTonerAt))
const deliveredToUser = computed(() => props.asset.lastTonerDeliveredToUser === true)
</script>

<template>
  <article class="machine">
    <header class="machine-head">
      <span class="machine-badge" aria-hidden="true"><el-icon size="22"><Printer /></el-icon></span>
      <div class="machine-title">
        <h3>{{ asset.assetBrandName }} {{ asset.model }}</h3>
        <span class="machine-serial">Serie {{ asset.serialNumber }}</span>
      </div>
      <div class="machine-counter" :title="counter ? 'Último contador registrado' : 'Sin lecturas'">
        <el-icon size="14"><Odometer /></el-icon>
        <strong>{{ counter ?? '—' }}</strong>
        <RentalRetirementTag :subject="asset" />
      </div>
    </header>

    <ul class="machine-meta">
      <li><el-icon><OfficeBuilding /></el-icon><span>{{ place }}</span></li>
      <li v-if="asset.area"><el-icon><Box /></el-icon><span>{{ asset.area }}</span></li>
      <li v-if="asset.cityName"><el-icon><Location /></el-icon><span>{{ asset.cityName }}</span></li>
    </ul>

    <section class="machine-toner" :class="{ empty: !dateLabel }" aria-label="Último tóner">
      <template v-if="dateLabel">
        <div class="toner-top">
          <span class="toner-label">Último tóner</span>
          <span class="toner-chip" :class="deliveredToUser ? 'left' : 'changed'">
            <el-icon size="13"><component :is="deliveredToUser ? Box : Tools" /></el-icon>
            {{ tonerDeliveryLabel(asset.lastTonerDeliveredToUser) }}
          </span>
        </div>
        <div class="toner-date">{{ dateLabel }}</div>
        <div class="toner-detail">
          <span v-if="asset.lastTonerItemName">{{ asset.lastTonerItemName }}</span>
          <span v-if="asset.lastTonerCounter != null">Contador {{ asset.lastTonerCounter }}</span>
          <span>{{ asset.tonerUnitsLast90Days }} en 90 días</span>
        </div>
      </template>
      <template v-else>
        <span class="toner-label">Último tóner</span>
        <span class="toner-none">Sin tóner registrado</span>
      </template>
    </section>

    <footer class="machine-actions">
      <el-button type="primary" :icon="Edit" @click="$emit('register')">Registrar contador</el-button>
      <el-button @click="$emit('toner')">Entregar tóner</el-button>
      <el-button v-if="showMaintenance" @click="$emit('maintenance')">Pedir mantenimiento</el-button>
    </footer>
  </article>
</template>

<style scoped>
.machine {
  display: flex;
  flex-direction: column;
  gap: 0.9rem;
  padding: 1.1rem;
  background: var(--board-panel);
  border: 1px solid var(--board-seam-soft);
  border-radius: 14px;
  transition: border-color 0.15s ease, transform 0.15s ease;
}
.machine:hover { border-color: var(--signal-blue-bright); transform: translateY(-1px); }

.machine-head { display: flex; align-items: center; gap: 0.75rem; }
.machine-badge {
  flex: none; display: grid; place-items: center; width: 44px; height: 44px; border-radius: 12px;
  background: var(--signal-blue-wash); color: var(--signal-blue-bright);
}
.machine-title { flex: 1; min-width: 0; }
.machine-title h3 { margin: 0; font-size: 1.05rem; line-height: 1.25; overflow-wrap: anywhere; }
.machine-serial { font-size: 0.78rem; color: var(--el-text-color-secondary); font-variant-numeric: tabular-nums; }
.machine-counter {
  flex: none; display: inline-flex; align-items: center; gap: 0.3rem; padding: 0.3rem 0.6rem; border-radius: 999px;
  background: var(--board-panel-raised); font-variant-numeric: tabular-nums;
}

.machine-meta { list-style: none; margin: 0; padding: 0; display: grid; gap: 0.3rem; color: var(--el-text-color-secondary); font-size: 0.85rem; }
.machine-meta li { display: flex; align-items: center; gap: 0.5rem; }

.machine-toner { padding: 0.8rem 0.9rem; border-radius: 10px; background: var(--board-panel-raised); display: grid; gap: 0.35rem; }
.machine-toner.empty { display: flex; justify-content: space-between; align-items: center; }
.toner-top { display: flex; justify-content: space-between; align-items: center; gap: 0.5rem; flex-wrap: wrap; }
.toner-label { font-size: 0.7rem; letter-spacing: 0.08em; text-transform: uppercase; color: var(--el-text-color-secondary); }
.toner-date { font-size: 1.15rem; font-weight: 600; }
.toner-detail { display: flex; flex-wrap: wrap; gap: 0.25rem 0.9rem; font-size: 0.8rem; color: var(--el-text-color-secondary); font-variant-numeric: tabular-nums; }
.toner-none { color: var(--el-text-color-secondary); font-size: 0.85rem; }
.toner-chip { display: inline-flex; align-items: center; gap: 0.3rem; padding: 0.15rem 0.55rem; border-radius: 999px; font-size: 0.75rem; font-weight: 600; }
.toner-chip.changed { background: var(--signal-blue-wash); color: var(--signal-blue-bright); }
.toner-chip.left { background: var(--signal-amber-wash); color: var(--signal-amber); }

.machine-actions { display: flex; flex-wrap: wrap; gap: 0.5rem; }
.machine-actions .el-button { flex: 1 1 auto; margin: 0; }
.machine-actions .el-button:first-child { flex-basis: 100%; }
</style>
