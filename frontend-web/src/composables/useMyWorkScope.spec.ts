import { describe, expect, it } from 'vitest'
import { MY_WORK_PARTS, myWorkPartsFor } from './useMyWorkScope'

describe('myWorkPartsFor', () => {
  it('un aviso de ticket no vuelve a pedir órdenes, instalaciones ni cronogramas', () => {
    expect(myWorkPartsFor({ entity: 'Ticket', action: 'updated' })).toEqual(['status', 'tickets', 'coverageTickets', 'machineTickets'])
  })

  it('pide todo al reconectar o ante un aviso que puede cambiar cualquier cosa', () => {
    expect(myWorkPartsFor({ entity: 'Ticket', action: 'resync' })).toEqual(MY_WORK_PARTS)
    for (const entity of ['Zone', 'Technician', 'Asset', 'TechnicianAsset', 'Otro']) {
      expect(myWorkPartsFor({ entity, action: 'updated' })).toEqual(MY_WORK_PARTS)
    }
  })
})
