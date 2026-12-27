using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Lms;

public sealed class Course : AuditableEntity
{
    public Guid SectionId { get; set; }
    public Guid SubjectId { get; set; }
    public string Title { get; set; } = "";
    public bool Published { get; set; }
    public List<Lesson> Lessons { get; set; } = [];
}

public sealed class Lesson : AuditableEntity
{
    public Guid CourseId { get; set; }
    public int Position { get; set; }
    public string Title { get; set; } = "";
    public string Content { get; set; } = "";
    public string Competency { get; set; } = "";
    public string? ResourceUrl { get; set; }
    public DateOnly? PlannedDate { get; set; }
    public bool RequiresPrevious { get; set; }
}

public sealed class LessonCompletion : AuditableEntity
{
    public Guid LessonId { get; set; }
    public Guid StudentId { get; set; }
}
