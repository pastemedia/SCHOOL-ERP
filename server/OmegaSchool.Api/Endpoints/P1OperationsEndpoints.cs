using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Events;
using OmegaSchool.Domain.Finance;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Staff;
using OmegaSchool.Domain.Timetable;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record CreateTimetableSlotRequest(Guid AcademicYearId, Guid SectionId, Guid SubjectId, Guid TeacherUserId, int DayOfWeek, int PeriodNumber, TimeOnly StartTime, TimeOnly EndTime, string RoomNumber);
public sealed record WeekRequest(Guid SectionId, string RoomNumber, TimeOnly Start, int PeriodMinutes, int PeriodsPerDay, int WeeklyTarget,
    CreateTimetableSlotRequest[]? Confirm = null);
public sealed record CreateSubstitutionRequest(Guid TimetableSlotId, DateOnly SubstitutionDate, Guid SubstituteTeacherUserId, string Reason);
public sealed record CreateEmployeeRequest(string EmployeeCode, string FullName, string Department, string Designation, decimal BasicMonthlySalary, string? Email = null, string? Phone = null, Guid? UserId = null, DateOnly? JoinDate = null, DateOnly? TerminationDate = null);
public sealed record CreateLeaveRequest(Guid EmployeeId, string LeaveType, DateOnly StartDate, DateOnly EndDate, string Reason);
public sealed record DecideLeaveRequest(bool Approve);
public sealed record CreateSalaryComponentRequest(string Code, string Name, SalaryComponentType Type, decimal? FlatAmount = null, decimal? PercentageOfBasic = null, Guid? EmployeeId = null);
public sealed record CreatePayrollRunRequest(string PayPeriodCode);
public sealed record ReversePayrollRunRequest(string Reason);
public sealed record CreateSchoolEventRequest(string Title, string Category, DateOnly StartDate, DateOnly EndDate, bool IsHoliday = false, string? Description = null, string Audience = "All");

public static class P1OperationsEndpoints
{
    public static void MapP1OperationsEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // TIM: Timetable with teacher, section, and room clash detection
        api.MapGet("/timetable/slots", async (Guid? sectionId, Guid? teacherUserId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var q = db.TimetableSlots.AsNoTracking().Where(s => s.SchoolId == current.SchoolId && s.IsActive);
            if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childSectionIds = await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync();
                q = q.Where(s => childSectionIds.Contains(s.SectionId));
            }
            if (sectionId is not null) q = q.Where(s => s.SectionId == sectionId);
            if (teacherUserId is not null) q = q.Where(s => s.TeacherUserId == teacherUserId);
            return Results.Ok(await q.OrderBy(s => s.DayOfWeek).ThenBy(s => s.PeriodNumber).ToListAsync());
        });

        api.MapPost("/timetable/week", async (WeekRequest req, ICurrentUserContext current, IResourceAuthorizationService authz,
            OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.RoomNumber) || req.PeriodMinutes is < 10 or > 120 || req.WeeklyTarget is < 1 or > 5 ||
                req.PeriodsPerDay is < 1 or > 12 || req.Start.ToTimeSpan().TotalMinutes + req.PeriodMinutes * req.PeriodsPerDay >= 1440)
                throw DomainException.Validation("Check the room, period length, number of periods and weekly target.");
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({current.SchoolId.ToString()}))");
            var section = await db.Sections.SingleOrDefaultAsync(s => s.Id == req.SectionId && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Section", req.SectionId);
            var links = await (from t in db.TeacherAssignments
                join u in db.Users on t.TeacherUserId equals u.Id
                join subject in db.Subjects on t.SubjectId equals subject.Id
                where t.SchoolId == current.SchoolId && t.IsActive && t.SectionId == section.Id && t.AcademicYearId == section.AcademicYearId &&
                    u.SchoolId == current.SchoolId && u.IsActive && (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow) &&
                    subject.IsActive && subject.SchoolId == current.SchoolId &&
                    db.UserRoles.Any(l => l.UserId == u.Id && db.Roles.Any(r => r.Id == l.RoleId && r.Name == RoleNames.Teacher))
                orderby subject.Name, t.Id
                select new { t.TeacherUserId, SubjectId = subject.Id }).ToListAsync();
            if (links.Count == 0) throw DomainException.Validation("Assign an active subject teacher to this class first.");
            var busy = await db.TimetableSlots.AsNoTracking().Where(s => s.SchoolId == current.SchoolId &&
                s.AcademicYearId == section.AcademicYearId && s.IsActive).ToListAsync();
            var plan = new List<CreateTimetableSlotRequest>();
            var room = req.RoomNumber.Trim();
            var missing = 0;
            foreach (var group in links.GroupBy(t => t.SubjectId))
            {
                var remaining = req.WeeklyTarget - busy.Count(s => s.SectionId == section.Id && s.SubjectId == group.Key);
                for (int day = 1; day <= 5 && remaining > 0; day++)
                {
                    if (busy.Any(s => s.DayOfWeek == day && s.SectionId == section.Id && s.SubjectId == group.Key)) continue;
                    for (int period = 1; period <= req.PeriodsPerDay; period++)
                    {
                        var start = req.Start.AddMinutes((period - 1) * req.PeriodMinutes);
                        var end = start.AddMinutes(req.PeriodMinutes);
                        var occupied = busy.Where(s => s.DayOfWeek == day &&
                            (s.PeriodNumber == period || s.StartTime < end && s.EndTime > start)).ToList();
                        if (occupied.Any(s => s.SectionId == section.Id || string.Equals(s.RoomNumber, room, StringComparison.OrdinalIgnoreCase))) continue;
                        var teacher = group.FirstOrDefault(t => occupied.All(s => s.TeacherUserId != t.TeacherUserId));
                        if (teacher == null) continue;
                        plan.Add(new(section.AcademicYearId, section.Id, group.Key, teacher.TeacherUserId, day, period, start, end, room));
                        var slot = new TimetableSlot { SchoolId = current.SchoolId, SectionId = section.Id, AcademicYearId = section.AcademicYearId,
                            SubjectId = group.Key, TeacherUserId = teacher.TeacherUserId, DayOfWeek = day, PeriodNumber = period,
                            StartTime = start, EndTime = end, RoomNumber = room, CreatedBy = current.UserId, UpdatedBy = current.UserId };
                        busy.Add(slot);
                        if (req.Confirm != null) db.TimetableSlots.Add(slot);
                        remaining--;
                        break;
                    }
                }
                missing += Math.Max(0, remaining);
            }
            if (req.Confirm != null)
            {
                if (plan.Count == 0 || !plan.SequenceEqual(req.Confirm)) throw DomainException.Conflict("Schedule changed. Preview again.");
                await db.SaveChangesAsync();
                await tx.CommitAsync();
                await audit.RecordAsync("WeekScheduled", "Section", section.Id.ToString(), detailsRedacted: new { plan.Count, missing });
            }
            return Results.Ok(new { plan, missing });
        });

        api.MapPost("/timetable/slots", async (CreateTimetableSlotRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden("Only Principal or SchoolAdmin can modify timetables.");
            if (req.DayOfWeek < 1 || req.DayOfWeek > 7) throw DomainException.Validation("DayOfWeek must be 1..7.");
            if (req.EndTime <= req.StartTime) throw DomainException.Validation("EndTime must be after StartTime.");

            if (req.PeriodNumber < 1 || string.IsNullOrWhiteSpace(req.RoomNumber)) throw DomainException.Validation("Enter a room and period.");
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({current.SchoolId.ToString()}))");
            var room = req.RoomNumber.Trim();
            var clash = await db.TimetableSlots.AsNoTracking()
                .FirstOrDefaultAsync(s => s.SchoolId == current.SchoolId && s.IsActive &&
                    s.AcademicYearId == req.AcademicYearId && s.DayOfWeek == req.DayOfWeek &&
                    (s.PeriodNumber == req.PeriodNumber || s.StartTime < req.EndTime && s.EndTime > req.StartTime) &&
                    (s.SectionId == req.SectionId || s.TeacherUserId == req.TeacherUserId || s.RoomNumber.ToLower() == room.ToLower()));
            if (clash is not null)
            {
                var kind = clash.SectionId == req.SectionId ? "Section" : (clash.TeacherUserId == req.TeacherUserId ? "Teacher" : "Room");
                throw DomainException.Conflict($"{kind} clash detected on Day {req.DayOfWeek} Period {req.PeriodNumber}.");
            }

            if (!await db.Sections.AnyAsync(s => s.SchoolId == current.SchoolId && s.AcademicYearId == req.AcademicYearId && s.Id == req.SectionId) ||
                !await db.Subjects.AnyAsync(s => s.SchoolId == current.SchoolId && s.IsActive && s.Id == req.SubjectId) ||
                !await db.Users.AnyAsync(u => u.Id == req.TeacherUserId && u.SchoolId == current.SchoolId && u.IsActive &&
                    (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow) &&
                    db.UserRoles.Any(l => l.UserId == u.Id && db.Roles.Any(r => r.Id == l.RoleId &&
                        (r.Name == RoleNames.Teacher || r.Name == RoleNames.SchoolAdmin || r.Name == RoleNames.Principal)))))
                throw DomainException.Validation("Select an active instructor, section and subject for this year.");
            var slot = new TimetableSlot
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                SectionId = req.SectionId,
                SubjectId = req.SubjectId,
                TeacherUserId = req.TeacherUserId,
                DayOfWeek = req.DayOfWeek,
                PeriodNumber = req.PeriodNumber,
                StartTime = req.StartTime,
                EndTime = req.EndTime,
                RoomNumber = room,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TimetableSlots.Add(slot);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("TimetableSlotCreated", "TimetableSlot", slot.Id.ToString());
            return Results.Created($"/api/v1/timetable/slots/{slot.Id}", slot);
        });

        api.MapGet("/timetable/substitutions", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var manage = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal);
            if (!manage && !current.IsInAnyRole(RoleNames.Teacher)) throw DomainException.Forbidden();
            return Results.Ok(await (from sub in db.TimetableSubstitutions
                join slot in db.TimetableSlots on sub.TimetableSlotId equals slot.Id
                join teacher in db.Users on sub.SubstituteTeacherUserId equals teacher.Id
                where sub.SchoolId == current.SchoolId && slot.SchoolId == current.SchoolId && teacher.SchoolId == current.SchoolId &&
                    (manage || slot.TeacherUserId == current.UserId || sub.SubstituteTeacherUserId == current.UserId)
                orderby sub.SubstitutionDate descending, slot.PeriodNumber
                select new { sub.Id, sub.SubstitutionDate, slot.PeriodNumber, slot.SectionId, slot.SubjectId,
                    slot.RoomNumber, slot.StartTime, slot.EndTime, teacher.FullName, sub.SubstituteTeacherUserId }).ToListAsync());
        });

        api.MapPost("/timetable/substitutions", async (CreateSubstitutionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var slot = await db.TimetableSlots.AsNoTracking().FirstOrDefaultAsync(s => s.Id == req.TimetableSlotId && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("TimetableSlot", req.TimetableSlotId);

            if (!slot.IsActive || string.IsNullOrWhiteSpace(req.Reason) ||
                ((int)req.SubstitutionDate.DayOfWeek + 6) % 7 + 1 != slot.DayOfWeek ||
                !await (from user in db.Users
                    join link in db.UserRoles on user.Id equals link.UserId
                    join role in db.Roles on link.RoleId equals role.Id
                    where user.SchoolId == current.SchoolId && user.Id == req.SubstituteTeacherUserId &&
                        user.IsActive && (user.AccessExpiresAtUtc == null || user.AccessExpiresAtUtc > DateTimeOffset.UtcNow)
                        && role.Name == RoleNames.Teacher select user.Id).AnyAsync())
                throw DomainException.Validation("Choose an active teacher, matching weekday and reason.");
            await using var tx = await db.Database.BeginTransactionAsync();
            var key = $"{current.SchoolId}:cover:{req.SubstitutionDate:yyyyMMdd}";
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({key}))");
            if (await (from existing in db.TimetableSubstitutions
                join other in db.TimetableSlots on existing.TimetableSlotId equals other.Id
                where existing.SchoolId == current.SchoolId && existing.SubstitutionDate == req.SubstitutionDate &&
                    (other.Id == slot.Id || existing.SubstituteTeacherUserId == req.SubstituteTeacherUserId &&
                        (other.PeriodNumber == slot.PeriodNumber || other.StartTime < slot.EndTime && other.EndTime > slot.StartTime))
                select existing.Id).AnyAsync()) throw DomainException.Conflict("This slot or teacher is already assigned.");
            var subBusy = await db.TimetableSlots.AnyAsync(s =>
                s.SchoolId == current.SchoolId && s.IsActive &&
                s.AcademicYearId == slot.AcademicYearId && s.DayOfWeek == slot.DayOfWeek &&
                (s.PeriodNumber == slot.PeriodNumber || s.StartTime < slot.EndTime && s.EndTime > slot.StartTime) &&
                s.TeacherUserId == req.SubstituteTeacherUserId);
            if (subBusy) throw DomainException.Conflict("Substitute teacher already has a scheduled class in this period.");

            var sub = new TimetableSubstitution
            {
                SchoolId = current.SchoolId,
                TimetableSlotId = slot.Id,
                SubstitutionDate = req.SubstitutionDate,
                SubstituteTeacherUserId = req.SubstituteTeacherUserId,
                Reason = req.Reason.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TimetableSubstitutions.Add(sub);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.Created($"/api/v1/timetable/substitutions/{sub.Id}", sub);
        });

        // HR: Staff & Leaves
        api.MapGet("/staff/employees", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.Employees.AsNoTracking().Where(e => e.SchoolId == current.SchoolId).OrderBy(e => e.EmployeeCode).ToListAsync());
        });

        api.MapPost("/staff/employees", async (CreateEmployeeRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();

            await using var transaction = await db.Database.BeginTransactionAsync();
            if (req.UserId is Guid userId)
            {
                await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({userId.ToString()}))");
                var roles = await (from user in db.Users
                    join link in db.UserRoles on user.Id equals link.UserId
                    join role in db.Roles on link.RoleId equals role.Id
                    where user.Id == userId && user.SchoolId == current.SchoolId && user.IsActive &&
                        (user.AccessExpiresAtUtc == null || user.AccessExpiresAtUtc > DateTimeOffset.UtcNow)
                    select role.Name).ToListAsync();
                if (roles.Count == 0 || roles.Contains(RoleNames.Student) || roles.Contains(RoleNames.Guardian))
                    throw DomainException.Validation("Select an active staff account.");
                if (await db.Employees.AnyAsync(e => e.SchoolId == current.SchoolId && e.UserId == userId))
                    throw DomainException.Validation("This account is already linked to an employee.");
            }
            var joined = req.JoinDate ?? await db.SchoolDateAsync(current.SchoolId);
            if (req.TerminationDate < joined) throw DomainException.Validation("Employment must end on or after joining.");
            var emp = new Employee
            {
                SchoolId = current.SchoolId,
                JoinDate = joined,
                TerminationDate = req.TerminationDate,
                EmployeeCode = req.EmployeeCode.Trim().ToUpperInvariant(),
                FullName = req.FullName.Trim(),
                Department = req.Department.Trim(),
                Designation = req.Designation.Trim(),
                BasicMonthlySalary = Money.NonNegative(req.BasicMonthlySalary, "Basic salary").Amount,
                Email = req.Email?.Trim(),
                Phone = req.Phone?.Trim(),
                UserId = req.UserId,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Employees.Add(emp);
            await db.SaveChangesAsync();
            await audit.RecordAsync("EmployeeCreated", "Employee", emp.Id.ToString());
            await transaction.CommitAsync();
            return Results.Created($"/api/v1/staff/employees/{emp.Id}", emp);
        });

        api.MapGet("/staff/leaves", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var q = db.StaffLeaves.AsNoTracking().Where(l => l.SchoolId == current.SchoolId);
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                var ownEmployeeId = await db.Employees.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.UserId == current.UserId)
                    .Select(e => (Guid?)e.Id)
                    .FirstOrDefaultAsync();
                if (ownEmployeeId is null)
                    return Results.Ok(Array.Empty<StaffLeave>());
                q = q.Where(l => l.EmployeeId == ownEmployeeId.Value);
            }
            return Results.Ok(await q.OrderByDescending(l => l.CreatedAtUtc).Take(200).ToListAsync());
        });

        api.MapPost("/staff/leaves", async (CreateLeaveRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (req.EndDate < req.StartDate) throw DomainException.Validation("Leave end date cannot precede start date.");

            var isAdminOrPrincipal = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal);
            var targetEmployeeId = req.EmployeeId;

            if (!isAdminOrPrincipal)
            {
                var ownEmployeeId = await db.Employees.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.UserId == current.UserId)
                    .Select(e => (Guid?)e.Id)
                    .FirstOrDefaultAsync();
                if (ownEmployeeId is null)
                    throw DomainException.Forbidden("No employee record is linked to your account.");
                if (req.EmployeeId != Guid.Empty && req.EmployeeId != ownEmployeeId.Value)
                    throw DomainException.Forbidden("You can only submit leave requests for yourself.");
                targetEmployeeId = ownEmployeeId.Value;
            }
            else if (targetEmployeeId == Guid.Empty)
            {
                var ownEmployeeId = await db.Employees.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.UserId == current.UserId)
                    .Select(e => (Guid?)e.Id)
                    .FirstOrDefaultAsync();
                targetEmployeeId = ownEmployeeId ?? throw DomainException.Validation("EmployeeId is required.");
            }

            var leave = new StaffLeave
            {
                SchoolId = current.SchoolId,
                EmployeeId = targetEmployeeId,
                LeaveType = req.LeaveType.Trim(),
                StartDate = req.StartDate,
                EndDate = req.EndDate,
                Reason = req.Reason.Trim(),
                Status = LeaveStatus.Pending,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.StaffLeaves.Add(leave);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/staff/leaves/{leave.Id}", leave);
        });

        api.MapPost("/staff/leaves/{id:guid}/decide", async (Guid id, DecideLeaveRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var leave = await db.StaffLeaves.FirstOrDefaultAsync(l => l.Id == id && l.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("StaffLeave", id);
            leave.Status = req.Approve ? LeaveStatus.Approved : LeaveStatus.Rejected;
            leave.DecidedByUserId = current.UserId;
            leave.DecidedAtUtc = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync();
            await audit.RecordAsync(req.Approve ? "LeaveApproved" : "LeaveRejected", "StaffLeave", leave.Id.ToString());
            return Results.Ok(leave);
        });

        // PAY: Salary Components, Payroll Runs, Double-Entry Posting, Reversal & Payslip PDF
        api.MapGet("/payroll/components", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.SalaryComponents.AsNoTracking().Where(c => c.SchoolId == current.SchoolId && c.IsActive).ToListAsync());
        });

        api.MapPost("/payroll/components", async (CreateSalaryComponentRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.Code) || string.IsNullOrWhiteSpace(req.Name) || !Enum.IsDefined(req.Type) ||
                req.FlatAmount.HasValue == req.PercentageOfBasic.HasValue ||
                req.FlatAmount is <= 0 || req.PercentageOfBasic is <= 0 or > 100 ||
                req.FlatAmount is decimal flat && flat != decimal.Round(flat, 2) ||
                req.PercentageOfBasic is decimal rate && rate != decimal.Round(rate, 2))
                throw DomainException.Validation("Enter a code, name and one positive amount or percentage up to 100.");
            if (await db.SalaryComponents.AnyAsync(c => c.SchoolId == current.SchoolId && c.Code == req.Code.Trim().ToUpperInvariant()))
                throw DomainException.Conflict("Component code is already in use.");
            if (req.EmployeeId.HasValue && !await db.Employees.AnyAsync(x => x.Id == req.EmployeeId && x.SchoolId == current.SchoolId && x.IsActive))
                throw DomainException.Validation("Select an active employee.");
            var comp = new SalaryComponent
            {
                EmployeeId = req.EmployeeId,
                SchoolId = current.SchoolId,
                Code = req.Code.Trim().ToUpperInvariant(),
                Name = req.Name.Trim(),
                Type = req.Type,
                FlatAmount = req.FlatAmount is not null ? Money.NonNegative(req.FlatAmount.Value).Amount : null,
                PercentageOfBasic = req.PercentageOfBasic,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.SalaryComponents.Add(comp);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/payroll/components/{comp.Id}", comp);
        });

        api.MapGet("/payroll/runs", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await db.PayrollRuns.AsNoTracking().Include(r => r.Payslips)
                .Where(r => r.SchoolId == current.SchoolId).OrderByDescending(r => r.CreatedAtUtc).ToListAsync());
        });

        api.MapPost("/payroll/runs", async (CreatePayrollRunRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, INumberingService numbering, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();

            var periodCode = req.PayPeriodCode?.Trim() ?? "";
            if (!DateOnly.TryParseExact(periodCode + "-01", "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.None, out var firstDay)) throw DomainException.Validation("Enter a pay period as YYYY-MM.");
            if (await db.PayrollRuns.AnyAsync(r => r.SchoolId == current.SchoolId && r.PayPeriodCode == periodCode))
                throw DomainException.Conflict($"Payroll run for period '{periodCode}' already exists.");

            var monthDays = DateTime.DaysInMonth(firstDay.Year, firstDay.Month);
            var lastDay = firstDay.AddDays(monthDays - 1);
            var employees = await db.Employees.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.IsActive &&
                e.JoinDate <= lastDay && (e.TerminationDate == null || e.TerminationDate >= firstDay)).ToListAsync();
            var absences = (await db.StaffLeaves.AsNoTracking().Where(l => l.SchoolId == current.SchoolId &&
                l.Status == LeaveStatus.Approved && l.EndDate >= firstDay && l.StartDate <= lastDay)
                .ToListAsync()).Where(l => l.LeaveType.Trim().ToLowerInvariant() is "unpaid" or "leave without pay" or "lwp")
                .ToLookup(l => l.EmployeeId);
            if (employees.Count == 0) throw DomainException.Validation("No active employees found for payroll run.");
            var components = await db.SalaryComponents.AsNoTracking().Where(c => c.SchoolId == current.SchoolId && c.IsActive).ToListAsync();

            var run = new PayrollRun
            {
                SchoolId = current.SchoolId,
                RunNumber = await numbering.NextAsync(current.SchoolId, "payroll"),
                PayPeriodCode = periodCode,
                Status = PayrollRunStatus.Draft,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };

            foreach (var emp in employees)
            {
                var paidDays = Enumerable.Range(0, monthDays).Select(offset => firstDay.AddDays(offset))
                    .Count(day => day >= emp.JoinDate && (emp.TerminationDate == null || day <= emp.TerminationDate) &&
                        !absences[emp.Id].Any(l => day >= l.StartDate && day <= l.EndDate));
                decimal Prorate(decimal amount) => decimal.Round(amount * paidDays / monthDays, 2, MidpointRounding.AwayFromZero);
                var basic = Prorate(emp.BasicMonthlySalary);
                decimal allowances = 0m, deductions = 0m;
                var breakdown = new List<object> {
                    new { name = "Paid calendar days", type = "Attendance", amount = $"{paidDays}/{monthDays}" }
                };
                foreach (var c in components.Where(c => c.EmployeeId == null || c.EmployeeId == emp.Id))
                {
                    var amt = c.FlatAmount.HasValue ? Prorate(c.FlatAmount.Value) : decimal.Round(basic * (c.PercentageOfBasic ?? 0m) / 100m, 2, MidpointRounding.AwayFromZero);
                    if (amt <= 0m) continue;
                    if (c.Type == SalaryComponentType.Allowance) allowances += amt;
                    else deductions += amt;
                    breakdown.Add(new { name = c.Name, type = c.Type.ToString(), amount = CryptoHelpers.FormatIndianRupees(amt) });
                }

                var net = Payslip.ComputeNet(basic, allowances, deductions);
                run.Payslips.Add(new Payslip
                {
                    SchoolId = current.SchoolId,
                    PayrollRunId = run.Id,
                    EmployeeId = emp.Id,
                    EmployeeNameSnapshot = emp.FullName,
                    EmployeeCodeSnapshot = emp.EmployeeCode,
                    BasicPay = basic,
                    TotalAllowances = allowances,
                    TotalDeductions = deductions,
                    NetPay = net,
                    BreakdownJson = JsonSerializer.Serialize(breakdown),
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                run.TotalGross += decimal.Round(basic + allowances, 2, MidpointRounding.AwayFromZero);
                run.TotalDeductions += decimal.Round(deductions, 2, MidpointRounding.AwayFromZero);
                run.TotalNet += net;
            }

            db.PayrollRuns.Add(run);
            await db.SaveChangesAsync();
            await audit.RecordAsync("PayrollRunCreated", "PayrollRun", run.Id.ToString(), detailsRedacted: new { run.PayPeriodCode, run.TotalGross, run.TotalNet });
            return Results.Created($"/api/v1/payroll/runs/{run.Id}", run);
        });

        api.MapPost("/payroll/runs/{id:guid}/post", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, INumberingService numbering, IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            await using var tx = await db.Database.BeginTransactionAsync();

            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({id.ToString()}))");
            var run = await db.PayrollRuns.Include(r => r.Payslips).FirstOrDefaultAsync(r => r.Id == id && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("PayrollRun", id);
            if (run.CreatedBy == current.UserId) throw DomainException.Forbidden("Another approver must post this payroll.");
            if (run.Status != PayrollRunStatus.Draft) throw DomainException.Conflict($"Payroll run is already {run.Status}.");

            if (run.Payslips.Count == 0 || run.Payslips.Any(p => p.SchoolId != current.SchoolId ||
                    p.NetPay != Payslip.ComputeNet(p.BasicPay, p.TotalAllowances, p.TotalDeductions)) ||
                run.TotalNet != run.Payslips.Sum(p => p.NetPay) ||
                run.TotalDeductions != run.Payslips.Sum(p => p.TotalDeductions) ||
                run.TotalGross != run.Payslips.Sum(p => p.BasicPay + p.TotalAllowances))
                throw DomainException.Conflict("Payslips do not reconcile. Review payroll before posting.");

            var period = await FeesAndFinanceEndpoints.EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);

            var expAcc = await EnsureAccountAsync(db, current.SchoolId, DefaultAccountCodes.PayrollExpense, "Payroll & Staff Expense", AccountType.Expense, current.UserId);
            var payAcc = await EnsureAccountAsync(db, current.SchoolId, DefaultAccountCodes.PayrollPayable, "Payroll Payable", AccountType.Liability, current.UserId);
            var dedAcc = await EnsureAccountAsync(db, current.SchoolId, DefaultAccountCodes.StatutoryDeductionsPayable, "Statutory Deductions Payable", AccountType.Liability, current.UserId);

            var lines = new List<(Guid AccountId, decimal Debit, decimal Credit, string? Memo)>
            {
                (expAcc.Id, run.TotalGross, 0m, $"Payroll gross {run.RunNumber}"),
                (payAcc.Id, 0m, run.TotalNet, $"Net payable {run.RunNumber}")
            };
            if (run.TotalDeductions > 0m)
            {
                lines.Add((dedAcc.Id, 0m, run.TotalDeductions, $"Deductions payable {run.RunNumber}"));
            }

            var jrn = Journal.CreatePosted(
                current.SchoolId,
                period,
                await numbering.NextAsync(current.SchoolId, "journal"),
                "PayrollRun",
                run.Id,
                $"Payroll posted {run.RunNumber} ({run.PayPeriodCode})",
                current.UserId,
                lines);

            db.Journals.Add(jrn);
            run.PostedJournalId = jrn.Id;
            run.Status = PayrollRunStatus.Posted;
            run.PostedAtUtc = DateTimeOffset.UtcNow;

            await db.SaveChangesAsync();
            await audit.RecordAsync("PayrollRunPosted", "PayrollRun", run.Id.ToString(), detailsRedacted: new { jrn.JournalNumber, run.TotalGross });
            await tx.CommitAsync();
            return Results.Ok(new { run.Id, run.Status, journalId = jrn.Id, run.TotalGross, run.TotalDeductions, run.TotalNet });
        });

        api.MapPost("/payroll/runs/{id:guid}/reverse", async (Guid id, ReversePayrollRunRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, INumberingService numbering, IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            await using var tx = await db.Database.BeginTransactionAsync();

            if (string.IsNullOrWhiteSpace(req.Reason)) throw DomainException.Validation("Enter a payroll reversal reason.");
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({id.ToString()}))");
            var run = await db.PayrollRuns.FirstOrDefaultAsync(r => r.Id == id && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("PayrollRun", id);
            if (run.Status != PayrollRunStatus.Posted || run.PostedJournalId is null)
                throw DomainException.Conflict("Only posted payroll runs can be reversed.");

            var origJournal = await db.Journals.Include(j => j.Lines).FirstAsync(j => j.Id == run.PostedJournalId);
            var period = await FeesAndFinanceEndpoints.EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var rev = origJournal.CreateMirrorReversal(period, await numbering.NextAsync(current.SchoolId, "journal"), req.Reason.Trim(), current.UserId);
            db.Journals.Add(rev);

            run.ReversalJournalId = rev.Id;
            run.ReversalReason = req.Reason.Trim();
            run.Status = PayrollRunStatus.Reversed;
            await db.SaveChangesAsync();
            await audit.RecordAsync("PayrollRunReversed", "PayrollRun", run.Id.ToString(), reason: req.Reason);
            await tx.CommitAsync();
            return Results.Ok(new { run.Id, run.Status, reversalJournalId = rev.Id });
        });

        api.MapGet("/payroll/payslips/mine", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var ownEmployeeId = await db.Employees.AsNoTracking()
                .Where(e => e.SchoolId == current.SchoolId && e.UserId == current.UserId)
                .Select(e => (Guid?)e.Id)
                .FirstOrDefaultAsync();
            if (ownEmployeeId is null)
                return Results.Ok(Array.Empty<object>());

            var slips = await db.Payslips.AsNoTracking()
                .Where(p => p.SchoolId == current.SchoolId && p.EmployeeId == ownEmployeeId.Value)
                .Join(
                    db.PayrollRuns.AsNoTracking().Where(r => r.SchoolId == current.SchoolId),
                    p => p.PayrollRunId,
                    r => r.Id,
                    (p, r) => new
                    {
                        p.Id,
                        p.PayrollRunId,
                        runNumber = r.RunNumber,
                        payPeriodCode = r.PayPeriodCode,
                        runStatus = r.Status,
                        p.EmployeeId,
                        p.EmployeeNameSnapshot,
                        p.EmployeeCodeSnapshot,
                        p.BasicPay,
                        p.TotalAllowances,
                        p.TotalDeductions,
                        p.NetPay,
                        p.PrintCount,
                        createdAtUtc = r.CreatedAtUtc
                    })
                .OrderByDescending(x => x.createdAtUtc)
                .ToListAsync();

            return Results.Ok(slips);
        });

        api.MapGet("/payroll/payslips/{id:guid}/pdf", async (Guid id, ICurrentUserContext current, OmegaSchoolDbContext db, IPdfRenderer pdf) =>
        {
            var slip = await db.Payslips.FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Payslip", id);
            var emp = await db.Employees.AsNoTracking().FirstAsync(e => e.Id == slip.EmployeeId);
            var isPrivileged = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor);
            if (!isPrivileged && emp.UserId != current.UserId)
                throw DomainException.Forbidden();

            var run = await db.PayrollRuns.AsNoTracking().FirstAsync(r => r.Id == slip.PayrollRunId);
            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);

            var tmpl = await db.DocumentTemplates.Include(t => t.Versions)
                .FirstOrDefaultAsync(t => t.SchoolId == current.SchoolId && t.TemplateKey == "payslip_a5");
            var html = tmpl?.Versions.OrderByDescending(v => v.VersionNumber).FirstOrDefault()?.HtmlContent
                ?? "<html><body><h1>{{ school_name }}</h1><p>Payslip: {{ employee_name }} - Net INR {{ net_pay }}</p></body></html>";

            var lines = JsonSerializer.Deserialize<List<Dictionary<string, string>>>(slip.BreakdownJson) ?? [];
            slip.PrintCount++;
            await db.SaveChangesAsync();

            var bytes = await pdf.RenderHtmlToPdfAsync(html, new
            {
                SchoolName = school.Name,
                SchoolAddress = $"{school.Address}, {school.City}",
                PayPeriod = run.PayPeriodCode,
                RunNumber = run.RunNumber,
                EmployeeName = slip.EmployeeNameSnapshot,
                EmployeeCode = slip.EmployeeCodeSnapshot,
                Department = emp.Department,
                Designation = emp.Designation,
                BasicPay = CryptoHelpers.FormatIndianRupees(slip.BasicPay),
                TotalAllowances = CryptoHelpers.FormatIndianRupees(slip.TotalAllowances),
                TotalDeductions = CryptoHelpers.FormatIndianRupees(slip.TotalDeductions),
                NetPay = CryptoHelpers.FormatIndianRupees(slip.NetPay),
                Lines = lines.Select(l => new
                {
                    Name = l.GetValueOrDefault("name", ""),
                    Type = l.GetValueOrDefault("type", ""),
                    Amount = l.GetValueOrDefault("amount", "")
                }).ToList()
            }, "A5", true);
            return Results.File(bytes, "application/pdf", $"Payslip-{slip.EmployeeCodeSnapshot}-{run.PayPeriodCode}.pdf");
        });

        // EVT: School Calendar & Holiday CSV import
        api.MapGet("/events", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.SchoolEvents.AsNoTracking().Where(e => e.SchoolId == current.SchoolId).OrderBy(e => e.StartDate).ToListAsync()));

        api.MapPost("/events", async (CreateSchoolEventRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            if (req.EndDate < req.StartDate) throw DomainException.Validation("EndDate cannot precede StartDate.");
            var evt = new SchoolEvent
            {
                SchoolId = current.SchoolId,
                Title = req.Title.Trim(),
                Category = req.Category.Trim(),
                Description = req.Description?.Trim(),
                StartDate = req.StartDate,
                EndDate = req.EndDate,
                IsHoliday = req.IsHoliday,
                Audience = req.Audience.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.SchoolEvents.Add(evt);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/events/{evt.Id}", evt);
        });

        api.MapPost("/events/import-csv", async (HttpRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            using var reader = new StreamReader(req.Body);
            var text = await reader.ReadToEndAsync();
            var lines = text.Replace("\r\n", "\n").Split('\n', StringSplitOptions.RemoveEmptyEntries);
            var imported = 0;
            for (var i = 1; i < lines.Length && i <= 500; i++)
            {
                var cols = lines[i].Split(',');
                if (cols.Length < 3 || !DateOnly.TryParse(cols[1].Trim(), out var start)) continue;
                var end = DateOnly.TryParse(cols[2].Trim(), out var parsedEnd) ? parsedEnd : start;
                var cat = cols.Length > 3 ? cols[3].Trim() : "Holiday";
                db.SchoolEvents.Add(new SchoolEvent
                {
                    SchoolId = current.SchoolId,
                    Title = cols[0].Trim(),
                    StartDate = start,
                    EndDate = end >= start ? end : start,
                    Category = cat,
                    IsHoliday = cat.Equals("Holiday", StringComparison.OrdinalIgnoreCase),
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                imported++;
            }
            await db.SaveChangesAsync();
            return Results.Ok(new { importedCount = imported });
        });
    }

    private static async Task<Account> EnsureAccountAsync(OmegaSchoolDbContext db, Guid schoolId, string code, string name, AccountType type, Guid actorId)
    {
        var acc = await db.Accounts.FirstOrDefaultAsync(a => a.SchoolId == schoolId && a.Code == code);
        if (acc is not null) return acc;
        acc = new Account { SchoolId = schoolId, Code = code, Name = name, Type = type, IsSystem = true, IsActive = true, CreatedBy = actorId, UpdatedBy = actorId };
        db.Accounts.Add(acc);
        await db.SaveChangesAsync();
        return acc;
    }
}
