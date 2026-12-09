<script setup lang="ts">
import type { PartRequestDto } from '../../api/inventory'

defineProps<{ request: PartRequestDto; loading: boolean }>()
const emit = defineEmits<{ attend: [] }>()
</script>

<script lang="ts">
const dateTimeFormatter = new Intl.DateTimeFormat('es-CO', { dateStyle: 'medium', timeStyle: 'short' })
</script>

<template>
  <div class="request-notice">
    <div class="request-text">
      <strong>{{ request.technicianName }} pidió {{ request.itemName }}</strong>
      <div class="request-detail">{{ request.locationName }} · {{ dateTimeFormatter.format(new Date(request.createdAt)) }}</div>
    </div>
    <el-button size="small" type="primary" plain :loading="loading" @click="emit('attend')">Marcar como atendido</el-button>
  </div>
</template>

<style scoped>
.request-notice {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 0.5rem;
  margin-bottom: 0.5rem;
  padding: 0.4rem 0.6rem;
  border-left: 3px solid var(--el-color-warning);
  background: var(--el-color-warning-light-9);
}
.request-detail { font-size: 0.75rem; color: var(--el-text-color-secondary); }
</style>
