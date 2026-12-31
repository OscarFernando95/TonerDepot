// Fusiona recargas completas de una vista. Un solo guardado avisa por varios recursos (ticket, visita, técnico,
// lectura…) y cada aviso pedía recargar todo: con una carga en curso, las siguientes se juntan en UNA sola repetición.
// Quien espera la promesa recibe siempre datos pedidos después de su llamada.
export function useCoalescedLoad(run: (silent: boolean) => Promise<void>) {
  let running: Promise<void> | null = null
  let queued: Promise<void> | null = null
  let queuedSilent = true

  function load(silent = false): Promise<void> {
    if (!running) {
      running = run(silent).finally(() => {
        running = null
      })
      return running
    }

    // Si alguna de las llamadas en espera quiere el indicador de carga, la repetición lo muestra.
    queuedSilent = queuedSilent && silent
    queued ??= running
      .catch(() => {}) // el error ya lo recibió quien pidió esa carga
      .then(() => {
        const next = queuedSilent
        queued = null
        queuedSilent = true
        return load(next)
      })
    return queued
  }

  return load
}
