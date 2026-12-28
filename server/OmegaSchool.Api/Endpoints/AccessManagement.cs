using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Infrastructure.Identity;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public static class AccessManagement
{
    public record Change(string Action, string Reason, string? Role, string? Password);
    public record LinkRights(bool Revoked, bool Academic, bool Finance, bool Notices, bool Chat, string Reason);

    public static void MapAccessManagement(this WebApplication app)
    {
        var group = app.MapGroup("/api/v1/access").RequireAuthorization();
        group.AddEndpointFilter(async (ctx, next) =>
        {
            var who = ctx.HttpContext.RequestServices.GetRequiredService<ICurrentUserContext>();
            if (!who.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal) || who.IsInRole(RoleNames.Auditor))
                throw DomainException.Forbidden();
            return await next(ctx);
        });
        group.MapGet("/links", async (ICurrentUserContext me, OmegaSchoolDbContext db) =>
        {
            var parents = await (from l in db.StudentGuardians
                join g in db.Guardians on l.GuardianId equals g.Id
                join child in db.Students on l.StudentId equals child.Id
                where l.SchoolId == me.SchoolId && g.SchoolId == me.SchoolId && child.SchoolId == me.SchoolId
                orderby child.FullName
                select new { l.Id, name = g.FullName, detail = child.FullName + " · " + child.AdmissionNumber,
                    l.IsVerified, l.IsRevoked, l.CanViewFinance, l.CanViewAcademic, l.CanReceiveNotices, l.CanChat }).ToListAsync();
            var teachers = await (from a in db.TeacherAssignments
                join u in db.Users on a.TeacherUserId equals u.Id
                join s in db.Sections on a.SectionId equals s.Id
                join grade in db.GradeLevels on s.GradeLevelId equals grade.Id
                join year in db.AcademicYears on s.AcademicYearId equals year.Id
                from subject in db.Subjects.Where(t => t.Id == a.SubjectId && t.SchoolId == me.SchoolId).DefaultIfEmpty()
                where a.IsActive && a.SchoolId == me.SchoolId && u.SchoolId == me.SchoolId && s.SchoolId == me.SchoolId &&
                    grade.SchoolId == me.SchoolId && year.SchoolId == me.SchoolId
                orderby u.FullName
                select new { a.Id, name = u.FullName, detail = grade.Name + " " + s.Name + " · " + year.Name +
                    (a.IsClassTeacher ? " · Class teacher" : "") + (subject == null ? "" : " · " + subject.Name) }).ToListAsync();
            return Results.Ok(new { parents, teachers });
        });
        group.MapPost("/parents/{id:guid}", async (Guid id, LinkRights request, ICurrentUserContext me,
            OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (string.IsNullOrWhiteSpace(request.Reason)) throw DomainException.Validation("Enter a reason.");
            var link = await db.StudentGuardians.SingleOrDefaultAsync(l => l.Id == id && l.SchoolId == me.SchoolId)
                ?? throw DomainException.NotFound("Relationship", id);
            if (!request.Revoked && !await db.Guardians.AnyAsync(g => g.SchoolId == me.SchoolId && g.Id == link.GuardianId &&
                db.Users.Any(u => u.Id == g.UserId && u.SchoolId == me.SchoolId && u.IsActive)))
                throw DomainException.Validation("Link an active portal account first.");
            await using var tx = await db.Database.BeginTransactionAsync();
            link.IsRevoked = request.Revoked;
            link.IsVerified = !request.Revoked;
            link.CanViewAcademic = request.Academic;
            link.CanViewFinance = request.Finance;
            link.CanReceiveNotices = request.Notices;
            link.CanChat = request.Chat;
            link.UpdatedBy = me.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync(request.Revoked ? "GuardianRevoked" : "GuardianVerified", "StudentGuardian", id.ToString(), reason: request.Reason);
            await tx.CommitAsync();
            return Results.Ok(new { link.Id });
        });
        group.MapPost("/teachers/{id:guid}", async (Guid id, Change request, ICurrentUserContext me,
            OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (request.Action != "Unassign" || string.IsNullOrWhiteSpace(request.Reason)) throw DomainException.Validation("Confirm unassignment.");
            await using var tx = await db.Database.BeginTransactionAsync();
            var assignment = await db.TeacherAssignments.SingleOrDefaultAsync(a => a.SchoolId == me.SchoolId && a.IsActive && a.Id == id)
                ?? throw DomainException.NotFound("Assignment", id);
            assignment.IsActive = false;
            assignment.UpdatedBy = me.UserId;
            if (assignment.IsClassTeacher)
            {
                var section = await db.Sections.SingleAsync(s => s.Id == assignment.SectionId && s.SchoolId == me.SchoolId);
                if (section.ClassTeacherUserId == assignment.TeacherUserId) section.ClassTeacherUserId = null;
            }
            await db.SaveChangesAsync();
            await audit.RecordAsync("TeacherUnassigned", "TeacherAssignment", id.ToString(), reason: request.Reason);
            await tx.CommitAsync();
            return Results.Ok(new { assignment.Id });
        });
        group.MapPost("/users/{id:guid}", async (Guid id, Change request, ICurrentUserContext me,
            OmegaSchoolDbContext db, UserManager<AppUser> manager, IAuditService audit) =>
        {
            if (!me.IsInRole(RoleNames.SchoolAdmin) || id == me.UserId) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(request.Reason)) throw DomainException.Validation("Enter a reason.");
            await using var tx = await db.Database.BeginTransactionAsync();
            var user = await db.Users.SingleOrDefaultAsync(u => u.Id == id && u.SchoolId == me.SchoolId)
                ?? throw DomainException.NotFound("User", id);
            static void Require(IdentityResult result)
            {
                if (!result.Succeeded) throw DomainException.Validation(string.Join(" ", result.Errors.Select(e => e.Description)));
            }
            switch (request.Action)
            {
                case "Suspend": user.IsActive = false; break;
                case "Restore": user.IsActive = true; break;
                case "Reset password":
                    if (string.IsNullOrWhiteSpace(request.Password)) throw DomainException.Validation("Password required.");
                    Require(await manager.ResetPasswordAsync(user, await manager.GeneratePasswordResetTokenAsync(user), request.Password));
                    break;
                case "Replace role":
                    if (!RoleNames.All.Contains(request.Role)) throw DomainException.Validation("Unknown role.");
                    Require(await manager.RemoveFromRolesAsync(user, await manager.GetRolesAsync(user)));
                    Require(await manager.AddToRoleAsync(user, request.Role!));
                    break;
                default: throw DomainException.Validation("Unknown action.");
            }
            user.AccessVersion++;
            Require(await manager.UpdateAsync(user));
            await db.RefreshSessions.Where(s => s.SchoolId == me.SchoolId && s.UserId == id && s.RevokedAtUtc == null)
                .ExecuteUpdateAsync(q => q.SetProperty(s => s.RevokedAtUtc, DateTimeOffset.UtcNow)
                    .SetProperty(s => s.RevokedReason, "AccountChanged"));
            await audit.RecordAsync("AccountChanged", "User", id.ToString(), reason: request.Reason,
                detailsRedacted: new { request.Action, request.Role });
            await tx.CommitAsync();
            return Results.Ok(new { user.Id, user.IsActive });
        });
    }
}
