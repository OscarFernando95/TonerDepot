<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import * as ticketsApi from '../../api/tickets'
import * as clientLocationsApi from '../../api/clientLocations'
import * as assetsApi from '../../api/assets'
import { useAuthStore } from '../../stores/auth'
import { apiErrorMessage } from '../../utils/apiError'
import { ServiceTicketPriorities, type AssetDto, type ClientLocationDto, type ServiceTicketPriorityName } from '../../api/types'

// "Reportar ticket" del usuario Cliente. Es el mismo flujo de la app (TicketCreateSheet): se abre encima de la pantalla en la
// que estás (Inicio o Tickets), pide Sede, Área, Equipo, Descripción y Prioridad, "Reportar" solo se habilita con sede y
// descripción, y los errores del servidor se muestran tal cual dentro del formulario. El personal usa el formulario de la
// lista de tickets, que además elige el cliente.
const emit = defineEmits<{ created: [] }>()

const auth = useAuthStore()

const visible = ref(false)
const loadingOptions = ref(false)
const loadError = ref('')
const submitting = ref(false)
const submitError = ref('')

const locations = ref<ClientLocationDto[]>([])
const assets = ref<AssetDto[]>([])
const selectedArea = ref('')

const priorityOptions = Object.values(ServiceTicketPriorities)

const form = reactive({
  clientLocationId: '',
  assetId: '',
  description: '',
  priority: ServiceTicketPriorities.Media as ServiceTicketPriorityName
})

const areasAtLocation = computed(() =>
  [...new Set(assets.value.map((a) => a.area).filter((a): a is string => !!a))].sort((a, b) => a.localeCompare(b, 'es'))
)
const assetsAtLocation = computed(() =>
  selectedArea.value ? assets.value.filter((a) => a.area === selectedArea.value) : assets.value
)
const canSubmit = computed(() => !!form.clientLocationId && !!form.description.trim() && !submitting.value)

function assetOptionLabel(a: AssetDto) {
  return `${a.assetBrandName} ${a.model} — ${a.serialNumber}`
}

function locationLabel(l: ClientLocationDto) {
  return l.cityName ? `${l.name} — ${l.cityName}` : l.name
}

async function open() {
  form.clientLocationId = ''
  form.assetId = ''
  form.description = ''
  form.priority = ServiceTicketPriorities.Media
  selectedArea.value = ''
  assets.value = []
  locations.value = []
  loadError.value = ''
  submitError.value = ''
  visible.value = true

  const clientId = auth.user?.clientId
  if (!clientId) {
    loadError.value = 'Tu usuario no tiene un cliente asociado.'
    return
  }

  loadingOptions.value = true
  try {
    locations.value = (await clientLocationsApi.listClientLocations(clientId)).data
  } catch (err) {
    console.error('ClientTicketDialog: no se pudieron cargar las sedes', err)
    loadError.value = apiErrorMessage(err, 'No se pudieron cargar tus sedes.')
  } finally {
    loadingOptions.value = false
  }
}

// Los equipos se piden por sede, en el servidor; elegir otra sede limpia el área y el equipo.
watch(
  () => form.clientLocationId,
  async (locationId) => {
    form.assetId = ''
    selectedArea.value = ''
    assets.value = []
    if (!locationId) return
    try {
      assets.value = await assetsApi.listAllAssets({ clientLocationId: locationId })
    } catch (err) {
      console.error('ClientTicketDialog: no se pudieron cargar los equipos de la sede', err)
      submitError.value = apiErrorMessage(err, 'No se pudieron cargar los equipos de la sede.')
    }
  }
)
watch(selectedArea, () => {
  form.assetId = ''
})

async function submit() {
  if (!canSubmit.value) return
  submitting.value = true
  submitError.value = ''
  try {
    await ticketsApi.createTicket({
      clientLocationId: form.clientLocationId,
      assetId: form.assetId || null,
      description: form.description.trim(),
      priority: form.priority
    })
    visible.value = false
    emit('created')
  } catch (err) {
    console.error('ClientTicketDialog: no se pudo reportar el ticket', err)
    submitError.value = apiErrorMessage(err, 'No se pudo reportar el ticket.')
  } finally {
    submitting.value = false
  }
}

defineExpose({ open })
</script>

<template>
  <el-dialog v-model="visible" title="Reportar ticket" width="560px" :close-on-click-modal="!submitting">
    <div v-if="loadingOptions" v-loading="true" class="state-box" />
    <p v-else-if="loadError" class="state-box state-error" role="alert">{{ loadError }}</p>
    <el-form v-else label-position="top" @submit.prevent="submit">
      <el-form-item label="Sede *">
        <el-select v-model="form.clientLocationId" style="width: 100%" placeholder="Selecciona una sede">
          <el-option v-for="l in locations" :key="l.id" :label="locationLabel(l)" :value="l.id" />
        </el-select>
      </el-form-item>
      <el-form-item label="Área (opcional)">
        <el-select
          v-model="selectedArea"
          style="width: 100%"
          clearable
          placeholder="Todas las áreas"
          :disabled="!form.clientLocationId || areasAtLocation.length === 0"
        >
          <el-option v-for="area in areasAtLocation" :key="area" :label="area" :value="area" />
        </el-select>
      </el-form-item>
      <el-form-item label="Equipo (opcional)">
        <el-select
          v-model="form.assetId"
          style="width: 100%"
          filterable
          clearable
          placeholder="Equipo no catalogado / otro"
          :disabled="!form.clientLocationId"
        >
          <el-option v-for="a in assetsAtLocation" :key="a.id" :label="assetOptionLabel(a)" :value="a.id" />
        </el-select>
      </el-form-item>
      <el-form-item label="Descripción del problema *">
        <el-input v-model="form.description" type="textarea" :rows="4" maxlength="2000" show-word-limit />
      </el-form-item>
      <el-form-item label="Prioridad">
        <el-select v-model="form.priority" style="width: 100%">
          <el-option v-for="p in priorityOptions" :key="p" :label="p" :value="p" />
        </el-select>
      </el-form-item>
      <p v-if="submitError" class="state-error" role="alert">{{ submitError }}</p>
    </el-form>
    <template #footer>
      <el-button :disabled="submitting" @click="visible = false">Cancelar</el-button>
      <el-button type="primary" :loading="submitting" :disabled="!canSubmit || !!loadError || loadingOptions" @click="submit">
        Reportar
      </el-button>
    </template>
  </el-dialog>
</template>

<style scoped>
.state-box {
  min-height: 120px;
}
.state-error {
  color: var(--el-color-danger);
  margin: 0.5rem 0 0;
}
</style>
