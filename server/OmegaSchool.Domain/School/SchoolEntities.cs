using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.School;

public class SchoolProfile : AuditableEntity
{
    public string Name { get; set; } = string.Empty;
    public string? ShortName { get; set; }
    public string Board { get; set; } = "BSEM";
    public string? AffiliationCode { get; set; }
    public string? UdiseCode { get; set; }
    public string Address { get; set; } = string.Empty;
    public string City { get; set; } = "Imphal";
    public string State { get; set; } = "Manipur";
    public string Country { get; set; } = "India";
    public string? Phone { get; set; }
    public string? Email { get; set; }
    public string DefaultLanguage { get; set; } = "en";
    public string TimeZoneId { get; set; } = "Asia/Kolkata";
    public string CurrencyCode { get; set; } = "INR";
    public Guid? LogoAttachmentId { get; set; }
    public bool IsBootstrapCompleted { get; set; }
    public DateTimeOffset? BootstrapCompletedAtUtc { get; set; }
}

public class AcademicYear : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public bool IsCurrent { get; set; }
    public bool IsArchived { get; set; }
    public DateTimeOffset? ArchivedAtUtc { get; set; }

    public ICollection<Term> Terms { get; set; } = [];
    public ICollection<Section> Sections { get; set; } = [];
}

public class Term : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public string Name { get; set; } = string.Empty;
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public int DisplayOrder { get; set; }
}

public class GradeLevel : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public int SortOrder { get; set; }
}

public class Section : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid GradeLevelId { get; set; }
    public string Name { get; set; } = string.Empty;
    public int Capacity { get; set; } = 40;
    public string? RoomNumber { get; set; }
    public Guid? ClassTeacherUserId { get; set; }
}

public class Subject : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public bool IsOptional { get; set; }
    public bool IsActive { get; set; } = true;
}

public class TeacherAssignment : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid TeacherUserId { get; set; }
    public Guid SectionId { get; set; }
    public Guid? SubjectId { get; set; }
    public bool IsClassTeacher { get; set; }
    public bool IsActive { get; set; } = true;
}

public class NumberingSequence : AuditableEntity
{
    public string SequenceKey { get; set; } = string.Empty;
    public string Prefix { get; set; } = string.Empty;
    public string? Suffix { get; set; }
    public int PaddingLength { get; set; } = 5;
    public long NextValue { get; set; } = 1;
    public bool IncludeYear { get; set; } = true;

    public string FormatNext(int year)
    {
        var current = NextValue++;
        var padded = current.ToString().PadLeft(PaddingLength, '0');
        var yearPart = IncludeYear ? $"{year}-" : string.Empty;
        return $"{Prefix}{yearPart}{padded}{Suffix}";
    }
}
