namespace OmegaSchool.Domain.Lms;

public sealed class BoardFile
{
    public bool Archived { get; set; }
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
    public Guid? SectionId { get; set; }
    public DateTimeOffset? Expires { get; set; }
    public string Model { get; set; } = "";
    public string ServiceNotes { get; set; } = "";
    public Guid Id { get; set; }
    public Guid SchoolId { get; set; }
    public string Room { get; set; } = "";
    public string Asset { get; set; } = "";
    public string TokenHash { get; set; } = "";
    public bool Blanked { get; set; }
    public bool Maintenance { get; set; }
    public Guid Version { get; set; }
}

public sealed class BoardRevision
{
    public Guid FileId { get; set; }
    public int Revision { get; set; }
    public string Title { get; set; } = "";
    public string Pages { get; set; } = "";
    public DateTimeOffset Updated { get; set; }
}
