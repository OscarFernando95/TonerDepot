using Toner.Domain.Common;
using Toner.Domain.Enums;

namespace Toner.Domain.Entities;

// Artículo del catálogo de inventario. No lleva cantidades: el stock sale de sumar sus movimientos por ubicación.
public class InventoryItem : BaseEntity
{
    public string Name { get; set; } = string.Empty;
    public InventoryCategory Category { get; set; }
    public string? Unit { get; set; }

    // Solo para Revelador: gramos que trae cada bolsa. El saldo del ítem se guarda y se descuenta en gramos; este valor
    // convierte las compras (bolsas) a gramos y permite mostrar el saldo como bolsas.
    public int? GramsPerBag { get; set; }

    // Costo por unidad, opcional: alimenta el costo por página del BI.
    public decimal? UnitCost { get; set; }

    // Debajo o igual a este saldo (en cualquier ubicación) se marca como stock bajo. 0 = sin alerta.
    public int MinimumStock { get; set; }

    // Un ítem con movimientos no se borra: se desactiva para que deje de ofrecerse.
    public bool IsActive { get; set; } = true;

    // Sirve para cualquier equipo. Si es false, solo se ofrece en los modelos de InventoryItemModel o cuyo kit lo incluye.
    public bool IsUniversal { get; set; }
}

// Modelo de equipo con el que es compatible un ítem (un tóner o repuesto puede servir para varios).
public class InventoryItemModel : BaseEntity
{
    public Guid InventoryItemId { get; set; }
    public InventoryItem InventoryItem { get; set; } = null!;

    public Guid AssetModelId { get; set; }
    public AssetModel AssetModel { get; set; } = null!;
}
