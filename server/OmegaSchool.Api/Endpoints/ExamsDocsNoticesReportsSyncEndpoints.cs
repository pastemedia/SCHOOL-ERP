using System.Text.Json;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using QRCoder;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Attendance;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Docs;
using OmegaSchool.Domain.Exams;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Messages;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public sealed record NewScheme(string Name, string Code, string Board, GradeBand[] Bands);
public sealed record CreateExamRequest(Guid AcademicYearId, Guid GradeLevelId, Guid GradingSchemeId, string Name, string ExamType, DateOnly StartDate, DateOnly EndDate, ExamSubjectDto[] Subjects);
public sealed record ExamSubjectDto(Guid SubjectId, decimal MaxMarks = 100m, decimal PassMarks = 33m);
public sealed record MarkEntryDto(Guid ExamSubjectId, Guid EnrolmentId, Guid StudentId, decimal? MarksObtained, bool IsAbsent = false, bool IsExempt = false, string? Remarks = null, long? ExpectedVersion = null);
public sealed record SaveMarksRequest(Guid SectionId, MarkEntryDto[] Entries);
public sealed record PublishResultRequest(string? CorrectionReason = null, int? ExpectedRevision = null, long? ExpectedMarksVersion = null);
public sealed record CreateNoticeRequest(string Title, string Body, string Priority = "Normal", string TargetType = "School", string? TargetValue = null, DateTimeOffset? ExpiresAtUtc = null);
public sealed record CreateReportJobRequest(string ReportType, string Format = "csv");
public sealed record SyncCommandDto(Guid ClientCommandId, string CommandType, long BaseVersion, JsonElement Payload);
public sealed record SyncCommandsRequest(Guid DeviceId, SyncCommandDto[] Commands);
public sealed record CreateQuestionPaperRequest(
    Guid AcademicYearId,
    Guid GradeLevelId,
    Guid SubjectId,
    string Title,
    Guid? ExamId = null,
    string? PaperCode = null,
    string SetLabel = "Set A",
    int DurationMinutes = 180,
    decimal MaxMarks = 100m,
    string Instructions = "",
    string? QuestionsJson = null,
    Guid? AttachmentId = null);
public sealed record ApproveQuestionPaperRequest(bool ReleaseToStudents = false);
public sealed record CreateAssessmentRequest(
    Guid AcademicYearId,
    Guid SectionId,
    Guid SubjectId,
    string Title,
    string AssessmentType = "Quiz",
    decimal MaxScore = 20m,
    decimal WeightagePercent = 10m,
    DateOnly? DueDate = null,
    Guid? ExamId = null,
    AssessmentQuestionItem[]? Questions = null);
public sealed record SubmitAssessmentRequest(Guid StudentId, AssessmentAnswerItem[] Answers);
public sealed record GradeAssessmentAttemptRequest(decimal FinalScore, string? Feedback = null);

public static class ExamsDocsNoticesReportsSyncEndpoints
{
    internal static async Task<IQueryable<Notice>> VisibleNoticesAsync(
        ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db,
        IReadOnlySet<Guid>? students = null, IReadOnlySet<Guid>? assigned = null)
    {
        var now = DateTimeOffset.UtcNow;
        var notices = db.Notices.AsNoTracking().Where(n => n.SchoolId == current.SchoolId && n.IsActive &&
            n.PublishedAtUtc <= now && (n.ExpiresAtUtc == null || n.ExpiresAtUtc > now));
        if (current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor)) return notices;

        var sections = new HashSet<Guid>();
        if (current.IsInRole(RoleNames.Teacher))
            sections.UnionWith(assigned ?? await authz.GetAssignedSectionIdsAsync());
        if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student))
        {
            Guid[] ids;
            if (current.IsInRole(RoleNames.Guardian) && !current.IsInRole(RoleNames.Student))
            {
                ids = await db.StudentGuardians.Where(l => l.SchoolId == current.SchoolId && l.IsVerified && !l.IsRevoked &&
                    l.CanReceiveNotices && l.Guardian!.SchoolId == current.SchoolId && l.Guardian.UserId == current.UserId &&
                    l.Student!.SchoolId == current.SchoolId && l.Student.Status == OmegaSchool.Domain.Students.StudentStatus.Active)
                    .Select(l => l.StudentId).ToArrayAsync();
                if (ids.Length == 0 && !current.IsInRole(RoleNames.Teacher)) return notices.Where(n => false);
            }
            else ids = (students ?? await authz.GetAuthorizedStudentIdsAsync()).ToArray();
            sections.UnionWith(await db.Enrolments.Where(e => e.SchoolId == current.SchoolId &&
                e.IsActive && ids.Contains(e.StudentId)).Select(e => e.SectionId).Distinct().ToListAsync());
        }
        var targets = sections.Select(id => id.ToString()).ToArray();
        return notices.Where(n => !n.Audiences.Any() || n.Audiences.Any(a => a.TargetType == "School" ||
            (a.TargetType == "Section" && a.TargetValue != null && targets.Contains(a.TargetValue.Trim().ToLower()))));
    }


    public static void MapExamsDocsNoticesReportsSyncEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // EXM: Exams & grading schemes
        api.MapGet("/exams/grading-schemes", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.GradingSchemes.AsNoTracking().Where(g => g.SchoolId == current.SchoolId).ToListAsync()));

        api.MapPost("/exams/grading-schemes", async (NewScheme req, ICurrentUserContext current, IResourceAuthorizationService authz,
            OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.Code) || string.IsNullOrWhiteSpace(req.Board) || string.IsNullOrWhiteSpace(req.Name) ||
                req.Bands is not { Length: >= 2 and <= 30 } || req.Bands.Any(b => b == null || string.IsNullOrWhiteSpace(b.Grade) ||
                    b.MinPercentage < 0 || b.MinPercentage > 100 || b.MinPercentage != decimal.Round(b.MinPercentage, 2)))
                throw DomainException.Validation("Enter a code, board, name and 2–30 valid grade thresholds.");
            var bands = req.Bands.OrderBy(b => b.MinPercentage).ToArray();
            if (bands[0].MinPercentage != 0 || bands.Select(b => b.MinPercentage).Distinct().Count() != bands.Length ||
                bands.Select(b => b.Grade.Trim()).Distinct(StringComparer.OrdinalIgnoreCase).Count() != bands.Length)
                throw DomainException.Validation("Use unique grades and percentages including zero.");
            for (int i = 0; i < bands.Length; i++)
                bands[i].MaxPercentage = i == bands.Length - 1 ? 100m : bands[i + 1].MinPercentage - 0.01m;
            var code = req.Code.Trim().ToUpperInvariant();
            if (await db.GradingSchemes.AnyAsync(g => g.SchoolId == current.SchoolId && g.Code == code))
                throw DomainException.Conflict("Scheme code already exists.");
            var scheme = new GradingScheme { Code = code, Name = req.Name.Trim(), Board = req.Board.Trim(), SchoolId = current.SchoolId,
                BandsJson = JsonSerializer.Serialize(bands), CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.GradingSchemes.Add(scheme);
            await db.SaveChangesAsync();
            await audit.RecordAsync("GradingSchemeCreated", "GradingScheme", scheme.Id.ToString());
            return Results.Ok(scheme);
        });

        api.MapGet("/results/{examId:guid}/review", async (Guid examId, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal) || current.IsInRole(RoleNames.Auditor))
                throw DomainException.Forbidden();
            await using var reviewTx = await db.Database.BeginTransactionAsync(System.Data.IsolationLevel.RepeatableRead);
            var exam = await db.Exams.AsNoTracking().Where(e => e.Id == examId && e.SchoolId == current.SchoolId)
                .Select(e => new { e.AcademicYearId, e.GradeLevelId, e.Name, subjects = e.Subjects.Count }).SingleOrDefaultAsync()
                ?? throw DomainException.NotFound("Exam", examId);
            var revision = await db.ResultRevisions.Where(r => r.SchoolId == current.SchoolId && r.ExamId == examId && r.IsCurrent)
                .MaxAsync(r => (int?)r.RevisionNumber) ?? 0;
            var marks = db.MarkEntries.Where(m => m.SchoolId == current.SchoolId && m.ExamId == examId);
            var roster = db.Enrolments.Where(en => en.SchoolId == current.SchoolId && en.IsActive &&
                en.AcademicYearId == exam.AcademicYearId && en.GradeLevelId == exam.GradeLevelId);
            var missing = await roster.CountAsync(en => !marks.Any(m => m.EnrolmentId == en.Id));
            var incomplete = await marks.GroupBy(m => m.EnrolmentId)
                .CountAsync(g => g.Count() != exam.subjects || !g.Any(m => !m.IsExempt));
            return Results.Ok(new { exam.Name, exam.subjects, revision, missing, incomplete,
                marksVersion = await marks.SumAsync(m => m.RowVersion),
                marked = await marks.Select(m => m.EnrolmentId).Distinct().CountAsync() });
        });

        api.MapGet("/exams", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.Exams.AsNoTracking().Include(e => e.Subjects).Where(e => e.SchoolId == current.SchoolId).OrderByDescending(e => e.StartDate).ToListAsync()));

        api.MapPost("/exams", async (CreateExamRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();

            if (req.Subjects is not { Length: > 0 } || req.EndDate < req.StartDate || string.IsNullOrWhiteSpace(req.Name) ||
                req.Subjects.Any(s => s.MaxMarks <= 0 || s.PassMarks < 0 || s.PassMarks > s.MaxMarks ||
                    decimal.Round(s.MaxMarks, 2) != s.MaxMarks || decimal.Round(s.PassMarks, 2) != s.PassMarks))
                throw DomainException.Validation("Check the exam name, dates and pass marks.");
            var ids = req.Subjects.Select(s => s.SubjectId).ToArray();
            if (!await db.AcademicYears.AnyAsync(y => y.SchoolId == current.SchoolId && y.Id == req.AcademicYearId && !y.IsArchived) ||
                !await db.GradeLevels.AnyAsync(g => g.SchoolId == current.SchoolId && g.Id == req.GradeLevelId) ||
                !await db.GradingSchemes.AnyAsync(g => g.SchoolId == current.SchoolId && g.Id == req.GradingSchemeId) ||
                await db.Subjects.CountAsync(s => s.SchoolId == current.SchoolId && ids.Contains(s.Id) && s.IsActive) != ids.Length)
                throw DomainException.Validation("Check the year, grade, scheme and distinct subjects.");
            var exam = new Exam
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                GradeLevelId = req.GradeLevelId,
                GradingSchemeId = req.GradingSchemeId,
                Name = req.Name.Trim(),
                ExamType = req.ExamType.Trim(),
                StartDate = req.StartDate,
                EndDate = req.EndDate,
                Status = "Draft",
                ShowPeerRank = false,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            foreach (var s in req.Subjects)
            {
                exam.Subjects.Add(new ExamSubject
                {
                    SchoolId = current.SchoolId,
                    ExamId = exam.Id,
                    SubjectId = s.SubjectId,
                    MaxMarks = s.MaxMarks,
                    PassMarks = s.PassMarks,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
            }
            db.Exams.Add(exam);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/exams/{exam.Id}", exam);
        });

        api.MapGet("/exams/{examId:guid}/marks", async (Guid examId, Guid sectionId, Guid? examSubjectId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessSectionAsync(sectionId, requireWrite: false);
            var enrolmentIds = await db.Enrolments.AsNoTracking()
                .Where(e => e.SchoolId == current.SchoolId && e.SectionId == sectionId)
                .Select(e => e.Id)
                .ToListAsync();

            var q = db.MarkEntries.AsNoTracking()
                .Where(m => m.SchoolId == current.SchoolId && m.ExamId == examId && enrolmentIds.Contains(m.EnrolmentId));
            if (examSubjectId is not null)
                q = q.Where(m => m.ExamSubjectId == examSubjectId);

            if (current.IsInRole(RoleNames.Teacher) && !current.IsInAnyRole(RoleNames.SchoolAdmin,RoleNames.Principal,RoleNames.Auditor))
                q = q.Where(m => db.TeacherAssignments.Any(t => t.SchoolId == current.SchoolId && t.IsActive &&
                    t.TeacherUserId == current.UserId && t.SectionId == sectionId &&
                    (t.IsClassTeacher || db.ExamSubjects.Any(es => es.Id == m.ExamSubjectId && es.SubjectId == t.SubjectId))));
            var marks = await q
                .Select(m => new
                {
                    m.Id,
                    m.ExamSubjectId,
                    m.EnrolmentId,
                    m.StudentId,
                    m.RowVersion,
                    m.MarksObtained,
                    m.IsAbsent,
                    m.IsExempt,
                    m.State,
                    m.Remarks
                })
                .ToListAsync();
            return Results.Ok(marks);
        });

        api.MapPost("/exams/{examId:guid}/marks", async (SaveMarksRequest req, Guid examId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({examId.ToString()}))");
            var exam = await db.Exams.AsNoTracking().SingleOrDefaultAsync(e => e.SchoolId == current.SchoolId && e.Id == examId)
                ?? throw DomainException.NotFound("Exam", examId);
            if (req.Entries is not { Length: > 0 } || req.Entries.Select(e => (e.EnrolmentId, e.ExamSubjectId)).Distinct().Count() != req.Entries.Length)
                throw DomainException.Validation("Enter one mark per student and subject.");
            var roster = await db.Enrolments.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.SectionId == req.SectionId &&
                e.IsActive && e.AcademicYearId == exam.AcademicYearId && e.GradeLevelId == exam.GradeLevelId).ToDictionaryAsync(e => e.Id, e => e.StudentId);
            var examSubjects = await db.ExamSubjects.Where(es => es.ExamId == examId && es.SchoolId == current.SchoolId).ToDictionaryAsync(es => es.Id);
            foreach (var id in req.Entries.Select(e => e.ExamSubjectId).Distinct())
            {
                if (!examSubjects.TryGetValue(id, out var subject)) throw DomainException.NotFound("ExamSubject", id);
                await authz.EnsureCanEnterMarksAsync(req.SectionId, subject.SubjectId);
            }
            var enrolments = req.Entries.Select(e => e.EnrolmentId).Distinct().ToArray();
            var changedSubjects = req.Entries.Select(e => e.ExamSubjectId).Distinct().ToArray();
            var previous = await db.MarkEntries.Where(m => m.SchoolId == current.SchoolId && m.ExamId == examId &&
                changedSubjects.Contains(m.ExamSubjectId) && enrolments.Contains(m.EnrolmentId)).ToDictionaryAsync(m => (m.EnrolmentId, m.ExamSubjectId));
            var savedMarks = new List<MarkEntry>();
            foreach (var entry in req.Entries)
            {
                if (!roster.TryGetValue(entry.EnrolmentId, out var student) || student != entry.StudentId)
                    throw DomainException.Validation("Student is outside this exam roster.");
                if (entry.MarksObtained is decimal points && points != decimal.Round(points, 2))
                    throw DomainException.Validation("Use at most two decimals for marks.");
                var es = examSubjects[entry.ExamSubjectId];
                previous.TryGetValue((entry.EnrolmentId, entry.ExamSubjectId), out var mark);
                if (entry.ExpectedVersion.HasValue && entry.ExpectedVersion != (mark?.RowVersion ?? 0))
                    throw DomainException.Conflict("Marks changed on another device. Refresh the section and compare your entries.");
                if (mark is null)
                {
                    mark = new MarkEntry
                    {
                        SchoolId = current.SchoolId,
                        ExamId = examId,
                        ExamSubjectId = entry.ExamSubjectId,
                        EnrolmentId = entry.EnrolmentId,
                        StudentId = entry.StudentId,
                        CreatedBy = current.UserId,
                        UpdatedBy = current.UserId
                    };
                    db.MarkEntries.Add(mark);
                }

                mark.MarksObtained = entry.MarksObtained;
                mark.IsAbsent = entry.IsAbsent;
                mark.IsExempt = entry.IsExempt;
                mark.Remarks = entry.Remarks?.Trim();
                mark.State = "Draft";
                mark.ValidateAgainst(es.MaxMarks);
                savedMarks.Add(mark);
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("MarksDraftSaved", "Exam", examId.ToString(), detailsRedacted: new { count = req.Entries.Length });
            await tx.CommitAsync();
            return Results.Ok(new { examId, savedCount = req.Entries.Length,
                versions = savedMarks.Select(x => new { x.EnrolmentId, x.ExamSubjectId, x.RowVersion }).ToArray() });
        });

        // Principal-only immutable result publication & versioned correction
        api.MapPost("/results/{examId:guid}/publish", async (Guid examId, PublishResultRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit, IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden("Only Principal or SchoolAdmin can publish official exam results.");

            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({examId.ToString()}))");
            var exam = await db.Exams.Include(e => e.Subjects).FirstOrDefaultAsync(e => e.Id == examId && e.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Exam", examId);
            var scheme = await db.GradingSchemes.FirstAsync(g => g.Id == exam.GradingSchemeId && g.SchoolId == current.SchoolId);
            var bands = JsonSerializer.Deserialize<List<GradeBand>>(scheme.BandsJson) ?? [];
            var subjectNames = await db.Subjects.Where(s => s.SchoolId == current.SchoolId).ToDictionaryAsync(s => s.Id, s => s.Name);

            var marks = await db.MarkEntries.AsNoTracking().Where(m => m.ExamId == examId && m.SchoolId == current.SchoolId).ToListAsync();
            var byStudent = marks.GroupBy(m => new { m.StudentId, m.EnrolmentId }).ToList();
            var subjects = exam.Subjects.Select(es => es.Id).ToHashSet();
            if (byStudent.Count == 0 || byStudent.Select(g => g.Key.StudentId).Distinct().Count() != byStudent.Count ||
                byStudent.Any(g => g.Count() != subjects.Count || !subjects.SetEquals(g.Select(m => m.ExamSubjectId)) || g.All(m => m.IsExempt)))
                throw DomainException.Validation("Complete every subject for each student before publishing.");
            var prior = await db.ResultRevisions.Where(r => r.SchoolId == current.SchoolId &&
                r.ExamId == examId && r.IsCurrent).ToListAsync();
            var revision = prior.Count == 0 ? 0 : prior.Max(r => r.RevisionNumber);
            if (req.ExpectedMarksVersion.HasValue && req.ExpectedMarksVersion != marks.Sum(m => m.RowVersion))
                throw DomainException.Conflict("Marks changed after review. Review again before publishing.");
            if (req.ExpectedRevision.HasValue && req.ExpectedRevision != revision)
                throw DomainException.Conflict("Results changed. Refresh the exam before publishing.");
            if (revision > 0 && string.IsNullOrWhiteSpace(req.CorrectionReason))
                throw DomainException.Validation("Supply a correction reason before republishing.");
            if (revision == 0)
            {
                var included = byStudent.Select(g => g.Key.EnrolmentId).ToArray();
                var missing = await db.Enrolments.CountAsync(en => en.SchoolId == current.SchoolId && en.IsActive &&
                    en.AcademicYearId == exam.AcademicYearId && en.GradeLevelId == exam.GradeLevelId && !included.Contains(en.Id));
                if (missing > 0) throw DomainException.Validation($"Marks missing for {missing} active enrolment(s). Check all sections.");
            }
            var history = prior.ToLookup(r => r.StudentId);
            var published = new List<Guid>();
            foreach (var grp in byStudent)
            {
                var priorCurrent = history[grp.Key.StudentId];
                var nextRev = priorCurrent.Select(r => r.RevisionNumber).DefaultIfEmpty(0).Max() + 1;
                foreach (var old in priorCurrent) old.IsCurrent = false;
                var entries = grp.ToDictionary(m => m.ExamSubjectId);

                decimal totalObt = 0m, totalMax = 0m;
                bool allPassed = true;
                var subjectSnapshots = new List<object>();

                foreach (var es in exam.Subjects)
                {
                    var m = entries[es.Id];
                    var status = m is null ? "Pending" : (m.IsAbsent ? "Absent" : (m.IsExempt ? "Exempt" : ((m.MarksObtained ?? 0) >= es.PassMarks ? "Pass" : "Fail")));
                    if (m is not null && !m.IsExempt)
                    {
                        totalMax += es.MaxMarks;
                        totalObt += m.IsAbsent ? 0m : (m.MarksObtained ?? 0m);
                        if (m.IsAbsent || (m.MarksObtained ?? 0m) < es.PassMarks) allPassed = false;
                    }
                    subjectSnapshots.Add(new
                    {
                        subjectName = subjectNames.GetValueOrDefault(es.SubjectId, "Subject"),
                        maxMarks = es.MaxMarks.ToString("0.##"),
                        passMarks = es.PassMarks.ToString("0.##"),
                        obtainedDisplay = m is null ? "-" : (m.IsAbsent ? "AB" : (m.IsExempt ? "EX" : (m.MarksObtained ?? 0m).ToString("0.##"))),
                        status
                    });
                }

                var pct = totalMax > 0 ? decimal.Round(totalObt / totalMax * 100m, 2, MidpointRounding.AwayFromZero) : 0m;
                var grade = bands.FirstOrDefault(b => pct >= b.MinPercentage && pct <= b.MaxPercentage)?.Grade ?? "N/A";

                var rev = new ResultRevision
                {
                    SchoolId = current.SchoolId,
                    ExamId = examId,
                    StudentId = grp.Key.StudentId,
                    EnrolmentId = grp.Key.EnrolmentId,
                    RevisionNumber = nextRev,
                    TotalObtained = totalObt,
                    TotalMaxMarks = totalMax,
                    Percentage = pct,
                    Grade = grade,
                    Passed = allPassed,
                    SnapshotJson = JsonSerializer.Serialize(subjectSnapshots),
                    CorrectionReason = nextRev > 1 ? (req.CorrectionReason ?? "Revision correction") : null,
                    PublishedByUserId = current.UserId,
                    PublishedAtUtc = DateTimeOffset.UtcNow,
                    IsCurrent = true,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.ResultRevisions.Add(rev);
                published.Add(rev.Id);
            }

            exam.Status = "Published";
            await db.SaveChangesAsync();
            await audit.RecordAsync("ResultsPublished", "Exam", examId.ToString(), reason: req.CorrectionReason, detailsRedacted: new { count = published.Count });
            await tx.CommitAsync();
            await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.ResultsPublished, new { examId, publishedCount = published.Count, publishedAtUtc = DateTimeOffset.UtcNow });
            return Results.Ok(new { examId, revisionNumber = revision + 1, publishedRevisionIds = published });
        });

        api.MapGet("/students/{studentId:guid}/transcript", async (Guid studentId, ICurrentUserContext current,
            IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Guardian, RoleNames.Student, RoleNames.Auditor))
                throw DomainException.Forbidden();
            await authz.EnsureCanAccessStudentAsync(studentId);
            return Results.Ok(await (from r in db.ResultRevisions.AsNoTracking()
                join e in db.Exams on r.ExamId equals e.Id
                where r.SchoolId == current.SchoolId && e.SchoolId == current.SchoolId && r.StudentId == studentId && r.IsCurrent
                orderby e.StartDate descending, e.Name
                select new { e.Name, e.StartDate, r.RevisionNumber, r.TotalObtained, r.TotalMaxMarks, r.Percentage,
                    r.Grade, r.Passed, r.SnapshotJson, r.PublishedAtUtc }).ToListAsync());
        });

        api.MapGet("/students/{studentId:guid}/results", async (Guid studentId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessStudentAsync(studentId, requireFinance: false);
            var results = await db.ResultRevisions.AsNoTracking()
                .Where(r => r.SchoolId == current.SchoolId && r.StudentId == studentId && r.IsCurrent)
                .OrderByDescending(r => r.PublishedAtUtc)
                .ToListAsync();
            return Results.Ok(results);
        });

        // DOC: Attachments
        api.MapPost("/attachments", async (
            HttpRequest request,
            IAttachmentStore store,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            var staff = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk,
                RoleNames.Teacher, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Librarian, RoleNames.TransportClerk);
            if (!staff && !current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)) throw DomainException.Forbidden();
            if (!request.HasFormContentType) throw DomainException.Validation("Multipart form upload required.");
            var form = await request.ReadFormAsync();
            var owner = form["ownerResourceType"].FirstOrDefault() ?? "General";
            if (!staff && owner != "HomeworkResponse") throw DomainException.Forbidden();
            var file = form.Files.GetFile("file") ?? form.Files.FirstOrDefault()
                ?? throw DomainException.Validation("Missing 'file' field.");

            await using var stream = file.OpenReadStream();
            var (opaqueKey, sha, size, mime) = await store.SaveAsync(stream, file.FileName, file.ContentType);

            var att = new Attachment
            {
                SchoolId = current.SchoolId,
                OpaqueKey = opaqueKey,
                OriginalFileName = Path.GetFileName(file.FileName),
                ContentType = mime,
                SizeBytes = size,
                Sha256 = sha,
                OwnerResourceType = owner,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Attachments.Add(att);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/attachments/{att.Id}", new { att.Id, att.ContentType, att.SizeBytes, att.Sha256 });
        }).RequireRateLimiting("uploads");

        api.MapGet("/attachments/{id:guid}", async (
            Guid id,
            IAttachmentStore store,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            var att = await db.Attachments.AsNoTracking()
                .FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Attachment", id);

            var isStaffOrAuditor = current.IsInAnyRole(
                RoleNames.SchoolAdmin,
                RoleNames.Principal,
                RoleNames.AdmissionClerk,
                RoleNames.Teacher,
                RoleNames.Accountant,
                RoleNames.Cashier,
                RoleNames.Librarian,
                RoleNames.TransportClerk,
                RoleNames.Auditor);

            if (att.OwnerResourceType is "Homework" or "HomeworkResponse")
            {
                var resources = db.Assignments.AsNoTracking().Where(a => a.SchoolId == current.SchoolId);
                if (att.OwnerResourceType == "Homework") resources = resources.Where(a => a.AttachmentId == id);
                else resources = resources.Where(a => db.AssignmentSubmissions.Any(sub =>
                    sub.SchoolId == current.SchoolId && sub.AssignmentId == a.Id && sub.AttachmentId == id));
                if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
                {
                    var teacher = current.IsInRole(RoleNames.Teacher) && await resources.AnyAsync(a =>
                        db.TeacherAssignments.Any(t => t.SchoolId == current.SchoolId && t.TeacherUserId == current.UserId &&
                            t.IsActive && t.SectionId == a.SectionId && (t.SubjectId == a.SubjectId || t.IsClassTeacher)));
                    if (!teacher)
                    {
                        if (!current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)) throw DomainException.Forbidden();
                        var ids = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                        if (!await resources.AnyAsync(a => db.Enrolments.Any(e => e.IsActive && e.SchoolId == current.SchoolId &&
                            e.SectionId == a.SectionId && ids.Contains(e.StudentId) && (att.OwnerResourceType == "Homework" ||
                                db.AssignmentSubmissions.Any(sub => sub.SchoolId == current.SchoolId && sub.AssignmentId == a.Id &&
                                    sub.AttachmentId == id && sub.StudentId == e.StudentId))))) throw DomainException.Forbidden();
                    }
                }
            }
            else if (string.Equals(att.OwnerResourceType, "QuestionPaper", StringComparison.OrdinalIgnoreCase))
            {
                var isPaperStaff = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor);
                if (!isPaperStaff)
                {
                    var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                    var childGradeIds = await db.Enrolments.AsNoTracking()
                        .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                        .Select(e => e.GradeLevelId)
                        .Distinct()
                        .ToListAsync();
                    var released = await db.QuestionPapers.AsNoTracking().AnyAsync(qp =>
                        qp.SchoolId == current.SchoolId
                        && qp.AttachmentId == att.Id
                        && qp.Status == "Approved"
                        && qp.IsReleasedToStudents
                        && childGradeIds.Contains(qp.GradeLevelId));
                    if (!released)
                    {
                        throw DomainException.Forbidden("Question paper attachments are confidential until approved and released.");
                    }
                }
            }
            else if (!isStaffOrAuditor && att.CreatedBy != current.UserId)
            {
                throw DomainException.Forbidden();
            }

            var stream = await store.OpenReadAsync(att.OpaqueKey);
            return Results.File(stream, att.ContentType, att.OriginalFileName);
        });

        api.MapGet("/templates", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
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
            return Results.Ok(await db.DocumentTemplates.AsNoTracking().Include(t => t.Versions).Where(t => t.SchoolId == current.SchoolId).ToListAsync());
        });

        // Receipt PDF (identical number, COPY watermark + audit log on reprint)
        api.MapGet("/receipts/{id:guid}/pdf", async (
            Guid id,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IPdfRenderer pdf,
            IAuditService audit) =>
        {
            var receipt = await db.Receipts.Include(r => r.Payment)!.ThenInclude(p => p!.Allocations)
                .FirstOrDefaultAsync(r => r.Id == id && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Receipt", id);
            await authz.EnsureCanAccessStudentAsync(receipt.Payment!.StudentId, requireFinance: true);

            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);
            var student = await db.Students.AsNoTracking().FirstAsync(s => s.Id == receipt.Payment.StudentId);
            var template = await db.DocumentTemplates.Include(t => t.Versions)
                .FirstAsync(t => t.SchoolId == current.SchoolId && t.TemplateKey == "fee_receipt_a5");
            var version = template.Versions.OrderByDescending(v => v.VersionNumber).First();

            var isCopy = receipt.PrintCount > 0;
            receipt.PrintCount++;
            receipt.LastPrintedAtUtc = DateTimeOffset.UtcNow;

            var model = new
            {
                SchoolName = school.Name,
                SchoolAddress = $"{school.Address}, {school.City}, {school.State}",
                SchoolBoard = school.Board,
                ReceiptNumber = receipt.ReceiptNumber,
                IssuedDate = receipt.IssuedAtUtc.ToString("dd MMM yyyy"),
                StudentName = student.FullName,
                StudentLocalName = student.LocalScriptName ?? student.MeiteiMayekName ?? "",
                AdmissionNumber = student.AdmissionNumber,
                ClassSection = "-",
                PaymentMethod = receipt.Payment.Method.ToString(),
                ExternalReference = receipt.Payment.ExternalReference ?? "-",
                IsCopy = isCopy,
                TotalAmount = CryptoHelpers.FormatIndianRupees(receipt.Payment.Amount),
                DocHashShort = version.ContentSha256[..10],
                Lines = receipt.Payment.Allocations.Select(a => new
                {
                    Description = $"Fee Invoice Allocation ({a.InvoiceId.ToString()[..8]})",
                    Amount = CryptoHelpers.FormatIndianRupees(a.AllocatedAmount)
                }).ToList()
            };

            var bytes = await pdf.RenderHtmlToPdfAsync(version.HtmlContent, model, "A5", false);
            var hash = CryptoHelpers.Sha256Hex(bytes);
            db.DocumentIssues.Add(new DocumentIssue
            {
                SchoolId = current.SchoolId,
                DocumentType = "FeeReceipt",
                SourceId = receipt.Id,
                DocumentNumber = receipt.ReceiptNumber,
                TemplateVersionId = version.Id,
                ContentSha256 = hash,
                PrintCount = receipt.PrintCount,
                IsCopy = isCopy,
                IssuedByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            await db.SaveChangesAsync();
            await audit.RecordAsync(isCopy ? "ReceiptReprinted" : "ReceiptPrinted", "Receipt", receipt.Id.ToString(), detailsRedacted: new { receipt.ReceiptNumber, isCopy });
            return Results.File(bytes, "application/pdf", $"{receipt.ReceiptNumber}{(isCopy ? "-COPY" : "")}.pdf");
        });

        // Report Card PDF (Standard A4, CBSE 8-Point, or NEP-2020 Holistic Progress Card)
        api.MapGet("/results/{revisionId:guid}/report-card/pdf", async (
            Guid revisionId,
            string? format,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IPdfRenderer pdf) =>
        {
            var rev = await db.ResultRevisions.AsNoTracking()
                .FirstOrDefaultAsync(r => r.Id == revisionId && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("ResultRevision", revisionId);
            await authz.EnsureCanAccessStudentAsync(rev.StudentId, requireFinance: false);

            var fmtKey = (format ?? "standard").Trim().ToLowerInvariant();
            var (templateKey, fileSuffix) = fmtKey switch
            {
                "cbse" => ("report_card_cbse_a4", "CBSE"),
                "nep2020" or "hpc" => ("report_card_nep2020_hpc_a4", "NEP2020-HPC"),
                _ => ("report_card_a4", "A4")
            };

            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);
            var student = await db.Students.AsNoTracking().FirstAsync(s => s.Id == rev.StudentId);
            var exam = await db.Exams.AsNoTracking().FirstAsync(e => e.Id == rev.ExamId);
            var year = await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.Id == exam.AcademicYearId);
            var template = await db.DocumentTemplates.Include(t => t.Versions)
                .FirstOrDefaultAsync(t => t.SchoolId == current.SchoolId && t.TemplateKey == templateKey);
            var htmlContent = template?.Versions.OrderByDescending(v => v.VersionNumber).FirstOrDefault()?.HtmlContent
                ?? OmegaSchool.Infrastructure.Persistence.Seeding.ReferenceDataSeeder.LoadTemplateContent($"{templateKey}.html");

            var enrolment = await db.Enrolments.AsNoTracking()
                .Where(e => e.SchoolId == current.SchoolId && e.StudentId == rev.StudentId && e.IsActive)
                .OrderByDescending(e => e.StartDate)
                .FirstOrDefaultAsync();
            string classSection = "-";
            if (enrolment is not null)
            {
                var gradeName = await db.GradeLevels.AsNoTracking()
                    .Where(g => g.Id == enrolment.GradeLevelId).Select(g => g.Name).FirstOrDefaultAsync();
                var secName = await db.Sections.AsNoTracking()
                    .Where(s => s.Id == enrolment.SectionId).Select(s => s.Name).FirstOrDefaultAsync();
                classSection = string.Join(" - ", new[] { gradeName, secName }.Where(x => !string.IsNullOrWhiteSpace(x)));
                if (string.IsNullOrWhiteSpace(classSection)) classSection = "-";
            }

            var attStats = await db.AttendanceRecords.AsNoTracking()
                .Where(r => r.SchoolId == current.SchoolId && r.StudentId == rev.StudentId)
                .GroupBy(_ => 1)
                .Select(g => new
                {
                    Total = g.Count(),
                    Attended = g.Count(x => x.Status == OmegaSchool.Domain.Attendance.AttendanceStatus.Present
                                            || x.Status == OmegaSchool.Domain.Attendance.AttendanceStatus.Late)
                })
                .FirstOrDefaultAsync();
            var attSummary = attStats is null || attStats.Total == 0
                ? "Not recorded"
                : $"{attStats.Attended} / {attStats.Total} ({decimal.Round(attStats.Attended * 100m / attStats.Total, 1, MidpointRounding.AwayFromZero):0.#}%)";

            var subjects = JsonSerializer.Deserialize<List<Dictionary<string, string>>>(rev.SnapshotJson) ?? [];
            static (string Grade, string Gp, string Competency) ClassifySubject(string obtainedDisplay, string maxStr, string status)
            {
                if (string.Equals(obtainedDisplay, "AB", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(status, "Absent", StringComparison.OrdinalIgnoreCase))
                    return ("AB", "-", "Absent");
                if (string.Equals(obtainedDisplay, "EX", StringComparison.OrdinalIgnoreCase)
                    || string.Equals(status, "Exempt", StringComparison.OrdinalIgnoreCase))
                    return ("EX", "-", "Exempt");
                if (!decimal.TryParse(obtainedDisplay, System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out var obt)
                    || !decimal.TryParse(maxStr, System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out var max)
                    || max <= 0m)
                    return ("-", "-", "Pending");
                var pct = obt * 100m / max;
                if (pct >= 91m) return ("A1", "10", "Exemplary");
                if (pct >= 81m) return ("A2", "9", "Exemplary");
                if (pct >= 71m) return ("B1", "8", "Proficient");
                if (pct >= 61m) return ("B2", "7", "Proficient");
                if (pct >= 51m) return ("C1", "6", "Developing");
                if (pct >= 41m) return ("C2", "5", "Developing");
                if (pct >= 33m) return ("D", "4", "Beginning");
                return ("E", "0", "Beginning");
            }

            var model = new
            {
                SchoolName = school.Name,
                SchoolAddress = $"{school.Address}, {school.City}",
                SchoolBoard = school.Board,
                SchoolAffiliationCode = school.AffiliationCode ?? "-",
                SchoolUdiseCode = school.UdiseCode ?? "-",
                ExamName = exam.Name,
                RevisionNumber = rev.RevisionNumber,
                StudentName = student.FullName,
                StudentLocalName = $"{student.LocalScriptName} {student.MeiteiMayekName}".Trim(),
                AdmissionNumber = student.AdmissionNumber,
                StudentPen = student.PenNumber ?? "-",
                StudentApaar = student.ApaarNumber ?? "-",
                ClassSection = classSection,
                AcademicYear = year?.Code ?? "",
                AttendanceSummary = attSummary,
                PublishedDate = rev.PublishedAtUtc.ToString("dd MMM yyyy"),
                TotalObtained = rev.TotalObtained.ToString("0.##"),
                TotalMax = rev.TotalMaxMarks.ToString("0.##"),
                Percentage = rev.Percentage.ToString("0.##"),
                Grade = rev.Grade,
                ResultLabel = rev.Passed ? "PASSED" : "NEEDS IMPROVEMENT",
                TeacherRemarks = rev.Passed
                    ? "Demonstrates steady progress and active participation in classroom activities."
                    : "Requires focused revision and guided support in weaker competency areas.",
                Subjects = subjects.Select(s =>
                {
                    var obtDisp = s.GetValueOrDefault("obtainedDisplay", "");
                    var maxStr = s.GetValueOrDefault("maxMarks", "");
                    var statusStr = s.GetValueOrDefault("status", "");
                    var (g, gp, comp) = ClassifySubject(obtDisp, maxStr, statusStr);
                    return new
                    {
                        SubjectName = s.GetValueOrDefault("subjectName", ""),
                        MaxMarks = maxStr,
                        PassMarks = s.GetValueOrDefault("passMarks", ""),
                        ObtainedDisplay = obtDisp,
                        Status = statusStr,
                        Grade = g,
                        GradePoint = gp,
                        CompetencyLevel = comp
                    };
                }).ToList()
            };

            var bytes = await pdf.RenderHtmlToPdfAsync(htmlContent, model, "A4", false);
            return Results.File(bytes, "application/pdf", $"ReportCard-{student.AdmissionNumber}-{fileSuffix}-Rev{rev.RevisionNumber}.pdf");
        });

        // Student CR80 ID Card PDF (85.60mm x 53.98mm with opaque QR)
        api.MapGet("/sections/{id:guid}/enrolment-certificates/pdf", async (Guid id, ICurrentUserContext current,
            OmegaSchoolDbContext db, IPdfRenderer pdf, IAuditService audit, CancellationToken ct) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();
            var school = await db.Schools.AsNoTracking().SingleAsync(s => s.Id == current.SchoolId, ct);
            var rows = await (from enrol in db.Enrolments
                join student in db.Students on enrol.StudentId equals student.Id
                join section in db.Sections on enrol.SectionId equals section.Id
                join grade in db.GradeLevels on enrol.GradeLevelId equals grade.Id
                join year in db.AcademicYears on enrol.AcademicYearId equals year.Id
                where enrol.SectionId == id && enrol.SchoolId == current.SchoolId && enrol.IsActive &&
                    student.SchoolId == current.SchoolId && section.SchoolId == current.SchoolId &&
                    grade.SchoolId == current.SchoolId && year.SchoolId == current.SchoolId
                orderby student.AdmissionNumber
                select new { student.FullName, student.AdmissionNumber, Grade = grade.Name, Section = section.Name, Year = year.Code }).ToListAsync(ct);
            if (rows.Count == 0) throw DomainException.Validation("The selected section has no active enrolments.");
            const string template = """
                <html><head><style>
                body { font: 16pt serif; color: #152a48; }
                section { padding: 18mm; border: 2pt solid #23536c; line-height: 1.7; }
                section + section { break-before: page; }
                h1 { font: bold 22pt sans-serif; } h2 { color: #22645c; }
                footer { margin-top: 45mm; text-align: right; }
                </style></head><body>
                {{ for row in rows }}<section>
                <h1>{{ school | html.escape }}</h1>
                <h2>Certificate of enrolment</h2>
                <p>Academic year {{ row.year | html.escape }} · Issued {{ issued }}</p>
                <p>This certifies that <strong>{{ row.full_name | html.escape }}</strong>,
                admission number {{ row.admission_number | html.escape }}, is enrolled in
                {{ row.grade | html.escape }}, section {{ row.section | html.escape }}.</p>
                <footer>_________________________<br>Principal · Signature and seal</footer>
                </section>{{ end }}</body></html>
                """;
            var bytes = await pdf.RenderHtmlToPdfAsync(template, new { school = school.Name, rows,
                issued = DateTime.UtcNow.ToString("dd MMM yyyy") }, "A4", false, ct: ct);
            await audit.RecordAsync("EnrolmentCertificatesGenerated", "Section", id.ToString(), detailsRedacted: new { rows.Count });
            return Results.File(bytes, "application/pdf", "Enrolment-certificates.pdf");
        });

        api.MapGet("/students/{id:guid}/id-card/pdf", async (
            Guid id,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IPdfRenderer pdf) =>
        {
            await authz.EnsureCanAccessStudentAsync(id, requireFinance: false);
            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);
            var student = await db.Students.AsNoTracking().FirstAsync(s => s.Id == id && s.SchoolId == current.SchoolId);
            var template = await db.DocumentTemplates.Include(t => t.Versions)
                .FirstAsync(t => t.SchoolId == current.SchoolId && t.TemplateKey == "id_card_cr80");
            var version = template.Versions.OrderByDescending(v => v.VersionNumber).First();

            using var qrGen = new QRCodeGenerator();
            using var qrData = qrGen.CreateQrCode($"omega-id:{student.Id}", QRCodeGenerator.ECCLevel.M);
            var qrPng = new PngByteQRCode(qrData).GetGraphic(4);
            var qrUri = $"data:image/png;base64,{Convert.ToBase64String(qrPng)}";

            var model = new
            {
                SchoolName = school.Name,
                SchoolBoard = school.Board,
                AcademicYear = await (from e in db.Enrolments join y in db.AcademicYears on e.AcademicYearId equals y.Id
                    where e.StudentId == id && e.SchoolId == current.SchoolId && e.IsActive && y.SchoolId == current.SchoolId
                    select y.Code).FirstOrDefaultAsync() ?? "-",
                StudentName = student.FullName,
                StudentLocalName = $"{student.LocalScriptName} {student.MeiteiMayekName}".Trim(),
                AdmissionNumber = student.AdmissionNumber,
                ClassSection = student.RollNumber ?? "-",
                Dob = student.DateOfBirth.ToString("dd MMM yyyy"),
                EmergencyPhone = student.EmergencyPhone ?? school.Phone ?? "",
                QrDataUri = qrUri
            };

            var bytes = await pdf.RenderHtmlToPdfAsync(version.HtmlContent, model, "A4", true, "85.60", "53.98");
            return Results.File(bytes, "application/pdf", $"IDCard-{student.AdmissionNumber}.pdf");
        });

        // MSG: Notices (sanitized push outbox - zero sensitive student data; section-scoped for Guardian/Student)
        api.MapGet("/notices", async (ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var visible = await VisibleNoticesAsync(current, authz, db);
            return Results.Ok(await visible.OrderByDescending(n => n.PublishedAtUtc).ThenBy(n => n.Id)
                .Take(100).Select(n => new
                {
                    n.Id, n.Title, n.Body, n.Priority, n.PublishedAtUtc, n.ExpiresAtUtc, n.IsActive, n.Audiences,
                    isAcknowledgedByMe = db.NoticeAcknowledgements.Any(a => a.SchoolId == current.SchoolId &&
                        a.UserId == current.UserId && a.NoticeId == n.Id)
                }).ToListAsync());
        });

        api.MapPost("/notices", async (CreateNoticeRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IChangeFeedWriter feed, IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher))
                throw DomainException.Forbidden();

            if (string.IsNullOrWhiteSpace(req.Title) || string.IsNullOrWhiteSpace(req.Body) || req.TargetType is not ("School" or "Section"))
                throw DomainException.Validation("Enter a title and message and select a valid audience.");
            if (req.ExpiresAtUtc <= DateTimeOffset.UtcNow)
                throw DomainException.Validation("Notice expiry must be in the future.");
            if (req.TargetType == "Section")
            {
                if (!Guid.TryParse(req.TargetValue, out var section) ||
                    !await db.Sections.AnyAsync(s => s.Id == section && s.SchoolId == current.SchoolId))
                    throw DomainException.Validation("Select a section in this school.");
                await authz.EnsureCanAccessSectionAsync(section, requireWrite: true);
            }
            var notice = new Notice
            {
                SchoolId = current.SchoolId,
                Title = req.Title.Trim(),
                Body = req.Body.Trim(),
                Priority = req.Priority.Trim(),
                ExpiresAtUtc = req.ExpiresAtUtc,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            notice.Audiences.Add(new NoticeAudience
            {
                SchoolId = current.SchoolId,
                NoticeId = notice.Id,
                TargetType = req.TargetType,
                TargetValue = req.TargetType == "Section" ? Guid.Parse(req.TargetValue!).ToString() : null,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            db.Notices.Add(notice);
            // Sanitized push payload: NEVER include grades, fees, or student names
            db.MessageOutboxes.Add(new MessageOutbox
            {
                SchoolId = current.SchoolId,
                Channel = "Push",
                NoticeId = notice.Id,
                SanitizedTitle = "New school notice",
                SanitizedBody = "Open Omega School ERP to read a new notice.",
                Status = "Pending",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            await feed.AppendAsync("Notice", notice.Id, "Upsert", 1, new { notice.Id, notice.Priority });
            await db.SaveChangesAsync();
            await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.NoticePublished, new { noticeId = notice.Id, title = "New notice", notice.Priority, notice.PublishedAtUtc });
            return Results.Created($"/api/v1/notices/{notice.Id}", notice);
        });

        api.MapPost("/notices/{id:guid}/acknowledge", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            await using var tx = await db.Database.BeginTransactionAsync();
            var key = $"{current.UserId}:{id}";
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(7413, hashtext({key}))");
            var visible = await VisibleNoticesAsync(current, authz, db);
            if (!await visible.AnyAsync(n => n.Id == id)) throw DomainException.NotFound("Notice", id);
            if (!await db.NoticeAcknowledgements.AnyAsync(a => a.NoticeId == id && a.UserId == current.UserId))
            {
                db.NoticeAcknowledgements.Add(new NoticeAcknowledgement
                {
                    SchoolId = current.SchoolId,
                    NoticeId = id,
                    UserId = current.UserId,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
                await db.SaveChangesAsync();
            }
            await tx.CommitAsync();
            return Results.Ok(new { acknowledged = true });
        });

        // RPT: Async report jobs
        api.MapPost("/reports/jobs", async (CreateReportJobRequest req, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var job = new BackgroundJob
            {
                SchoolId = current.SchoolId,
                JobType = "ReportExport",
                PayloadJson = JsonSerializer.Serialize(new { reportType = req.ReportType, format = req.Format }),
                Status = "Queued",
                RequestedByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.BackgroundJobs.Add(job);
            await db.SaveChangesAsync();
            await audit.RecordAsync("ReportJobQueued", "BackgroundJob", job.Id.ToString(), detailsRedacted: new { req.ReportType, req.Format });
            return Results.Accepted($"/api/v1/jobs/{job.Id}", new { jobId = job.Id, job.Status });
        }).RequireRateLimiting("reports");

        api.MapGet("/reports/jobs", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var canSeeAll = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor);
            var q = db.BackgroundJobs.AsNoTracking()
                .Where(j => j.SchoolId == current.SchoolId && j.JobType == "ReportExport");
            if (!canSeeAll)
            {
                q = q.Where(j => j.RequestedByUserId == current.UserId);
            }
            var items = await q.OrderByDescending(j => j.CreatedAtUtc)
                .Take(25)
                .Select(j => new
                {
                    j.Id,
                    j.JobType,
                    j.Status,
                    j.ResultFileName,
                    j.ResultContentType,
                    j.ErrorMessage,
                    j.CreatedAtUtc,
                    j.CompletedAtUtc
                })
                .ToListAsync();
            return Results.Ok(items);
        });

        api.MapGet("/jobs/{id:guid}", async (Guid id, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var job = await db.BackgroundJobs.AsNoTracking().FirstOrDefaultAsync(j => j.Id == id && j.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("BackgroundJob", id);
            if (job.RequestedByUserId != current.UserId
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }
            return Results.Ok(new { job.Id, job.JobType, job.Status, job.Attempts, job.ResultFileName, job.ResultContentType, job.ErrorMessage, job.CompletedAtUtc });
        });

        api.MapGet("/jobs/{id:guid}/download", async (Guid id, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            var job = await db.BackgroundJobs.AsNoTracking().FirstOrDefaultAsync(j => j.Id == id && j.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("BackgroundJob", id);
            if (job.RequestedByUserId != current.UserId
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }
            if (job.Status != "Completed" || string.IsNullOrEmpty(job.ResultPath))
            {
                throw DomainException.Validation("Report file is not ready for download.");
            }
            var exportsRoot = Path.GetFullPath(Path.Combine(
                Environment.GetEnvironmentVariable("OMEGA_DATA_DIR")
                ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Omega", "SchoolERP"),
                "staging", "exports")) + Path.DirectorySeparatorChar;
            var fullPath = Path.GetFullPath(job.ResultPath);
            if (!fullPath.StartsWith(exportsRoot, StringComparison.Ordinal) || !File.Exists(fullPath))
            {
                throw DomainException.Validation("Report file is not ready for download.");
            }
            return Results.File(await File.ReadAllBytesAsync(fullPath), job.ResultContentType ?? "application/octet-stream", job.ResultFileName);
        });

        // SYNC: Scope-aware offline-first engine
        api.MapGet("/sync/baseline", async (ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var studentIds = await authz.GetAuthorizedStudentIdsAsync();
            var sectionIds = await authz.GetAssignedSectionIdsAsync();
            var scopeHash = authz.ComputeScopeHash(current.Roles, studentIds, sectionIds);
            var maxSeq = await db.ChangeFeedEntries.Where(c => c.SchoolId == current.SchoolId).MaxAsync(c => (long?)c.SequenceId) ?? 0L;

            var visible = await VisibleNoticesAsync(current, authz, db, studentIds, sectionIds);
            var notices = await visible.OrderByDescending(n => n.PublishedAtUtc).ThenBy(n => n.Id)
                .Take(50).Select(n => new { n.Id, n.Title, n.Body, n.Priority, n.PublishedAtUtc }).ToListAsync();

            var students = await db.Students.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId && studentIds.Contains(s.Id))
                .Take(200)
                .Select(s => new { s.Id, s.AdmissionNumber, s.FullName, s.LocalScriptName, s.RowVersion })
                .ToListAsync();

            return Results.Ok(new { cursor = maxSeq, scopeHash, serverTimeUtc = DateTimeOffset.UtcNow, notices, students });
        });

        api.MapGet("/sync/changes", async (long cursor, string? scopeHash, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var studentIds = await authz.GetAuthorizedStudentIdsAsync();
            var sectionIds = await authz.GetAssignedSectionIdsAsync();
            var currentScopeHash = authz.ComputeScopeHash(current.Roles, studentIds, sectionIds);

            if (!string.IsNullOrWhiteSpace(scopeHash) && !string.Equals(scopeHash, currentScopeHash, StringComparison.Ordinal))
            {
                return Results.Ok(new { fullResyncRequired = true, scopeHash = currentScopeHash, cursor = 0L, changes = Array.Empty<object>() });
            }

            var entries = await db.ChangeFeedEntries.AsNoTracking()
                .Where(c => c.SchoolId == current.SchoolId && c.SequenceId > cursor)
                .OrderBy(c => c.SequenceId)
                .Take(500)
                .ToListAsync();

            var filtered = entries.Where(e =>
                (string.IsNullOrEmpty(e.ScopeRole) || current.IsInRole(e.ScopeRole)) &&
                (e.ScopeStudentId is null || studentIds.Contains(e.ScopeStudentId.Value)) &&
                (e.ScopeSectionId is null || sectionIds.Contains(e.ScopeSectionId.Value)))
                .Select(e => new { e.SequenceId, e.EntityType, e.EntityId, e.Operation, e.Version, e.PayloadJson, e.OccurredAtUtc })
                .ToList();

            var nextCursor = entries.Count > 0 ? entries.Max(e => e.SequenceId) : cursor;
            return Results.Ok(new { fullResyncRequired = false, scopeHash = currentScopeHash, cursor = nextCursor, hasMore = entries.Count == 500, changes = filtered });
        });

        api.MapPost("/sync/commands", async (SyncCommandsRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IChangeFeedWriter feed) =>
        {
            authz.EnsureNotAuditorWrite();
            var results = new List<object>();

            if (req.Commands is not { Length: > 0 and <= 100 } ||
                req.Commands.Select(c => c.ClientCommandId).Distinct().Count() != req.Commands.Length)
                throw DomainException.Validation("Send 1 to 100 distinct commands.");
            await using var transaction = await db.Database.BeginTransactionAsync();
            await EnrolmentGuard.LockAsync(db, current.SchoolId);
            var commandIds = req.Commands.Select(c => c.ClientCommandId).ToArray();
            var processed = await db.ProcessedSyncCommands.AsNoTracking().Where(p =>
                p.SchoolId == current.SchoolId && commandIds.Contains(p.ClientCommandId)).ToDictionaryAsync(p => p.ClientCommandId);
            foreach (var cmd in req.Commands)
            {
                if (processed.TryGetValue(cmd.ClientCommandId, out var already))
                {
                    if (already.UserId != current.UserId || already.DeviceId != req.DeviceId || already.CommandType != cmd.CommandType)
                        throw DomainException.Forbidden();
                    results.Add(new { clientCommandId = cmd.ClientCommandId,
                        status = already.Status == "Accepted" ? "DuplicateAccepted" : already.Status,
                        cachedResponse = already.ResponseJson });
                    continue;
                }

                if (cmd.CommandType == "AttendanceBatch")
                {
                    AttendanceBatchRequest? batch;
                    try { batch = cmd.Payload.Deserialize<AttendanceBatchRequest>(JsonSerializerOptions.Web); }
                    catch (JsonException) { batch = null; }
                    if (batch is null || batch.SectionId == Guid.Empty || batch.SessionDate == default)
                    {
                        results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Rejected", reason = "InvalidAttendance" });
                        continue;
                    }
                    var sectionId = batch.SectionId;
                    await authz.EnsureCanAccessSectionAsync(sectionId, requireWrite: true);
                    if (!await EnrolmentGuard.ValidRosterAsync(db, current.SchoolId, batch))
                    {
                        results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Rejected", reason = "RosterMismatch" });
                        continue;
                    }
                    var sessionDate = batch.SessionDate;
                    var academicYearId = batch.AcademicYearId;
                    var sessionSlot = string.IsNullOrWhiteSpace(batch.SessionSlot) ? "Morning" : batch.SessionSlot.Trim();

                    var session = await db.AttendanceSessions.Include(s => s.Records)
                        .FirstOrDefaultAsync(s => s.SchoolId == current.SchoolId && s.SectionId == sectionId && s.SessionDate == sessionDate && s.SessionSlot == sessionSlot);

                    if (session is not null && session.IsLocked)
                    {
                        var lockedResp = JsonSerializer.Serialize(new { reason = "SessionLocked", serverVersion = session.RowVersion });
                        results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Conflict", reason = "SessionLocked", serverVersion = session.RowVersion });
                        db.ProcessedSyncCommands.Add(new ProcessedSyncCommand
                        {
                            SchoolId = current.SchoolId,
                            ClientCommandId = cmd.ClientCommandId,
                            UserId = current.UserId,
                            DeviceId = req.DeviceId,
                            CommandType = cmd.CommandType,
                            Status = "Conflict",
                            ResponseJson = lockedResp
                        });
                        continue;
                    }

                    if ((session?.RowVersion ?? 0) != cmd.BaseVersion)
                    {
                        var conflictResp = JsonSerializer.Serialize(new { reason = "VersionConflict", serverVersion = session?.RowVersion ?? 0 });
                        results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Conflict", reason = "VersionConflict", serverVersion = session?.RowVersion ?? 0 });
                        db.ProcessedSyncCommands.Add(new ProcessedSyncCommand
                        {
                            SchoolId = current.SchoolId,
                            ClientCommandId = cmd.ClientCommandId,
                            UserId = current.UserId,
                            DeviceId = req.DeviceId,
                            CommandType = cmd.CommandType,
                            Status = "Conflict",
                            ResponseJson = conflictResp
                        });
                        continue;
                    }

                    if (session is null)
                    {
                        session = new AttendanceSession
                        {
                            SchoolId = current.SchoolId,
                            AcademicYearId = academicYearId,
                            SectionId = sectionId,
                            SessionDate = sessionDate,
                            SessionSlot = sessionSlot,
                            SubmittedByUserId = current.UserId,
                            SubmittedAtUtc = DateTimeOffset.UtcNow,
                            CreatedBy = current.UserId,
                            UpdatedBy = current.UserId
                        };
                        db.AttendanceSessions.Add(session);
                    }

                    session.SubmittedByUserId = current.UserId;
                    session.SubmittedAtUtc = DateTimeOffset.UtcNow;
                    session.UpdatedBy = current.UserId;
                    var records = session.Records.ToDictionary(r => r.EnrolmentId);
                    foreach (var item in batch.Items)
                    {
                        var enrolId = item.EnrolmentId;
                        var studentId = item.StudentId;
                        var status = item.Status;
                        records.TryGetValue(enrolId, out var rec);
                        if (rec is null)
                        {
                            session.Records.Add(new AttendanceRecord
                            {
                                SchoolId = current.SchoolId,
                                AttendanceSessionId = session.Id,
                                EnrolmentId = enrolId,
                                StudentId = studentId,
                                Status = status,
                                Remarks = item.Remarks?.Trim(),
                                CreatedBy = current.UserId,
                                UpdatedBy = current.UserId
                            });
                        }
                        else
                        {
                            rec.Status = status;
                            rec.Remarks = item.Remarks?.Trim();
                            rec.UpdatedBy = current.UserId;
                        }
                    }

                    await feed.AppendAsync("AttendanceSession", session.Id, "Upsert", db.Entry(session).State == EntityState.Added ? 1 : session.RowVersion + 1,
                        new { session.Id, session.SectionId, session.SessionDate }, scopeSectionId: sectionId);
                    await db.SaveChangesAsync();

                    var okResp = JsonSerializer.Serialize(new { sessionId = session.Id, serverVersion = session.RowVersion });
                    db.ProcessedSyncCommands.Add(new ProcessedSyncCommand
                    {
                        SchoolId = current.SchoolId,
                        ClientCommandId = cmd.ClientCommandId,
                        UserId = current.UserId,
                        DeviceId = req.DeviceId,
                        CommandType = cmd.CommandType,
                        Status = "Accepted",
                        ResponseJson = okResp
                    });
                    results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Accepted", sessionId = session.Id, serverVersion = session.RowVersion });
                }
                else
                {
                    results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Rejected", reason = "UnsupportedCommandType" });
                }
            }

            await db.SaveChangesAsync();
            await transaction.CommitAsync();
            return Results.Ok(new { results });
        });

        // QPR: Question Papers (draft -> approved -> optionally released to students/guardians; printable A4 PDF)
        api.MapGet("/question-papers", async (
            Guid? examId,
            Guid? gradeLevelId,
            Guid? subjectId,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            var q = db.QuestionPapers.AsNoTracking().Where(p => p.SchoolId == current.SchoolId);
            var isStaffOrAuditor = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor);
            if (!isStaffOrAuditor)
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childGradeIds = await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.GradeLevelId)
                    .Distinct()
                    .ToListAsync();
                q = q.Where(p => p.Status == "Approved" && p.IsReleasedToStudents && childGradeIds.Contains(p.GradeLevelId));
            }
            if (examId is not null) q = q.Where(p => p.ExamId == examId);
            if (gradeLevelId is not null) q = q.Where(p => p.GradeLevelId == gradeLevelId);
            if (subjectId is not null) q = q.Where(p => p.SubjectId == subjectId);
            return Results.Ok(await q.OrderByDescending(p => p.CreatedAtUtc).ToListAsync());
        });

        api.MapPost("/question-papers", async (
            CreateQuestionPaperRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher))
                throw DomainException.Forbidden();

            if (string.IsNullOrWhiteSpace(req.Title))
                throw DomainException.Validation("Title is required.");
            var maxMarks = Money.Positive(req.MaxMarks, "MaxMarks").Amount;
            if (req.DurationMinutes <= 0)
                throw DomainException.Validation("DurationMinutes must be positive.");
            if (req.AttachmentId is not null)
            {
                var attExists = await db.Attachments.AsNoTracking()
                    .AnyAsync(a => a.Id == req.AttachmentId.Value && a.SchoolId == current.SchoolId && a.OwnerResourceType == "QuestionPaper");
                if (!attExists)
                    throw DomainException.NotFound("Attachment", req.AttachmentId.Value);
            }

            var code = string.IsNullOrWhiteSpace(req.PaperCode)
                ? await numbering.NextAsync(current.SchoolId, "qpaper")
                : req.PaperCode.Trim().ToUpperInvariant();

            var paper = new QuestionPaper
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                ExamId = req.ExamId,
                GradeLevelId = req.GradeLevelId,
                SubjectId = req.SubjectId,
                PaperCode = code,
                Title = req.Title.Trim(),
                SetLabel = string.IsNullOrWhiteSpace(req.SetLabel) ? "Set A" : req.SetLabel.Trim(),
                DurationMinutes = req.DurationMinutes,
                MaxMarks = maxMarks,
                Instructions = req.Instructions?.Trim() ?? string.Empty,
                QuestionsJson = string.IsNullOrWhiteSpace(req.QuestionsJson) ? "[]" : req.QuestionsJson.Trim(),
                AttachmentId = req.AttachmentId,
                Status = "Draft",
                IsReleasedToStudents = false,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.QuestionPapers.Add(paper);
            await db.SaveChangesAsync();
            await audit.RecordAsync("QuestionPaperCreated", "QuestionPaper", paper.Id.ToString(), detailsRedacted: new { paper.PaperCode, paper.Title, paper.SetLabel });
            return Results.Created($"/api/v1/question-papers/{paper.Id}", paper);
        });

        api.MapPost("/question-papers/{id:guid}/approve", async (
            Guid id,
            ApproveQuestionPaperRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden("Only Principal or SchoolAdmin can approve or release question papers.");

            var paper = await db.QuestionPapers.FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("QuestionPaper", id);

            paper.Status = "Approved";
            paper.ApprovedByUserId = current.UserId;
            paper.ApprovedAtUtc = DateTimeOffset.UtcNow;
            paper.IsReleasedToStudents = req.ReleaseToStudents;
            paper.UpdatedBy = current.UserId;

            await db.SaveChangesAsync();
            await audit.RecordAsync("QuestionPaperApproved", "QuestionPaper", paper.Id.ToString(), detailsRedacted: new { paper.PaperCode, releaseToStudents = paper.IsReleasedToStudents });
            return Results.Ok(paper);
        });

        api.MapGet("/question-papers/{id:guid}/pdf", async (
            Guid id,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAttachmentStore store,
            IPdfRenderer pdf) =>
        {
            var paper = await db.QuestionPapers.AsNoTracking()
                .FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("QuestionPaper", id);

            var isStaffOrAuditor = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor);
            if (!isStaffOrAuditor)
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childGradeIds = await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.GradeLevelId)
                    .Distinct()
                    .ToListAsync();
                if (paper.Status != "Approved" || !paper.IsReleasedToStudents || !childGradeIds.Contains(paper.GradeLevelId))
                {
                    throw DomainException.Forbidden("Question paper is confidential until approved and released.");
                }
            }

            if (paper.AttachmentId is not null && (string.IsNullOrWhiteSpace(paper.QuestionsJson) || paper.QuestionsJson.Trim() == "[]"))
            {
                var att = await db.Attachments.AsNoTracking()
                    .FirstOrDefaultAsync(a => a.Id == paper.AttachmentId.Value && a.SchoolId == current.SchoolId)
                    ?? throw DomainException.NotFound("Attachment", paper.AttachmentId.Value);
                var stream = await store.OpenReadAsync(att.OpaqueKey);
                return Results.File(stream, att.ContentType, att.OriginalFileName);
            }

            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);
            var grade = await db.GradeLevels.AsNoTracking().FirstOrDefaultAsync(g => g.Id == paper.GradeLevelId);
            var subject = await db.Subjects.AsNoTracking().FirstOrDefaultAsync(s => s.Id == paper.SubjectId);

            var questionsHtml = new System.Text.StringBuilder();
            try
            {
                using var doc = JsonDocument.Parse(string.IsNullOrWhiteSpace(paper.QuestionsJson) ? "[]" : paper.QuestionsJson);
                if (doc.RootElement.ValueKind == JsonValueKind.Array)
                {
                    var idx = 1;
                    foreach (var el in doc.RootElement.EnumerateArray())
                    {
                        var num = el.TryGetProperty("number", out var np) && np.TryGetInt32(out var nv) ? nv : idx;
                        var prompt = el.TryGetProperty("prompt", out var pp) ? (pp.GetString() ?? "") : "";
                        var marks = el.TryGetProperty("marks", out var mp) && mp.TryGetDecimal(out var mv) ? mv.ToString("0.##") : "";
                        questionsHtml.Append($"<div style='margin:10px 0;'><strong>Q{num}.</strong> {System.Net.WebUtility.HtmlEncode(prompt)}");
                        if (!string.IsNullOrEmpty(marks))
                            questionsHtml.Append($" <span style='float:right;color:#333;'>[{System.Net.WebUtility.HtmlEncode(marks)} marks]</span>");
                        if (el.TryGetProperty("options", out var opts) && opts.ValueKind == JsonValueKind.Array)
                        {
                            questionsHtml.Append("<ul style='list-style-type:none;padding-left:20px;margin:4px 0;'>");
                            var optChar = 'A';
                            foreach (var o in opts.EnumerateArray())
                            {
                                questionsHtml.Append($"<li>({optChar++}) {System.Net.WebUtility.HtmlEncode(o.GetString() ?? "")}</li>");
                            }
                            questionsHtml.Append("</ul>");
                        }
                        questionsHtml.Append("</div>");
                        idx++;
                    }
                }
            }
            catch (JsonException)
            {
                questionsHtml.Append($"<p>{System.Net.WebUtility.HtmlEncode(paper.QuestionsJson)}</p>");
            }

            var html = $$"""
                <!DOCTYPE html>
                <html><head><meta charset="utf-8"><style>
                  body { font-family: sans-serif; margin: 28px; color: #111; line-height: 1.45; }
                  .hdr { text-align: center; border-bottom: 2px solid #1E293B; padding-bottom: 10px; margin-bottom: 16px; }
                  .meta { width: 100%; border-collapse: collapse; margin-bottom: 14px; font-size: 13px; }
                  .meta td { padding: 4px 6px; border: 1px solid #cbd5e1; }
                </style></head><body>
                  <div class="hdr">
                    <h2 style="margin:0;">{{System.Net.WebUtility.HtmlEncode(school.Name)}}</h2>
                    <h3 style="margin:6px 0 0 0;">{{System.Net.WebUtility.HtmlEncode(paper.Title)}} ({{System.Net.WebUtility.HtmlEncode(paper.SetLabel)}})</h3>
                    <div style="font-size:12px;color:#475569;">Paper Code: {{System.Net.WebUtility.HtmlEncode(paper.PaperCode)}} • Status: {{System.Net.WebUtility.HtmlEncode(paper.Status)}}</div>
                  </div>
                  <table class="meta">
                    <tr>
                      <td><strong>Class:</strong> {{System.Net.WebUtility.HtmlEncode(grade?.Name ?? "-")}}</td>
                      <td><strong>Subject:</strong> {{System.Net.WebUtility.HtmlEncode(subject?.Name ?? "-")}}</td>
                    </tr>
                    <tr>
                      <td><strong>Duration:</strong> {{paper.DurationMinutes}} mins</td>
                      <td><strong>Max Marks:</strong> {{paper.MaxMarks:0.##}}</td>
                    </tr>
                  </table>
                  {{(string.IsNullOrWhiteSpace(paper.Instructions) ? "" : $"<p><strong>Instructions:</strong> {System.Net.WebUtility.HtmlEncode(paper.Instructions)}</p><hr/>")}}
                  {{questionsHtml}}
                </body></html>
                """;

            var bytes = await pdf.RenderHtmlToPdfAsync(html, new { }, "A4", false);
            return Results.File(bytes, "application/pdf", $"{paper.PaperCode}.pdf");
        });

        // ASM: Continuous Assessments & MCQ Quizzes
        api.MapGet("/assessments", async (
            Guid? sectionId,
            Guid? subjectId,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            var q = db.Assessments.AsNoTracking().Where(a => a.SchoolId == current.SchoolId);
            var isStaffOrAuditor = current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor);

            if (!isStaffOrAuditor)
            {
                if (!current.IsInAnyRole(RoleNames.Student, RoleNames.Guardian)) throw DomainException.Forbidden();
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childSectionIds = await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync();
                q = q.Where(a => a.IsPublished && childSectionIds.Contains(a.SectionId));
            }
            else if (current.IsInRole(RoleNames.Teacher)
                     && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                q = q.Where(a => db.TeacherAssignments.Any(t => t.SchoolId == current.SchoolId && t.IsActive &&
                    t.TeacherUserId == current.UserId && t.SectionId == a.SectionId && (t.IsClassTeacher || t.SubjectId == a.SubjectId)));
            }

            if (sectionId is not null) q = q.Where(a => a.SectionId == sectionId);
            if (subjectId is not null) q = q.Where(a => a.SubjectId == subjectId);

            var list = await q.OrderByDescending(a => a.DueDate).ThenByDescending(a => a.CreatedAtUtc).ToListAsync();
            if (isStaffOrAuditor)
            {
                return Results.Ok(list);
            }

            // Strip answer keys for Guardians and Students
            var sanitized = list.Select(a =>
            {
                var items = DeserializeQuestions(a.QuestionsJson)
                    .Select(qi => new { number = qi.Number, prompt = qi.Prompt, options = qi.Options, marks = qi.Marks })
                    .ToList();
                return new
                {
                    a.Id,
                    a.AcademicYearId,
                    a.SectionId,
                    a.SubjectId,
                    a.ExamId,
                    a.Title,
                    a.AssessmentType,
                    a.MaxScore,
                    a.WeightagePercent,
                    a.DueDate,
                    a.IsPublished,
                    questionsJson = JsonSerializer.Serialize(items)
                };
            }).ToList();
            return Results.Ok(sanitized);
        });

        api.MapPost("/assessments", async (
            CreateAssessmentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            await authz.EnsureCanEnterMarksAsync(req.SectionId, req.SubjectId);
            if (string.IsNullOrWhiteSpace(req.Title))
                throw DomainException.Validation("Title is required.");
            var maxScore = Money.Positive(req.MaxScore, "MaxScore").Amount;
            if (req.WeightagePercent < 0m || req.WeightagePercent > 100m)
                throw DomainException.Validation("WeightagePercent must be between 0 and 100.");

            if (!await db.Sections.AnyAsync(s => s.SchoolId == current.SchoolId && s.Id == req.SectionId &&
                s.AcademicYearId == req.AcademicYearId) ||
                !await db.Subjects.AnyAsync(s => s.SchoolId == current.SchoolId && s.IsActive && s.Id == req.SubjectId))
                throw DomainException.Validation("Choose an active subject and a section in the selected year.");
            if (req.Questions is { Length: > 0 } items)
            {
                foreach (var item in items)
                {
                    if (item is null || item.Number < 1 || string.IsNullOrWhiteSpace(item.Prompt) ||
                        item.Marks <= 0 || item.Marks > maxScore || decimal.Round(item.Marks, 2) != item.Marks)
                        throw DomainException.Validation("Each question needs a number, prompt and positive marks.");
                    if (item.CorrectOptionIndex is int key &&
                        (item.Options is not { Length: >= 2 } choices || key < 0 || key >= choices.Length ||
                         choices.Any(string.IsNullOrWhiteSpace) ||
                         choices.Select(c => c.Trim()).Distinct(StringComparer.OrdinalIgnoreCase).Count() != choices.Length))
                        throw DomainException.Validation("Use distinct choices and a valid answer key.");
                }
                if (items.Select(i => i.Number).Distinct().Count() != items.Length || items.Sum(i => i.Marks) != maxScore)
                    throw DomainException.Validation("Use unique numbers and ensure marks add up to the maximum score.");
            }
            else if (string.IsNullOrWhiteSpace(req.AssessmentType) || req.AssessmentType.Equals("Quiz", StringComparison.OrdinalIgnoreCase))
                throw DomainException.Validation("Include at least one quiz question.");

            var questionsJson = req.Questions is { Length: > 0 }
                ? JsonSerializer.Serialize(req.Questions)
                : "[]";

            var assessment = new Assessment
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                SectionId = req.SectionId,
                SubjectId = req.SubjectId,
                ExamId = req.ExamId,
                Title = req.Title.Trim(),
                AssessmentType = string.IsNullOrWhiteSpace(req.AssessmentType) ? "Quiz" : req.AssessmentType.Trim(),
                MaxScore = maxScore,
                WeightagePercent = decimal.Round(req.WeightagePercent, 2, MidpointRounding.AwayFromZero),
                DueDate = req.DueDate ?? DateOnly.FromDateTime(DateTime.UtcNow.AddDays(7)),
                QuestionsJson = questionsJson,
                IsPublished = false,
                CreatedByTeacherId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Assessments.Add(assessment);
            await db.SaveChangesAsync();
            await audit.RecordAsync("AssessmentCreated", "Assessment", assessment.Id.ToString(), detailsRedacted: new { assessment.Title, assessment.AssessmentType, assessment.MaxScore });
            return Results.Created($"/api/v1/assessments/{assessment.Id}", assessment);
        });

        api.MapPost("/assessments/{id:guid}/publish", async (
            Guid id,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            var assessment = await db.Assessments.FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assessment", id);
            await authz.EnsureCanEnterMarksAsync(assessment.SectionId, assessment.SubjectId);

            assessment.IsPublished = true;
            assessment.UpdatedBy = current.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("AssessmentPublished", "Assessment", assessment.Id.ToString());
            return Results.Ok(assessment);
        });

        api.MapPost("/assessments/{id:guid}/submit", async (
            Guid id,
            SubmitAssessmentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Student, RoleNames.Guardian))
                throw DomainException.Forbidden();
            await authz.EnsureCanAccessStudentAsync(req.StudentId, requireFinance: false);

            var assessment = await db.Assessments.AsNoTracking()
                .FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assessment", id);
            if (!assessment.IsPublished)
            {
                throw DomainException.Conflict("Assessment has not been published yet.");
            }
            if (!await db.Enrolments.AnyAsync(e => e.SchoolId == current.SchoolId && e.IsActive &&
                e.StudentId == req.StudentId && e.SectionId == assessment.SectionId && e.AcademicYearId == assessment.AcademicYearId))
                throw DomainException.Forbidden();
            var duplicate = await db.AssessmentAttempts.AnyAsync(at =>
                at.SchoolId == current.SchoolId && at.AssessmentId == assessment.Id && at.StudentId == req.StudentId);
            if (duplicate)
            {
                throw DomainException.Conflict("An attempt has already been submitted for this student.");
            }

            var questions = DeserializeQuestions(assessment.QuestionsJson);
            var answers = req.Answers ?? [];
            var byNumber = questions.ToLookup(q => q.Number);
            var answered = new HashSet<int>();
            foreach (var answer in answers)
            {
                if (answer is null || !answered.Add(answer.Number) || byNumber[answer.Number].FirstOrDefault() is not { } question ||
                    (answer.SelectedOptionIndex is int choice && (choice < 0 || choice >= (question.Options?.Length ?? 0))))
                    throw DomainException.Validation("Each answer must refer to a distinct question and a valid option.");
            }
            var (autoScore, allAutoGraded) = AssessmentScorer.ScoreMcq(questions, answers, assessment.MaxScore);

            var attempt = new AssessmentAttempt
            {
                SchoolId = current.SchoolId,
                AssessmentId = assessment.Id,
                StudentId = req.StudentId,
                AnswersJson = JsonSerializer.Serialize(answers),
                AutoScore = autoScore,
                FinalScore = allAutoGraded ? autoScore : null,
                Status = allAutoGraded ? "Graded" : "Submitted",
                SubmittedAtUtc = DateTimeOffset.UtcNow,
                GradedAtUtc = allAutoGraded ? DateTimeOffset.UtcNow : null,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.AssessmentAttempts.Add(attempt);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/assessments/{assessment.Id}/attempts/{attempt.Id}", attempt);
        });

        api.MapGet("/assessments/{id:guid}/attempts", async (
            Guid id,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            var assessment = await db.Assessments.AsNoTracking()
                .FirstOrDefaultAsync(a => a.Id == id && a.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Assessment", id);

            var attemptsQ = db.AssessmentAttempts.AsNoTracking()
                .Where(at => at.SchoolId == current.SchoolId && at.AssessmentId == assessment.Id);

            if (current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                if (current.IsInRole(RoleNames.Auditor)) await authz.EnsureCanAccessSectionAsync(assessment.SectionId, requireWrite: false);
                else await authz.EnsureCanEnterMarksAsync(assessment.SectionId, assessment.SubjectId);
            }
            else
            {
                if (!current.IsInAnyRole(RoleNames.Student, RoleNames.Guardian)) throw DomainException.Forbidden();
                var authorizedStudentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                attemptsQ = attemptsQ.Where(at => authorizedStudentIds.Contains(at.StudentId));
            }

            var rows = await attemptsQ
                .Join(
                    db.Students.AsNoTracking().Where(st => st.SchoolId == current.SchoolId),
                    at => at.StudentId,
                    st => st.Id,
                    (at, st) => new
                    {
                        at.Id,
                        at.AssessmentId,
                        at.StudentId,
                        studentName = st.FullName,
                        admissionNumber = st.AdmissionNumber,
                        at.AnswersJson,
                        at.AutoScore,
                        at.FinalScore,
                        at.Status,
                        at.Feedback,
                        at.SubmittedAtUtc,
                        at.GradedAtUtc
                    })
                .OrderByDescending(x => x.SubmittedAtUtc)
                .ToListAsync();

            return Results.Ok(rows);
        });

        api.MapPost("/assessments/attempts/{attemptId:guid}/grade", async (
            Guid attemptId,
            GradeAssessmentAttemptRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            var attempt = await db.AssessmentAttempts
                .FirstOrDefaultAsync(at => at.Id == attemptId && at.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("AssessmentAttempt", attemptId);
            var assessment = await db.Assessments.AsNoTracking()
                .FirstAsync(a => a.Id == attempt.AssessmentId);
            await authz.EnsureCanEnterMarksAsync(assessment.SectionId, assessment.SubjectId);

            attempt.ApplyGrade(req.FinalScore, assessment.MaxScore, req.Feedback, current.UserId);
            attempt.UpdatedBy = current.UserId;
            await db.SaveChangesAsync();
            return Results.Ok(attempt);
        });
    }

    private static List<AssessmentQuestionItem> DeserializeQuestions(string? json)
    {
        if (string.IsNullOrWhiteSpace(json)) return [];
        try
        {
            return JsonSerializer.Deserialize<List<AssessmentQuestionItem>>(
                json,
                new JsonSerializerOptions { PropertyNameCaseInsensitive = true }) ?? [];
        }
        catch (JsonException)
        {
            return [];
        }
    }
}
