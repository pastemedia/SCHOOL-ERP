using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.School;

public sealed class Campus : AuditableEntity
{
    public string Name { get; set; } = "";
    public string Address { get; set; } = "";
}

public sealed class CampusVisit : AuditableEntity
{
    public Guid CampusId { get; set; }
    public string Visitor { get; set; } = "";
    public string Purpose { get; set; } = "";
    public string Host { get; set; } = "";
    public DateTimeOffset? CheckedOutAtUtc { get; set; }
}

public sealed class StudentCase : AuditableEntity
{
    public Guid StudentId { get; set; }
    public string Category { get; set; } = "";
    public string Notes { get; set; } = "";
    public string? Resolution { get; set; }
    public DateTimeOffset? ResolvedAtUtc { get; set; }
}

public sealed class StaffPresence : AuditableEntity
{
    public Guid EmployeeId { get; set; }
    public DateOnly Day { get; set; }
    public string Status { get; set; } = "";
}

public sealed class CampusAsset : AuditableEntity
{
    public Guid CampusId { get; set; }
    public string AssetTag { get; set; } = "";
    public string Name { get; set; } = "";
    public string Location { get; set; } = "";
    public Guid? CustodianId { get; set; }
    public DateTimeOffset? RetiredAtUtc { get; set; }
}
