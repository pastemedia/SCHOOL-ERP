using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Timetable;

public class TimetableSlot : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid SectionId { get; set; }
    public Guid SubjectId { get; set; }
    public Guid TeacherUserId { get; set; }
    public int DayOfWeek { get; set; } // 1=Mon .. 7=Sun
    public int PeriodNumber { get; set; }
    public TimeOnly StartTime { get; set; }
    public TimeOnly EndTime { get; set; }
    public string RoomNumber { get; set; } = string.Empty;
    public bool IsActive { get; set; } = true;
}

public class TimetableSubstitution : AuditableEntity
{
    public Guid TimetableSlotId { get; set; }
    public DateOnly SubstitutionDate { get; set; }
    public Guid SubstituteTeacherUserId { get; set; }
    public string Reason { get; set; } = string.Empty;
}
