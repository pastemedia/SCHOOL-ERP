using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Attendance;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.School;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record CampusInput(string Name, string Address);
public sealed record VisitInput(Guid CampusId, string Visitor, string Host, string Purpose);
public sealed record CaseInput(Guid StudentId, string Category, string Notes);
public sealed record ResolutionInput(string Resolution);
public sealed record PresenceInput(Guid EmployeeId, DateOnly Day, string Status);
public sealed record AssetInput(Guid CampusId, string Name, string AssetTag, string Location, Guid? CustodianId);
public sealed record StudentEdit(string FullName, string? EmergencyPhone, string? LocalScriptName, string? MeiteiMayekName,
    DateOnly DateOfBirth, long RowVersion, string Reason);

public static class OfficeEndpoints
{
    public static void MapOffice(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1/office").RequireAuthorization();
        api.AddEndpointFilter(async (context, next) =>
        {
            var user = context.HttpContext.RequestServices.GetRequiredService<ICurrentUserContext>();
            if (!user.IsInAnyRole(RoleNames.Principal, RoleNames.SchoolAdmin) || user.IsInRole(RoleNames.Auditor))
                throw DomainException.Forbidden();
            return await next(context);
        });

        api.MapGet("/overview", async (ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            var school = user.SchoolId;
            var today = DateOnly.FromDateTime(DateTime.UtcNow);
            var attendance = await db.AttendanceRecords.Where(a => a.SchoolId == school && a.Session!.SessionDate == today)
                .GroupBy(a => a.Status).Select(g => new { status = g.Key, count = g.Count() }).ToListAsync();
            var balances = db.Invoices.Where(i => i.SchoolId == school &&
                (i.Status == InvoiceStatus.PartiallyPaid || i.Status == InvoiceStatus.Issued));
            return Results.Ok(new
            {
                today, attendance,
                students = await db.Students.CountAsync(s => s.SchoolId == school && s.Status == StudentStatus.Active),
                visitors = await db.CampusVisits.CountAsync(v => v.SchoolId == school && v.CheckedOutAtUtc == null),
                openCases = await db.StudentCases.CountAsync(c => c.SchoolId == school && c.ResolvedAtUtc == null),
                staffPresent = await db.StaffPresences.CountAsync(s => s.SchoolId == school && s.Day == today && s.Status == "Present"),
                outstanding = await balances.SumAsync(i => i.TotalAmount - i.ConcessionAmount - i.PaidAmount),
                overdue = await balances.Where(i => i.DueDate < today).SumAsync(i => i.TotalAmount - i.ConcessionAmount - i.PaidAmount),
                courses = await db.Courses.CountAsync(c => c.SchoolId == school && c.Published),
                completions = await db.LessonCompletions.CountAsync(c => c.SchoolId == school)
            });
        });
        api.MapGet("/campuses", async (ICurrentUserContext u, OmegaSchoolDbContext db) =>
            Results.Ok(await db.Campuses.AsNoTracking().Where(c => c.SchoolId == u.SchoolId).OrderBy(c => c.Name).ToListAsync()));
        api.MapPost("/campuses", async (CampusInput req, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            var name = Text(req.Name);
            if (await db.Campuses.AnyAsync(c => c.SchoolId == u.SchoolId && c.Name == name))
                throw DomainException.Conflict("Campus already exists.");
            return await Save(new Campus { Name = name, Address = Text(req.Address) }, u, db, audit);
        });

        api.MapGet("/visits", async (ICurrentUserContext u, OmegaSchoolDbContext db) =>
            Results.Ok(await db.CampusVisits.AsNoTracking().Where(v => v.SchoolId == u.SchoolId)
                .OrderBy(v => v.CheckedOutAtUtc != null).ThenByDescending(v => v.CreatedAtUtc).Take(500).ToListAsync()));
        api.MapPost("/visits", async (VisitInput req, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            await RequireCampus(req.CampusId, u, db);
            return await Save(new CampusVisit { CampusId = req.CampusId, Visitor = Text(req.Visitor),
                Host = Text(req.Host), Purpose = Text(req.Purpose) }, u, db, audit);
        });
        api.MapPost("/visits/{id:guid}/checkout", async (Guid id, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            var visit = await db.CampusVisits.SingleOrDefaultAsync(v => v.SchoolId == u.SchoolId && v.Id == id)
                ?? throw DomainException.NotFound("Visit", id);
            if (visit.CheckedOutAtUtc.HasValue) throw DomainException.Conflict("Visitor already checked out.");
            visit.CheckedOutAtUtc = DateTimeOffset.UtcNow;
            return await Save(visit, u, db, audit);
        });

        api.MapGet("/cases", async (ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            await audit.RecordAsync("StudentCasesViewed", "School", u.SchoolId.ToString());
            return Results.Ok(await db.StudentCases.AsNoTracking().Where(c => c.SchoolId == u.SchoolId)
                .OrderBy(c => c.ResolvedAtUtc != null).ThenByDescending(c => c.CreatedAtUtc).Take(500).ToListAsync());
        });
        api.MapPost("/cases", async (CaseInput req, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (req.Category is not ("Health" or "Discipline") ||
                !await db.Students.AnyAsync(s => s.SchoolId == u.SchoolId && s.Id == req.StudentId && s.Status == StudentStatus.Active))
                throw DomainException.Validation("Choose an active student and a valid case category.");
            return await Save(new StudentCase { StudentId = req.StudentId, Category = req.Category, Notes = Text(req.Notes) }, u, db, audit);
        });
        api.MapPost("/cases/{id:guid}/resolve", async (Guid id, ResolutionInput req, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            var item = await db.StudentCases.SingleOrDefaultAsync(c => c.SchoolId == u.SchoolId && c.Id == id)
                ?? throw DomainException.NotFound("StudentCase", id);
            if (item.ResolvedAtUtc.HasValue) throw DomainException.Conflict("Already resolved.");
            item.Resolution = Text(req.Resolution);
            item.ResolvedAtUtc = DateTimeOffset.UtcNow;
            return await Save(item, u, db, audit);
        });
        api.MapGet("/presence", async (DateOnly? day, ICurrentUserContext u, OmegaSchoolDbContext db) =>
        {
            var date = day ?? DateOnly.FromDateTime(DateTime.UtcNow);
            return Results.Ok(await db.StaffPresences.AsNoTracking().Where(r => r.SchoolId == u.SchoolId && r.Day == date).ToListAsync());
        });
        api.MapPost("/presence", async (PresenceInput req, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (req.Status is not ("Present" or "Absent" or "Late" or "On leave") || req.Day == default ||
                req.Day > DateOnly.FromDateTime(DateTime.UtcNow)) throw DomainException.Validation("Invalid attendance day or status.");
            await RequireEmployee(req.EmployeeId, u, db);
            var item = await db.StaffPresences.SingleOrDefaultAsync(r => r.SchoolId == u.SchoolId && r.EmployeeId == req.EmployeeId && r.Day == req.Day)
                ?? new StaffPresence { EmployeeId = req.EmployeeId, Day = req.Day };
            item.Status = req.Status;
            return await Save(item, u, db, audit);
        });
        api.MapGet("/assets", async (ICurrentUserContext u, OmegaSchoolDbContext db) =>
            Results.Ok(await db.CampusAssets.AsNoTracking().Where(a => a.SchoolId == u.SchoolId).OrderBy(a => a.AssetTag).ToListAsync()));
        api.MapPost("/assets", async (AssetInput req, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            await RequireCampus(req.CampusId, u, db);
            if (req.CustodianId.HasValue) await RequireEmployee(req.CustodianId.Value, u, db);
            var tag = Text(req.AssetTag).ToUpperInvariant();
            if (await db.CampusAssets.AnyAsync(a => a.SchoolId == u.SchoolId && a.AssetTag == tag))
                throw DomainException.Conflict("Tag already assigned.");
            return await Save(new CampusAsset { CampusId = req.CampusId, Name = Text(req.Name), AssetTag = tag,
                Location = Text(req.Location), CustodianId = req.CustodianId }, u, db, audit);
        });
        api.MapPost("/assets/{id:guid}/retire", async (Guid id, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            var asset = await db.CampusAssets.SingleOrDefaultAsync(a => a.Id == id && a.SchoolId == u.SchoolId)
                ?? throw DomainException.NotFound("Asset", id);
            if (asset.RetiredAtUtc.HasValue) throw DomainException.Conflict("Already retired.");
            asset.RetiredAtUtc = DateTimeOffset.UtcNow;
            return await Save(asset, u, db, audit);
        });

        api.MapGet("/alumni", async (ICurrentUserContext u, OmegaSchoolDbContext db) =>
            Results.Ok(await db.Students.AsNoTracking().Where(s => s.SchoolId == u.SchoolId && s.Status == StudentStatus.Graduated)
                .OrderBy(s => s.FullName).Select(s => new { s.Id, s.FullName, s.AdmissionNumber, graduated = s.UpdatedAtUtc }).ToListAsync()));
        api.MapPost("/students/{id:guid}/graduate", async (Guid id, ICurrentUserContext u, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, u.SchoolId);
            var student = await db.Students.SingleOrDefaultAsync(s => s.SchoolId == u.SchoolId && s.Id == id)
                ?? throw DomainException.NotFound("Student", id);
            if (student.Status != StudentStatus.Active ||
                await db.LibraryLoans.AnyAsync(l => l.SchoolId == u.SchoolId && l.StudentId == id && l.ReturnedAtUtc == null) ||
                await db.HostelAllocations.AnyAsync(a => a.SchoolId == u.SchoolId && a.StudentId == id && a.IsActive) ||
                await db.TransportAssignments.AnyAsync(a => a.SchoolId == u.SchoolId && a.StudentId == id && a.IsActive))
                throw DomainException.Conflict("Select an active student and close current loans, transport and hostel allocations first.");
            var enrolments = await db.Enrolments.Where(e => e.StudentId == id && e.SchoolId == u.SchoolId && e.IsActive).ToListAsync();
            if (enrolments.Count != 1) throw DomainException.Conflict("Expected one active enrolment.");
            var current = enrolments.Single();
            current.EnrolmentStatus = "Graduated";
            current.IsActive = false;
            current.EndDate = DateOnly.FromDateTime(DateTime.UtcNow);
            current.UpdatedBy = u.UserId;
            student.Status = StudentStatus.Graduated;
            student.UpdatedBy = u.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("StudentGraduated", "Student", id.ToString());
            await transaction.CommitAsync();
            return Results.Ok(new { student.Id });
        });

        api.MapPost("/students/{id:guid}/edit", async (Guid id, StudentEdit req, ICurrentUserContext u,
            OmegaSchoolDbContext db, IAuditService audit, IChangeFeedWriter feed) =>
        {
            var student = await db.Students.SingleOrDefaultAsync(s => s.SchoolId == u.SchoolId && s.Id == id)
                ?? throw DomainException.NotFound("Student", id);
            if (student.RowVersion != req.RowVersion) throw DomainException.Conflict("Student changed. Reload the profile.");
            if (req.DateOfBirth == default || req.DateOfBirth >= student.AdmissionDate)
                throw DomainException.Validation("Birth date must precede admission.");
            var reason = Text(req.Reason);
            student.FullName = Text(req.FullName);
            student.LocalScriptName = req.LocalScriptName?.Trim();
            student.MeiteiMayekName = req.MeiteiMayekName?.Trim();
            student.EmergencyPhone = req.EmergencyPhone?.Trim();
            student.DateOfBirth = req.DateOfBirth;
            student.UpdatedBy = u.UserId;
            await using var tx = await db.Database.BeginTransactionAsync();
            await feed.AppendAsync("Student", id, "Upsert", student.RowVersion + 1, new { student.Id, student.FullName }, scopeStudentId: id);
            await db.SaveChangesAsync();
            await audit.RecordAsync("StudentCorrected", "Student", id.ToString(), reason: reason);
            await tx.CommitAsync();
            return Results.Ok(new { student.Id, student.RowVersion });
        });
    }

    private static string Text(string? value) => string.IsNullOrWhiteSpace(value) || value.Length > 1000
        ? throw DomainException.Validation("Enter between 1 and 1000 characters.") : value.Trim();

    private static async Task RequireEmployee(Guid id, ICurrentUserContext u, OmegaSchoolDbContext db)
    {
        if (!await db.Employees.AnyAsync(e => e.SchoolId == u.SchoolId && e.Id == id && e.IsActive))
            throw DomainException.Validation("Select an active employee.");
    }

    private static async Task RequireCampus(Guid id, ICurrentUserContext u, OmegaSchoolDbContext db)
    {
        if (!await db.Campuses.AnyAsync(c => c.SchoolId == u.SchoolId && c.Id == id))
            throw DomainException.Validation("Select a campus in this school.");
    }

    private static async Task<IResult> Save(AuditableEntity item, ICurrentUserContext user, OmegaSchoolDbContext db, IAuditService audit)
    {
        var create = db.Entry(item).State == EntityState.Detached;
        if (create)
        {
            item.SchoolId = user.SchoolId;
            item.CreatedBy = user.UserId;
            db.Add(item);
        }
        item.UpdatedBy = user.UserId;
        await using var tx = await db.Database.BeginTransactionAsync();
        await db.SaveChangesAsync();
        await audit.RecordAsync(create ? "RegisterEntryAdded" : "RegisterEntryUpdated", item.GetType().Name, item.Id.ToString());
        await tx.CommitAsync();
        return Results.Ok(new { item.Id, item.RowVersion });
    }
}
