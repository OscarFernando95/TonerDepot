// Fusiona las recargas de una vista. Un solo guardado avisa por varios recursos (ticket, visita, técnico, lectura…):
// con una carga en curso, las siguientes se juntan en UNA sola repetición que pide la unión de lo que pidió cada una.
// Quien espera la promesa recibe siempre datos pedidos después de su llamada.
export function useCoalescedLoad<K>(all: readonly K[], run: (parts: ReadonlySet<K>, silent: boolean) => Promise<void>) {
  let running: Promise<void> | null = null
  let queued: Promise<void> | null = null
  let queuedSilent = true
  const queuedParts = new Set<K>()

  function load(silent = false, parts: readonly K[] = all): Promise<void> {
    if (!running) {
      running = run(new Set(parts), silent).finally(() => {
        running = null
      })
      return running
    }

    // Si alguna de las llamadas en espera quiere el indicador de carga, la repetición lo muestra.
    queuedSilent = queuedSilent && silent
    for (const part of parts) queuedParts.add(part)
    queued ??= running
      .catch(() => {}) // el error ya lo recibió quien pidió esa carga
      .then(() => {
        const nextSilent = queuedSilent
        const nextParts = [...queuedParts]
        queued = null
        queuedSilent = true
        queuedParts.clear()
        return load(nextSilent, nextParts)
      })
    return queued
  }

  return load
}
