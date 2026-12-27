using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Memory;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public record ClassQuestion(Guid SectionId, string Question, string[] Choices, int? Answer);
public record ClassResponse(Guid PollId, int? Vote, bool? Raised);
public record SharedMark(string Action, int Generation, Guid Key, double[]? Points);
internal record SharedLine(bool Teacher, double[] Points);
internal sealed record Poll(Guid Owner, ClassQuestion Question)
{
    public bool Closing { get; set; }
    public int Generation { get; set; }
    public bool Open { get; set; }
    public List<SharedLine> Lines { get; } = [];
    public HashSet<(Guid,Guid)> Keys { get; } = [];
    public HashSet<Guid> Writers { get; } = [];
    public DateTimeOffset Started { get; } = DateTimeOffset.UtcNow;
    public Guid Id { get; } = Guid.NewGuid();
    public Dictionary<Guid,int> Votes { get; } = [];
    public Dictionary<Guid,string> Hands { get; } = [];
}

internal static class ClassPolls
{
    internal static void MapClassPolls(this WebApplication app)
    {
        // One short-lived activity per section. Polls never modify the grade book.
        var rooms = new MemoryCache(new MemoryCacheOptions { SizeLimit = 32 });
        app.Lifetime.ApplicationStopped.Register(rooms.Dispose);
        var gate = new object();
        var api = app.MapGroup("/api/v1/smartboards/polls").RequireAuthorization();
        api.MapPost("/start", async (ClassQuestion q, ICurrentUserContext user, IResourceAuthorizationService auth) =>
        {
            if (!Instructor(user) || !(await auth.GetAssignedSectionIdsAsync()).Contains(q.SectionId))
                throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(q.Question) || q.Question.Length > 300 || q.Choices is not { Length: >= 2 and <= 6 } ||
                q.Choices.Any(x => string.IsNullOrWhiteSpace(x) || x.Length > 100) ||
                q.Answer < 0 || q.Answer >= q.Choices.Length) return Results.BadRequest();
            lock (gate)
            {
                var key = (user.SchoolId, q.SectionId);
                if (rooms.TryGetValue(key, out _)) return Results.Conflict();
                var poll = new Poll(user.UserId, q);
                rooms.Set(key, poll, new MemoryCacheEntryOptions().SetSize(1).SetAbsoluteExpiration(TimeSpan.FromMinutes(60)));
                return rooms.TryGetValue(key, out _) ? Results.Ok(new { poll.Id }) : Results.StatusCode(503);
            }
        });
        api.MapGet("/active", async (ICurrentUserContext user, OmegaSchoolDbContext db, IResourceAuthorizationService auth) =>
        {
            var staff = Instructor(user);
            if (!staff && !user.IsInRole(RoleNames.Student)) throw DomainException.Forbidden();
            var sections = staff ? (await auth.GetAssignedSectionIdsAsync()).ToArray() :
                await Membership(db, user).Select(x => x.SectionId).Distinct().ToArrayAsync();
            var results = new List<object>();
            lock (gate)
            {
                foreach (var id in sections)
                {
                    var p = rooms.Get<Poll>((user.SchoolId, id));
                    if (p == null || staff && p.Owner != user.UserId) continue;
                    var q = p.Question;
                    var voted = p.Votes.TryGetValue(user.UserId, out var vote);
                    results.Add(new { p.Id, q.SectionId, q.Question, q.Choices, voted, raised = p.Hands.ContainsKey(user.UserId),
                        stats = staff ? new { p.Started, contributors = p.Writers.Count, marks = p.Lines.Count,
                            votes = p.Votes.Count, correctCount = q.Answer.HasValue ? p.Votes.Values.Count(v => v == q.Answer) : (int?)null } : null,
                        correct = voted && q.Answer != null ? vote == q.Answer : (bool?)null,
                        hands = staff ? p.Hands.Values.ToArray() : null,
                        counts = staff ? q.Choices.Select((_,i) => p.Votes.Values.Count(v => v == i)).ToArray() : null });
                }
            }
            return Results.Ok(results);
        });
        api.MapPatch("/{section:guid}", async (Guid section, ClassResponse response, ICurrentUserContext user, OmegaSchoolDbContext db) =>
        {
            if (!user.IsInRole(RoleNames.Student) || Instructor(user)) throw DomainException.Forbidden();
            var name = await Membership(db, user).Where(x => x.SectionId == section).Select(x => x.Name).FirstOrDefaultAsync();
            if (name == null) throw DomainException.Forbidden();
            lock (gate)
            {
                var p = rooms.Get<Poll>((user.SchoolId, section));
                if (p == null || p.Closing || p.Id != response.PollId) return Results.NotFound();
                if (response.Vote is int vote)
                {
                    if (vote < 0 || vote >= p.Question.Choices.Length) return Results.BadRequest();
                    if (!p.Votes.TryAdd(user.UserId, vote)) return Results.Conflict();
                }
                if (response.Raised == true) p.Hands[user.UserId] = name;
                if (response.Raised == false) p.Hands.Remove(user.UserId);
                return Results.Ok(new { accepted = true });
            }
        });
        api.MapGet("/{section:guid}/{id:guid}/ink", async (Guid section, Guid id, int generation, int after,
            ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            var teacher = await BoardAccess(section, user, auth, db);
            lock (gate)
            {
                var poll = rooms.Get<Poll>((user.SchoolId,section));
                if (poll?.Id != id || poll.Closing || teacher && poll.Owner != user.UserId) return Results.NotFound();
                var offset = generation == poll.Generation && after >= 0 && after <= poll.Lines.Count ? after : 0;
                return Results.Ok(new { poll.Generation, poll.Open, offset, lines = poll.Lines.Skip(offset).ToArray() });
            }
        });
        api.MapPatch("/{section:guid}/{id:guid}/ink", async (Guid section, Guid id, SharedMark mark,
            ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            var teacher = await BoardAccess(section, user, auth, db);
            lock (gate)
            {
                var poll = rooms.Get<Poll>((user.SchoolId,section));
                if (poll?.Id != id || poll.Closing || teacher && poll.Owner != user.UserId) return Results.NotFound();
                if (mark.Generation != poll.Generation) return Results.Conflict();
                if (mark.Action == "draw")
                {
                    if (!teacher && !poll.Open) throw DomainException.Forbidden();
                    if (mark.Points is not { Length: >= 2 and <= 1024 } p || p.Length % 2 != 0 ||
                        p.Any(v => !double.IsFinite(v) || v is < 0 or > 1) || mark.Key == Guid.Empty)
                        return Results.BadRequest();
                    if (poll.Lines.Count >= 400) return Results.Conflict();
                    if (poll.Keys.Add((user.UserId,mark.Key)))
                    {
                        poll.Lines.Add(new SharedLine(teacher, p));
                        if (!teacher) poll.Writers.Add(user.UserId);
                    }
                }
                else
                {
                    if (!teacher) throw DomainException.Forbidden();
                    switch (mark.Action)
                    {
                        case "open": poll.Open = true; break;
                        case "lock": poll.Open = false; break;
                        case "clear": poll.Generation++; poll.Keys.Clear(); poll.Lines.Clear(); break;
                        default: return Results.BadRequest();
                    }
                }
                return Results.Ok(new { poll.Generation, poll.Open });
            }
        });
        api.MapGet("/history", async (ICurrentUserContext user, OmegaSchoolDbContext db, IResourceAuthorizationService auth) =>
        {
            if (!Instructor(user)) throw DomainException.Forbidden();
            var sections = (await auth.GetAssignedSectionIdsAsync()).Select(x => x.ToString()).ToArray();
            var summaries = await db.AuditEvents.AsNoTracking()
                .Where(x => x.SchoolId == user.SchoolId && x.ActorUserId == user.UserId &&
                    x.Action == "Classroom.Completed" && x.ResourceType == "ClassSection" && sections.Contains(x.ResourceId))
                .OrderByDescending(x => x.OccurredAtUtc).Take(100)
                .Select(x => x.DetailsRedactedJson).ToListAsync();
            return Results.Ok(summaries.Select(x => System.Text.Json.JsonSerializer.Deserialize<System.Text.Json.JsonElement>(x!)));
        });
        api.MapDelete("/{section:guid}/{id:guid}", async (Guid section, Guid id, ICurrentUserContext user,
            IResourceAuthorizationService auth, IAuditService audit) =>
        {
            if (!Instructor(user) || !(await auth.GetAssignedSectionIdsAsync()).Contains(section)) throw DomainException.Forbidden();
            var key = (user.SchoolId, section);
            Poll? poll;
            object summary;
            lock (gate)
            {
                poll = rooms.Get<Poll>(key);
                if (poll?.Id != id || poll.Owner != user.UserId) return Results.NotFound();
                if (poll.Closing) return Results.Conflict();
                poll.Closing = true;
                summary = new { id, section, started = poll.Started, ended = DateTimeOffset.UtcNow,
                    votes = poll.Votes.Count, contributors = poll.Writers.Count, marks = poll.Lines.Count,
                    correct = poll.Question.Answer.HasValue ? poll.Votes.Values.Count(v => v == poll.Question.Answer) : (int?)null };
            }
            try
            {
                await audit.RecordAsync("Classroom.Completed", "ClassSection", section.ToString(), detailsRedacted: summary);
            }
            catch
            {
                lock (gate) poll.Closing = false;
                throw;
            }
            lock (gate)
            {
                if (rooms.Get<Poll>(key) == poll) rooms.Remove(key);
            }
            return Results.Ok(new { closed = true });
        });
    }

    private static async Task<bool> BoardAccess(Guid section, ICurrentUserContext user,
        IResourceAuthorizationService auth, OmegaSchoolDbContext db)
    {
        if (Instructor(user) && (await auth.GetAssignedSectionIdsAsync()).Contains(section)) return true;
        if (!Instructor(user) && user.IsInRole(RoleNames.Student) &&
            await Membership(db,user).AnyAsync(x => x.SectionId == section)) return false;
        throw DomainException.Forbidden();
    }

    private static bool Instructor(ICurrentUserContext user) =>
        user.IsInAnyRole(RoleNames.Teacher, RoleNames.Principal, RoleNames.SchoolAdmin) && !user.IsInRole(RoleNames.Auditor);
    private sealed class Member { public Guid SectionId { get; init; } public required string Name { get; init; } }
    private static IQueryable<Member> Membership(OmegaSchoolDbContext db, ICurrentUserContext user) =>
        from e in db.Enrolments join s in db.Students on e.StudentId equals s.Id
        where s.SchoolId == user.SchoolId && e.SchoolId == user.SchoolId && e.IsActive &&
            s.Status == StudentStatus.Active && s.UserId == user.UserId
        select new Member { SectionId = e.SectionId, Name = s.FullName };
}
