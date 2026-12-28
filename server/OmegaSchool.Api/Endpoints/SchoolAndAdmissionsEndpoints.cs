using System.Globalization;
using System.Text.Json;
using CsvHelper;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Admissions;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.School;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Identity;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record UpdateSchoolRequest(string Name, string Board, string Address, string City, string State, string DefaultLanguage, string? Phone, string? Email);
public sealed record CreateAcademicYearRequest(string Code, string Name, DateOnly StartDate, DateOnly EndDate, bool IsCurrent = false);
public sealed record CreateGradeRequest(string Code, string Name, int SortOrder);
public sealed record CreateSectionRequest(Guid AcademicYearId, Guid GradeLevelId, string Name, int Capacity = 40, string? RoomNumber = null);
public sealed record CreateSubjectRequest(string Code, string Name, bool IsOptional = false);
public sealed record CreateTeacherAssignmentRequest(Guid AcademicYearId, Guid TeacherUserId, Guid SectionId, Guid? SubjectId, bool IsClassTeacher = false);
public sealed record CreateUserRequest(string FullName, string Email, string Password, string[] Roles, DateTimeOffset? AccessExpiresAtUtc = null);

public sealed record CreateApplicationRequest(
    Guid AcademicYearId,
    Guid TargetGradeLevelId,
    string FullName,
    string? LocalScriptName,
    DateOnly DateOfBirth,
    string Gender,
    string GuardianName,
    string? GuardianPhone,
    string? GuardianEmail,
    string? PreviousSchool);

public sealed record ApplicationDecisionRequest(Guid? TargetSectionId = null, string? Notes = null);

public sealed class CsvApplicantRow
{
    public string FullName { get; set; } = string.Empty;
    public string? LocalScriptName { get; set; }
    public string DateOfBirth { get; set; } = string.Empty;
    public string Gender { get; set; } = "Unspecified";
    public string TargetGradeCode { get; set; } = string.Empty;
    public string GuardianName { get; set; } = string.Empty;
    public string? GuardianPhone { get; set; }
}

public static class SchoolAndAdmissionsEndpoints
{
    public static void MapSchoolAndAdmissionsEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // SCH: School profile
        api.MapGet("/school", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var school = await db.Schools.AsNoTracking().FirstOrDefaultAsync(s => s.Id == current.SchoolId)
                ?? throw DomainException.NotFound("School", current.SchoolId);
            return Results.Ok(school);
        });

        api.MapPut("/school", async (UpdateSchoolRequest req, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var school = await db.Schools.FirstOrDefaultAsync(s => s.Id == current.SchoolId)
                ?? throw DomainException.NotFound("School", current.SchoolId);
            school.Name = req.Name.Trim();
            school.Board = req.Board.Trim();
            school.Address = req.Address.Trim();
            school.City = req.City.Trim();
            school.State = req.State.Trim();
            school.DefaultLanguage = req.DefaultLanguage.Trim();
            school.Phone = req.Phone?.Trim();
            school.Email = req.Email?.Trim();
            school.UpdatedBy = current.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("SchoolUpdated", "School", school.Id.ToString());
            return Results.Ok(school);
        });

        // Academic years
        api.MapGet("/academic-years", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.AcademicYears.AsNoTracking().Where(y => y.SchoolId == current.SchoolId).OrderByDescending(y => y.StartDate).ToListAsync()));

        api.MapPost("/academic-years", async (CreateAcademicYearRequest req, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            if (req.EndDate <= req.StartDate) throw DomainException.Validation("Academic year end date must be after start date.");
            if (req.IsCurrent)
            {
                var currentYears = await db.AcademicYears.Where(y => y.SchoolId == current.SchoolId && y.IsCurrent).ToListAsync();
                foreach (var y in currentYears) y.IsCurrent = false;
            }
            var year = new AcademicYear
            {
                SchoolId = current.SchoolId,
                Code = req.Code.Trim(),
                Name = req.Name.Trim(),
                StartDate = req.StartDate,
                EndDate = req.EndDate,
                IsCurrent = req.IsCurrent,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.AcademicYears.Add(year);
            await db.SaveChangesAsync();
            await audit.RecordAsync("AcademicYearCreated", "AcademicYear", year.Id.ToString());
            return Results.Created($"/api/v1/academic-years/{year.Id}", year);
        });

        api.MapPost("/academic-years/{id:guid}/archive", async (Guid id, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInRole(RoleNames.SchoolAdmin)) throw DomainException.Forbidden();
            var year = await db.AcademicYears.FirstOrDefaultAsync(y => y.Id == id && y.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("AcademicYear", id);
            year.IsArchived = true;
            year.IsCurrent = false;
            year.ArchivedAtUtc = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync();
            await audit.RecordAsync("AcademicYearArchived", "AcademicYear", id.ToString());
            return Results.Ok(year);
        });

        // Grades, Sections, Subjects, Teacher Assignments
        api.MapGet("/grade-levels", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.GradeLevels.AsNoTracking().Where(g => g.SchoolId == current.SchoolId).OrderBy(g => g.SortOrder).ToListAsync()));

        api.MapPost("/grade-levels", async (CreateGradeRequest req, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var g = new GradeLevel { SchoolId = current.SchoolId, Code = req.Code.Trim().ToUpperInvariant(), Name = req.Name.Trim(), SortOrder = req.SortOrder, CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.GradeLevels.Add(g);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/grade-levels/{g.Id}", g);
        });

        api.MapGet("/sections", async (Guid? academicYearId, bool? assignedOnly, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var q = db.Sections.AsNoTracking().Where(s => s.SchoolId == current.SchoolId);
            if (academicYearId is not null) q = q.Where(s => s.AcademicYearId == academicYearId);

            var restrictToAssigned = assignedOnly == true
                || (current.IsInRole(RoleNames.Teacher)
                    && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor, RoleNames.AdmissionClerk));
            if (restrictToAssigned)
            {
                var assignedIds = (await authz.GetAssignedSectionIdsAsync()).ToList();
                q = q.Where(s => assignedIds.Contains(s.Id));
            }

            return Results.Ok(await q.OrderBy(s => s.Name).ToListAsync());
        });

        api.MapPost("/sections", async (CreateSectionRequest req, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var sec = new Section { SchoolId = current.SchoolId, AcademicYearId = req.AcademicYearId, GradeLevelId = req.GradeLevelId, Name = req.Name.Trim(), Capacity = req.Capacity, RoomNumber = req.RoomNumber, CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.Sections.Add(sec);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/sections/{sec.Id}", sec);
        });

        api.MapGet("/subjects", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.Subjects.AsNoTracking().Where(s => s.SchoolId == current.SchoolId).OrderBy(s => s.Name).ToListAsync()));

        api.MapPost("/subjects", async (CreateSubjectRequest req, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var sub = new Subject { SchoolId = current.SchoolId, Code = req.Code.Trim().ToUpperInvariant(), Name = req.Name.Trim(), IsOptional = req.IsOptional, CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.Subjects.Add(sub);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/subjects/{sub.Id}", sub);
        });

        api.MapGet("/teacher-assignments", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(
                RoleNames.SchoolAdmin,
                RoleNames.Principal,
                RoleNames.AdmissionClerk,
                RoleNames.Teacher,
                RoleNames.Accountant,
                RoleNames.Cashier,
                RoleNames.Librarian,
                RoleNames.TransportClerk,
                RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }
            return Results.Ok(await db.TeacherAssignments.AsNoTracking().Where(t => t.SchoolId == current.SchoolId && t.IsActive).ToListAsync());
        });

        api.MapPost("/teacher-assignments", async (CreateTeacherAssignmentRequest req, UserManager<AppUser> users, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            await using var transaction = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({req.SectionId.ToString()}))");
            var teacher = await db.Users.SingleOrDefaultAsync(u => u.SchoolId == current.SchoolId &&
                u.Id == req.TeacherUserId && u.IsActive);
            if (teacher is null || teacher.AccessExpiresAtUtc <= DateTimeOffset.UtcNow ||
                !await users.IsInRoleAsync(teacher, RoleNames.Teacher))
                throw DomainException.Validation("Select an active teacher in this school.");
            var section = await db.Sections.SingleOrDefaultAsync(s => s.SchoolId == current.SchoolId &&
                s.Id == req.SectionId && s.AcademicYearId == req.AcademicYearId);
            if (section is null || !await db.AcademicYears.AnyAsync(y => y.SchoolId == current.SchoolId &&
                y.Id == req.AcademicYearId && !y.IsArchived))
                throw DomainException.Validation("Select a section in an open academic year.");
            if (req.SubjectId is Guid subject && !await db.Subjects.AnyAsync(s =>
                s.SchoolId == current.SchoolId && s.Id == subject && s.IsActive))
                throw DomainException.Validation("Select an active subject.");
            var existing = db.TeacherAssignments.Where(a => a.SchoolId == current.SchoolId &&
                a.SectionId == section.Id && a.IsActive);
            if (await existing.AnyAsync(a => a.TeacherUserId == teacher.Id && a.SubjectId == req.SubjectId))
                throw DomainException.Validation("Teacher already assigned.");
            if (req.IsClassTeacher)
            {
                if ((section.ClassTeacherUserId.HasValue && section.ClassTeacherUserId != teacher.Id) ||
                    await existing.AnyAsync(a => a.IsClassTeacher))
                    throw DomainException.Validation("Section already has a class teacher.");
                section.ClassTeacherUserId = teacher.Id;
            }
            var ta = new TeacherAssignment
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                TeacherUserId = req.TeacherUserId,
                SectionId = req.SectionId,
                SubjectId = req.SubjectId,
                IsClassTeacher = req.IsClassTeacher,
                IsActive = true,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.TeacherAssignments.Add(ta);
            await db.SaveChangesAsync();
            await transaction.CommitAsync();
            return Results.Created($"/api/v1/teacher-assignments/{ta.Id}", ta);
        });

        api.MapGet("/numbering-sequences", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(
                RoleNames.SchoolAdmin,
                RoleNames.Principal,
                RoleNames.Accountant,
                RoleNames.AdmissionClerk,
                RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }
            return Results.Ok(await db.NumberingSequences.AsNoTracking().Where(n => n.SchoolId == current.SchoolId).OrderBy(n => n.SequenceKey).ToListAsync());
        });

        // Users & Roles
        api.MapGet("/guardian-accounts", async (ICurrentUserContext me, OmegaSchoolDbContext db) =>
        {
            if (!me.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk)) throw DomainException.Forbidden();
            return Results.Ok(await (from u in db.Users
                join link in db.UserRoles on u.Id equals link.UserId
                join role in db.Roles on link.RoleId equals role.Id
                where u.SchoolId == me.SchoolId && u.IsActive && role.Name == RoleNames.Guardian
                orderby u.FullName select new { u.Id, u.FullName, u.Email }).ToListAsync());
        });
        api.MapGet("/users", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var users = await db.Users.AsNoTracking().Where(u => u.SchoolId == current.SchoolId)
                .OrderBy(u => u.FullName).Select(u => new
                {
                    u.Id, u.FullName, u.Email, u.IsActive, u.AccessExpiresAtUtc,
                    roles = (from link in db.UserRoles join role in db.Roles on link.RoleId equals role.Id
                             where link.UserId == u.Id select role.Name).ToList()
                }).ToListAsync();
            return Results.Ok(users);
        });

        api.MapPost("/users", async (CreateUserRequest req, ICurrentUserContext current, UserManager<AppUser> userManager, IAuditService audit) =>
        {
            if (!current.IsInRole(RoleNames.SchoolAdmin)) throw DomainException.Forbidden();
            var invalid = req.Roles.Where(r => !RoleNames.All.Contains(r, StringComparer.OrdinalIgnoreCase)).ToList();
            if (invalid.Count > 0) throw DomainException.Validation($"Unknown role(s): {string.Join(", ", invalid)}");

            var user = new AppUser
            {
                Id = Guid.CreateVersion7(),
                SchoolId = current.SchoolId,
                UserName = req.Email.Trim(),
                Email = req.Email.Trim(),
                FullName = req.FullName.Trim(),
                EmailConfirmed = true,
                IsActive = true,
                AccessExpiresAtUtc = req.AccessExpiresAtUtc
            };
            var res = await userManager.CreateAsync(user, req.Password);
            if (!res.Succeeded) throw DomainException.Validation(string.Join("; ", res.Errors.Select(e => e.Description)));
            await userManager.AddToRolesAsync(user, req.Roles);
            await audit.RecordAsync("UserCreated", "User", user.Id.ToString(), detailsRedacted: new { roles = req.Roles });
            return Results.Created($"/api/v1/users/{user.Id}", new { user.Id, user.FullName, user.Email, roles = req.Roles });
        });

        // ADM: Admissions workflow
        api.MapGet("/admissions/applications", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk, RoleNames.Auditor))
                throw DomainException.Forbidden();
            var apps = await db.AdmissionApplications.AsNoTracking()
                .Include(a => a.Applicant)
                .Where(a => a.SchoolId == current.SchoolId)
                .OrderByDescending(a => a.AppliedAtUtc)
                .Take(200)
                .ToListAsync();
            return Results.Ok(apps);
        });

        api.MapPost("/admissions/applications", async (
            CreateApplicationRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            // Duplicate check against active students
            var duplicate = await db.Students.AnyAsync(s =>
                s.SchoolId == current.SchoolId &&
                s.FullName.ToLower() == req.FullName.Trim().ToLower() &&
                s.DateOfBirth == req.DateOfBirth);
            if (duplicate)
            {
                throw DomainException.Conflict("A student with the same name and date of birth already exists.");
            }

            var applicant = new Applicant
            {
                SchoolId = current.SchoolId,
                FullName = req.FullName.Trim(),
                LocalScriptName = req.LocalScriptName?.Trim(),
                DateOfBirth = req.DateOfBirth,
                Gender = req.Gender.Trim(),
                GuardianName = req.GuardianName.Trim(),
                GuardianPhone = req.GuardianPhone?.Trim(),
                GuardianEmail = req.GuardianEmail?.Trim(),
                PreviousSchool = req.PreviousSchool?.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Applicants.Add(applicant);

            var appNo = await numbering.NextAsync(current.SchoolId, "application");
            var application = new AdmissionApplication
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                ApplicantId = applicant.Id,
                Applicant = applicant,
                TargetGradeLevelId = req.TargetGradeLevelId,
                ApplicationNumber = appNo,
                Status = ApplicationStatus.Applied,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.AdmissionApplications.Add(application);
            await db.SaveChangesAsync();
            await audit.RecordAsync("ApplicationCreated", "AdmissionApplication", application.Id.ToString());
            return Results.Created($"/api/v1/admissions/applications/{application.Id}", application);
        });

        api.MapPost("/admissions/{id:guid}/approve", async (
            Guid id,
            ApplicationDecisionRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden("Only Principal or SchoolAdmin can approve admissions.");

            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            var appEntity = await db.AdmissionApplications.Include(a => a.Applicant)
                .FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("AdmissionApplication", id);

            if (req.TargetSectionId is Guid selected)
                await EnrolmentGuard.RequireSeatsAsync(db, current.SchoolId, appEntity.AcademicYearId, appEntity.TargetGradeLevelId, selected);
            appEntity.TransitionTo(ApplicationStatus.Approved, current.UserId, req.Notes);
            appEntity.TransitionTo(ApplicationStatus.Admitted, current.UserId, req.Notes);
            appEntity.AssignedAdmissionNumber ??= await numbering.NextAsync(current.SchoolId, "admission");

            if (req.TargetSectionId is not null && appEntity.Applicant is not null)
            {
                var student = new Student
                {
                    SchoolId = current.SchoolId,
                    AdmissionNumber = appEntity.AssignedAdmissionNumber,
                    FullName = appEntity.Applicant.FullName,
                    LocalScriptName = appEntity.Applicant.LocalScriptName,
                    DateOfBirth = appEntity.Applicant.DateOfBirth,
                    Gender = appEntity.Applicant.Gender,
                    AdmissionDate = await db.SchoolDateAsync(current.SchoolId),
                    EmergencyPhone = appEntity.Applicant.GuardianPhone,
                    Status = StudentStatus.Active,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.Students.Add(student);

                var guardian = new Guardian
                {
                    SchoolId = current.SchoolId,
                    FullName = appEntity.Applicant.GuardianName,
                    Phone = appEntity.Applicant.GuardianPhone,
                    Email = appEntity.Applicant.GuardianEmail,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.Guardians.Add(guardian);
                db.StudentGuardians.Add(new StudentGuardian
                {
                    SchoolId = current.SchoolId,
                    StudentId = student.Id,
                    GuardianId = guardian.Id,
                    Relationship = "Parent",
                    IsPrimary = true,
                    IsEmergencyContact = true,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                db.Enrolments.Add(new Enrolment
                {
                    SchoolId = current.SchoolId,
                    StudentId = student.Id,
                    AcademicYearId = appEntity.AcademicYearId,
                    GradeLevelId = appEntity.TargetGradeLevelId,
                    SectionId = req.TargetSectionId.Value,
                    StartDate = await db.SchoolDateAsync(current.SchoolId),
                    IsActive = true,
                    EnrolmentStatus = "Active",
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                appEntity.EnrolledStudentId = student.Id;
                appEntity.TransitionTo(ApplicationStatus.Enrolled, current.UserId, req.Notes);
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("ApplicationApproved", "AdmissionApplication", appEntity.Id.ToString());
            await transaction.CommitAsync();
            return Results.Ok(appEntity);
        });

        // CSV Import preview & commit
        api.MapPost("/admissions/import/preview", async (
            HttpRequest httpRequest,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            using var reader = new StreamReader(httpRequest.Body);
            var csvContent = await reader.ReadToEndAsync();
            if (string.IsNullOrWhiteSpace(csvContent)) throw DomainException.Validation("CSV body is empty.");

            var rows = ParseCsvApplicantRows(csvContent).Take(1000).ToList();

            var staged = new List<object>();
            int valid = 0, dup = 0, err = 0;
            foreach (var r in rows)
            {
                var okDob = DateOnly.TryParse(r.DateOfBirth, out var dob);
                var isDup = okDob && await db.Students.AnyAsync(s =>
                    s.SchoolId == current.SchoolId && s.FullName.ToLower() == r.FullName.Trim().ToLower() && s.DateOfBirth == dob);
                var status = (!okDob || string.IsNullOrWhiteSpace(r.FullName)) ? "Error" : (isDup ? "Duplicate" : "Valid");
                if (status == "Valid") valid++;
                else if (status == "Duplicate") dup++;
                else err++;

                staged.Add(new
                {
                    fullName = r.FullName.Trim(),
                    localScriptName = r.LocalScriptName?.Trim(),
                    dateOfBirth = r.DateOfBirth,
                    gender = r.Gender,
                    targetGradeCode = r.TargetGradeCode.Trim().ToUpperInvariant(),
                    guardianName = r.GuardianName.Trim(),
                    guardianPhone = r.GuardianPhone?.Trim(),
                    status
                });
            }

            var batch = new CsvImportBatch
            {
                SchoolId = current.SchoolId,
                FileName = "admissions.csv",
                Status = "Staged",
                TotalRows = rows.Count,
                ValidRows = valid,
                DuplicateRows = dup,
                ErrorRows = err,
                StagedRowsJson = JsonSerializer.Serialize(staged),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.CsvImportBatches.Add(batch);
            await db.SaveChangesAsync();
            return Results.Ok(new { batch.Id, batch.TotalRows, batch.ValidRows, batch.DuplicateRows, batch.ErrorRows, preview = staged });
        });

        api.MapPost("/admissions/import/{batchId:guid}/commit", async (
            Guid batchId,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk))
                throw DomainException.Forbidden();

            var batch = await db.CsvImportBatches.FirstOrDefaultAsync(b => b.Id == batchId && b.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("CsvImportBatch", batchId);
            if (batch.Status == "Committed") throw DomainException.Conflict("This import batch has already been committed.");

            var year = await db.AcademicYears.FirstOrDefaultAsync(y => y.SchoolId == current.SchoolId && y.IsCurrent)
                ?? throw DomainException.Validation("No current academic year configured.");
            var grades = await db.GradeLevels.Where(g => g.SchoolId == current.SchoolId).ToDictionaryAsync(g => g.Code, g => g.Id);

            using var doc = JsonDocument.Parse(batch.StagedRowsJson);
            var created = 0;
            foreach (var item in doc.RootElement.EnumerateArray())
            {
                if (item.GetProperty("status").GetString() != "Valid") continue;
                var gradeCode = item.GetProperty("targetGradeCode").GetString() ?? "";
                if (!grades.TryGetValue(gradeCode, out var gradeId)) continue;

                var applicant = new Applicant
                {
                    SchoolId = current.SchoolId,
                    FullName = item.GetProperty("fullName").GetString()!,
                    LocalScriptName = item.TryGetProperty("localScriptName", out var l) ? l.GetString() : null,
                    DateOfBirth = DateOnly.Parse(item.GetProperty("dateOfBirth").GetString()!),
                    Gender = item.GetProperty("gender").GetString() ?? "Unspecified",
                    GuardianName = item.GetProperty("guardianName").GetString()!,
                    GuardianPhone = item.TryGetProperty("guardianPhone", out var p) ? p.GetString() : null,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.Applicants.Add(applicant);
                db.AdmissionApplications.Add(new AdmissionApplication
                {
                    SchoolId = current.SchoolId,
                    AcademicYearId = year.Id,
                    ApplicantId = applicant.Id,
                    TargetGradeLevelId = gradeId,
                    ApplicationNumber = await numbering.NextAsync(current.SchoolId, "application"),
                    Status = ApplicationStatus.Applied,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                created++;
            }

            batch.Status = "Committed";
            batch.CommittedAtUtc = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync();
            await audit.RecordAsync("CsvImportCommitted", "CsvImportBatch", batch.Id.ToString(), detailsRedacted: new { created });
            return Results.Ok(new { batch.Id, status = batch.Status, createdApplications = created });
        });
    }

    private static IEnumerable<CsvApplicantRow> ParseCsvApplicantRows(string csvContent)
    {
        var lines = csvContent.Replace("\r\n", "\n").Split('\n', StringSplitOptions.RemoveEmptyEntries);
        if (lines.Length <= 1) yield break;
        var headers = SplitCsvLine(lines[0]).Select(h => h.Trim().ToLowerInvariant()).ToList();
        string Get(List<string> cols, params string[] keys)
        {
            foreach (var k in keys)
            {
                var idx = headers.IndexOf(k);
                if (idx >= 0 && idx < cols.Count) return cols[idx].Trim();
            }
            return string.Empty;
        }
        for (var i = 1; i < lines.Length; i++)
        {
            var cols = SplitCsvLine(lines[i]);
            if (cols.All(string.IsNullOrWhiteSpace)) continue;
            yield return new CsvApplicantRow
            {
                FullName = Get(cols, "fullname", "full_name", "name"),
                LocalScriptName = Get(cols, "localscriptname", "local_script_name", "localname"),
                DateOfBirth = Get(cols, "dateofbirth", "date_of_birth", "dob"),
                Gender = Get(cols, "gender") is { Length: > 0 } g ? g : "Unspecified",
                TargetGradeCode = Get(cols, "targetgradecode", "target_grade_code", "grade", "class"),
                GuardianName = Get(cols, "guardianname", "guardian_name", "guardian"),
                GuardianPhone = Get(cols, "guardianphone", "guardian_phone", "phone")
            };
        }
    }

    private static List<string> SplitCsvLine(string line)
    {
        var result = new List<string>();
        var cur = new System.Text.StringBuilder();
        var inQuotes = false;
        for (var i = 0; i < line.Length; i++)
        {
            var c = line[i];
            if (c == '"')
            {
                if (inQuotes && i + 1 < line.Length && line[i + 1] == '"') { cur.Append('"'); i++; }
                else inQuotes = !inQuotes;
            }
            else if (c == ',' && !inQuotes) { result.Add(cur.ToString()); cur.Clear(); }
            else cur.Append(c);
        }
        result.Add(cur.ToString());
        return result;
    }
}
