<script setup lang="ts">
import { computed } from 'vue'
import { Box, Calendar, Document, Sort, Clock, Location, Odometer, OfficeBuilding, Printer, Tickets, Tools, User } from '@element-plus/icons-vue'

// Tarjeta común (ticket, mantenimiento, instalación, cronograma o activo): qué es, dónde, qué tan urgente
// es y qué se puede hacer con él. El contenido de los botones lo pone quien la usa.
export type WorkLine = { icon: 'client' | 'place' | 'person' | 'calendar' | 'counter' | 'machine' | 'clock'; text: string }

const props = defineProps<{
  kind: 'ticket' | 'order' | 'install' | 'schedule' | 'asset' | 'contract' | 'client' | 'item' | 'movement' | 'location'
  title: string
  subtitle?: string
  statusLabel?: string
  statusType?: 'primary' | 'success' | 'warning' | 'info' | 'danger'
  priority?: string
  // Para lo que no tiene prioridad pero sí un estado que distinguir (activos).
  accentColor?: string
  lines?: WorkLine[]
  description?: string
  // Piezas que el personal exige cambiar (tickets): se muestra aparte de la descripción, sin recortarse.
  requiredItems?: string[]
  // Ticket reabierto por el personal: qué faltó.
  reopenReason?: string | null
  // Dato destacado en una franja al pie (p. ej. el último contador).
  metric?: { label: string; value: string }
}>()

const kindIcon = computed(() => ({ ticket: Tickets, order: Tools, install: Printer, schedule: Calendar, asset: Printer, contract: Document, client: OfficeBuilding, item: Box, movement: Sort, location: Location })[props.kind])
const lineIcons = { client: OfficeBuilding, place: Location, person: User, calendar: Calendar, counter: Odometer, machine: Printer, clock: Clock }

// El color de la franja dice la urgencia: prioridad en tickets; el resto, azul.
const accent = computed(() => {
  if (props.accentColor) return props.accentColor
  switch (props.priority) {
    case 'Critica': return 'var(--signal-red)'
    case 'Alta': return 'var(--signal-amber)'
    case 'Baja': return 'var(--board-seam)'
    default: return 'var(--signal-blue-bright)'
  }
})
</script>

<template>
  <article class="work" :style="{ '--accent': accent }">
    <header class="work-head">
      <span class="work-badge" aria-hidden="true"><el-icon size="20"><component :is="kindIcon" /></el-icon></span>
      <div class="work-title">
        <h3>{{ title }}</h3>
        <span v-if="subtitle" class="work-subtitle">{{ subtitle }}</span>
      </div>
      <div class="work-tags">
        <el-tag v-if="priority" size="small" :type="priority === 'Critica' ? 'danger' : priority === 'Alta' ? 'warning' : 'info'" effect="dark">
          {{ priority === 'Critica' ? 'Crítica' : priority }}
        </el-tag>
        <el-tag v-if="statusLabel" size="small" :type="statusType ?? 'primary'">{{ statusLabel }}</el-tag>
      </div>
    </header>

    <ul v-if="lines?.length" class="work-lines">
      <li v-for="(l, i) in lines" :key="i">
        <el-icon><component :is="lineIcons[l.icon]" /></el-icon>
        <span>{{ l.text }}</span>
      </li>
    </ul>

    <p v-if="reopenReason" class="work-required"><strong>Reabierto. Falta:</strong> {{ reopenReason }}</p>

    <div v-if="description" class="work-description"><p>{{ description }}</p></div>
    <div v-if="requiredItems?.length" class="work-required">
      <strong>Piezas obligatorias:</strong>
      <ul><li v-for="item in requiredItems" :key="item">{{ item }}</li></ul>
    </div>

    <slot />

    <div v-if="metric" class="work-metric">
      <el-icon><Odometer /></el-icon>
      <span>{{ metric.label }}</span>
      <strong>{{ metric.value }}</strong>
    </div>

    <footer v-if="$slots.actions" class="work-actions"><slot name="actions" /></footer>
  </article>
</template>

<style scoped>
.work {
  position: relative;
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  padding: 1rem 1rem 1rem 1.2rem;
  background: var(--board-panel);
  border: 1px solid var(--board-seam-soft);
  border-radius: 14px;
  overflow: hidden;
  transition: border-color 0.15s ease, transform 0.15s ease;
}
.work::before { content: ''; position: absolute; inset: 0 auto 0 0; width: 4px; background: var(--accent); }
.work:hover { border-color: var(--accent); transform: translateY(-1px); }

.work-head { display: flex; align-items: flex-start; gap: 0.7rem; }
.work-badge {
  flex: none; display: grid; place-items: center; width: 38px; height: 38px; border-radius: 10px;
  background: var(--board-panel-raised); color: var(--accent);
}
.work-title { flex: 1; min-width: 0; }
.work-title h3 { margin: 0; font-size: 1rem; line-height: 1.3; overflow-wrap: anywhere; }
.work-subtitle { font-size: 0.78rem; color: var(--el-text-color-secondary); }
.work-tags { flex: none; display: flex; flex-direction: column; align-items: flex-end; gap: 0.25rem; }

.work-lines { list-style: none; margin: 0; padding: 0; display: grid; gap: 0.3rem; font-size: 0.85rem; color: var(--el-text-color-secondary); }
.work-lines li { display: flex; align-items: flex-start; gap: 0.5rem; }
.work-lines .el-icon { margin-top: 0.15rem; flex: none; }

/* El relleno va en el contenedor: si fuera en el párrafo recortado, asomaría media línea por debajo de los puntos. */
.work-description { padding: 0.6rem 0.75rem; border-radius: 8px; background: var(--board-panel-raised); font-size: 0.88rem; line-height: 1.45; }
.work-description p {
  margin: 0; white-space: pre-line; display: -webkit-box; -webkit-line-clamp: 3; line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden;
}

.work-metric {
  display: flex; align-items: center; gap: 0.5rem; padding: 0.6rem 0.8rem; border-radius: 10px;
  background: var(--board-panel-raised); font-variant-numeric: tabular-nums;
}
.work-metric span { flex: 1; font-size: 0.8rem; color: var(--el-text-color-secondary); }
.work-metric strong { font-size: 1.1rem; }

.work-required ul { margin: 0.25rem 0 0; padding-left: 1.2rem; list-style: disc; }
.work-required {
  margin: 0; padding: 0.5rem 0.75rem; border-radius: 8px; font-size: 0.85rem; line-height: 1.4;
  background: var(--el-color-warning-light-9); color: var(--el-color-warning-dark-2);
}

.work-actions { display: flex; flex-wrap: wrap; justify-content: flex-end; gap: 0.5rem; margin-top: auto; }
.work-actions .el-button { margin: 0; }
</style>
