using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Messages;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public static class ChatEndpoints
{
    public record SendChat(Guid ClientId, string Body);
    private record Room(string Key, string Name, string Kind);
    private static readonly string[] Staff = [RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher,
        RoleNames.AdmissionClerk, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Librarian, RoleNames.TransportClerk];

    // Recheck current membership on each read and write, even with an older bearer token.
    private record Access(string Name, bool Manager, bool Employee, bool Guardian);
    private static async Task<Access> Member(OmegaSchoolDbContext db, ICurrentUserContext me)
    {
        var roles = await (from u in db.Users
            join link in db.UserRoles on u.Id equals link.UserId
            join r in db.Roles on link.RoleId equals r.Id
            where u.Id == me.UserId && u.SchoolId == me.SchoolId && u.IsActive &&
                (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow) && (Staff.Contains(r.Name!) || r.Name == RoleNames.Guardian)
            select new { u.FullName, r.Name }).ToListAsync();
        if (roles.Count == 0) throw DomainException.Forbidden();
        return new Access(roles[0].FullName, roles.Any(r => r.Name is RoleNames.SchoolAdmin or RoleNames.Principal),
            roles.Any(r => Staff.Contains(r.Name!)), roles.Any(r => r.Name == RoleNames.Guardian));
    }

    private static IQueryable<Room> People(OmegaSchoolDbContext db, ICurrentUserContext me, string? key = null) =>
        from u in db.Users
        where (key == null || key == "dm-" + u.Id.ToString()) && u.SchoolId == me.SchoolId && u.Id != me.UserId && u.IsActive &&
            (u.AccessExpiresAtUtc == null || u.AccessExpiresAtUtc > DateTimeOffset.UtcNow) &&
            (from link in db.UserRoles join role in db.Roles on link.RoleId equals role.Id
             where link.UserId == u.Id && Staff.Contains(role.Name!) select link).Any()
        orderby u.FullName
        select new Room("dm-" + u.Id.ToString(), u.FullName, "Direct");

    private static IQueryable<Room> Classes(OmegaSchoolDbContext db, ICurrentUserContext me, Access access, string? key = null) =>
        from s in db.Sections
        join grade in db.GradeLevels on s.GradeLevelId equals grade.Id
        join year in db.AcademicYears on s.AcademicYearId equals year.Id
        where (key == null || key == "class-" + s.Id.ToString()) && s.SchoolId == me.SchoolId && grade.SchoolId == me.SchoolId && year.SchoolId == me.SchoolId &&
            !year.IsArchived && (access.Manager ||
            (access.Guardian && (from g in db.Guardians
                join link in db.StudentGuardians on g.Id equals link.GuardianId
                join child in db.Students on link.StudentId equals child.Id
                join enrol in db.Enrolments on child.Id equals enrol.StudentId
                where g.SchoolId == me.SchoolId && link.SchoolId == me.SchoolId && child.SchoolId == me.SchoolId &&
                    enrol.SchoolId == me.SchoolId && g.UserId == me.UserId && link.IsVerified && !link.IsRevoked &&
                    link.CanReceiveNotices && child.Status == StudentStatus.Active && enrol.IsActive &&
                    enrol.AcademicYearId == year.Id && enrol.SectionId == s.Id
                select g.Id).Any()) ||
            (access.Employee && (s.ClassTeacherUserId == me.UserId ||
            db.TeacherAssignments.Any(a => a.SchoolId == me.SchoolId && a.SectionId == s.Id &&
                a.AcademicYearId == year.Id && a.IsActive && a.TeacherUserId == me.UserId))))
        orderby year.StartDate descending, grade.SortOrder, s.Name
        select new Room("class-" + s.Id.ToString(), grade.Name + " · " + s.Name + " · " + year.Name, "Class");

    private static async Task<(string Key, string Name)> Resolve(string room, OmegaSchoolDbContext db, ICurrentUserContext me)
    {
        var member = await Member(db, me);
        if (member.Employee && room == "staff") return (room, member.Name);
        if (room.StartsWith("class-") && await Classes(db, me, member, room).AnyAsync())
            return (room, member.Name);
        if (member.Employee && room.StartsWith("dm-") && await People(db, me, room).AnyAsync())
        {
            var pair = new[] { me.UserId.ToString(), room[3..] };
            Array.Sort(pair, StringComparer.Ordinal);
            return ("direct-" + string.Join("-", pair), member.Name);
        }
        throw DomainException.Forbidden();
    }

    public static void MapChat(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1/chat").RequireAuthorization();
        api.MapGet("/rooms", async (OmegaSchoolDbContext db, ICurrentUserContext me) =>
        {
            var member = await Member(db, me);
            var rooms = new List<Room>();
            if (member.Employee) rooms.Add(new("staff", "All staff", "School"));
            rooms.AddRange(await Classes(db, me, member).ToListAsync());
            if (member.Employee) rooms.AddRange(await People(db, me).ToListAsync());
            return Results.Ok(rooms);
        });
        api.MapGet("/{room}/messages", async (string room, OmegaSchoolDbContext db, ICurrentUserContext me, Guid? before, Guid? latest) =>
        {
            var (key, _) = await Resolve(room, db, me);
            var query = db.ChatMessages.AsNoTracking().Where(m => m.SchoolId == me.SchoolId && m.Room == key);
            if (!before.HasValue && latest.HasValue &&
                await query.OrderByDescending(m => m.CreatedAtUtc).ThenByDescending(m => m.Id)
                    .Select(m => m.Id).FirstOrDefaultAsync() == latest.Value)
                return Results.Ok(Array.Empty<object>());
            if (before.HasValue)
            {
                var cursor = await query.SingleOrDefaultAsync(m => m.Id == before.Value)
                    ?? throw DomainException.Validation("Invalid message cursor.");
                query = query.Where(m => m.CreatedAtUtc < cursor.CreatedAtUtc ||
                    (m.CreatedAtUtc == cursor.CreatedAtUtc && m.Id.CompareTo(cursor.Id) < 0));
            }
            return Results.Ok(await query.OrderByDescending(m => m.CreatedAtUtc).ThenByDescending(m => m.Id)
                .Take(50).Select(m => new { m.Id, m.SenderName, m.Body, m.CreatedAtUtc, mine = m.SenderId == me.UserId }).ToListAsync());
        });
        api.MapPost("/{room}/messages", async (string room, SendChat input, OmegaSchoolDbContext db, ICurrentUserContext me) =>
        {
            var (key, name) = await Resolve(room, db, me);
            if (input.ClientId == Guid.Empty || string.IsNullOrWhiteSpace(input.Body) || input.Body.Length > 2000)
                throw DomainException.Validation("Enter 1 to 2,000 characters.");
            var prior = db.ChatMessages.AsNoTracking().Where(m => m.SchoolId == me.SchoolId &&
                m.SenderId == me.UserId && m.ClientId == input.ClientId);
            var message = await prior.SingleOrDefaultAsync();
            if (message == null)
            {
                message = new ChatMessage { SchoolId = me.SchoolId, SenderId = me.UserId, SenderName = name,
                    ClientId = input.ClientId, Room = key, Body = input.Body.Trim() };
                db.ChatMessages.Add(message);
                try { await db.SaveChangesAsync(); }
                catch (DbUpdateException)
                {
                    message = await prior.SingleOrDefaultAsync();
                    if (message == null) throw;
                }
            }
            if (message.Room != key || message.Body != input.Body.Trim()) return Results.Conflict();
            return Results.Ok(new { message.Id, message.SenderName, message.Body, message.CreatedAtUtc, mine = true });
        });
    }
}
