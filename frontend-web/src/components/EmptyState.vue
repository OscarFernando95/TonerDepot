<script setup lang="ts">
import { Box } from '@element-plus/icons-vue'
import type { Component } from 'vue'

// Estado vacío común: icono + texto, en vez de una línea suelta. `compact` es para secciones dentro de una pantalla.
defineProps<{ text?: string; icon?: Component; compact?: boolean }>()
</script>

<template>
  <div class="empty-state" :class="{ compact }" role="status">
    <span class="empty-state__icon" aria-hidden="true"><el-icon><component :is="icon ?? Box" /></el-icon></span>
    <p><slot>{{ text }}</slot></p>
    <slot name="action" />
  </div>
</template>

<style scoped>
.empty-state {
  grid-column: 1 / -1;
  display: flex;
  flex-direction: column;
  align-items: center;
  gap: 0.75rem;
  padding: 2.5rem 1rem;
  border: 1px dashed var(--board-seam-soft);
  border-radius: 14px;
  text-align: center;
  color: var(--el-text-color-secondary);
}
.empty-state__icon {
  display: grid;
  place-items: center;
  width: 48px;
  height: 48px;
  border-radius: 14px;
  background: var(--signal-blue-wash);
  color: var(--signal-blue-bright);
  font-size: 1.4rem;
}
.empty-state p { margin: 0; max-width: 36rem; line-height: 1.5; }
.empty-state.compact { flex-direction: row; justify-content: center; padding: 0.9rem 1rem; }
.compact .empty-state__icon { width: 32px; height: 32px; border-radius: 10px; font-size: 1rem; flex: none; }
.compact p { text-align: left; font-size: var(--text-md); }
</style>
