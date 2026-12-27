// Lo que el técnico confirma antes de abrir una visita.
export interface CheckInTarget {
  kind: 'Ticket' | 'Mantenimiento' | 'Instalación'
  title: string
  clientName: string
  serialNumber?: string | null
  locationName?: string | null
  cityName?: string | null
  area?: string | null
  detail?: string | null
  reopenReason?: string | null
  requiresPhoto: boolean
  // Registra el check-in; si falla lanza y la ventana se queda abierta para reintentar.
  submit: (photo: File | null) => Promise<void>
}
