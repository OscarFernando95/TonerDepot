<script setup lang="ts">
import { Grid, List } from '@element-plus/icons-vue'
import type { ViewMode } from '../composables/useViewMode'

const mode = defineModel<ViewMode>({ required: true })
</script>

<template>
  <el-radio-group v-model="mode" aria-label="Forma de ver el listado">
    <el-radio-button value="cards"><el-icon aria-hidden="true"><Grid /></el-icon> Tarjetas</el-radio-button>
    <el-radio-button value="list"><el-icon aria-hidden="true"><List /></el-icon> Lista</el-radio-button>
  </el-radio-group>
</template>
