<script setup lang="ts">
import { computed, onMounted, reactive, ref } from 'vue'
import { useRealtimeUpdates } from '../../composables/useRealtime'
import { useRoute, useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import { ArrowLeft } from '@element-plus/icons-vue'
import * as contractsApi from '../../api/contracts'
import * as contractAssetsApi from '../../api/contractAssets'
import * as assetsApi from '../../api/assets'
import * as clientLocationsApi from '../../api/clientLocations'
import {
  AssetLifecycleStatusLabels,
  ContractStatuses,
  type AssetDto,
  type AssetLifecycleStatusName,
  type ClientLocationDto,
  type ContractAssetDto,
  type ContractDto
} from '../../api/types'
import { apiErrorMessage } from '../../utils/apiError'

const route = useRoute()
const router = useRouter()
const contractId = route.params.id as string

const contract = ref<ContractDto | null>(null)
const contractAssets = ref<ContractAssetDto[]>([])
const assets = ref<AssetDto[]>([])
const locations = ref<ClientLocationDto[]>([])
const loading = ref(false)

// Solo se puede vincular un activo que esté disponible en bodega (ver ContractAssetService.AddAsync) —
// se filtra acá para no ofrecer opciones que el backend va a rechazar.
const availableAssets = computed(() => assets.value.filter((a) => a.lifecycleStatus === 'EnBodega'))

const statusOptions = Object.values(ContractStatuses)

const form = reactive({
  startDate: '',
  endDate: '',
  includedPrintsPerMonth: undefined as number | undefined,
  pricePerExtraPage: undefined as number | undefined,
  notes: ''
})
const saving = ref(false)
const changingStatus = ref(false)

const addAssetDialogVisible = ref(false)
const savingAsset = ref(false)
const addAssetForm = reactive({ assetId: '', clientLocationId: '' })

const endLinkDialogVisible = ref(false)
const savingEndLink = ref(false)
const endingLink = ref<ContractAssetDto | null>(null)
const endLinkForm = reactive({ reason: '', newAssetStatus: 'EnBodega' as AssetLifecycleStatusName })
const endLinkStatusOptions: AssetLifecycleStatusName[] = ['EnBodega', 'DadoDeBaja']

async function loadAll(silent = false) {
  if (!silent) loading.value = true
  try {
    const [contractRes, contractAssetsRes, assetsRes] = await Promise.all([
      contractsApi.getContract(contractId),
      contractAssetsApi.listContractAssets(contractId),
      // Solo los que están en bodega (los únicos vinculables), filtrado en el servidor (AUDIT.md H-11).
      assetsApi.listAllAssets({ status: 'EnBodega' })
    ])
    contract.value = contractRes.data
    contractAssets.value = contractAssetsRes.data
    assets.value = assetsRes
    if (!silent) syncForm()

    // Acotado al cliente del contrato: el backend exige que la sede pertenezca a ese cliente.
    const { data: locationsData } = await clientLocationsApi.listClientLocations(contract.value.clientId)
    locations.value = locationsData
  } catch (err: any) {
    console.error('ContractDetailView: no se pudo cargar el contrato', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cargar el contrato.'))
  } finally {
    loading.value = false
  }
}

function syncForm() {
  if (!contract.value) return
  form.startDate = contract.value.startDate.slice(0, 10)
  form.endDate = contract.value.endDate ? contract.value.endDate.slice(0, 10) : ''
  form.includedPrintsPerMonth = contract.value.includedPrintsPerMonth ?? undefined
  form.pricePerExtraPage = contract.value.pricePerExtraPage ?? undefined
  form.notes = contract.value.notes ?? ''
}

async function saveContract() {
  saving.value = true
  try {
    const { data } = await contractsApi.updateContract(contractId, {
      startDate: new Date(form.startDate).toISOString(),
      endDate: form.endDate ? new Date(form.endDate).toISOString() : null,
      includedPrintsPerMonth: form.includedPrintsPerMonth ?? null,
      pricePerExtraPage: form.pricePerExtraPage ?? null,
      notes: form.notes || null
    })
    contract.value = data
    ElMessage.success('Contrato actualizado.')
  } catch (err: any) {
    console.error('ContractDetailView: no se pudo actualizar el contrato', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo actualizar el contrato.'))
  } finally {
    saving.value = false
  }
}

async function changeStatus(status: string) {
  if (!contract.value || status === contract.value.status) return
  changingStatus.value = true
  try {
    const { data } = await contractsApi.setContractStatus(contractId, status)
    contract.value = data
    ElMessage.success('Estado actualizado.')
  } catch (err: any) {
    console.error('ContractDetailView: no se pudo cambiar el estado', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo cambiar el estado.'))
  } finally {
    changingStatus.value = false
  }
}

function openAddAssetDialog() {
  addAssetForm.assetId = ''
  addAssetForm.clientLocationId = ''
  addAssetDialogVisible.value = true
}

async function saveAddAsset() {
  savingAsset.value = true
  try {
    await contractAssetsApi.addContractAsset(contractId, {
      assetId: addAssetForm.assetId,
      clientLocationId: addAssetForm.clientLocationId
    })
    ElMessage.success('Activo vinculado al contrato — queda "Pendiente de instalar" en la sede elegida.')
    addAssetDialogVisible.value = false
    const [{ data: caData }, { data: contractData }, assetsData] = await Promise.all([
      contractAssetsApi.listContractAssets(contractId),
      contractsApi.getContract(contractId),
      assetsApi.listAllAssets({ status: 'EnBodega' })
    ])
    contractAssets.value = caData
    contract.value = contractData
    assets.value = assetsData
  } catch (err: any) {
    console.error('ContractDetailView: no se pudo vincular el activo', err)
    ElMessage.error(apiErrorMessage(err, 'No se pudo vincular el activo.'))
  } finally {
    savingAsset.value = false
  }
}

// Finalizar el vínculo exige decidir ahí mismo el destino del activo (Bodega o Dado de baja, con
// motivo) — ver ContractAssetService.EndAsync, backend. El motivo queda en su historial de estados.
function openEndLinkDialog(contractAsset: ContractAssetDto) {
  endingLink.value = contractAsset
  endLinkForm.reason = ''
  endLinkForm.newAssetStatus = 'EnBodega'
  endLinkDialogVisible.value = true
}

async function saveEndLink() {
  if (!endingLink.value) return
  // Dar de baja no tiene vuelta (ningún estado sale de "Dado de baja"): se confirma aparte, porque el diálogo
  // trae "Bodega" preseleccionado y el cambio es un solo clic en el radio.
  if (endLinkForm.newAssetStatus === 'DadoDeBaja') {
    try {
      await ElMessageBox.confirm(
        'Dar de baja el activo es definitivo: no podrá volver a bodega ni instalarse. ¿Continuar?',
        'Confirmar baja',
        { type: 'warning' }
      )
    } catch {
      return // el usuario canceló la confirmación
    }
  }
  savingEndLink.value = true
  try {
    await contractAssetsApi.endContractAsset(contractId, endingLink.value.id, {
      reason: endLinkForm.reason,
      newAssetStatus: endLinkForm.newAssetStatus
    })
    ElMessage.success('Vinculación finalizada.')
    endLinkDialogVisible.value = false
    const [{ data: caData }, { data: contractData }] = await Promise.all([
      contractAssetsApi.listContractAssets(contractId),
      contractsApi.getContract(contractId)
    ])
    contractAssets.value = caData
    contract.value = contractData
  } catch (err: any) {
    console.error('ContractDetailView.saveEndLink failed', err)
    ElMessage.error(err.response?.data?.title ?? 'No se pudo finalizar la vinculación.')
  } finally {
    savingEndLink.value = false
  }
}

function sortByAssetLabel(a: ContractAssetDto, b: ContractAssetDto) {
  const labelOf = (ca: ContractAssetDto) => `${ca.assetBrandName} ${ca.assetModel} ${ca.assetSerialNumber}`
  return labelOf(a).localeCompare(labelOf(b))
}

function goToClient() {
  if (contract.value) {
    router.push({ name: 'client-detail', params: { id: contract.value.clientId } })
  }
}

onMounted(loadAll)
useRealtimeUpdates(['Contract', 'MeterReading'], (e) => { if (e.entity !== 'Contract' || e.action === 'resync' || e.id === contractId) loadAll(true) })
</script>

<template>
  <div v-loading="loading">
    <template v-if="contract">
      <div class="page-header">
        <el-button :icon="ArrowLeft" circle title="Volver a Contratos" @click="router.push({ name: 'contracts' })" />
        <h1>
          Contrato —
          <el-link type="primary" @click="goToClient">{{ contract.clientName }}</el-link>
        </h1>
        <el-select
          :model-value="contract.status"
          style="width: 160px"
          :disabled="changingStatus"
          @change="changeStatus"
        >
          <el-option v-for="s in statusOptions" :key="s" :label="s" :value="s" />
        </el-select>
      </div>

      <el-card class="section-card">
        <template #header>Condiciones</template>
        <el-form :model="form" label-position="top">
          <div class="form-grid">
            <el-form-item label="Fecha inicio">
              <el-date-picker v-model="form.startDate" type="date" style="width: 100%" value-format="YYYY-MM-DD" />
            </el-form-item>
            <el-form-item label="Fecha fin (opcional)">
              <el-date-picker v-model="form.endDate" type="date" style="width: 100%" value-format="YYYY-MM-DD" />
            </el-form-item>
            <el-form-item label="Impresiones incluidas / mes">
              <el-input-number v-model="form.includedPrintsPerMonth" :min="0" style="width: 100%" />
            </el-form-item>
            <el-form-item label="Precio por página extra">
              <el-input-number v-model="form.pricePerExtraPage" :min="0" :precision="2" style="width: 100%" />
            </el-form-item>
          </div>
          <el-form-item label="Notas">
            <el-input v-model="form.notes" type="textarea" :rows="2" />
          </el-form-item>
        </el-form>
        <div class="section-actions">
          <el-button type="primary" :loading="saving" @click="saveContract">Guardar cambios</el-button>
        </div>
      </el-card>

      <el-card class="section-card">
        <template #header>
          <div class="section-card-header">
            <span>Activos vinculados</span>
            <el-button type="primary" size="small" @click="openAddAssetDialog">Vincular activo</el-button>
          </div>
        </template>

        <el-table :data="contractAssets" stripe>
          <el-table-column label="Activo" sortable :sort-method="sortByAssetLabel">
            <template #default="{ row }">{{ row.assetBrandName }} {{ row.assetModel }} — {{ row.assetSerialNumber }}</template>
          </el-table-column>
          <el-table-column label="Área" prop="area" width="120" sortable>
            <template #default="{ row }">{{ row.area ?? '—' }}</template>
          </el-table-column>
          <el-table-column label="Última lectura" prop="lastMeterReading" width="130" sortable>
            <template #default="{ row }">{{ row.lastMeterReading ?? '—' }}</template>
          </el-table-column>
          <el-table-column label="Promedio impresiones/mes" prop="averageMonthlyPrints" width="170" sortable>
            <template #default="{ row }">
              <span v-if="row.averageMonthlyPrints != null">{{ row.averageMonthlyPrints }}</span>
            </template>
          </el-table-column>
          <el-table-column label="Desde" prop="startDate" width="140" sortable>
            <template #default="{ row }">{{ new Date(row.startDate).toLocaleDateString(undefined, { timeZone: 'UTC' }) }}</template>
          </el-table-column>
          <el-table-column label="Hasta" prop="endDate" width="140" sortable>
            <template #default="{ row }">
              <span v-if="row.endDate">{{ new Date(row.endDate).toLocaleDateString(undefined, { timeZone: 'UTC' }) }}</span>
              <el-tag v-else type="success" size="small">Activo</el-tag>
            </template>
          </el-table-column>
          <el-table-column label="" width="160">
            <template #default="{ row }">
              <el-button v-if="!row.endDate" link @click="openEndLinkDialog(row)">Finalizar vínculo</el-button>
            </template>
          </el-table-column>
        </el-table>
      </el-card>
    </template>

    <el-dialog v-model="addAssetDialogVisible" title="Vincular activo" width="420px">
      <el-form :model="addAssetForm" label-position="top">
        <el-form-item label="Activo">
          <el-select v-model="addAssetForm.assetId" style="width: 100%" filterable placeholder="Selecciona un activo en bodega">
            <el-option
              v-for="a in availableAssets"
              :key="a.id"
              :label="`${a.assetBrandName} ${a.model} — ${a.serialNumber}`"
              :value="a.id"
            />
          </el-select>
        </el-form-item>
        <el-form-item label="Sede de destino">
          <el-select v-model="addAssetForm.clientLocationId" style="width: 100%" filterable placeholder="Selecciona una sede">
            <el-option v-for="l in locations" :key="l.id" :label="l.name" :value="l.id" />
          </el-select>
        </el-form-item>
        <p class="dialog-hint">
          El activo quedará "Pendiente de instalar" en esta sede hasta que el técnico confirme la instalación.
        </p>
      </el-form>
      <template #footer>
        <el-button @click="addAssetDialogVisible = false">Cancelar</el-button>
        <el-button type="primary" :loading="savingAsset" @click="saveAddAsset">Guardar</el-button>
      </template>
    </el-dialog>

    <el-dialog v-model="endLinkDialogVisible" title="Finalizar vínculo" width="420px">
      <p v-if="endingLink" class="dialog-hint">
        {{ endingLink.assetBrandName }} {{ endingLink.assetModel }} ({{ endingLink.assetSerialNumber }})
      </p>
      <el-form :model="endLinkForm" label-position="top">
        <el-form-item label="¿Qué pasa con el activo?">
          <el-radio-group v-model="endLinkForm.newAssetStatus">
            <el-radio v-for="s in endLinkStatusOptions" :key="s" :value="s">
              {{ AssetLifecycleStatusLabels[s] }}
            </el-radio>
          </el-radio-group>
        </el-form-item>
        <el-form-item label="Motivo de la finalización">
          <el-input v-model="endLinkForm.reason" type="textarea" :rows="3" maxlength="500" show-word-limit />
        </el-form-item>
        <p class="dialog-hint">El motivo queda guardado en el historial de estados del activo.</p>
      </el-form>
      <template #footer>
        <el-button @click="endLinkDialogVisible = false">Cancelar</el-button>
        <el-button
          type="primary"
          :loading="savingEndLink"
          :disabled="!endLinkForm.reason.trim()"
          @click="saveEndLink"
        >
          Finalizar vínculo
        </el-button>
      </template>
    </el-dialog>
  </div>
</template>

<style scoped>
.page-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  margin-bottom: 1rem;
}

.section-card {
  margin-bottom: 1.5rem;
}

.section-card-header {
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.form-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 0 1rem;
}

.section-actions {
  display: flex;
  justify-content: flex-end;
}

.dialog-hint {
  color: var(--el-text-color-secondary);
  font-size: 0.8rem;
  margin: 0;
}
</style>
