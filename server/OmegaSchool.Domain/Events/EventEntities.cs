using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Events;

public class SchoolEvent : AuditableEntity
{
    public string Title { get; set; } = string.Empty;
    public string Category { get; set; } = "Activity"; // Holiday, Exam, Activity, Meeting
    public string? Description { get; set; }
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public bool IsHoliday { get; set; }
    public string Audience { get; set; } = "All";
}
