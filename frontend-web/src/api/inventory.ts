import { http } from './http'
import { getPaged } from './paging'

export type InventoryCategory = 'ConsumibleBase' | 'Repuesto' | 'Toner' | 'Revelador'

export const InventoryCategoryLabels: Record<InventoryCategory, string> = {
  ConsumibleBase: 'Consumible base',
  Repuesto: 'Repuesto',
  Toner: 'Tóner',
  Revelador: 'Revelador (gramos)'
}

export const InventoryCategories = Object.keys(InventoryCategoryLabels) as InventoryCategory[]

export interface InventoryItemDto {
  id: string
  name: string
  category: InventoryCategory
  unit: string | null
  // Solo Revelador: gramos por bolsa. Su saldo, mínimo y kit se expresan en gramos.
  gramsPerBag: number | null
  unitCost: number | null
  minimumStock: number
  isActive: boolean
  isUniversal: boolean
  compatibleModelIds: string[]
  // No es universal, no tiene modelos ni está en un kit: no aparece en ningún equipo catalogado.
  needsCompatibility: boolean
}

export interface CompatibilityModelDto {
  id: string
  name: string
  brandId: string
  brandName: string
}

export function listCompatibilityModels() {
  return http.get<CompatibilityModelDto[]>('/inventory/compatibility-models')
}

export interface InventoryItemRequest {
  isUniversal?: boolean
  compatibleModelIds?: string[]
  name: string
  category: InventoryCategory
  unit?: string | null
  gramsPerBag?: number | null
  unitCost?: number | null
  minimumStock: number
  isActive?: boolean
}

export interface InventoryLocationDto {
  id: string
  kind: 'Principal' | 'Zona'
  name: string
  zoneId: string | null
  address: string | null
  cityId: string | null
  cityName: string | null
}

export interface StockRowDto {
  itemId: string
  itemName: string
  category: InventoryCategory
  locationId: string
  locationName: string
  quantity: number
  gramsPerBag: number | null
  minimumStock: number
  isLow: boolean
}

export interface InventoryMovementDto {
  id: string
  itemId: string
  itemName: string
  locationId: string
  locationName: string
  type: 'Entrada' | 'TraspasoSalida' | 'TraspasoEntrada' | 'Consumo' | 'Ajuste'
  delta: number
  gramsPerBag: number | null
  notes: string | null
  // A dónde fue o de dónde vino: ticket, cliente, equipo, contador u otra ubicación.
  detail: string | null
  createdByUserName: string | null
  occurredAt: string
}

export const MovementTypeLabels: Record<InventoryMovementDto['type'], string> = {
  Entrada: 'Entrada',
  TraspasoSalida: 'Traspaso (sale)',
  TraspasoEntrada: 'Traspaso (entra)',
  Consumo: 'Consumo',
  Ajuste: 'Ajuste'
}

export interface BaseKitItemDto {
  itemId: string
  itemName: string
  category: InventoryCategory
  groupName: string
  // Para un Revelador son gramos por cambio.
  quantity: number
  gramsPerBag: number | null
}

export interface ModelKitItemDto extends BaseKitItemDto {
  source: 'Marca' | 'Modelo'
  excluded: boolean
}

export interface ModelKitOverride {
  itemId: string
  excluded: boolean
  groupName?: string | null
  quantity?: number | null
}

export function listItems(params: { search?: string; category?: string; activeOnly?: boolean; modelId?: string; page?: number; pageSize?: number }) {
  return getPaged<InventoryItemDto>('/inventory/items', params as never)
}

export function createItem(request: InventoryItemRequest) {
  return http.post<InventoryItemDto>('/inventory/items', request)
}

export function updateItem(id: string, request: InventoryItemRequest) {
  return http.put<InventoryItemDto>(`/inventory/items/${id}`, request)
}

export function listLocations() {
  return http.get<InventoryLocationDto[]>('/inventory/locations')
}

export function updateMainLocation(request: { name: string; address?: string | null; cityId?: string | null }) {
  return http.put<InventoryLocationDto>('/inventory/locations/main', request)
}

export function listStock(params: { locationId?: string; itemId?: string; category?: string; onlyLow?: boolean; modelId?: string; search?: string; page?: number; pageSize?: number }) {
  return getPaged<StockRowDto>('/inventory/stock', params as never)
}

export function listMovements(params: { locationId?: string; itemId?: string; search?: string; cursor?: string; pageSize?: number }) {
  return getPaged<InventoryMovementDto>('/inventory/movements', params as never)
}

// Lo que ve un técnico (solo lectura): las bodegas de sus zonas.
export function listMyZoneLocations() {
  return http.get<InventoryLocationDto[]>('/inventory/my-zone/locations')
}

export function listMyZoneStock(params: { locationId?: string; search?: string; page?: number; pageSize?: number }) {
  return getPaged<StockRowDto>('/inventory/my-zone/stock', params as never)
}

// consumption: true = en qué se gastó; false = traspasos, entradas y ajustes.
export function listMyZoneMovements(params: { locationId?: string; consumption: boolean; search?: string; cursor?: string; pageSize?: number }) {
  return getPaged<InventoryMovementDto>('/inventory/my-zone/movements', params as never)
}

export function registerEntry(request: { locationId: string; itemId: string; quantity: number; notes?: string | null }) {
  return http.post<InventoryMovementDto>('/inventory/entries', request)
}

export function transfer(request: { fromLocationId: string; toLocationId: string; items: { itemId: string; quantity: number }[]; notes?: string | null }) {
  return http.post<InventoryMovementDto[]>('/inventory/transfers', request)
}

export function adjust(request: { locationId: string; itemId: string; delta: number; notes: string }) {
  return http.post<InventoryMovementDto>('/inventory/adjustments', request)
}

export function getBrandKit(brandId: string) {
  return http.get<BaseKitItemDto[]>(`/asset-brands/${brandId}/base-items`)
}

export function setBrandKit(brandId: string, items: { itemId: string; groupName: string; quantity: number }[]) {
  return http.put<BaseKitItemDto[]>(`/asset-brands/${brandId}/base-items`, { items })
}

export function getModelKit(brandId: string, modelId: string) {
  return http.get<ModelKitItemDto[]>(`/asset-brands/${brandId}/models/${modelId}/base-items`)
}

export function setModelKit(brandId: string, modelId: string, overrides: ModelKitOverride[]) {
  return http.put<ModelKitItemDto[]>(`/asset-brands/${brandId}/models/${modelId}/base-items`, { overrides })
}

// ── Inventario en la visita y tóner por máquina ───────────────────────────────────────────────────

export interface VisitKitItemDto {
  itemId: string
  itemName: string
  category: InventoryCategory
  groupName: string
  quantity: number
  // Saldo en la ubicación de inventario de la zona del equipo (gramos si es Revelador).
  stock: number
  gramsPerBag: number | null
  // Solo true para técnicos: puede pedirlo (stock bajo el mínimo) / ya lo pidió y sigue sin atender.
  canRequest: boolean
  requested: boolean
}

export interface VisitKitDto {
  assetId: string | null
  locationId: string
  locationName: string
  // El municipio del equipo no tiene zona (o no está catalogado): se descuenta de la bodega principal.
  usesMainWarehouse: boolean
  items: VisitKitItemDto[]
}

export interface PartOptionDto {
  itemId: string
  name: string
  category: InventoryCategory
  unit: string | null
  stock: number
  canRequest: boolean
  requested: boolean
}

export interface PartRequestDto {
  id: string
  technicianId: string
  technicianName: string
  itemId: string
  itemName: string
  locationName: string
  stockAtRequest: number
  createdAt: string
}

export interface TonerEntryDto {
  movementId: string
  itemId: string
  itemName: string
  quantity: number
  occurredAt: string
  counterValue: number | null
  notes: string | null
  registeredBy: string | null
  stockWarning: string | null
}

// clientLocationId es el respaldo cuando no hay assetId (ticket de equipo no catalogado): resuelve el
// saldo por la zona de esa sede en vez de caer directo a la bodega principal — ver
// InventoryConsumptionService.ResolveSourceAsync, backend.
export function getVisitKit(assetId?: string | null, clientLocationId?: string | null) {
  return http.get<VisitKitDto>('/inventory/kit', {
    params: { assetId: assetId || undefined, clientLocationId: clientLocationId || undefined }
  })
}

export function searchParts(params: {
  assetId?: string | null
  clientLocationId?: string | null
  search?: string
  category?: InventoryCategory
  pageSize?: number
}) {
  return getPaged<PartOptionDto>('/inventory/parts', {
    ...params,
    assetId: params.assetId || undefined,
    clientLocationId: params.clientLocationId || undefined
  } as never)
}

// assetId / clientLocationId: los mismos con los que se pidió el saldo, para que el servidor mire la misma ubicación.
export function createPartRequest(request: { itemId: string; assetId?: string | null; clientLocationId?: string | null; inventoryLocationId?: string | null }) {
  return http.post<PartRequestDto>('/inventory/part-requests', {
    itemId: request.itemId,
    inventoryLocationId: request.inventoryLocationId || undefined,
    assetId: request.assetId || undefined,
    clientLocationId: request.clientLocationId || undefined
  })
}

export function listPartRequests(params: { page?: number; pageSize?: number }) {
  return getPaged<PartRequestDto>('/inventory/part-requests', params)
}

export function attendPartRequest(id: string) {
  return http.post<void>(`/inventory/part-requests/${id}/attend`)
}

export function registerToner(request: {
  assetId: string
  itemId: string
  quantity: number
  occurredAt?: string | null
  deliveredToUser: boolean
  counterValue?: number | null
  notes?: string | null
}) {
  return http.post<TonerEntryDto>('/inventory/toner', request)
}

export function listToner(assetId: string, params?: { from?: string; to?: string; cursor?: string; pageSize?: number }) {
  return getPaged<TonerEntryDto>(`/inventory/toner/assets/${assetId}`, params as never)
}
