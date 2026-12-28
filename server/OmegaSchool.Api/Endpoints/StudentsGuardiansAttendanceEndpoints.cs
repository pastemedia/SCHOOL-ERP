using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Application.Attendance;
using OmegaSchool.Application.Common;
using OmegaSchool.Application.Finance;
using OmegaSchool.Domain.Attendance;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Students;
using OmegaSchool.Domain.SystemEntities;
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
public sealed record PromoteStudentsRequest(Guid FromAcademicYearId, Guid ToAcademicYearId, Guid ToGradeLevelId, Guid ToSectionId, Guid[] StudentIds, Guid? FromSectionId = null);
public sealed record WithdrawStudentRequest(DateOnly WithdrawalDate, string Reason);
public sealed record CreateGuardianRequest(string FullName, string? Phone, string? Email, string? Occupation, string? Address, Guid? UserId = null);
public sealed record LinkGuardianRequest(Guid StudentId, string Relationship, bool IsPrimary = false, bool IsEmergencyContact = false, bool CanViewAcademic = true, bool CanViewFinance = true, bool CanChat = false);

public sealed record AttendanceItemDto(Guid EnrolmentId, Guid StudentId, AttendanceStatus Status, string? Remarks = null);
public sealed record AttendanceBatchRequest(Guid AcademicYearId, Guid SectionId, DateOnly SessionDate, string SessionSlot, AttendanceItemDto[] Items, long? BaseVersion = null);
public sealed record CorrectAttendanceRequest(AttendanceStatus NewStatus, string Reason);

public sealed record UpsertBiometricDeviceRequest(
    string DeviceCode,
    string Name,
    string Vendor = "GenericCsv",
    string? Location = null,
    string LateCutoffTime = "08:30",
    string DefaultSessionSlot = "Morning",
    string? WebhookSecret = null,
    bool IsActive = true);

public sealed record BiometricWebhookPunchDto(
    string Identifier,
    DateOnly SessionDate,
    string? PunchTime = null,
    string? ExplicitStatus = null,
    string? SessionSlot = null);

public sealed record BiometricWebhookBatchRequest(BiometricWebhookPunchDto[] Punches);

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

            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            await EnrolmentGuard.RequireSeatsAsync(db, current.SchoolId, req.AcademicYearId, req.GradeLevelId, req.SectionId);
            if (string.IsNullOrWhiteSpace(req.FullName) || req.DateOfBirth > await db.SchoolDateAsync(current.SchoolId))
                throw DomainException.Validation("Enter a student name and valid birth date.");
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
                AdmissionDate = await db.SchoolDateAsync(current.SchoolId),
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
                StartDate = await db.SchoolDateAsync(current.SchoolId),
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
            await transaction.CommitAsync();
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

            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            var oldEnrol = await db.Enrolments.FirstOrDefaultAsync(e => e.Id == id && e.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Enrolment", id);
            if (!oldEnrol.IsActive || req.TargetSectionId == oldEnrol.SectionId ||
                req.EffectiveDate < oldEnrol.StartDate || string.IsNullOrWhiteSpace(req.Reason))
                throw DomainException.Validation("Use a current enrolment, different section, valid date and transfer reason.");
            await EnrolmentGuard.RequireSeatsAsync(db, current.SchoolId, oldEnrol.AcademicYearId, req.TargetGradeLevelId, req.TargetSectionId);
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
            await transaction.CommitAsync();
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

            if (req.StudentIds is not { Length: > 0 }) throw DomainException.Validation("Select students to promote.");
            var ids = req.StudentIds.Distinct().ToArray();
            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            var source = await db.AcademicYears.SingleOrDefaultAsync(y => y.SchoolId == current.SchoolId && y.Id == req.FromAcademicYearId);
            if (source is null || !await db.AcademicYears.AnyAsync(y => y.SchoolId == current.SchoolId &&
                y.Id == req.ToAcademicYearId && y.StartDate > source.EndDate))
                throw DomainException.Validation("Choose a later academic year.");
            await EnrolmentGuard.RequireSeatsAsync(db, current.SchoolId, req.ToAcademicYearId, req.ToGradeLevelId, req.ToSectionId, ids.Length);
            var active = await db.Enrolments.Where(e => e.SchoolId == current.SchoolId && e.IsActive && ids.Contains(e.StudentId)).ToListAsync();
            if (active.Count != ids.Length || active.Select(e => e.StudentId).Distinct().Count() != ids.Length ||
                active.Any(e => e.AcademicYearId != req.FromAcademicYearId || (req.FromSectionId.HasValue && e.SectionId != req.FromSectionId)) ||
                await db.Students.CountAsync(s => s.SchoolId == current.SchoolId && ids.Contains(s.Id) && s.Status == StudentStatus.Active) != ids.Length)
                throw DomainException.Conflict("The roster changed. Refresh and select active students again.");
            var promoted = 0;
            foreach (var prior in active)
            {
                var sid = prior.StudentId;
                prior.IsActive = false;
                prior.EnrolmentStatus = "Promoted";
                prior.EndDate = await db.SchoolDateAsync(current.SchoolId);
                prior.UpdatedBy = current.UserId;

                db.Enrolments.Add(new Enrolment
                {
                    SchoolId = current.SchoolId,
                    StudentId = sid,
                    AcademicYearId = req.ToAcademicYearId,
                    GradeLevelId = req.ToGradeLevelId,
                    SectionId = req.ToSectionId,
                    StartDate = await db.SchoolDateAsync(current.SchoolId),
                    IsActive = true,
                    EnrolmentStatus = "Active",
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                promoted++;
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("StudentsPromoted", "AcademicYear", req.ToAcademicYearId.ToString(), detailsRedacted: new { promoted });
            await transaction.CommitAsync();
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

            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            var student = await db.Students.FirstOrDefaultAsync(s => s.Id == id && s.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Student", id);
            if (student.Status != StudentStatus.Active || string.IsNullOrWhiteSpace(req.Reason) || req.WithdrawalDate < student.AdmissionDate)
                throw DomainException.Validation("Check the active student, withdrawal date and reason.");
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
            await transaction.CommitAsync();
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

            if (req.UserId != null && !await (from u in db.Users
                join link in db.UserRoles on u.Id equals link.UserId
                join role in db.Roles on link.RoleId equals role.Id
                where u.Id == req.UserId && u.SchoolId == current.SchoolId && u.IsActive && role.Name == RoleNames.Guardian
                select u.Id).AnyAsync()) throw DomainException.Validation("Choose an active guardian account.");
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

            if (!await db.Guardians.AnyAsync(g => g.SchoolId == current.SchoolId && g.Id == id) ||
                !await db.Students.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == req.StudentId))
                throw DomainException.Validation("Choose a guardian and student at this school.");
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
                CanChat = req.CanChat,
                IsVerified = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal),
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
            var targetDate = date ?? await db.SchoolDateAsync(current.SchoolId);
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
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            if (!await EnrolmentGuard.ValidRosterAsync(db, current.SchoolId, req))
                throw DomainException.Validation("Attendance must match the active class roster.");
            var session = await db.AttendanceSessions
                .Include(s => s.Records)
                .FirstOrDefaultAsync(s => s.SchoolId == current.SchoolId && s.SectionId == req.SectionId && s.SessionDate == req.SessionDate && s.SessionSlot == slot);

            if (req.BaseVersion.HasValue && req.BaseVersion != (session?.RowVersion ?? 0))
                throw DomainException.Conflict("Attendance changed. Reload the roster before saving.");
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

            session.SubmittedByUserId = current.UserId;
            session.SubmittedAtUtc = DateTimeOffset.UtcNow;
            session.UpdatedBy = current.UserId;
            var records = session.Records.ToDictionary(r => r.EnrolmentId);
            foreach (var item in req.Items.DistinctBy(i => i.EnrolmentId))
            {
                records.TryGetValue(item.EnrolmentId, out var existing);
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

            await feed.AppendAsync("AttendanceSession", session.Id, "Upsert", db.Entry(session).State == EntityState.Added ? 1 : session.RowVersion + 1,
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

        // ---- Milestone 12: UDISE+ & APAAR Compliance Summary and Formula-Safe CSV Exports ----
        api.MapGet("/exports/compliance-summary", async (Guid? academicYearId, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var school = await db.Schools.AsNoTracking().FirstOrDefaultAsync(s => s.Id == current.SchoolId);
            var year = academicYearId is not null
                ? await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.Id == academicYearId.Value && y.SchoolId == current.SchoolId)
                : await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.SchoolId == current.SchoolId && y.IsCurrent);

            var students = await db.Students.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && s.Status == StudentStatus.Active)
                .Select(s => new { s.Id, s.PenNumber, s.ApaarNumber })
                .ToListAsync();
            var activeIds = students.Select(s => s.Id).ToHashSet();

            var consentCount = await db.ConsentRecords.AsNoTracking()
                .Where(c => c.SchoolId == current.SchoolId && c.IsGranted && activeIds.Contains(c.StudentId) && c.ConsentType.ToLower().Contains("apaar"))
                .Select(c => c.StudentId)
                .Distinct()
                .CountAsync();

            var penLinked = students.Count(s => !string.IsNullOrWhiteSpace(s.PenNumber));
            var apaarLinked = students.Count(s => !string.IsNullOrWhiteSpace(s.ApaarNumber));
            var apaarValid = students.Count(s => PaymentGatewayHelpers.IsValidApaarId(s.ApaarNumber));

            return Results.Ok(new
            {
                udiseCode = school?.UdiseCode ?? "",
                academicYear = year?.Code ?? "",
                totalActiveStudents = students.Count,
                penLinkedCount = penLinked,
                apaarLinkedCount = apaarLinked,
                apaarValidFormatCount = apaarValid,
                apaarConsentCount = consentCount,
                missingApaarCount = students.Count - apaarLinked,
                missingPenCount = students.Count - penLinked
            });
        });

        api.MapGet("/exports/udise-students", async (Guid? academicYearId, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var school = await db.Schools.AsNoTracking().FirstOrDefaultAsync(s => s.Id == current.SchoolId);
            var year = academicYearId is not null
                ? await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.Id == academicYearId.Value && y.SchoolId == current.SchoolId)
                : await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.SchoolId == current.SchoolId && y.IsCurrent);

            var students = await db.Students.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && s.Status == StudentStatus.Active)
                .OrderBy(s => s.AdmissionNumber)
                .ToListAsync();
            var enrolQ = db.Enrolments.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.IsActive);
            if (year is not null) enrolQ = enrolQ.Where(e => e.AcademicYearId == year.Id);
            var enrolBySt = (await enrolQ.ToListAsync()).GroupBy(e => e.StudentId).ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.StartDate).First());
            var grades = await db.GradeLevels.AsNoTracking().Where(g => g.SchoolId == current.SchoolId).ToDictionaryAsync(g => g.Id, g => g.Name);
            var sections = await db.Sections.AsNoTracking().Where(s => s.SchoolId == current.SchoolId).ToDictionaryAsync(s => s.Id, s => s.Name);
            var links = await db.StudentGuardians.AsNoTracking()
                .Where(sg => sg.SchoolId == current.SchoolId && !sg.IsRevoked)
                .Join(db.Guardians.AsNoTracking(), sg => sg.GuardianId, g => g.Id, (sg, g) => new { sg.StudentId, sg.IsPrimary, g.FullName, g.Phone })
                .ToListAsync();
            var guardianBySt = links.GroupBy(x => x.StudentId).ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.IsPrimary).First());

            var sb = new StringBuilder();
            var headers = new[] { "UDISE_Code", "Academic_Year", "Admission_Number", "Student_Name", "Local_Script_Name", "Date_Of_Birth", "Gender", "Category_Code", "Grade", "Section", "Roll_Number", "PEN_Number", "APAAR_ID", "Admission_Date", "Guardian_Name", "Guardian_Phone", "Address", "Status" };
            sb.AppendLine(string.Join(",", headers));

            foreach (var s in students)
            {
                enrolBySt.TryGetValue(s.Id, out var enr);
                guardianBySt.TryGetValue(s.Id, out var g);
                var vals = new[]
                {
                    school?.UdiseCode ?? "",
                    year?.Code ?? "",
                    s.AdmissionNumber,
                    s.FullName,
                    s.LocalScriptName ?? s.MeiteiMayekName ?? "",
                    s.DateOfBirth.ToString("yyyy-MM-dd"),
                    s.Gender,
                    s.CategoryCode ?? "",
                    enr is not null && grades.TryGetValue(enr.GradeLevelId, out var gn) ? gn : "",
                    enr is not null && sections.TryGetValue(enr.SectionId, out var sn) ? sn : "",
                    enr?.RollNumber ?? s.RollNumber ?? "",
                    s.PenNumber ?? "",
                    s.ApaarNumber ?? "",
                    s.AdmissionDate.ToString("yyyy-MM-dd"),
                    g?.FullName ?? "",
                    g?.Phone ?? "",
                    s.ResidentialAddress ?? "",
                    s.Status.ToString()
                };
                sb.AppendLine(string.Join(",", vals.Select(v => EscapeCsvField(CsvSanitizer.SanitizeCell(v)))));
            }

            await audit.RecordAsync("UdiseExportGenerated", "School", current.SchoolId.ToString(), detailsRedacted: new { rowCount = students.Count, academicYear = year?.Code });
            return Results.File(Encoding.UTF8.GetBytes(sb.ToString()), "text/csv; charset=utf-8", $"UDISE-Students-{DateTime.UtcNow:yyyyMMdd}.csv");
        });

        api.MapGet("/exports/apaar-roster", async (Guid? academicYearId, bool? onlyMissing, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var school = await db.Schools.AsNoTracking().FirstOrDefaultAsync(s => s.Id == current.SchoolId);
            var year = academicYearId is not null
                ? await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.Id == academicYearId.Value && y.SchoolId == current.SchoolId)
                : await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.SchoolId == current.SchoolId && y.IsCurrent);

            var students = await db.Students.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && s.Status == StudentStatus.Active)
                .OrderBy(s => s.AdmissionNumber)
                .ToListAsync();
            if (onlyMissing == true)
            {
                students = students.Where(s => !PaymentGatewayHelpers.IsValidApaarId(s.ApaarNumber)).ToList();
            }

            var enrolQ = db.Enrolments.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.IsActive);
            if (year is not null) enrolQ = enrolQ.Where(e => e.AcademicYearId == year.Id);
            var enrolBySt = (await enrolQ.ToListAsync()).GroupBy(e => e.StudentId).ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.StartDate).First());
            var grades = await db.GradeLevels.AsNoTracking().Where(g => g.SchoolId == current.SchoolId).ToDictionaryAsync(g => g.Id, g => g.Name);
            var sections = await db.Sections.AsNoTracking().Where(s => s.SchoolId == current.SchoolId).ToDictionaryAsync(s => s.Id, s => s.Name);
            var links = await db.StudentGuardians.AsNoTracking()
                .Where(sg => sg.SchoolId == current.SchoolId && !sg.IsRevoked)
                .Join(db.Guardians.AsNoTracking(), sg => sg.GuardianId, g => g.Id, (sg, g) => new { sg.StudentId, sg.IsPrimary, g.FullName, g.Phone })
                .ToListAsync();
            var guardianBySt = links.GroupBy(x => x.StudentId).ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.IsPrimary).First());
            var consents = (await db.ConsentRecords.AsNoTracking()
                .Where(c => c.SchoolId == current.SchoolId && c.IsGranted && c.ConsentType.ToLower().Contains("apaar"))
                .Select(c => c.StudentId)
                .Distinct()
                .ToListAsync()).ToHashSet();

            var sb = new StringBuilder();
            sb.AppendLine("UDISE_Code,Admission_Number,Student_Name,Date_Of_Birth,Gender,Class_Section,PEN_Number,APAAR_ID,APAAR_Status,Consent_Granted,Guardian_Name,Guardian_Phone");

            foreach (var s in students)
            {
                enrolBySt.TryGetValue(s.Id, out var enr);
                guardianBySt.TryGetValue(s.Id, out var g);
                var classSec = enr is not null
                    ? string.Join(" - ", new[]
                    {
                        grades.TryGetValue(enr.GradeLevelId, out var gn) ? gn : "",
                        sections.TryGetValue(enr.SectionId, out var sn) ? sn : ""
                    }.Where(x => !string.IsNullOrWhiteSpace(x)))
                    : "";
                var statusLabel = string.IsNullOrWhiteSpace(s.ApaarNumber)
                    ? "Missing"
                    : (PaymentGatewayHelpers.IsValidApaarId(s.ApaarNumber) ? "Valid" : "InvalidFormat");
                var vals = new[]
                {
                    school?.UdiseCode ?? "",
                    s.AdmissionNumber,
                    s.FullName,
                    s.DateOfBirth.ToString("yyyy-MM-dd"),
                    s.Gender,
                    classSec,
                    s.PenNumber ?? "",
                    s.ApaarNumber ?? "",
                    statusLabel,
                    consents.Contains(s.Id) ? "Yes" : "No",
                    g?.FullName ?? "",
                    g?.Phone ?? ""
                };
                sb.AppendLine(string.Join(",", vals.Select(v => EscapeCsvField(CsvSanitizer.SanitizeCell(v)))));
            }

            await audit.RecordAsync("ApaarExportGenerated", "School", current.SchoolId.ToString(), detailsRedacted: new { rowCount = students.Count, onlyMissing });
            return Results.File(Encoding.UTF8.GetBytes(sb.ToString()), "text/csv; charset=utf-8", $"APAAR-Roster-{DateTime.UtcNow:yyyyMMdd}.csv");
        });

        // ---- Milestone 12: Biometric Attendance Devices, CSV Import & Signed Push Webhook ----
        api.MapGet("/attendance/biometric/devices", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var devices = await db.BiometricDeviceConfigs.AsNoTracking()
                .Where(d => d.SchoolId == current.SchoolId)
                .OrderBy(d => d.DeviceCode)
                .Select(d => new
                {
                    d.Id,
                    d.DeviceCode,
                    d.Name,
                    d.Vendor,
                    d.Location,
                    lateCutoffTime = d.LateCutoffTime.ToString("HH:mm"),
                    d.DefaultSessionSlot,
                    hasWebhookSecret = !string.IsNullOrEmpty(d.EncryptedWebhookSecret),
                    d.IsActive,
                    d.UpdatedAtUtc
                })
                .ToListAsync();
            return Results.Ok(devices);
        });

        api.MapPost("/attendance/biometric/devices", async (
            UpsertBiometricDeviceRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            ISecretProtector protector,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden();

            if (string.IsNullOrWhiteSpace(req.DeviceCode) || string.IsNullOrWhiteSpace(req.Name))
                throw DomainException.Validation("DeviceCode and Name are required.");
            if (!TimeOnly.TryParse(req.LateCutoffTime, out var cutoff))
                throw DomainException.Validation("LateCutoffTime must be in HH:mm format (e.g., 08:30).");

            var code = req.DeviceCode.Trim().ToUpperInvariant();
            var device = await db.BiometricDeviceConfigs
                .FirstOrDefaultAsync(d => d.SchoolId == current.SchoolId && d.DeviceCode == code);
            if (device is null)
            {
                device = new BiometricDeviceConfig
                {
                    SchoolId = current.SchoolId,
                    DeviceCode = code,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.BiometricDeviceConfigs.Add(device);
            }

            device.Name = req.Name.Trim();
            device.Vendor = string.IsNullOrWhiteSpace(req.Vendor) ? "GenericCsv" : req.Vendor.Trim();
            device.Location = string.IsNullOrWhiteSpace(req.Location) ? null : req.Location.Trim();
            device.LateCutoffTime = cutoff;
            device.DefaultSessionSlot = string.IsNullOrWhiteSpace(req.DefaultSessionSlot) ? "Morning" : req.DefaultSessionSlot.Trim();
            device.IsActive = req.IsActive;
            device.UpdatedBy = current.UserId;
            if (!string.IsNullOrWhiteSpace(req.WebhookSecret))
            {
                device.EncryptedWebhookSecret = protector.Protect(req.WebhookSecret.Trim());
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("BiometricDeviceSaved", "BiometricDeviceConfig", device.Id.ToString(), detailsRedacted: new { device.DeviceCode, device.Vendor, device.IsActive });
            return Results.Ok(new
            {
                device.Id,
                device.DeviceCode,
                device.Name,
                device.Vendor,
                device.Location,
                lateCutoffTime = device.LateCutoffTime.ToString("HH:mm"),
                device.DefaultSessionSlot,
                hasWebhookSecret = !string.IsNullOrEmpty(device.EncryptedWebhookSecret),
                device.IsActive
            });
        });

        api.MapGet("/attendance/biometric/logs", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var logs = await db.BiometricImportLogs.AsNoTracking()
                .Where(l => l.SchoolId == current.SchoolId)
                .OrderByDescending(l => l.ImportedAtUtc)
                .Take(50)
                .ToListAsync();
            return Results.Ok(logs);
        });

        api.MapPost("/attendance/biometric/import-csv", async (
            HttpRequest httpRequest,
            string? lateCutoff,
            string? sessionSlot,
            string? deviceCode,
            bool? dryRun,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit,
            IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher))
                throw DomainException.Forbidden();

            var isDryRun = dryRun == true;
            const int maxCsvBytes = 2 * 1024 * 1024;
            using var ms = new MemoryStream();
            var buf = new byte[16384];
            int read;
            long total = 0;
            while ((read = await httpRequest.Body.ReadAsync(buf)) > 0)
            {
                total += read;
                if (total > maxCsvBytes)
                    return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
                ms.Write(buf, 0, read);
            }
            var csvContent = Encoding.UTF8.GetString(ms.ToArray());
            if (string.IsNullOrWhiteSpace(csvContent))
                throw DomainException.Validation("Biometric CSV body is empty.");

            var cutoff = TimeOnly.TryParse(lateCutoff, out var parsedCutoff) ? parsedCutoff : new TimeOnly(8, 30);
            var defaultSlot = string.IsNullOrWhiteSpace(sessionSlot) ? "Morning" : sessionSlot.Trim();
            var effectiveDevice = string.IsNullOrWhiteSpace(deviceCode) ? "CSV-UPLOAD" : deviceCode.Trim().ToUpperInvariant();

            IReadOnlySet<Guid>? allowedSections = null;
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
            {
                allowedSections = await authz.GetAssignedSectionIdsAsync();
            }

            var punches = BiometricPunchParser.ParseCsv(csvContent);
            var result = await ProcessBiometricPunchesAsync(
                db, hub, current.SchoolId, current.UserId, "CsvUpload", effectiveDevice, punches, cutoff, defaultSlot, allowedSections, isDryRun);

            if (!isDryRun)
            {
                await audit.RecordAsync("BiometricCsvImported", "BiometricImportLog", result.LogId.ToString(),
                    detailsRedacted: new { effectiveDevice, result.TotalPunches, result.MatchedStudents, result.UnmatchedIdentifiers, result.SkippedLockedSessions });
            }
            return Results.Ok(result);
        });

        // Anonymous HMAC-SHA256 signed biometric push webhook (eSSL / ZKTeco middleware bridge)
        app.MapPost("/api/v1/attendance/biometric/webhook/{deviceCode}", async (
            string deviceCode,
            HttpContext http,
            OmegaSchoolDbContext db,
            ISecretProtector protector,
            IHubContext<SchoolHub> hub) =>
        {
            const int maxBytes = 256 * 1024;
            using var ms = new MemoryStream();
            var buf = new byte[16384];
            int read;
            long total = 0;
            while ((read = await http.Request.Body.ReadAsync(buf)) > 0)
            {
                total += read;
                if (total > maxBytes)
                    return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
                ms.Write(buf, 0, read);
            }
            var rawBody = Encoding.UTF8.GetString(ms.ToArray());
            if (string.IsNullOrWhiteSpace(rawBody))
                return Results.BadRequest(new { error = "Empty webhook payload." });

            var normalizedCode = deviceCode.Trim().ToUpperInvariant();
            var devQ = db.BiometricDeviceConfigs.AsNoTracking()
                .Where(d => d.DeviceCode == normalizedCode && d.IsActive);
            var schoolHdr = http.Request.Headers["X-Omega-School-Id"].FirstOrDefault();
            if (Guid.TryParse(schoolHdr, out var parsedSchoolId))
            {
                devQ = devQ.Where(d => d.SchoolId == parsedSchoolId);
            }
            var device = await devQ.FirstOrDefaultAsync();
            if (device is null)
                return Results.NotFound(new { error = "Active biometric device not found." });
            if (string.IsNullOrEmpty(device.EncryptedWebhookSecret))
                return Results.Unauthorized();

            string secret;
            try
            {
                secret = protector.Unprotect(device.EncryptedWebhookSecret);
            }
            catch
            {
                return Results.Unauthorized();
            }

            var sig = http.Request.Headers["X-Biometric-Signature"].FirstOrDefault();
            if (!PaymentGatewayHelpers.VerifyHmacSha256Hex(rawBody, secret, sig))
                return Results.Unauthorized();

            BiometricWebhookBatchRequest? batch;
            try
            {
                batch = JsonSerializer.Deserialize<BiometricWebhookBatchRequest>(rawBody, new JsonSerializerOptions { PropertyNameCaseInsensitive = true });
            }
            catch (JsonException)
            {
                return Results.BadRequest(new { error = "Invalid JSON payload." });
            }

            if (batch?.Punches is null || batch.Punches.Length == 0)
                return Results.BadRequest(new { error = "No punches provided." });

            var punches = batch.Punches.Take(2000).Select((p, idx) =>
            {
                TimeOnly? t = TimeOnly.TryParse(p.PunchTime, out var pt) ? pt : null;
                return new BiometricPunchRow(p.Identifier, p.SessionDate, t, p.ExplicitStatus, p.SessionSlot, idx + 1);
            }).ToList();

            var result = await ProcessBiometricPunchesAsync(
                db, hub, device.SchoolId, device.CreatedBy ?? Guid.Empty, "DeviceWebhook", device.DeviceCode, punches, device.LateCutoffTime, device.DefaultSessionSlot, allowedSections: null, dryRun: false);
            await FeesAndFinanceEndpoints.RecordSystemAuditAsync(
                db, device.SchoolId, device.CreatedBy, $"biometric:{device.DeviceCode}", "BiometricWebhookImported", "BiometricImportLog", result.LogId.ToString(),
                new { device.DeviceCode, result.TotalPunches, result.MatchedStudents, result.SkippedLockedSessions });
            return Results.Ok(result);
        }).AllowAnonymous().RequireRateLimiting("webhooks");
    }

    private sealed record BiometricImportResult(
        Guid LogId,
        bool DryRun,
        int TotalPunches,
        int MatchedStudents,
        int UnmatchedIdentifiers,
        int SessionsUpdated,
        int SkippedLockedSessions,
        List<object> Preview,
        List<string> Errors);

    private static async Task<BiometricImportResult> ProcessBiometricPunchesAsync(
        OmegaSchoolDbContext db,
        IHubContext<SchoolHub> hub,
        Guid schoolId,
        Guid actorUserId,
        string sourceType,
        string deviceCode,
        IReadOnlyList<BiometricPunchRow> punches,
        TimeOnly lateCutoff,
        string defaultSessionSlot,
        IReadOnlySet<Guid>? allowedSections,
        bool dryRun)
    {
        var activeStudents = await db.Students.AsNoTracking()
            .Where(s => s.SchoolId == schoolId && s.Status == StudentStatus.Active)
            .Select(s => new { s.Id, s.AdmissionNumber, s.FullName, s.RollNumber })
            .ToListAsync();
        var activeEnrols = await db.Enrolments.AsNoTracking()
            .Where(e => e.SchoolId == schoolId && e.IsActive)
            .ToListAsync();
        var enrolBySt = activeEnrols
            .GroupBy(e => e.StudentId)
            .ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.StartDate).First());

        var byAdm = activeStudents
            .Where(s => !string.IsNullOrWhiteSpace(s.AdmissionNumber))
            .GroupBy(s => s.AdmissionNumber.Trim(), StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.First(), StringComparer.OrdinalIgnoreCase);

        var byRoll = activeEnrols
            .Where(e => !string.IsNullOrWhiteSpace(e.RollNumber))
            .Join(activeStudents, e => e.StudentId, s => s.Id, (e, s) => new { Roll = e.RollNumber!.Trim(), Student = s })
            .GroupBy(x => x.Roll, StringComparer.OrdinalIgnoreCase)
            .ToDictionary(g => g.Key, g => g.First().Student, StringComparer.OrdinalIgnoreCase);

        int matched = 0, unmatched = 0, skippedLocked = 0;
        var errors = new List<string>();
        var preview = new List<object>();
        var matchedBySession = new Dictionary<(Guid SectionId, Guid AcademicYearId, DateOnly Date, string Slot), List<(Guid EnrolmentId, Guid StudentId, AttendanceStatus Status, TimeOnly? PunchTime)>>();

        foreach (var p in punches)
        {
            var key = p.Identifier.Trim();
            if (!byAdm.TryGetValue(key, out var student) && !byRoll.TryGetValue(key, out student))
            {
                unmatched++;
                if (errors.Count < 50) errors.Add($"Line {p.LineNumber}: Unmatched identifier '{key}'.");
                continue;
            }
            if (!enrolBySt.TryGetValue(student.Id, out var enr))
            {
                unmatched++;
                if (errors.Count < 50) errors.Add($"Line {p.LineNumber}: Student '{student.AdmissionNumber}' has no active enrolment.");
                continue;
            }
            if (allowedSections is not null && !allowedSections.Contains(enr.SectionId))
            {
                unmatched++;
                if (errors.Count < 50) errors.Add($"Line {p.LineNumber}: Student '{student.AdmissionNumber}' is outside your assigned sections.");
                continue;
            }

            var status = BiometricPunchParser.ClassifyStatus(p.ExplicitStatus, p.PunchTime, lateCutoff);
            var slot = string.IsNullOrWhiteSpace(p.SessionSlot) ? defaultSessionSlot : p.SessionSlot.Trim();
            matched++;

            if (preview.Count < 100)
            {
                preview.Add(new
                {
                    identifier = key,
                    admissionNumber = student.AdmissionNumber,
                    fullName = student.FullName,
                    sessionDate = p.SessionDate,
                    sessionSlot = slot,
                    punchTime = p.PunchTime?.ToString("HH:mm"),
                    classifiedStatus = status.ToString()
                });
            }

            var sessKey = (enr.SectionId, enr.AcademicYearId, p.SessionDate, slot);
            if (!matchedBySession.TryGetValue(sessKey, out var list))
            {
                list = [];
                matchedBySession[sessKey] = list;
            }
            list.Add((enr.Id, student.Id, status, p.PunchTime));
        }

        var sessionsUpdated = 0;
        var logId = Guid.Empty;
        if (!dryRun)
        {
            await using var tx = await db.Database.BeginTransactionAsync();
            var touchedSessions = new List<(Guid SessionId, Guid SectionId, DateOnly Date, int Count)>();

            foreach (var (key, items) in matchedBySession)
            {
                var session = await db.AttendanceSessions
                    .Include(s => s.Records)
                    .FirstOrDefaultAsync(s => s.SectionId == key.SectionId && s.SessionDate == key.Date && s.SessionSlot == key.Slot);

                if (session is not null && session.IsLocked)
                {
                    skippedLocked++;
                    if (errors.Count < 50) errors.Add($"Session {key.Date:yyyy-MM-dd} ({key.Slot}) is locked and was skipped.");
                    continue;
                }

                if (session is null)
                {
                    session = new AttendanceSession
                    {
                        SchoolId = schoolId,
                        AcademicYearId = key.AcademicYearId,
                        SectionId = key.SectionId,
                        SessionDate = key.Date,
                        SessionSlot = key.Slot,
                        SubmittedByUserId = actorUserId == Guid.Empty ? null : actorUserId,
                        SubmittedAtUtc = DateTimeOffset.UtcNow,
                        CreatedBy = actorUserId,
                        UpdatedBy = actorUserId
                    };
                    db.AttendanceSessions.Add(session);
                }

                var records = session.Records.ToDictionary(r => r.EnrolmentId);
                // Deduplicate by enrolment keeping latest punch
                foreach (var item in items.GroupBy(x => x.EnrolmentId).Select(g => g.Last()))
                {
                    var remark = item.PunchTime is not null ? $"Biometric {deviceCode} @ {item.PunchTime:HH:mm}" : $"Biometric {deviceCode}";
                    records.TryGetValue(item.EnrolmentId, out var existingRec);
                    if (existingRec is null)
                    {
                        session.Records.Add(new AttendanceRecord
                        {
                            SchoolId = schoolId,
                            AttendanceSessionId = session.Id,
                            EnrolmentId = item.EnrolmentId,
                            StudentId = item.StudentId,
                            Status = item.Status,
                            Remarks = remark,
                            CreatedBy = actorUserId,
                            UpdatedBy = actorUserId
                        });
                    }
                    else
                    {
                        existingRec.Status = item.Status;
                        existingRec.Remarks = remark;
                        existingRec.UpdatedBy = actorUserId;
                    }
                }

                db.ChangeFeedEntries.Add(new ChangeFeedEntry
                {
                    SchoolId = schoolId,
                    EntityType = "AttendanceSession",
                    EntityId = session.Id,
                    Operation = "Upsert",
                    Version = db.Entry(session).State == EntityState.Added ? 1 : session.RowVersion + 1,
                    ScopeSectionId = key.SectionId,
                    PayloadJson = JsonSerializer.Serialize(new { session.Id, session.SectionId, session.SessionDate, source = sourceType, deviceCode }),
                    OccurredAtUtc = DateTimeOffset.UtcNow
                });
                sessionsUpdated++;
                touchedSessions.Add((session.Id, key.SectionId, key.Date, session.Records.Count));
            }

            var log = new BiometricImportLog
            {
                SchoolId = schoolId,
                SourceType = sourceType,
                DeviceCode = deviceCode,
                TotalPunches = punches.Count,
                MatchedStudents = matched,
                UnmatchedIdentifiers = unmatched,
                SessionsUpdated = sessionsUpdated,
                SkippedLockedSessions = skippedLocked,
                ErrorsJson = errors.Count > 0 ? JsonSerializer.Serialize(errors) : null,
                ImportedAtUtc = DateTimeOffset.UtcNow,
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            };
            db.BiometricImportLogs.Add(log);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            logId = log.Id;

            foreach (var ts in touchedSessions)
            {
                await hub.BroadcastSchoolEventAsync(schoolId, SchoolHubEvents.AttendanceUpdated, new
                {
                    sessionId = ts.SessionId,
                    sectionId = ts.SectionId,
                    sessionDate = ts.Date,
                    recordCount = ts.Count
                });
            }
        }

        return new BiometricImportResult(
            logId,
            dryRun,
            punches.Count,
            matched,
            unmatched,
            sessionsUpdated,
            skippedLocked,
            preview,
            errors);
    }

    private static string EscapeCsvField(string value)
    {
        if (value.Contains(',') || value.Contains('"') || value.Contains('\n') || value.Contains('\r'))
        {
            return "\"" + value.Replace("\"", "\"\"") + "\"";
        }
        return value;
    }
}

// Serialize roster changes within a school so concurrent transfers, admissions and
// promotions cannot reserve the last seat twice. The caller owns the transaction.
internal static class EnrolmentGuard
{
    internal static Task LockAsync(OmegaSchoolDbContext db, Guid schoolId)
    {
        var key = $"roster:{schoolId}";
        return db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({key}))");
    }

    internal static async Task<bool> ValidRosterAsync(OmegaSchoolDbContext db, Guid schoolId, AttendanceBatchRequest batch)
    {
        if (batch.Items is null || batch.Items.Any(i => i is null || !Enum.IsDefined(i.Status)) ||
            batch.Items.Select(i => i.EnrolmentId).Distinct().Count() != batch.Items.Length) return false;
        var roster = await db.Enrolments.AsNoTracking().Where(e => e.SchoolId == schoolId && e.IsActive &&
            e.SectionId == batch.SectionId && e.AcademicYearId == batch.AcademicYearId)
            .Select(e => new { e.Id, e.StudentId }).ToDictionaryAsync(e => e.Id, e => e.StudentId);
        if (batch.Items.Length == 0)
            return roster.Count == 0 && await db.Sections.AnyAsync(s => s.Id == batch.SectionId && s.AcademicYearId == batch.AcademicYearId && s.SchoolId == schoolId);
        return batch.Items.All(i => roster.TryGetValue(i.EnrolmentId, out var sid) && sid == i.StudentId);
    }

    internal static async Task RequireSeatsAsync(OmegaSchoolDbContext db, Guid schoolId,
        Guid year, Guid grade, Guid sectionId, int count = 1)
    {
        var section = await db.Sections.SingleOrDefaultAsync(s => s.SchoolId == schoolId && s.Id == sectionId &&
            s.AcademicYearId == year && s.GradeLevelId == grade);
        if (section is null || !await db.AcademicYears.AnyAsync(y => y.SchoolId == schoolId && y.Id == year && !y.IsArchived) ||
            !await db.GradeLevels.AnyAsync(g => g.SchoolId == schoolId && g.Id == grade))
            throw DomainException.Validation("Choose a section in the selected grade and open year.");
        var occupied = await db.Enrolments.CountAsync(e => e.SchoolId == schoolId && e.SectionId == sectionId && e.IsActive);
        if (section.Capacity - occupied < count)
            throw DomainException.Conflict("Not enough seats in the selected section.");
    }
}
