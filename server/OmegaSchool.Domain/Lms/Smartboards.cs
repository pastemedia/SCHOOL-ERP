namespace OmegaSchool.Domain.Lms;

public sealed class BoardFile
{
    public Guid Id { get; set; }
    public Guid SchoolId { get; set; }
    public Guid OwnerId { get; set; }
    public string Title { get; set; } = "";
    public string Pages { get; set; } = "";
    public int Revision { get; set; }
    public DateTimeOffset Updated { get; set; }
}

public sealed class ClassroomDisplay
{
    public Guid Id { get; set; }
    public Guid SchoolId { get; set; }
    public string Room { get; set; } = "";
    public string Asset { get; set; } = "";
    public string TokenHash { get; set; } = "";
    public bool Blanked { get; set; }
    public bool Maintenance { get; set; }
    public Guid Version { get; set; }
}
