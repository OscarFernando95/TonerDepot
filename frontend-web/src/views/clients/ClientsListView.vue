<script setup lang="ts">
import ViewToggle from '../../components/ViewToggle.vue'
import { useViewMode } from '../../composables/useViewMode'
import WorkCard, { type WorkLine } from '../../components/technicians/WorkCard.vue'
import EmptyState from '../../components/EmptyState.vue'
import { computed, onMounted, reactive, ref } from 'vue'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import * as clientsApi from '../../api/clients'
import { SupportCoverageLabels, type ClientDto, type SupportCoverage } from '../../api/types'
import CreateClientDialog from '../../components/CreateClientDialog.vue'
import { apiErrorMessage } from '../../utils/apiError'

const router = useRouter()

const clients = ref<ClientDto[]>([])
const loading = ref(false)
const createClientDialogRef = ref<InstanceType<typeof CreateClientDialog> | null>(null)

const filters = reactive({ cityName: '' })

const cityOptions = computed(() =>
  [...new Set(clients.value.flatMap((c) => c.cityNames))].sort()
)

const filteredClients = computed(() =>
  clients.value.filter((c) => !filters.cityName || c.cityNames.includes(filters.cityName))
)

const emptyClientsText = computed(() =>
  filters.cityName ? 'No hay clientes en esa ciudad.' : 'No hay clientes registrados.'
)

async function loadClients(silent = false) {
  if (!silent) loading.value = true
  try {
    const { data } = await clientsApi.listClients()
    clients.value = data
  } catch (err: any) {
    console.error('ClientsListView: no se pudieron cargar los clientes', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudieron cargar los clientes.'))
  } finally {
    loading.value = false
  }
}

async function toggleStatus(client: ClientDto) {
  const nextStatus = !client.isActive
  await ElMessageBox.confirm(
    `¿${nextStatus ? 'Activar' : 'Desactivar'} a ${client.name}?`,
    'Confirmar',
    { type: 'warning' }
  )
  await clientsApi.setClientStatus(client.id, nextStatus)
  ElMessage.success('Cliente actualizado.')
  await loadClients()
}

function goToDetail(client: ClientDto) {
  router.push({ name: 'client-detail', params: { id: client.id } })
}

onMounted(loadClients)
useRealtimeUpdates(['Client'], () => loadClients(true))

const viewMode = useViewMode('clients')


function clientLines(c: ClientDto): WorkLine[] {
  const lines: WorkLine[] = [
    { icon: 'place', text: `${c.locationCount} ${c.locationCount === 1 ? 'sede' : 'sedes'}` },
    { icon: 'clock', text: `Soporte: ${SupportCoverageLabels[c.supportCoverage as SupportCoverage]}` }
  ]
  const contact = [c.contactName, c.contactPhone].filter(Boolean).join(' · ')
  if (contact) lines.push({ icon: 'person', text: contact })
  return lines
}
</script>

<template>
  <div :class="{ 'view-list': viewMode === 'list' }">
    <div class="page-header">
      <h1>Clientes</h1>
      <el-button type="primary" @click="createClientDialogRef?.open()">Nuevo cliente</el-button>
    </div>

    <div class="filters-bar">
      <el-select v-model="filters.cityName" clearable filterable placeholder="Filtrar por ciudad" style="width: 220px">
        <el-option v-for="c in cityOptions" :key="c" :label="c" :value="c" />
      </el-select>
      <ViewToggle v-model="viewMode" />
    </div>

    <div v-loading="loading" class="record-grid">
      <WorkCard
        v-for="row in filteredClients"
        :key="row.id"
        class="record-card"
        kind="client"
        :title="row.name"
        :subtitle="[row.isContractClient ? 'Contrato' : 'Externo', row.taxId ? `NIT ${row.taxId}` : ''].filter(Boolean).join(' · ')"
        :status-label="row.isActive ? 'Activo' : 'Inactivo'"
        :status-type="row.isActive ? 'success' : 'info'"
        :lines="clientLines(row)"
        @click="goToDetail(row)"
      >
        <template #actions>
          <el-button class="tap-btn" @click.stop="toggleStatus(row)">{{ row.isActive ? 'Desactivar' : 'Activar' }}</el-button>
          <el-button class="tap-btn" @click.stop="goToDetail(row)">Ver detalle</el-button>
        </template>
      </WorkCard>
      <EmptyState v-if="!loading && filteredClients.length === 0">{{ emptyClientsText }}</EmptyState>
    </div>

    <CreateClientDialog ref="createClientDialogRef" @created="() => loadClients()" />
  </div>
</template>

<style scoped>
.record-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(min(320px, 100%), 1fr));
  gap: 0.9rem;
  min-height: 3rem;
}

.record-card {
  cursor: pointer;
}

.page-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  margin-bottom: 1rem;
}

.filters-bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  margin-bottom: 1rem;
}

.clickable-rows :deep(tbody tr) {
  cursor: pointer;
}
</style>
