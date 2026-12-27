using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Admissions;

public enum ApplicationStatus
{
    Enquiry = 0,
    Applied = 1,
    UnderReview = 2,
    Approved = 3,
    Admitted = 4,
    Enrolled = 5,
    Rejected = 6
}

public class Applicant : AuditableEntity
{
    public string FullName { get; set; } = string.Empty;
    public string? LocalScriptName { get; set; }
    public DateOnly DateOfBirth { get; set; }
    public string Gender { get; set; } = "Unspecified";
    public string GuardianName { get; set; } = string.Empty;
    public string? GuardianPhone { get; set; }
    public string? GuardianEmail { get; set; }
    public string? Address { get; set; }
    public string? PreviousSchool { get; set; }
}

public class AdmissionApplication : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid ApplicantId { get; set; }
    public Applicant? Applicant { get; set; }
    public Guid TargetGradeLevelId { get; set; }
    public Guid? TargetSectionId { get; set; }
    public string ApplicationNumber { get; set; } = string.Empty;
    public string? AssignedAdmissionNumber { get; set; }
    public Guid? EnrolledStudentId { get; set; }
    public ApplicationStatus Status { get; set; } = ApplicationStatus.Enquiry;
    public string? ChecklistJson { get; set; }
    public string? ReviewNotes { get; set; }
    public DateTimeOffset AppliedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? DecidedAtUtc { get; set; }
    public Guid? DecidedBy { get; set; }

    public void TransitionTo(ApplicationStatus target, Guid actorId, string? notes = null)
    {
        var allowed = (Status, target) switch
        {
            (ApplicationStatus.Enquiry, ApplicationStatus.Applied) => true,
            (ApplicationStatus.Enquiry, ApplicationStatus.Rejected) => true,
            (ApplicationStatus.Applied, ApplicationStatus.UnderReview) => true,
            (ApplicationStatus.Applied, ApplicationStatus.Approved) => true,
            (ApplicationStatus.Applied, ApplicationStatus.Rejected) => true,
            (ApplicationStatus.UnderReview, ApplicationStatus.Approved) => true,
            (ApplicationStatus.UnderReview, ApplicationStatus.Rejected) => true,
            (ApplicationStatus.Approved, ApplicationStatus.Admitted) => true,
            (ApplicationStatus.Approved, ApplicationStatus.Rejected) => true,
            (ApplicationStatus.Admitted, ApplicationStatus.Enrolled) => true,
            _ => false
        };

        if (!allowed)
        {
            throw new DomainException(
                ErrorCodes.InvalidWorkflowTransition,
                $"Cannot transition admission application from {Status} to {target}.",
                409);
        }

        Status = target;
        UpdatedBy = actorId;
        UpdatedAtUtc = DateTimeOffset.UtcNow;
        if (!string.IsNullOrWhiteSpace(notes))
        {
            ReviewNotes = notes;
        }

        if (target is ApplicationStatus.Approved or ApplicationStatus.Rejected or ApplicationStatus.Admitted)
        {
            DecidedAtUtc = DateTimeOffset.UtcNow;
            DecidedBy = actorId;
        }
    }
}

public class ApplicationDocument : AuditableEntity
{
    public Guid ApplicationId { get; set; }
    public Guid AttachmentId { get; set; }
    public string DocumentType { get; set; } = string.Empty;
    public bool IsVerified { get; set; }
}

public class AdmissionReview : AuditableEntity
{
    public Guid ApplicationId { get; set; }
    public Guid ReviewerUserId { get; set; }
    public string Decision { get; set; } = string.Empty;
    public string? Notes { get; set; }
    public DateTimeOffset ReviewedAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class CsvImportBatch : AuditableEntity
{
    public string ImportType { get; set; } = "Admissions";
    public string FileName { get; set; } = string.Empty;
    public string Status { get; set; } = "Staged";
    public int TotalRows { get; set; }
    public int ValidRows { get; set; }
    public int DuplicateRows { get; set; }
    public int ErrorRows { get; set; }
    public string StagedRowsJson { get; set; } = "[]";
    public DateTimeOffset? CommittedAtUtc { get; set; }
}
