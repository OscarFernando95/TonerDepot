<script setup lang="ts">
import ViewToggle from '../../components/ViewToggle.vue'
import { useViewMode } from '../../composables/useViewMode'
import EmptyState from '../../components/EmptyState.vue'
import { computed, onMounted, ref } from 'vue'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { ElMessage } from 'element-plus'
import * as assetsApi from '../../api/assets'
import { AssetLifecycleStatuses, type AssetDto } from '../../api/types'
import ClientAssetCard from '../../components/portal/ClientAssetCard.vue'
import { apiErrorMessage } from '../../utils/apiError'

const assets = ref<AssetDto[]>([])
const loading = ref(false)
const loaded = ref(false)

// Los equipos que un técnico aún no instala van aparte de los ya instalados: no son lo mismo que un cliente espera ver.
const pendingInstallations = computed(() =>
  assets.value.filter((a) => a.lifecycleStatus === AssetLifecycleStatuses.PendienteInstalacion)
)
const installedAssets = computed(() =>
  assets.value.filter((a) => a.lifecycleStatus !== AssetLifecycleStatuses.PendienteInstalacion)
)

async function loadAssets(silent = false) {
  if (!silent) loading.value = true
  try {
    // El backend limita a un Cliente a los activos de sus sedes; se recorren todas las páginas (AUDIT.md H-11).
    assets.value = await assetsApi.listAllAssets()
    loaded.value = true
  } catch (err: any) {
    console.error('MyAssetsView: no se pudieron cargar los activos', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar tus activos.'))
  } finally {
    loading.value = false
  }
}

onMounted(loadAssets)
useRealtimeUpdates(['Asset', 'MeterReading'], () => loadAssets(true))

const viewMode = useViewMode('my-assets')

</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }">
    <h1>Mis activos</h1>
    <div class="view-bar"><ViewToggle v-model="viewMode" /></div>
    <p class="hint">Impresoras y equipos instalados actualmente en tus sedes.</p>

    <section v-if="pendingInstallations.length > 0" class="pending" aria-labelledby="pending-title">
      <h2 id="pending-title" class="section-title">Instalaciones pendientes</h2>
      <p class="hint">Un técnico instalará estos equipos próximamente.</p>
      <div class="asset-grid">
        <ClientAssetCard v-for="a in pendingInstallations" :key="a.id" :asset="a" pending />
      </div>
    </section>

    <h2 v-if="pendingInstallations.length > 0" class="section-title">Equipos instalados</h2>
    <div v-loading="loading" class="asset-grid">
      <ClientAssetCard v-for="a in installedAssets" :key="a.id" :asset="a" />
    </div>

    <EmptyState v-if="loaded && !loading && installedAssets.length === 0" compact>
      <template v-if="pendingInstallations.length > 0">
        Todavía no tienes equipos instalados. Cuando el técnico termine las instalaciones pendientes, aparecerán aquí.
      </template>
      <template v-else>
        Todavía no tienes activos instalados. Cuando el equipo técnico instale una impresora en una de tus sedes,
        aparecerá aquí.
      </template>
    </EmptyState>
  </div>
</template>

<style scoped>
.view-bar {
  display: flex;
  justify-content: flex-end;
  margin-bottom: 0.75rem;
}

.asset-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(320px, 1fr));
  gap: 1rem;
  min-height: 3rem;
}

.hint {
  color: var(--el-text-color-secondary);
  font-size: 0.85rem;
  margin: 0 0 1rem;
}

.muted {
  color: #9ca3af;
  margin-top: 1rem;
}

.section-title {
  font-size: var(--text-md);
  margin: 1.25rem 0 0.35rem;
}

.pending {
  margin-bottom: 1.5rem;
}

.pending-list {
  list-style: none;
  margin: 0;
  padding: 0;
  border: 1px solid var(--board-seam-soft);
  border-left: 3px solid var(--signal-amber);
  background: var(--signal-amber-wash);
}

.pending-row {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 1rem;
  padding: 0.7rem 1rem;
}

.pending-row + .pending-row {
  border-top: 1px solid var(--board-seam-soft);
}

.pending-main {
  display: flex;
  flex-direction: column;
  gap: 0.15rem;
  min-width: 0;
}

.pending-model {
  color: var(--flap-ink);
  font-weight: 600;
}

.pending-meta {
  color: var(--el-text-color-secondary);
  font-size: var(--text-sm);
}
</style>
