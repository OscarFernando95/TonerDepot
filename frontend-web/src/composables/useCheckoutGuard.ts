// Protege el check-out del técnico: salir de la página con el formulario lleno pide confirmación, y las fotos que ya se
// subieron en un intento fallido se reutilizan en el siguiente (las fotos solo cuentan cuando el check-out se registra).
import { onBeforeUnmount, onMounted, type Ref } from 'vue'
import { onBeforeRouteLeave } from 'vue-router'
import { ElMessageBox } from 'element-plus'

export function useCheckoutLeaveGuard(dirty: Ref<boolean>) {
  onBeforeRouteLeave(async () => {
    if (!dirty.value) return true
    try {
      await ElMessageBox.confirm(
        'Perderás lo que ya llenaste: comentarios, fotos, firma y piezas. La visita seguirá abierta.',
        '¿Salir del check-out?',
        { confirmButtonText: 'Salir', cancelButtonText: 'Seguir aquí', type: 'warning' }
      )
      return true
    } catch {
      return false
    }
  })

  // Cerrar la pestaña o recargar: el navegador pregunta por su cuenta.
  const beforeUnload = (event: BeforeUnloadEvent) => {
    if (!dirty.value) return
    event.preventDefault()
    event.returnValue = ''
  }
  onMounted(() => window.addEventListener('beforeunload', beforeUnload))
  onBeforeUnmount(() => window.removeEventListener('beforeunload', beforeUnload))
}

// Una subida por archivo: si el mismo File ya se subió (intento anterior que falló después), se devuelve su resultado.
export function createUploadCache<T>() {
  const cache = new Map<File, T>()
  return {
    async once(file: File, upload: () => Promise<T>): Promise<T> {
      const cached = cache.get(file)
      if (cached) return cached
      const result = await upload()
      cache.set(file, result)
      return result
    },
    clear: () => cache.clear()
  }
}
