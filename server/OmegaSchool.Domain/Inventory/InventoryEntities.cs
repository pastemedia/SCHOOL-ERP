using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Inventory;

public enum StockMovementType
{
    Receipt = 0,
    Issue = 1,
    AdjustmentPlus = 2,
    AdjustmentMinus = 3
}

public enum PurchaseRequestStatus
{
    Pending = 0,
    Approved = 1,
    Rejected = 2,
    Received = 3
}

public class InventoryLocation : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
}

public class InventoryItem : AuditableEntity
{
    public string Sku { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string Unit { get; set; } = "pcs";
    public decimal UnitCost { get; set; }
    public decimal QuantityOnHand { get; set; }
    public decimal ReorderLevel { get; set; } = 5;

    public StockMovement ApplyMovement(StockMovementType type, decimal quantity, Guid actorId, string? reason = null, Guid? locationId = null)
    {
        var qty = Money.Positive(quantity, "Movement quantity").Amount;
        var delta = type is StockMovementType.Receipt or StockMovementType.AdjustmentPlus ? qty : -qty;
        var nextQty = decimal.Round(QuantityOnHand + delta, 2, MidpointRounding.AwayFromZero);

        if (nextQty < 0m)
        {
            throw DomainException.Validation($"Insufficient stock for '{Name}' ({Sku}): on hand={QuantityOnHand:F2}, requested issue={qty:F2}.");
        }

        QuantityOnHand = nextQty;
        UpdatedBy = actorId;
        UpdatedAtUtc = DateTimeOffset.UtcNow;

        return new StockMovement
        {
            SchoolId = SchoolId,
            ItemId = Id,
            LocationId = locationId,
            MovementType = type,
            Quantity = qty,
            BalanceAfter = QuantityOnHand,
            Reason = reason,
            OccurredAtUtc = DateTimeOffset.UtcNow,
            CreatedBy = actorId,
            UpdatedBy = actorId
        };
    }
}

public class StockMovement : AuditableEntity
{
    public Guid ItemId { get; set; }
    public Guid? LocationId { get; set; }
    public StockMovementType MovementType { get; set; }
    public decimal Quantity { get; set; }
    public decimal BalanceAfter { get; set; }
    public string? Reason { get; set; }
    public DateTimeOffset OccurredAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class PurchaseRequest : AuditableEntity
{
    public Guid ItemId { get; set; }
    public decimal RequestedQuantity { get; set; }
    public decimal ReceivedQuantity { get; set; }
    public string? SupplierInvoice { get; set; }
    public decimal EstimatedTotalCost { get; set; }
    public string Reason { get; set; } = string.Empty;
    public PurchaseRequestStatus Status { get; set; } = PurchaseRequestStatus.Pending;
    public Guid RequestedByUserId { get; set; }
    public Guid? ApprovedByUserId { get; set; }
    public DateTimeOffset? DecidedAtUtc { get; set; }
}
