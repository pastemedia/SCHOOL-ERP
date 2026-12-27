using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Identity;

public static class RoleNames
{
    public const string SchoolAdmin = "SchoolAdmin";
    public const string Principal = "Principal";
    public const string AdmissionClerk = "AdmissionClerk";
    public const string Accountant = "Accountant";
    public const string Cashier = "Cashier";
    public const string Teacher = "Teacher";
    public const string Librarian = "Librarian";
    public const string TransportClerk = "TransportClerk";
    public const string Student = "Student";
    public const string Guardian = "Guardian";
    public const string Auditor = "Auditor";
    public const string TechnicalSupport = "TechnicalSupport";

    public static readonly string[] All =
    [
        SchoolAdmin, Principal, AdmissionClerk, Accountant, Cashier,
        Teacher, Librarian, TransportClerk, Student, Guardian,
        Auditor, TechnicalSupport
    ];
}

public static class PermissionCodes
{
    public const string SchoolConfigure = "school.configure";
    public const string UsersManage = "users.manage";
    public const string PairingManage = "pairing.manage";
    public const string AdmissionsManage = "admissions.manage";
    public const string StudentsRead = "students.read";
    public const string StudentsWrite = "students.write";
    public const string GuardiansManage = "guardians.manage";
    public const string AttendanceRead = "attendance.read";
    public const string AttendanceWrite = "attendance.write";
    public const string AttendanceCorrect = "attendance.correct";
    public const string FeesConfigure = "fees.configure";
    public const string FeesCollect = "fees.collect";
    public const string FeesApprove = "fees.approve";
    public const string FinanceRead = "finance.read";
    public const string FinanceClose = "finance.close";
    public const string FinancePeriodLock = "finance.period.lock";
    public const string ExamsConfigure = "exams.configure";
    public const string ExamsMarksDraft = "exams.marks.draft";
    public const string ExamsPublish = "exams.publish";
    public const string DocumentsManage = "documents.manage";
    public const string NoticesRead = "notices.read";
    public const string NoticesWrite = "notices.write";
    public const string ReportsExport = "reports.export";
    public const string BackupManage = "backup.manage";
    public const string DiagnosticsRead = "diagnostics.read";
}

public class RefreshSession : AuditableEntity
{
    public Guid UserId { get; set; }
    public Guid FamilyId { get; set; } = Guid.CreateVersion7();
    public Guid? DeviceId { get; set; }
    public string TokenHash { get; set; } = string.Empty;
    public DateTimeOffset ExpiresAtUtc { get; set; }
    public DateTimeOffset? RevokedAtUtc { get; set; }
    public string? RevokedReason { get; set; }
    public Guid? ReplacedBySessionId { get; set; }

    public bool IsActive => RevokedAtUtc is null && ExpiresAtUtc > DateTimeOffset.UtcNow;
}

public class PairedDevice : AuditableEntity
{
    public Guid? UserId { get; set; }
    public string DeviceName { get; set; } = string.Empty;
    public string Platform { get; set; } = string.Empty;
    public string AppVersion { get; set; } = "1.0.0";
    public string? PushToken { get; set; }
    public DateTimeOffset PairedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset LastSeenAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? RevokedAtUtc { get; set; }
    public string? RevokedReason { get; set; }

    public bool IsActive => RevokedAtUtc is null;
}

public class PairingToken : AuditableEntity
{
    public string TokenHash { get; set; } = string.Empty;
    public string Endpoint { get; set; } = string.Empty;
    public string CertPinSha256 { get; set; } = string.Empty;
    public string? SuggestedLabel { get; set; }
    public DateTimeOffset ExpiresAtUtc { get; set; }
    public DateTimeOffset? RedeemedAtUtc { get; set; }
    public Guid? RedeemedDeviceId { get; set; }

    public bool IsRedeemable => RedeemedAtUtc is null && ExpiresAtUtc > DateTimeOffset.UtcNow;
}

public class RecoveryEvent : AuditableEntity
{
    public Guid? ActorUserId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string Summary { get; set; } = string.Empty;
    public string? RecoveryKeyFingerprint { get; set; }
    public DateTimeOffset OccurredAtUtc { get; set; } = DateTimeOffset.UtcNow;
}
