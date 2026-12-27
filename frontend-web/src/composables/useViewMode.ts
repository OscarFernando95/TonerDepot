import { ref, watch } from 'vue'

export type ViewMode = 'cards' | 'list'

// Tarjetas o lista, recordado por pantalla. Sin almacenamiento disponible (modo privado) simplemente no se recuerda.
export function useViewMode(screen: string) {
  const key = `toner.view.${screen}`
  let saved: string | null = null
  try {
    saved = localStorage.getItem(key)
  } catch (err) {
    console.error('useViewMode: no se pudo leer la preferencia', err)
  }
  const viewMode = ref<ViewMode>(saved === 'list' ? 'list' : 'cards')
  watch(viewMode, (value) => {
    try {
      localStorage.setItem(key, value)
    } catch (err) {
      console.error('useViewMode: no se pudo guardar la preferencia', err)
    }
  })
  return viewMode
}
