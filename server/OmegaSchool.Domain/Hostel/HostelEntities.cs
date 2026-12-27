using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Hostel;

public class HostelBuilding : AuditableEntity
{
    public string Name { get; set; } = string.Empty;
    public string GenderCategory { get; set; } = "Mixed";
    public ICollection<HostelRoom> Rooms { get; set; } = [];
}

public class HostelRoom : AuditableEntity
{
    public Guid BuildingId { get; set; }
    public string RoomNumber { get; set; } = string.Empty;
    public int BedCapacity { get; set; } = 4;
    public decimal MonthlyFee { get; set; }
}

public class HostelAllocation : AuditableEntity
{
    public Guid RoomId { get; set; }
    public Guid StudentId { get; set; }
    public int BedNumber { get; set; }
    public DateOnly CheckInDate { get; set; } = DateOnly.FromDateTime(DateTime.UtcNow);
    public DateOnly? CheckOutDate { get; set; }
    public bool IsActive { get; set; } = true;
}
