<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import { isSignatureEmpty, type SignaturePoint } from '../../composables/useSignature'

// Firma del cliente en pantalla (touch o mouse). Los trazos se guardan en px CSS y se redibujan al cambiar el
// tamaño, así la firma sobrevive a rotar el celular o redimensionar la ventana.
const emit = defineEmits<{ (e: 'update:signed', value: boolean): void }>()

const LINE_WIDTH = 2.5
const INK = '#111827'

const canvas = ref<HTMLCanvasElement | null>(null)
const strokes: SignaturePoint[][] = []
let current: SignaturePoint[] | null = null
let activePointer: number | null = null
let observer: ResizeObserver | null = null
let lastSigned = false

function ctx() {
  return canvas.value?.getContext('2d') ?? null
}

function drawStroke(c: CanvasRenderingContext2D, stroke: SignaturePoint[]) {
  if (stroke.length === 0) return
  if (stroke.length < 3) {
    // Un punto (o un segmento corto): se dibuja como punto/línea simple.
    c.beginPath()
    c.moveTo(stroke[0].x, stroke[0].y)
    if (stroke.length === 1) c.lineTo(stroke[0].x + 0.01, stroke[0].y)
    else c.lineTo(stroke[1].x, stroke[1].y)
    c.stroke()
    return
  }
  // Curvas cuadráticas entre puntos medios: suaviza el temblor del dedo.
  c.beginPath()
  c.moveTo(stroke[0].x, stroke[0].y)
  for (let i = 1; i < stroke.length - 1; i++) {
    const midX = (stroke[i].x + stroke[i + 1].x) / 2
    const midY = (stroke[i].y + stroke[i + 1].y) / 2
    c.quadraticCurveTo(stroke[i].x, stroke[i].y, midX, midY)
  }
  const last = stroke[stroke.length - 1]
  c.lineTo(last.x, last.y)
  c.stroke()
}

function redraw() {
  const el = canvas.value
  const c = ctx()
  if (!el || !c) return
  const dpr = window.devicePixelRatio || 1
  c.setTransform(dpr, 0, 0, dpr, 0, 0)
  // Fondo blanco opaco: el PNG no debe quedar transparente (se vería negro sobre fondos oscuros).
  c.fillStyle = '#ffffff'
  c.fillRect(0, 0, el.width / dpr, el.height / dpr)
  c.strokeStyle = INK
  c.lineWidth = LINE_WIDTH
  c.lineCap = 'round'
  c.lineJoin = 'round'
  for (const s of strokes) drawStroke(c, s)
  if (current) drawStroke(c, current)
}

function resize() {
  const el = canvas.value
  if (!el) return
  const dpr = window.devicePixelRatio || 1
  const rect = el.getBoundingClientRect()
  if (rect.width === 0 || rect.height === 0) return
  const w = Math.round(rect.width * dpr)
  const h = Math.round(rect.height * dpr)
  if (el.width !== w || el.height !== h) {
    el.width = w
    el.height = h
  }
  redraw()
}

function pointFrom(e: PointerEvent): SignaturePoint {
  const rect = canvas.value!.getBoundingClientRect()
  return { x: e.clientX - rect.left, y: e.clientY - rect.top }
}

function notify() {
  const signed = !isSignatureEmpty(strokes)
  if (signed !== lastSigned) {
    lastSigned = signed
    emit('update:signed', signed)
  }
}

function onDown(e: PointerEvent) {
  if (activePointer !== null) return
  if (e.pointerType === 'mouse' && e.button !== 0) return
  activePointer = e.pointerId
  canvas.value?.setPointerCapture(e.pointerId)
  current = [pointFrom(e)]
  redraw()
}

function onMove(e: PointerEvent) {
  if (!current || e.pointerId !== activePointer) return
  // getCoalescedEvents da más puntos por frame y trazos más fieles en pantallas táctiles.
  const events = e.getCoalescedEvents?.() ?? []
  for (const ev of events.length ? events : [e]) current.push(pointFrom(ev))
  redraw()
}

function onUp(e: PointerEvent) {
  if (!current || e.pointerId !== activePointer) return
  strokes.push(current)
  current = null
  activePointer = null
  redraw()
  notify()
}

function clear() {
  strokes.length = 0
  current = null
  activePointer = null
  redraw()
  notify()
}

function isEmpty() {
  return isSignatureEmpty(strokes)
}

// Exporta la firma como PNG; null si está vacía o el navegador no pudo generar la imagen.
function toFile(): Promise<File | null> {
  const el = canvas.value
  if (!el || isEmpty()) return Promise.resolve(null)
  return new Promise((resolve) => {
    el.toBlob((blob) => resolve(blob ? new File([blob], 'firma.png', { type: 'image/png' }) : null), 'image/png')
  })
}

onMounted(() => {
  resize()
  observer = new ResizeObserver(resize)
  observer.observe(canvas.value!)
})
onBeforeUnmount(() => {
  observer?.disconnect()
  // Al desmontarse (p. ej. al pasar a "solo pausar") la firma se pierde: el padre no debe seguir creyéndola lista.
  if (lastSigned) emit('update:signed', false)
})

defineExpose({ clear, isEmpty, toFile })
</script>

<template>
  <div class="signature-pad">
    <canvas
      ref="canvas"
      class="surface"
      aria-label="Área de firma del cliente"
      @pointerdown.prevent="onDown"
      @pointermove.prevent="onMove"
      @pointerup="onUp"
      @pointercancel="onUp"
    />
    <div class="actions">
      <span class="hint">Pide al cliente que firme dentro del recuadro.</span>
      <el-button size="small" @click="clear">Limpiar</el-button>
    </div>
  </div>
</template>

<style scoped>
.signature-pad {
  width: 100%;
}

.surface {
  display: block;
  width: 100%;
  height: 200px;
  background: #ffffff;
  border: 1px solid var(--el-border-color);
  border-radius: 8px;
  cursor: crosshair;
  /* Sin esto el navegador interpreta el trazo como scroll/zoom en pantallas táctiles. */
  touch-action: none;
  user-select: none;
}

.actions {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.75rem;
  margin-top: 0.5rem;
}

.hint {
  color: var(--el-text-color-secondary);
  font-size: 0.8rem;
}
</style>
