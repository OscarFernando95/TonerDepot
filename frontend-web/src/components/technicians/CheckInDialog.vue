<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { Camera, Location, Monitor, OfficeBuilding } from '@element-plus/icons-vue'
import PhotoPicker from './PhotoPicker.vue'
import CheckoutSection from './CheckoutSection.vue'
import { apiErrorMessage } from '../../utils/apiError'
import type { CheckInTarget } from './checkInTarget'

// Confirmación de check-in, igual para todos los servicios. Nada se registra hasta tocar el botón, y si falla se
// queda abierta con la foto para reintentar.
const props = defineProps<{ target: CheckInTarget | null }>()
const emit = defineEmits<{ (e: 'close'): void }>()

const photo = ref<File | null>(null)
const submitting = ref(false)
const error = ref('')

watch(
  () => props.target,
  () => {
    photo.value = null
    error.value = ''
  }
)

const ready = computed(() => !props.target?.requiresPhoto || !!photo.value)
const place = computed(() => [props.target?.locationName, props.target?.cityName, props.target?.area].filter(Boolean).join(' · '))

async function confirm() {
  if (!props.target || !ready.value || submitting.value) return
  submitting.value = true
  error.value = ''
  try {
    await props.target.submit(photo.value)
    emit('close')
  } catch (err) {
    console.error('Check-in fallido:', err)
    error.value = apiErrorMessage(err, 'No se pudo hacer check-in.')
  } finally {
    submitting.value = false
  }
}
</script>

<template>
  <el-dialog
    :model-value="!!target"
    :title="`Check-in · ${target?.kind ?? ''}`"
    width="min(480px, 94vw)"
    :close-on-click-modal="false"
    :close-on-press-escape="!submitting"
    :show-close="!submitting"
    @update:model-value="emit('close')"
  >
    <template v-if="target">
      <el-alert v-if="target.reopenReason" type="warning" :closable="false" show-icon title="Ticket reabierto" class="ci-alert">
        Faltó: {{ target.reopenReason }}
      </el-alert>

      <CheckoutSection :icon="Monitor" :title="target.title">
        <p v-if="target.serialNumber" class="ci-serial">Serie {{ target.serialNumber }}</p>
        <p class="ci-line"><el-icon><OfficeBuilding /></el-icon>{{ target.clientName }}</p>
        <p v-if="place" class="ci-line"><el-icon><Location /></el-icon>{{ place }}</p>
        <p v-if="target.detail" class="ci-detail">{{ target.detail }}</p>
      </CheckoutSection>

      <CheckoutSection v-if="target.requiresPhoto" :icon="Camera" title="Foto antes de empezar" required :done="!!photo">
        <PhotoPicker v-model="photo" />
      </CheckoutSection>
    </template>

    <template #footer>
      <p class="ci-status" :class="{ 'is-error': error }" aria-live="polite">
        {{ error || (ready ? 'Se registrará la hora y tu ubicación.' : 'Falta: foto antes de empezar.') }}
      </p>
      <el-button type="primary" class="ci-confirm" :loading="submitting" :disabled="!ready" @click="confirm">Confirmar check-in</el-button>
    </template>
  </el-dialog>
</template>

<style scoped>
.ci-alert {
  margin-bottom: 0.9rem;
}

.ci-serial {
  margin: 0 0 0.5rem;
  color: var(--el-text-color-secondary);
  font-size: 0.8rem;
}

.ci-line {
  display: flex;
  align-items: center;
  gap: 0.45rem;
  margin: 0.25rem 0;
}

.ci-detail {
  margin: 0.75rem 0 0;
  padding: 0.6rem 0.75rem;
  border-radius: 10px;
  background: var(--el-fill-color-light);
}

.ci-status {
  margin: 0 0 0.6rem;
  text-align: center;
  font-size: 0.82rem;
  font-weight: 600;
  color: var(--el-text-color-secondary);
}

.ci-status.is-error {
  color: var(--el-color-danger);
}

.ci-confirm {
  width: 100%;
  min-height: 44px;
}
</style>
