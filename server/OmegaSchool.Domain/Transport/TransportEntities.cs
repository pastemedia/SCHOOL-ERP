using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Transport;

public class TransportRoute : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public decimal MonthlyFee { get; set; }
    public bool IsActive { get; set; } = true;
    public ICollection<TransportStop> Stops { get; set; } = [];
}

public class TransportStop : AuditableEntity
{
    public Guid RouteId { get; set; }
    public string Name { get; set; } = string.Empty;
    public int StopOrder { get; set; }
    public TimeOnly? PickupTime { get; set; }
}

public class TransportVehicle : AuditableEntity
{
    public string RegistrationNumber { get; set; } = string.Empty;
    public int SeatCapacity { get; set; } = 30;
    public string? DriverName { get; set; }
    public string? DriverPhone { get; set; }
    public Guid? RouteId { get; set; }
    public bool IsActive { get; set; } = true;
}

public class TransportAssignment : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Guid VehicleId { get; set; }
    public Guid RouteId { get; set; }
    public Guid? StopId { get; set; }
    public DateOnly StartDate { get; set; } = DateOnly.FromDateTime(DateTime.UtcNow);
    public DateOnly? EndDate { get; set; }
    public bool IsActive { get; set; } = true;
}
