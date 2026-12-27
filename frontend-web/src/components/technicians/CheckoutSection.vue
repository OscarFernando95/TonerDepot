<script setup lang="ts">
import type { Component } from 'vue'
import { CircleCheckFilled } from '@element-plus/icons-vue'

// Bloque del check-out: icono, título y una marca de "listo" u "obligatorio".
defineProps<{ icon: Component; title: string; required?: boolean; done?: boolean }>()
</script>

<template>
  <section class="co-section">
    <header>
      <el-icon class="co-icon"><component :is="icon" /></el-icon>
      <h3>{{ title }}</h3>
      <el-icon v-if="done" class="co-done" aria-label="Listo"><CircleCheckFilled /></el-icon>
      <span v-else-if="required" class="co-required">Obligatorio</span>
    </header>
    <slot />
  </section>
</template>

<style scoped>
.co-section {
  border: 1px solid var(--el-border-color-light);
  border-radius: 14px;
  padding: 1rem;
  margin-bottom: 0.9rem;
  background: var(--el-bg-color);
}

header {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  margin-bottom: 0.75rem;
}

h3 {
  flex: 1;
  margin: 0;
  font-size: 1rem;
}

.co-icon,
.co-done {
  color: var(--el-color-primary);
  font-size: 1.2rem;
}

.co-required {
  color: var(--el-color-warning);
  font-size: 0.72rem;
  font-weight: 700;
}
</style>
