<script setup lang="ts">
import { computed, ref } from 'vue'
import type { CompatibilityModelDto } from '../../api/inventory'

// Filtro dependiente marca → modelo de equipo. El valor es el id del modelo ('' = sin filtro); la marca sola no filtra.
const modelId = defineModel<string>({ required: true })
const props = defineProps<{ models: CompatibilityModelDto[] }>()

const pickedBrandId = ref('')
const brandId = computed(() => props.models.find((m) => m.id === modelId.value)?.brandId ?? pickedBrandId.value)
const brands = computed(() => [...new Map(props.models.map((m) => [m.brandId, m.brandName])).entries()].map(([id, name]) => ({ id, name })))
const brandModels = computed(() => props.models.filter((m) => m.brandId === brandId.value))

function setBrand(id: string | undefined) {
  pickedBrandId.value = id ?? ''
  modelId.value = ''
}
</script>

<template>
  <el-select :model-value="brandId || ''" clearable filterable placeholder="Marca del equipo" style="width: 180px" @update:model-value="setBrand">
    <el-option v-for="b in brands" :key="b.id" :label="b.name" :value="b.id" />
  </el-select>
  <el-select :model-value="modelId" clearable filterable :disabled="!brandId" :placeholder="brandId ? 'Modelo compatible' : 'Primero la marca'" style="width: 200px" @update:model-value="(v: string | undefined) => (modelId = v ?? '')">
    <el-option v-for="m in brandModels" :key="m.id" :label="m.name" :value="m.id" />
  </el-select>
</template>
