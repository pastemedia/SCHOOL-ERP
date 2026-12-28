using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Students;

public enum StudentStatus
{
    Active = 0,
    Withdrawn = 1,
    Graduated = 2,
    Transferred = 3
}

public class Student : AuditableEntity
{
    // Directory fields
    public string AdmissionNumber { get; set; } = string.Empty;
    public string FullName { get; set; } = string.Empty;
    public string? LocalScriptName { get; set; }
    public string? MeiteiMayekName { get; set; }
    public string? RollNumber { get; set; }
    public DateOnly DateOfBirth { get; set; }
    public string Gender { get; set; } = "Unspecified";
    public string? BloodGroup { get; set; }
    public Guid? PhotoAttachmentId { get; set; }
    public StudentStatus Status { get; set; } = StudentStatus.Active;
    public DateOnly AdmissionDate { get; set; }
    public DateOnly? WithdrawalDate { get; set; }
    public string? WithdrawalReason { get; set; }

    // Separate sensitive/optional identifier fields (no mandatory Aadhaar)
    public string? PenNumber { get; set; }
    public string? ApaarNumber { get; set; }
    public string? MedicalNotes { get; set; }
    public string? ResidentialAddress { get; set; }
    public string? EmergencyPhone { get; set; }
    public string? CategoryCode { get; set; }
    public Guid? UserId { get; set; }

    public ICollection<Enrolment> Enrolments { get; set; } = [];
    public ICollection<StudentGuardian> GuardianLinks { get; set; } = [];
}

public class Guardian : AuditableEntity
{
    public string FullName { get; set; } = string.Empty;
    public string? Phone { get; set; }
    public string? Email { get; set; }
    public string? Occupation { get; set; }
    public string? Address { get; set; }
    public Guid? UserId { get; set; }

    public ICollection<StudentGuardian> StudentLinks { get; set; } = [];
}

public class StudentGuardian : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Student? Student { get; set; }
    public Guid GuardianId { get; set; }
    public Guardian? Guardian { get; set; }
    public string Relationship { get; set; } = "Parent";
    public bool IsPrimary { get; set; }
    public bool IsEmergencyContact { get; set; }
    public bool CanViewAcademic { get; set; } = true;
    public bool CanViewFinance { get; set; } = true;
    public bool CanChat { get; set; }
    public bool CanReceiveNotices { get; set; } = true;
    public bool IsVerified { get; set; } = true;
    public bool IsRevoked { get; set; }
}

public class Enrolment : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Student? Student { get; set; }
    public Guid AcademicYearId { get; set; }
    public Guid GradeLevelId { get; set; }
    public Guid SectionId { get; set; }
    public string? RollNumber { get; set; }
    public DateOnly StartDate { get; set; }
    public DateOnly? EndDate { get; set; }
    public bool IsActive { get; set; } = true;
    public string EnrolmentStatus { get; set; } = "Active";
}

public class StudentTransfer : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Guid FromEnrolmentId { get; set; }
    public Guid ToEnrolmentId { get; set; }
    public DateOnly EffectiveDate { get; set; }
    public string Reason { get; set; } = string.Empty;
}

public class ConsentRecord : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Guid? GuardianId { get; set; }
    public string ConsentType { get; set; } = string.Empty;
    public bool IsGranted { get; set; }
    public DateTimeOffset RecordedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public string? Notes { get; set; }
}
