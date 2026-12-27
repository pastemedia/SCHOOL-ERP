using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Exams;

public class GradingScheme : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string Board { get; set; } = "BSEM";
    public bool IsDefault { get; set; }
    public string BandsJson { get; set; } = "[]";
}

public class GradeBand
{
    public string Grade { get; set; } = string.Empty;
    public decimal MinPercentage { get; set; }
    public decimal MaxPercentage { get; set; }
    public decimal? GradePoint { get; set; }
    public string? Remarks { get; set; }
}

public class Exam : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid? TermId { get; set; }
    public Guid GradeLevelId { get; set; }
    public Guid GradingSchemeId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string ExamType { get; set; } = "TermExam";
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public string Status { get; set; } = "Draft";
    public bool ShowPeerRank { get; set; } = false;

    public ICollection<ExamSubject> Subjects { get; set; } = [];
}

public class ExamSubject : AuditableEntity
{
    public Guid ExamId { get; set; }
    public Guid SubjectId { get; set; }
    public decimal MaxMarks { get; set; } = 100m;
    public decimal PassMarks { get; set; } = 33m;
    public int Version { get; set; } = 1;
}

public class MarkEntry : AuditableEntity
{
    public Guid ExamId { get; set; }
    public Guid ExamSubjectId { get; set; }
    public Guid EnrolmentId { get; set; }
    public Guid StudentId { get; set; }
    public decimal? MarksObtained { get; set; }
    public bool IsAbsent { get; set; }
    public bool IsExempt { get; set; }
    public string? Remarks { get; set; }
    public string State { get; set; } = "Draft";

    public void ValidateAgainst(decimal maxMarks)
    {
        if (IsAbsent && IsExempt)
        {
            throw DomainException.Validation("A mark entry cannot be both Absent and Exempt.");
        }

        if (IsAbsent || IsExempt)
        {
            if (MarksObtained is not null)
            {
                throw DomainException.Validation("Absent or Exempt entries must not have numeric marks.");
            }
            return;
        }

        if (MarksObtained is null)
        {
            throw DomainException.Validation("Numeric marks are required unless marked Absent or Exempt.");
        }

        if (MarksObtained < 0m || MarksObtained > maxMarks)
        {
            throw DomainException.Validation($"Marks must be between 0 and {maxMarks:F2}.");
        }
    }
}

public class ResultRevision : AuditableEntity
{
    public Guid ExamId { get; set; }
    public Guid StudentId { get; set; }
    public Guid EnrolmentId { get; set; }
    public int RevisionNumber { get; set; } = 1;
    public decimal TotalObtained { get; set; }
    public decimal TotalMaxMarks { get; set; }
    public decimal Percentage { get; set; }
    public string Grade { get; set; } = string.Empty;
    public bool Passed { get; set; }
    public string SnapshotJson { get; set; } = "{}";
    public string? CorrectionReason { get; set; }
    public Guid PublishedByUserId { get; set; }
    public DateTimeOffset PublishedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public bool IsCurrent { get; set; } = true;
}
