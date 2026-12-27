using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Attendance;

public enum AttendanceStatus
{
    Present = 0,
    Absent = 1,
    Late = 2,
    Excused = 3
}

public class AttendanceSession : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid SectionId { get; set; }
    public DateOnly SessionDate { get; set; }
    public string SessionSlot { get; set; } = "Morning";
    public bool IsLocked { get; set; }
    public Guid? SubmittedByUserId { get; set; }
    public DateTimeOffset? SubmittedAtUtc { get; set; }

    public ICollection<AttendanceRecord> Records { get; set; } = [];
}

public class AttendanceRecord : AuditableEntity
{
    public Guid AttendanceSessionId { get; set; }
    public AttendanceSession? Session { get; set; }
    public Guid EnrolmentId { get; set; }
    public Guid StudentId { get; set; }
    public AttendanceStatus Status { get; set; } = AttendanceStatus.Present;
    public string? Remarks { get; set; }
}

public class AttendanceCorrection : AuditableEntity
{
    public Guid AttendanceRecordId { get; set; }
    public AttendanceStatus PreviousStatus { get; set; }
    public AttendanceStatus NewStatus { get; set; }
    public string Reason { get; set; } = string.Empty;
    public Guid ApprovedByUserId { get; set; }
    public DateTimeOffset CorrectedAtUtc { get; set; } = DateTimeOffset.UtcNow;
}
