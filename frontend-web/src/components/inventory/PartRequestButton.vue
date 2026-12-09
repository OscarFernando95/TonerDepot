<script setup lang="ts">
import type { PartRequestState } from '../../composables/usePartRequests'

// "Pedir repuesto" junto a un ítem con stock bajo. El envoltorio frena el clic: dentro de una opción de un selector,
// pedir no debe además elegir el ítem.
defineProps<{ state: PartRequestState; loading: boolean }>()
const emit = defineEmits<{ request: [] }>()
</script>

<template>
  <span v-if="state !== 'none'" class="part-request" @click.stop>
    <el-tag v-if="state === 'sent'" size="small" type="success">Pedido enviado</el-tag>
    <el-button v-else size="small" type="warning" plain :loading="loading" @click="emit('request')">Pedir repuesto</el-button>
  </span>
</template>

<style scoped>
.part-request { display: inline-flex; flex: none; }
</style>
