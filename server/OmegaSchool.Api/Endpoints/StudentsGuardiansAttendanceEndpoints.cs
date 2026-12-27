using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Attendance;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record CreateStudentRequest(
    string FullName,
    string? LocalScriptName,
    string? MeiteiMayekName,
    DateOnly DateOfBirth,
    string Gender,
    Guid AcademicYearId,
    Guid GradeLevelId,
    Guid SectionId,
    string? RollNumber = null,
    string? EmergencyPhone = null,
    string? GuardianName = null,
    string? GuardianPhone = null);

public sealed record TransferEnrolmentRequest(Guid TargetGradeLevelId, Guid TargetSectionId, DateOnly EffectiveDate, string Reason);
public sealed record PromoteStudentsRequest(Guid FromAcademicYearId, Guid ToAcademicYearId, Guid ToGradeLevelId, Guid ToSectionId, Guid[] StudentIds);
public sealed record WithdrawStudentRequest(DateOnly WithdrawalDate, string Reason);
public sealed record CreateGuardianRequest(string FullName, string? Phone, string? Email, string? Occupation, string? Address, Guid? UserId = null);
public sealed record LinkGuardianRequest(Guid StudentId, string Relationship, bool IsPrimary = false, bool IsEmergencyContact = false, bool CanViewAcademic = true, bool CanViewFinance = true);

public sealed record AttendanceItemDto(Guid EnrolmentId, Guid StudentId, AttendanceStatus Status, string? Remarks = null);
public sealed record AttendanceBatchRequest(Guid AcademicYearId, Guid SectionId, DateOnly SessionDate, string SessionSlot, AttendanceItemDto[] Items);
public sealed record CorrectAttendanceRequest(AttendanceStatus NewStatus, string Reason);

public static class StudentsGuardiansAttendanceEndpoints
{
    public static void MapStudentsGuardiansAttendanceEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // STU: Paginated authorized student list
        api.MapGet("/students", async (
            string? search,
            Guid? sectionId,
            int? pageSize,
            Guid? cursor,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            authz.EnsureNoStudentPiiForSupport();
            var allowedIds = await authz.GetAuthorizedStudentIdsAsync();
            var q = db.Students.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && allowedIds.Contains(s.Id));

            if (!string.IsNullOrWhiteSpace(search))
            {
                var term = search.Trim().ToLower();
                q = q.Where(s => s.FullName.ToLower().Contains(term) || s.AdmissionNumber.ToLower().Contains(term) ||
                                 (s.LocalScriptName != null && s.LocalScriptName.Contains(search.Trim())));
            }

            if (sectionId is not null)
            {
                var enrolledIds = db.Enrolments.Where(e => e.SectionId == sectionId && e.IsActive).Select(e => e.StudentId);
                q = q.Where(s => enrolledIds.Contains(s.Id));
            }

            if (cursor is not null) q = q.Where(s => s.Id.CompareTo(cursor.Value) > 0);
            var requested = pageSize ?? 50;
            var take = requested <= 0 ? 50 : Math.Min(requested, 200);
            var items = await q.OrderBy(s => s.Id).Take(take + 1).Select(s => new
            {
                s.Id,
                s.AdmissionNumber,
                s.FullName,
                s.LocalScriptName,
                s.MeiteiMayekName,
                s.DateOfBirth,
                s.Gender,
                s.Status,
                s.RollNumber,
                s.EmergencyPhone,
                s.RowVersion
            }).ToListAsync();

            var hasMore = items.Count > take;
            if (hasMore) items.RemoveAt(items.Count - 1);
            return Results.Ok(new
            {
                items,
                nextCursor = hasMore ? items.Last().Id : (Guid?)null
            });
        });

        api.MapGet("/students/{id:guid}", async (
            Guid id,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessStudentAsync(id);
            var student = await db.Students.AsNoTracking()
                .Include(s => s.Enrolments)
                .Include(s => s.GuardianLinks).ThenInclude(l => l.Guardian)
                .FirstOrDefaultAsync(s => s.Id == id && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Student", id);
            return Results.Ok(student);
        });

        api.MapPost("/students", async (
            CreateStudentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IChangeFeedWriter feed,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            var admNo = await numbering.NextAsync(current.SchoolId, "admission");
            var student = new Student
            {
                SchoolId = current.SchoolId,
                AdmissionNumber = admNo,
                FullName = req.FullName.Trim(),
                LocalScriptName = req.LocalScriptName?.Trim(),
                MeiteiMayekName = req.MeiteiMayekName?.Trim(),
                DateOfBirth = req.DateOfBirth,
                Gender = req.Gender.Trim(),
                RollNumber = req.RollNumber?.Trim(),
                EmergencyPhone = req.EmergencyPhone?.Trim(),
                AdmissionDate = DateOnly.FromDateTime(DateTime.UtcNow),
                Status = StudentStatus.Active,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Students.Add(student);

            var enrolment = new Enrolment
            {
                SchoolId = current.SchoolId,
                StudentId = student.Id,
                AcademicYearId = req.AcademicYearId,
                GradeLevelId = req.GradeLevelId,
                SectionId = req.SectionId,
                RollNumber = req.RollNumber?.Trim(),
                StartDate = DateOnly.FromDateTime(DateTime.UtcNow),
                IsActive = true,
                EnrolmentStatus = "Active",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Enrolments.Add(enrolment);

            if (!string.IsNullOrWhiteSpace(req.GuardianName))
            {
                var g = new Guardian
                {
                    SchoolId = current.SchoolId,
                    FullName = req.GuardianName.Trim(),
                    Phone = req.GuardianPhone?.Trim(),
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.Guardians.Add(g);
                db.StudentGuardians.Add(new StudentGuardian
                {
                    SchoolId = current.SchoolId,
                    StudentId = student.Id,
                    GuardianId = g.Id,
                    Relationship = "Parent",
                    IsPrimary = true,
                    IsEmergencyContact = true,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
            }

            await feed.AppendAsync("Student", student.Id, "Upsert", 1, new { student.Id, student.AdmissionNumber, student.FullName }, req.SectionId, student.Id);
            await db.SaveChangesAsync();
            await audit.RecordAsync("StudentCreated", "Student", student.Id.ToString());
            return Results.Created($"/api/v1/students/{student.Id}", new { student.Id, student.AdmissionNumber, enrolmentId = enrolment.Id });
        });

        // Dated class transfer (never overwrites history)
        api.MapPost("/enrolments/{id:guid}/transfer", async (
            Guid id,
            TransferEnrolmentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            var oldEnrol = await db.Enrolments.FirstOrDefaultAsync(e => e.Id == id && e.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Enrolment", id);
            oldEnrol.IsActive = false;
            oldEnrol.EndDate = req.EffectiveDate;
            oldEnrol.EnrolmentStatus = "Transferred";

            var newEnrol = new Enrolment
            {
                SchoolId = current.SchoolId,
                StudentId = oldEnrol.StudentId,
                AcademicYearId = oldEnrol.AcademicYearId,
                GradeLevelId = req.TargetGradeLevelId,
                SectionId = req.TargetSectionId,
                StartDate = req.EffectiveDate,
                IsActive = true,
                EnrolmentStatus = "Active",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Enrolments.Add(newEnrol);
            db.StudentTransfers.Add(new StudentTransfer
            {
                SchoolId = current.SchoolId,
                StudentId = oldEnrol.StudentId,
                FromEnrolmentId = oldEnrol.Id,
                ToEnrolmentId = newEnrol.Id,
                EffectiveDate = req.EffectiveDate,
                Reason = req.Reason.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            await db.SaveChangesAsync();
            await audit.RecordAsync("EnrolmentTransferred", "Enrolment", newEnrol.Id.ToString(), reason: req.Reason);
            return Results.Ok(new { fromEnrolmentId = oldEnrol.Id, toEnrolmentId = newEnrol.Id });
        });

        api.MapPost("/enrolments/promote", async (
            PromoteStudentsRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();

            var promoted = 0;
            foreach (var sid in req.StudentIds.Distinct())
            {
                var prior = await db.Enrolments.FirstOrDefaultAsync(e =>
                    e.SchoolId == current.SchoolId && e.StudentId == sid && e.AcademicYearId == req.FromAcademicYearId && e.IsActive);
                if (prior is not null)
                {
                    prior.IsActive = false;
                    prior.EnrolmentStatus = "Promoted";
                    prior.EndDate = DateOnly.FromDateTime(DateTime.UtcNow);
                }

                db.Enrolments.Add(new Enrolment
                {
                    SchoolId = current.SchoolId,
                    StudentId = sid,
                    AcademicYearId = req.ToAcademicYearId,
                    GradeLevelId = req.ToGradeLevelId,
                    SectionId = req.ToSectionId,
                    StartDate = DateOnly.FromDateTime(DateTime.UtcNow),
                    IsActive = true,
                    EnrolmentStatus = "Active",
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                promoted++;
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("StudentsPromoted", "AcademicYear", req.ToAcademicYearId.ToString(), detailsRedacted: new { promoted });
            return Results.Ok(new { promotedCount = promoted });
        });

        api.MapPost("/students/{id:guid}/withdraw", async (
            Guid id,
            WithdrawStudentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();

            var student = await db.Students.FirstOrDefaultAsync(s => s.Id == id && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Student", id);
            student.Status = StudentStatus.Withdrawn;
            student.WithdrawalDate = req.WithdrawalDate;
            student.WithdrawalReason = req.Reason.Trim();

            var active = await db.Enrolments.Where(e => e.SchoolId == current.SchoolId && e.StudentId == id && e.IsActive).ToListAsync();
            foreach (var e in active)
            {
                e.IsActive = false;
                e.EndDate = req.WithdrawalDate;
                e.EnrolmentStatus = "Withdrawn";
            }

            var tcNumber = await numbering.NextAsync(current.SchoolId, "tc");
            await db.SaveChangesAsync();
            await audit.RecordAsync("StudentWithdrawn", "Student", id.ToString(), reason: req.Reason);
            return Results.Ok(new { student.Id, student.Status, tcNumber });
        });

        // GUA: Guardians & linking
        api.MapPost("/guardians", async (
            CreateGuardianRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            var g = new Guardian
            {
                SchoolId = current.SchoolId,
                FullName = req.FullName.Trim(),
                Phone = req.Phone?.Trim(),
                Email = req.Email?.Trim(),
                Occupation = req.Occupation?.Trim(),
                Address = req.Address?.Trim(),
                UserId = req.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Guardians.Add(g);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/guardians/{g.Id}", g);
        });

        api.MapPost("/guardians/{id:guid}/links", async (
            Guid id,
            LinkGuardianRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            var link = new StudentGuardian
            {
                SchoolId = current.SchoolId,
                GuardianId = id,
                StudentId = req.StudentId,
                Relationship = req.Relationship.Trim(),
                IsPrimary = req.IsPrimary,
                IsEmergencyContact = req.IsEmergencyContact,
                CanViewAcademic = req.CanViewAcademic,
                CanViewFinance = req.CanViewFinance,
                IsVerified = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.StudentGuardians.Add(link);
            await db.SaveChangesAsync();
            await audit.RecordAsync("GuardianLinked", "StudentGuardian", link.Id.ToString());
            return Results.Ok(link);
        });

        // ATT: Attendance roster, batch upsert, correction, monthly summary
        api.MapGet("/sections/{sectionId:guid}/attendance", async (
            Guid sectionId,
            DateOnly? date,
            string? sessionSlot,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessSectionAsync(sectionId, requireWrite: false);
            var targetDate = date ?? DateOnly.FromDateTime(DateTime.UtcNow);
            var slot = string.IsNullOrWhiteSpace(sessionSlot) ? "Morning" : sessionSlot.Trim();

            var roster = await db.Enrolments.AsNoTracking()
                .Include(e => e.Student)
                .Where(e => e.SchoolId == current.SchoolId && e.SectionId == sectionId && e.IsActive)
                .OrderBy(e => e.RollNumber).ThenBy(e => e.Student!.FullName)
                .Select(e => new { e.Id, e.StudentId, e.RollNumber, fullName = e.Student!.FullName, admissionNumber = e.Student.AdmissionNumber })
                .ToListAsync();

            var session = await db.AttendanceSessions.AsNoTracking()
                .Include(s => s.Records)
                .FirstOrDefaultAsync(s => s.SectionId == sectionId && s.SessionDate == targetDate && s.SessionSlot == slot);

            return Results.Ok(new { sectionId, date = targetDate, sessionSlot = slot, session, roster });
        });

        api.MapPost("/attendance/batch", async (
            AttendanceBatchRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IChangeFeedWriter feed,
            IAuditService audit,
            IHubContext<SchoolHub> hub) =>
        {
            await authz.EnsureCanAccessSectionAsync(req.SectionId, requireWrite: true);
            var slot = string.IsNullOrWhiteSpace(req.SessionSlot) ? "Morning" : req.SessionSlot.Trim();

            await using var tx = await db.Database.BeginTransactionAsync();
            var session = await db.AttendanceSessions
                .Include(s => s.Records)
                .FirstOrDefaultAsync(s => s.SectionId == req.SectionId && s.SessionDate == req.SessionDate && s.SessionSlot == slot);

            if (session is null)
            {
                session = new AttendanceSession
                {
                    SchoolId = current.SchoolId,
                    AcademicYearId = req.AcademicYearId,
                    SectionId = req.SectionId,
                    SessionDate = req.SessionDate,
                    SessionSlot = slot,
                    SubmittedByUserId = current.UserId,
                    SubmittedAtUtc = DateTimeOffset.UtcNow,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.AttendanceSessions.Add(session);
            }
            else if (session.IsLocked)
            {
                throw DomainException.Conflict("Attendance session is locked. Use audited correction endpoint.");
            }

            foreach (var item in req.Items.DistinctBy(i => i.EnrolmentId))
            {
                var existing = session.Records.FirstOrDefault(r => r.EnrolmentId == item.EnrolmentId);
                if (existing is null)
                {
                    existing = new AttendanceRecord
                    {
                        SchoolId = current.SchoolId,
                        AttendanceSessionId = session.Id,
                        EnrolmentId = item.EnrolmentId,
                        StudentId = item.StudentId,
                        Status = item.Status,
                        Remarks = item.Remarks?.Trim(),
                        CreatedBy = current.UserId,
                        UpdatedBy = current.UserId
                    };
                    session.Records.Add(existing);
                }
                else
                {
                    existing.Status = item.Status;
                    existing.Remarks = item.Remarks?.Trim();
                    existing.UpdatedBy = current.UserId;
                }
            }

            await feed.AppendAsync("AttendanceSession", session.Id, "Upsert", session.RowVersion + 1,
                new { session.Id, session.SectionId, session.SessionDate, count = req.Items.Length },
                scopeSectionId: req.SectionId);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("AttendanceBatchSaved", "AttendanceSession", session.Id.ToString(), detailsRedacted: new { count = req.Items.Length });
            await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.AttendanceUpdated, new { sessionId = session.Id, session.SectionId, session.SessionDate, recordCount = session.Records.Count });
            return Results.Ok(new { sessionId = session.Id, recordCount = session.Records.Count, session.RowVersion });
        });

        api.MapPost("/attendance/{recordId:guid}/correct", async (
            Guid recordId,
            CorrectAttendanceRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden("Only Principal or SchoolAdmin can apply post-submission attendance corrections.");

            var rec = await db.AttendanceRecords.FirstOrDefaultAsync(r => r.Id == recordId && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("AttendanceRecord", recordId);

            db.AttendanceCorrections.Add(new AttendanceCorrection
            {
                SchoolId = current.SchoolId,
                AttendanceRecordId = rec.Id,
                PreviousStatus = rec.Status,
                NewStatus = req.NewStatus,
                Reason = req.Reason.Trim(),
                ApprovedByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            rec.Status = req.NewStatus;
            rec.UpdatedBy = current.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("AttendanceCorrected", "AttendanceRecord", rec.Id.ToString(), reason: req.Reason);
            return Results.Ok(rec);
        });

        api.MapGet("/attendance/monthly-summary", async (
            Guid sectionId,
            int year,
            int month,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessSectionAsync(sectionId, requireWrite: false);
            var start = new DateOnly(year, month, 1);
            var end = start.AddMonths(1).AddDays(-1);
            var records = await db.AttendanceRecords.AsNoTracking()
                .Join(db.AttendanceSessions, r => r.AttendanceSessionId, s => s.Id, (r, s) => new { r, s })
                .Where(x => x.s.SectionId == sectionId && x.s.SessionDate >= start && x.s.SessionDate <= end)
                .GroupBy(x => x.r.StudentId)
                .Select(g => new
                {
                    studentId = g.Key,
                    present = g.Count(x => x.r.Status == AttendanceStatus.Present),
                    absent = g.Count(x => x.r.Status == AttendanceStatus.Absent),
                    late = g.Count(x => x.r.Status == AttendanceStatus.Late),
                    excused = g.Count(x => x.r.Status == AttendanceStatus.Excused)
                })
                .ToListAsync();
            return Results.Ok(new { sectionId, year, month, summary = records });
        });

        // Student-scoped attendance history & summary (Guardian / Student / authorized Staff)
        api.MapGet("/students/{studentId:guid}/attendance", async (
            Guid studentId,
            int? year,
            int? month,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessStudentAsync(studentId, requireFinance: false);

            var q = db.AttendanceRecords.AsNoTracking()
                .Join(
                    db.AttendanceSessions.AsNoTracking(),
                    r => r.AttendanceSessionId,
                    s => s.Id,
                    (r, s) => new { r, s })
                .Where(x => x.r.SchoolId == current.SchoolId && x.r.StudentId == studentId);

            if (year is >= 2000 and <= 2100 && month is >= 1 and <= 12)
            {
                var start = new DateOnly(year.Value, month.Value, 1);
                var end = start.AddMonths(1).AddDays(-1);
                q = q.Where(x => x.s.SessionDate >= start && x.s.SessionDate <= end);
            }

            var raw = await q
                .OrderByDescending(x => x.s.SessionDate)
                .ThenByDescending(x => x.s.SessionSlot)
                .Take(60)
                .Select(x => new
                {
                    id = x.r.Id,
                    sessionDate = x.s.SessionDate,
                    sessionSlot = x.s.SessionSlot,
                    statusEnum = x.r.Status,
                    remarks = x.r.Remarks
                })
                .ToListAsync();

            var present = raw.Count(x => x.statusEnum == AttendanceStatus.Present);
            var absent = raw.Count(x => x.statusEnum == AttendanceStatus.Absent);
            var late = raw.Count(x => x.statusEnum == AttendanceStatus.Late);
            var excused = raw.Count(x => x.statusEnum == AttendanceStatus.Excused);
            var total = raw.Count;
            var pct = total == 0 ? 0m : decimal.Round((present + late) * 100m / total, 1, MidpointRounding.AwayFromZero);

            return Results.Ok(new
            {
                studentId,
                summary = new { total, present, absent, late, excused, attendancePercentage = pct },
                records = raw.Select(x => new
                {
                    x.id,
                    x.sessionDate,
                    x.sessionSlot,
                    status = x.statusEnum.ToString(),
                    x.remarks
                }).ToList()
            });
        });

        // Unified Parent / Student Portal overview (strictly scoped to verified linked children)
        api.MapGet("/parent/overview", async (
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
            if (studentIds.Count == 0)
            {
                return Results.Ok(new { children = Array.Empty<object>() });
            }

            var students = await db.Students.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && studentIds.Contains(s.Id))
                .OrderBy(s => s.FullName)
                .ToListAsync();

            var enrolments = await db.Enrolments.AsNoTracking()
                .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                .ToListAsync();
            var sectionIds = enrolments.Select(e => e.SectionId).Distinct().ToList();
            var gradeIds = enrolments.Select(e => e.GradeLevelId).Distinct().ToList();
            var sections = await db.Sections.AsNoTracking()
                .Where(s => sectionIds.Contains(s.Id))
                .ToDictionaryAsync(s => s.Id);
            var grades = await db.GradeLevels.AsNoTracking()
                .Where(g => gradeIds.Contains(g.Id))
                .ToDictionaryAsync(g => g.Id);

            var attCounts = await db.AttendanceRecords.AsNoTracking()
                .Where(r => r.SchoolId == current.SchoolId && studentIds.Contains(r.StudentId))
                .GroupBy(r => r.StudentId)
                .Select(g => new
                {
                    StudentId = g.Key,
                    Total = g.Count(),
                    PresentOrLate = g.Count(x => x.Status == AttendanceStatus.Present || x.Status == AttendanceStatus.Late)
                })
                .ToDictionaryAsync(x => x.StudentId);

            var latestResults = await db.ResultRevisions.AsNoTracking()
                .Where(r => r.SchoolId == current.SchoolId && r.IsCurrent && studentIds.Contains(r.StudentId))
                .OrderByDescending(r => r.PublishedAtUtc)
                .ToListAsync();
            var latestResultByStudent = latestResults
                .GroupBy(r => r.StudentId)
                .ToDictionary(g => g.Key, g => g.First());

            var loansRaw = await db.LibraryLoans.AsNoTracking()
                .Where(l => l.SchoolId == current.SchoolId && l.ReturnedAtUtc == null && l.StudentId != null && studentIds.Contains(l.StudentId.Value))
                .Join(
                    db.LibraryCopies.AsNoTracking(),
                    l => l.CopyId,
                    c => c.Id,
                    (l, c) => new { l, c })
                .Join(
                    db.LibraryTitles.AsNoTracking(),
                    x => x.c.TitleId,
                    t => t.Id,
                    (x, t) => new { StudentId = x.l.StudentId!.Value, title = t.Title, dueDate = x.l.DueDate })
                .ToListAsync();
            var loansByStudent = loansRaw.GroupBy(x => x.StudentId).ToDictionary(g => g.Key, g => g.Select(x => new { x.title, x.dueDate }).ToList());

            var transportRaw = await db.TransportAssignments.AsNoTracking()
                .Where(ta => ta.SchoolId == current.SchoolId && ta.IsActive && studentIds.Contains(ta.StudentId))
                .Join(
                    db.TransportRoutes.AsNoTracking(),
                    ta => ta.RouteId,
                    r => r.Id,
                    (ta, r) => new { ta, r })
                .Join(
                    db.TransportVehicles.AsNoTracking(),
                    x => x.ta.VehicleId,
                    v => v.Id,
                    (x, v) => new { x.ta.StudentId, routeName = x.r.Name, vehicleRegistration = v.RegistrationNumber })
                .ToListAsync();
            var transportByStudent = transportRaw.GroupBy(x => x.StudentId).ToDictionary(g => g.Key, g => g.First());

            var hostelRaw = await db.HostelAllocations.AsNoTracking()
                .Where(ha => ha.SchoolId == current.SchoolId && ha.IsActive && studentIds.Contains(ha.StudentId))
                .Join(
                    db.HostelRooms.AsNoTracking(),
                    ha => ha.RoomId,
                    rm => rm.Id,
                    (ha, rm) => new { ha, rm })
                .Join(
                    db.HostelBuildings.AsNoTracking(),
                    x => x.rm.BuildingId,
                    b => b.Id,
                    (x, b) => new { x.ha.StudentId, buildingName = b.Name, roomNumber = x.rm.RoomNumber, bedNumber = x.ha.BedNumber })
                .ToListAsync();
            var hostelByStudent = hostelRaw.GroupBy(x => x.StudentId).ToDictionary(g => g.Key, g => g.First());

            var children = new List<object>();
            foreach (var st in students)
            {
                var enr = enrolments.FirstOrDefault(e => e.StudentId == st.Id);
                var className = "-";
                if (enr is not null)
                {
                    var gName = grades.TryGetValue(enr.GradeLevelId, out var gObj) ? gObj.Name : "";
                    var sName = sections.TryGetValue(enr.SectionId, out var sObj) ? sObj.Name : "";
                    className = string.Join(" - ", new[] { gName, sName }.Where(p => !string.IsNullOrWhiteSpace(p)));
                    if (string.IsNullOrWhiteSpace(className)) className = "-";
                }

                attCounts.TryGetValue(st.Id, out var att);
                var attTotal = att?.Total ?? 0;
                var attPresent = att?.PresentOrLate ?? 0;
                var attPct = attTotal == 0 ? 0m : decimal.Round(attPresent * 100m / attTotal, 1, MidpointRounding.AwayFromZero);

                var canViewFinance = await authz.CanAccessStudentAsync(st.Id, requireFinance: true);
                decimal? feeBalanceDue = null;
                if (canViewFinance)
                {
                    feeBalanceDue = await db.Invoices.AsNoTracking()
                        .Where(i => i.SchoolId == current.SchoolId
                                    && i.StudentId == st.Id
                                    && i.Status != OmegaSchool.Domain.Fees.InvoiceStatus.Paid
                                    && i.Status != OmegaSchool.Domain.Fees.InvoiceStatus.Voided)
                        .SumAsync(i => (decimal?)(i.TotalAmount - i.ConcessionAmount - i.PaidAmount)) ?? 0m;
                }

                latestResultByStudent.TryGetValue(st.Id, out var resRev);
                loansByStudent.TryGetValue(st.Id, out var childLoans);
                transportByStudent.TryGetValue(st.Id, out var childTransport);
                hostelByStudent.TryGetValue(st.Id, out var childHostel);

                children.Add(new
                {
                    studentId = st.Id,
                    admissionNumber = st.AdmissionNumber,
                    fullName = st.FullName,
                    localScriptName = st.LocalScriptName,
                    meiteiMayekName = st.MeiteiMayekName,
                    className,
                    sectionId = enr?.SectionId,
                    attendancePercentage = attPct,
                    attendancePresent = attPresent,
                    attendanceTotal = attTotal,
                    canViewFinance,
                    feeBalanceDue,
                    latestGrade = resRev?.Grade,
                    latestPercentage = resRev?.Percentage,
                    latestRevisionId = resRev?.Id,
                    activeLibraryLoans = childLoans is null ? Array.Empty<object>() : childLoans.Cast<object>().ToArray(),
                    transport = childTransport is null ? null : new { childTransport.routeName, childTransport.vehicleRegistration },
                    hostel = childHostel is null ? null : new { childHostel.buildingName, childHostel.roomNumber, childHostel.bedNumber }
                });
            }

            return Results.Ok(new { children });
        });
    }
}
