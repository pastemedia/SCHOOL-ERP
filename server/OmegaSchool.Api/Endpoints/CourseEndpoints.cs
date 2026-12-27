using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Lms;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record NewCourse(Guid SectionId, Guid SubjectId, string Title);
public sealed record NewLesson(string Title, string Content, string Competency, string? ResourceUrl,
    DateOnly? PlannedDate, bool RequiresPrevious = true);

public sealed record HostedImport(string Manifest, string Folder);

public static class CourseEndpoints
{
    public static void MapCourses(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1/lms").RequireAuthorization();
        api.MapGet("/gradebook/{studentId:guid}", async (Guid studentId, ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            if (!user.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Guardian, RoleNames.Student, RoleNames.Auditor))
                throw DomainException.Forbidden();
            await auth.EnsureCanAccessStudentAsync(studentId);
            var sections = db.Enrolments.Where(e => e.SchoolId == user.SchoolId && e.StudentId == studentId && e.IsActive).Select(e => e.SectionId);
            var teacher = user.IsInRole(RoleNames.Teacher) && !user.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor);
            var scope = db.TeacherAssignments.Where(t => t.SchoolId == user.SchoolId && t.IsActive && t.TeacherUserId == user.UserId);
            var homework = await (from a in db.Assignments.AsNoTracking()
                where a.SchoolId == user.SchoolId && sections.Contains(a.SectionId) &&
                    (!teacher || scope.Any(t => t.SectionId == a.SectionId && (t.IsClassTeacher || t.SubjectId == a.SubjectId)))
                from submission in db.AssignmentSubmissions.Where(s => s.SchoolId == user.SchoolId && s.AssignmentId == a.Id &&
                    s.StudentId == studentId).OrderByDescending(s => s.SubmittedAtUtc).Take(1).DefaultIfEmpty()
                select new { a.Title, a.SubjectId, a.DueDate, a.MaxScore, kind = "Homework",
                    status = submission == null ? "Not submitted" : submission.Status,
                    score = submission.Status == "Graded" ? submission.Score : null,
                    feedback = submission.Status == "Graded" ? submission.Feedback : null }).ToListAsync();
            var quizzes = await (from a in db.Assessments.AsNoTracking()
                where a.SchoolId == user.SchoolId && a.IsPublished && sections.Contains(a.SectionId) &&
                    (!teacher || scope.Any(t => t.SectionId == a.SectionId && (t.IsClassTeacher || t.SubjectId == a.SubjectId)))
                from attempt in db.AssessmentAttempts.Where(s => s.SchoolId == user.SchoolId && s.AssessmentId == a.Id &&
                    s.StudentId == studentId).DefaultIfEmpty()
                select new { a.Title, a.SubjectId, a.DueDate, a.MaxScore, kind = a.AssessmentType,
                    status = attempt == null ? "Not submitted" : attempt.Status,
                    score = attempt.Status == "Graded" ? attempt.FinalScore : null,
                    feedback = attempt.Status == "Graded" ? attempt.Feedback : null }).ToListAsync();
            return Results.Ok(homework.Concat(quizzes).OrderByDescending(r => r.DueDate));
        });

        api.MapGet("/courses", async (Guid? studentId, ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            var query = db.Courses.AsNoTracking().Where(c => c.SchoolId == user.SchoolId);
            if (studentId is Guid sid)
            {
                await auth.EnsureCanAccessStudentAsync(sid);
                query = query.Where(c => c.Published && db.Enrolments.Any(e => e.SchoolId == user.SchoolId &&
                    e.StudentId == sid && e.SectionId == c.SectionId && e.IsActive));
            }
            else if (!user.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
            {
                if (!user.IsInRole(RoleNames.Teacher)) throw DomainException.Forbidden();
                query = query.Where(c => db.TeacherAssignments.Any(t => t.SchoolId == user.SchoolId && t.IsActive &&
                    t.TeacherUserId == user.UserId && t.SectionId == c.SectionId && (t.IsClassTeacher || t.SubjectId == c.SubjectId)));
            }

            var courses = await query.Include(c => c.Lessons).OrderBy(c => c.Title).ToListAsync();
            var done = await db.LessonCompletions.AsNoTracking().Where(d => d.SchoolId == user.SchoolId &&
                (studentId == null || d.StudentId == studentId) &&
                db.Lessons.Any(l => l.Id == d.LessonId && query.Any(c => c.Id == l.CourseId)))
                .GroupBy(d => d.LessonId).Select(g => new { Id = g.Key, Count = g.Count() }).ToDictionaryAsync(g => g.Id, g => g.Count);
            var result = new List<object>();
            foreach (var course in courses)
            {
                var previousDone = true;
                var lessons = new List<object>();
                foreach (var l in course.Lessons.OrderBy(l => l.Position))
                {
                    var locked = studentId.HasValue && l.RequiresPrevious && !previousDone;
                    lessons.Add(new { l.Id, l.Position, l.Title, l.Competency, l.PlannedDate, l.RequiresPrevious, locked,
                        content = locked ? null : l.Content, resourceUrl = locked ? null : l.ResourceUrl,
                        completions = done.GetValueOrDefault(l.Id) });
                    previousDone = done.ContainsKey(l.Id);
                }
                result.Add(new { course.Id, course.Title, course.SectionId, course.SubjectId, course.Published, lessons });
            }
            return Results.Ok(result);
        });

        api.MapPost("/courses", async (NewCourse req, ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            await auth.EnsureCanEnterMarksAsync(req.SectionId, req.SubjectId);
            if (string.IsNullOrWhiteSpace(req.Title) || req.Title.Length > 180 ||
                !await db.Sections.AnyAsync(s => s.Id == req.SectionId && s.SchoolId == user.SchoolId) ||
                !await db.Subjects.AnyAsync(s => s.Id == req.SubjectId && s.SchoolId == user.SchoolId && s.IsActive))
                throw DomainException.Validation("Select a class, subject and course title.");
            if (await db.Courses.AnyAsync(c => c.SchoolId == user.SchoolId && c.SectionId == req.SectionId &&
                c.SubjectId == req.SubjectId && c.Title == req.Title.Trim())) throw DomainException.Conflict("Course already exists.");
            var course = new Course { SchoolId = user.SchoolId, Title = req.Title.Trim(), SectionId = req.SectionId,
                SubjectId = req.SubjectId, CreatedBy = user.UserId, UpdatedBy = user.UserId };
            db.Courses.Add(course);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/lms/courses/{course.Id}", course);
        });

        api.MapPost("/courses/{id:guid}/scorm", async (Guid id, HostedImport request, ICurrentUserContext user,
            IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({id.ToString()}))");
            var course = await Editable(id, user, auth, db);
            if (course.Published || await db.Lessons.AnyAsync(l => l.CourseId == id))
                throw DomainException.Conflict("Import into an empty draft course.");
            var lessons = Application.HostedScorm.Read(request.Manifest, request.Folder);
            var position = 0;
            foreach (var (title, url) in lessons)
                db.Lessons.Add(new Lesson { SchoolId = user.SchoolId, CourseId = id, Position = ++position,
                    Title = title, Content = "Open the hosted activity and return here to record completion.",
                    Competency = "SCORM activity", ResourceUrl = url, RequiresPrevious = false,
                    CreatedBy = user.UserId, UpdatedBy = user.UserId });
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.Ok(new { imported = position });
        });

        api.MapPost("/courses/{id:guid}/lessons", async (Guid id, NewLesson req, ICurrentUserContext user,
            IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({id.ToString()}))");
            var course = await Editable(id, user, auth, db);
            if (string.IsNullOrWhiteSpace(req.Title) || string.IsNullOrWhiteSpace(req.Content) ||
                string.IsNullOrWhiteSpace(req.Competency)) throw DomainException.Validation("Provide a title, lesson and competency.");
            var url = req.ResourceUrl?.Trim();
            if (!string.IsNullOrEmpty(url) && (!Uri.TryCreate(url, UriKind.Absolute, out var resource) ||
                resource.Scheme != "https" || resource.UserInfo.Length != 0)) throw DomainException.Validation("Use a secure HTTPS resource.");
            var position = await db.Lessons.CountAsync(l => l.CourseId == id) + 1;
            var lesson = new Lesson { SchoolId = user.SchoolId, CourseId = course.Id, Position = position, Title = req.Title.Trim(),
                Content = req.Content.Trim(), Competency = req.Competency.Trim(), PlannedDate = req.PlannedDate,
                ResourceUrl = url, RequiresPrevious = position > 1 && req.RequiresPrevious, CreatedBy = user.UserId, UpdatedBy = user.UserId };
            db.Lessons.Add(lesson);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.Ok(lesson);
        });

        api.MapPost("/courses/{id:guid}/publish", async (Guid id, ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            var course = await Editable(id, user, auth, db);
            if (!await db.Lessons.AnyAsync(l => l.CourseId == id)) throw DomainException.Validation("Add a lesson first.");
            course.Published = true;
            course.UpdatedBy = user.UserId;
            await db.SaveChangesAsync();
            return Results.Ok(new { course.Id, course.Published });
        });

        api.MapPost("/lessons/{id:guid}/complete/{studentId:guid}", async (Guid id, Guid studentId,
            ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db) =>
        {
            auth.EnsureNotAuditorWrite();
            if (!user.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)) throw DomainException.Forbidden();
            await auth.EnsureCanAccessStudentAsync(studentId);
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({studentId.ToString()}))");
            var lesson = await db.Lessons.SingleOrDefaultAsync(l => l.SchoolId == user.SchoolId && l.Id == id &&
                db.Courses.Any(c => c.SchoolId == user.SchoolId && c.Id == l.CourseId && c.Published &&
                    db.Enrolments.Any(e => e.SchoolId == user.SchoolId && e.SectionId == c.SectionId && e.StudentId == studentId && e.IsActive)))
                ?? throw DomainException.Forbidden();
            var completed = db.LessonCompletions.Where(d => d.SchoolId == user.SchoolId && d.StudentId == studentId);
            if (lesson.RequiresPrevious && !await completed.AnyAsync(d => db.Lessons.Any(l =>
                l.CourseId == lesson.CourseId && l.Position == lesson.Position - 1 && l.Id == d.LessonId)))
                throw DomainException.Conflict("Complete the preceding lesson first.");
            if (!await completed.AnyAsync(d => d.LessonId == id))
            {
                db.LessonCompletions.Add(new LessonCompletion { SchoolId = user.SchoolId, LessonId = id,
                    StudentId = studentId, CreatedBy = user.UserId, UpdatedBy = user.UserId });
                await db.SaveChangesAsync();
            }
            await tx.CommitAsync();
            return Results.Ok(new { completed = true });
        });
    }

    private static async Task<Course> Editable(Guid id, ICurrentUserContext user, IResourceAuthorizationService auth, OmegaSchoolDbContext db)
    {
        var course = await db.Courses.SingleOrDefaultAsync(c => c.SchoolId == user.SchoolId && c.Id == id)
            ?? throw DomainException.NotFound("Course", id);
        await auth.EnsureCanEnterMarksAsync(course.SectionId, course.SubjectId);
        return course;
    }
}
