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

public sealed record CreateExamRequest(Guid AcademicYearId, Guid GradeLevelId, Guid GradingSchemeId, string Name, string ExamType, DateOnly StartDate, DateOnly EndDate, ExamSubjectDto[] Subjects);
public sealed record ExamSubjectDto(Guid SubjectId, decimal MaxMarks = 100m, decimal PassMarks = 33m);
public sealed record MarkEntryDto(Guid ExamSubjectId, Guid EnrolmentId, Guid StudentId, decimal? MarksObtained, bool IsAbsent = false, bool IsExempt = false, string? Remarks = null);
public sealed record SaveMarksRequest(Guid SectionId, MarkEntryDto[] Entries);
public sealed record PublishResultRequest(string? CorrectionReason = null);
public sealed record CreateNoticeRequest(string Title, string Body, string Priority = "Normal", string TargetType = "School", string? TargetValue = null, DateTimeOffset? ExpiresAtUtc = null);
public sealed record CreateReportJobRequest(string ReportType, string Format = "csv");
public sealed record SyncCommandDto(Guid ClientCommandId, string CommandType, long BaseVersion, JsonElement Payload);
public sealed record SyncCommandsRequest(Guid DeviceId, SyncCommandDto[] Commands);

public static class ExamsDocsNoticesReportsSyncEndpoints
{
    public static void MapExamsDocsNoticesReportsSyncEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

        // EXM: Exams & grading schemes
        api.MapGet("/exams/grading-schemes", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.GradingSchemes.AsNoTracking().Where(g => g.SchoolId == current.SchoolId).ToListAsync()));

        api.MapGet("/exams", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.Exams.AsNoTracking().Include(e => e.Subjects).Where(e => e.SchoolId == current.SchoolId).OrderByDescending(e => e.StartDate).ToListAsync()));

        api.MapPost("/exams", async (CreateExamRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) throw DomainException.Forbidden();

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

            var marks = await q
                .Select(m => new
                {
                    m.Id,
                    m.ExamSubjectId,
                    m.EnrolmentId,
                    m.StudentId,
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
            var examSubjects = await db.ExamSubjects.Where(es => es.ExamId == examId && es.SchoolId == current.SchoolId).ToDictionaryAsync(es => es.Id);

            foreach (var entry in req.Entries)
            {
                if (!examSubjects.TryGetValue(entry.ExamSubjectId, out var es))
                    throw DomainException.NotFound("ExamSubject", entry.ExamSubjectId);

                await authz.EnsureCanEnterMarksAsync(req.SectionId, es.SubjectId);

                var mark = await db.MarkEntries.FirstOrDefaultAsync(m => m.ExamSubjectId == entry.ExamSubjectId && m.EnrolmentId == entry.EnrolmentId);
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
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("MarksDraftSaved", "Exam", examId.ToString(), detailsRedacted: new { count = req.Entries.Length });
            return Results.Ok(new { examId, savedCount = req.Entries.Length });
        });

        // Principal-only immutable result publication & versioned correction
        api.MapPost("/results/{examId:guid}/publish", async (Guid examId, PublishResultRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit, IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden("Only Principal or SchoolAdmin can publish official exam results.");

            var exam = await db.Exams.Include(e => e.Subjects).FirstOrDefaultAsync(e => e.Id == examId && e.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Exam", examId);
            var scheme = await db.GradingSchemes.FirstAsync(g => g.Id == exam.GradingSchemeId);
            var bands = JsonSerializer.Deserialize<List<GradeBand>>(scheme.BandsJson) ?? [];
            var subjectNames = await db.Subjects.Where(s => s.SchoolId == current.SchoolId).ToDictionaryAsync(s => s.Id, s => s.Name);

            var marks = await db.MarkEntries.Where(m => m.ExamId == examId && m.SchoolId == current.SchoolId).ToListAsync();
            var byStudent = marks.GroupBy(m => new { m.StudentId, m.EnrolmentId });
            var published = new List<Guid>();

            foreach (var grp in byStudent)
            {
                var priorCurrent = await db.ResultRevisions
                    .Where(r => r.ExamId == examId && r.StudentId == grp.Key.StudentId && r.IsCurrent)
                    .ToListAsync();
                var nextRev = priorCurrent.Count == 0 ? 1 : priorCurrent.Max(r => r.RevisionNumber) + 1;
                foreach (var old in priorCurrent) old.IsCurrent = false;

                decimal totalObt = 0m, totalMax = 0m;
                bool allPassed = true;
                var subjectSnapshots = new List<object>();

                foreach (var es in exam.Subjects)
                {
                    var m = grp.FirstOrDefault(x => x.ExamSubjectId == es.Id);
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
            await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.ResultsPublished, new { examId, publishedCount = published.Count, publishedAtUtc = DateTimeOffset.UtcNow });
            return Results.Ok(new { examId, publishedRevisionIds = published });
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
            if (!current.IsInAnyRole(
                RoleNames.SchoolAdmin,
                RoleNames.Principal,
                RoleNames.AdmissionClerk,
                RoleNames.Teacher,
                RoleNames.Accountant,
                RoleNames.Cashier,
                RoleNames.Librarian,
                RoleNames.TransportClerk))
            {
                throw DomainException.Forbidden();
            }
            if (!request.HasFormContentType) throw DomainException.Validation("Multipart form upload required.");
            var form = await request.ReadFormAsync();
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
                OwnerResourceType = form["ownerResourceType"].FirstOrDefault() ?? "General",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Attachments.Add(att);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/attachments/{att.Id}", new { att.Id, att.ContentType, att.SizeBytes, att.Sha256 });
        }).RequireRateLimiting("uploads");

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

        // Report Card PDF
        api.MapGet("/results/{revisionId:guid}/report-card/pdf", async (
            Guid revisionId,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            IPdfRenderer pdf) =>
        {
            var rev = await db.ResultRevisions.AsNoTracking()
                .FirstOrDefaultAsync(r => r.Id == revisionId && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("ResultRevision", revisionId);
            await authz.EnsureCanAccessStudentAsync(rev.StudentId, requireFinance: false);

            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);
            var student = await db.Students.AsNoTracking().FirstAsync(s => s.Id == rev.StudentId);
            var exam = await db.Exams.AsNoTracking().FirstAsync(e => e.Id == rev.ExamId);
            var year = await db.AcademicYears.AsNoTracking().FirstOrDefaultAsync(y => y.Id == exam.AcademicYearId);
            var template = await db.DocumentTemplates.Include(t => t.Versions)
                .FirstAsync(t => t.SchoolId == current.SchoolId && t.TemplateKey == "report_card_a4");
            var version = template.Versions.OrderByDescending(v => v.VersionNumber).First();

            var subjects = JsonSerializer.Deserialize<List<Dictionary<string, string>>>(rev.SnapshotJson) ?? [];
            var model = new
            {
                SchoolName = school.Name,
                SchoolAddress = $"{school.Address}, {school.City}",
                SchoolBoard = school.Board,
                ExamName = exam.Name,
                RevisionNumber = rev.RevisionNumber,
                StudentName = student.FullName,
                StudentLocalName = $"{student.LocalScriptName} {student.MeiteiMayekName}".Trim(),
                AdmissionNumber = student.AdmissionNumber,
                ClassSection = "-",
                AcademicYear = year?.Code ?? "",
                PublishedDate = rev.PublishedAtUtc.ToString("dd MMM yyyy"),
                TotalObtained = rev.TotalObtained.ToString("0.##"),
                TotalMax = rev.TotalMaxMarks.ToString("0.##"),
                Percentage = rev.Percentage.ToString("0.##"),
                Grade = rev.Grade,
                ResultLabel = rev.Passed ? "PASSED" : "NEEDS IMPROVEMENT",
                Subjects = subjects.Select(s => new
                {
                    SubjectName = s.GetValueOrDefault("subjectName", ""),
                    MaxMarks = s.GetValueOrDefault("maxMarks", ""),
                    PassMarks = s.GetValueOrDefault("passMarks", ""),
                    ObtainedDisplay = s.GetValueOrDefault("obtainedDisplay", ""),
                    Status = s.GetValueOrDefault("status", "")
                }).ToList()
            };

            var bytes = await pdf.RenderHtmlToPdfAsync(version.HtmlContent, model, "A4", false);
            return Results.File(bytes, "application/pdf", $"ReportCard-{student.AdmissionNumber}-Rev{rev.RevisionNumber}.pdf");
        });

        // Student CR80 ID Card PDF (85.60mm x 53.98mm with opaque QR)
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
                AcademicYear = "2026-27",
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
            var notices = await db.Notices.AsNoTracking().Include(n => n.Audiences)
                .Where(n => n.SchoolId == current.SchoolId && n.IsActive)
                .OrderByDescending(n => n.PublishedAtUtc)
                .Take(100)
                .ToListAsync();

            if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childSectionStrs = (await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync())
                    .Select(id => id.ToString().ToLowerInvariant())
                    .ToHashSet();

                notices = notices.Where(n =>
                    n.Audiences.Count == 0
                    || n.Audiences.Any(a =>
                        string.Equals(a.TargetType, "School", StringComparison.OrdinalIgnoreCase)
                        || (string.Equals(a.TargetType, "Section", StringComparison.OrdinalIgnoreCase)
                            && a.TargetValue is not null
                            && childSectionStrs.Contains(a.TargetValue.Trim().ToLowerInvariant()))))
                    .ToList();
            }

            var ackedIds = (await db.NoticeAcknowledgements.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId && a.UserId == current.UserId)
                .Select(a => a.NoticeId)
                .ToListAsync())
                .ToHashSet();

            return Results.Ok(notices.Select(n => new
            {
                n.Id,
                n.Title,
                n.Body,
                n.Priority,
                n.PublishedAtUtc,
                n.ExpiresAtUtc,
                n.IsActive,
                n.Audiences,
                isAcknowledgedByMe = ackedIds.Contains(n.Id)
            }).ToList());
        });

        api.MapPost("/notices", async (CreateNoticeRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IChangeFeedWriter feed, IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher))
                throw DomainException.Forbidden();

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
                TargetValue = req.TargetValue,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            db.Notices.Add(notice);
            // Sanitized push payload: NEVER include grades, fees, or student names
            db.MessageOutboxes.Add(new MessageOutbox
            {
                SchoolId = current.SchoolId,
                Channel = "Push",
                SanitizedTitle = "New school notice",
                SanitizedBody = "Open Omega School ERP to read a new notice.",
                Status = "Pending",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            });
            await feed.AppendAsync("Notice", notice.Id, "Upsert", 1, new { notice.Id, notice.Title, notice.Priority });
            await db.SaveChangesAsync();
            await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.NoticePublished, new { noticeId = notice.Id, notice.Title, notice.Priority, notice.PublishedAtUtc });
            return Results.Created($"/api/v1/notices/{notice.Id}", notice);
        });

        api.MapPost("/notices/{id:guid}/acknowledge", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            var notice = await db.Notices.AsNoTracking().Include(n => n.Audiences)
                .FirstOrDefaultAsync(n => n.Id == id && n.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Notice", id);

            if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                var studentIds = (await authz.GetAuthorizedStudentIdsAsync()).ToList();
                var childSectionStrs = (await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync())
                    .Select(sid => sid.ToString().ToLowerInvariant())
                    .ToHashSet();

                var allowed = notice.Audiences.Count == 0
                    || notice.Audiences.Any(a =>
                        string.Equals(a.TargetType, "School", StringComparison.OrdinalIgnoreCase)
                        || (string.Equals(a.TargetType, "Section", StringComparison.OrdinalIgnoreCase)
                            && a.TargetValue is not null
                            && childSectionStrs.Contains(a.TargetValue.Trim().ToLowerInvariant())));
                if (!allowed)
                {
                    throw DomainException.Forbidden("Notice is not targeted to your section.");
                }
            }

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

            var rawNotices = await db.Notices.AsNoTracking().Include(n => n.Audiences)
                .Where(n => n.SchoolId == current.SchoolId && n.IsActive)
                .OrderByDescending(n => n.PublishedAtUtc)
                .Take(100)
                .ToListAsync();

            if (current.IsInAnyRole(RoleNames.Guardian, RoleNames.Student)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Teacher, RoleNames.Auditor))
            {
                var childSectionStrs = (await db.Enrolments.AsNoTracking()
                    .Where(e => e.SchoolId == current.SchoolId && e.IsActive && studentIds.Contains(e.StudentId))
                    .Select(e => e.SectionId)
                    .Distinct()
                    .ToListAsync())
                    .Select(sid => sid.ToString().ToLowerInvariant())
                    .ToHashSet();

                rawNotices = rawNotices.Where(n =>
                    n.Audiences.Count == 0
                    || n.Audiences.Any(a =>
                        string.Equals(a.TargetType, "School", StringComparison.OrdinalIgnoreCase)
                        || (string.Equals(a.TargetType, "Section", StringComparison.OrdinalIgnoreCase)
                            && a.TargetValue is not null
                            && childSectionStrs.Contains(a.TargetValue.Trim().ToLowerInvariant()))))
                    .ToList();
            }

            var notices = rawNotices
                .Take(50)
                .Select(n => new { n.Id, n.Title, n.Body, n.Priority, n.PublishedAtUtc })
                .ToList();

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
                (e.ScopeStudentId is null && e.ScopeSectionId is null) ||
                (e.ScopeStudentId is not null && studentIds.Contains(e.ScopeStudentId.Value)) ||
                (e.ScopeSectionId is not null && sectionIds.Contains(e.ScopeSectionId.Value)))
                .Select(e => new { e.SequenceId, e.EntityType, e.EntityId, e.Operation, e.Version, e.PayloadJson, e.OccurredAtUtc })
                .ToList();

            var nextCursor = entries.Count > 0 ? entries.Max(e => e.SequenceId) : cursor;
            return Results.Ok(new { fullResyncRequired = false, scopeHash = currentScopeHash, cursor = nextCursor, changes = filtered });
        });

        api.MapPost("/sync/commands", async (SyncCommandsRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IChangeFeedWriter feed) =>
        {
            authz.EnsureNotAuditorWrite();
            var results = new List<object>();

            foreach (var cmd in req.Commands.Take(100))
            {
                var already = await db.ProcessedSyncCommands.AsNoTracking()
                    .FirstOrDefaultAsync(p => p.SchoolId == current.SchoolId && p.ClientCommandId == cmd.ClientCommandId);
                if (already is not null)
                {
                    results.Add(new { clientCommandId = cmd.ClientCommandId, status = "DuplicateAccepted", cachedResponse = already.ResponseJson });
                    continue;
                }

                if (cmd.CommandType == "AttendanceBatch")
                {
                    var sectionId = cmd.Payload.GetProperty("sectionId").GetGuid();
                    await authz.EnsureCanAccessSectionAsync(sectionId, requireWrite: true);
                    var sessionDate = DateOnly.Parse(cmd.Payload.GetProperty("sessionDate").GetString()!);
                    var academicYearId = cmd.Payload.GetProperty("academicYearId").GetGuid();
                    var sessionSlot = cmd.Payload.TryGetProperty("sessionSlot", out var slotProp)
                        && slotProp.ValueKind == JsonValueKind.String
                        && !string.IsNullOrWhiteSpace(slotProp.GetString())
                        ? slotProp.GetString()!.Trim()
                        : "Morning";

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

                    if (session is not null && cmd.BaseVersion > 0 && session.RowVersion != cmd.BaseVersion)
                    {
                        var conflictResp = JsonSerializer.Serialize(new { reason = "VersionConflict", serverVersion = session.RowVersion });
                        results.Add(new { clientCommandId = cmd.ClientCommandId, status = "Conflict", serverVersion = session.RowVersion });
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

                    if (cmd.Payload.TryGetProperty("items", out var items))
                    {
                        foreach (var it in items.EnumerateArray())
                        {
                            var enrolId = it.GetProperty("enrolmentId").GetGuid();
                            var studentId = it.GetProperty("studentId").GetGuid();
                            var status = (AttendanceStatus)it.GetProperty("status").GetInt32();
                            var rec = session.Records.FirstOrDefault(r => r.EnrolmentId == enrolId);
                            if (rec is null)
                            {
                                session.Records.Add(new AttendanceRecord
                                {
                                    SchoolId = current.SchoolId,
                                    AttendanceSessionId = session.Id,
                                    EnrolmentId = enrolId,
                                    StudentId = studentId,
                                    Status = status,
                                    CreatedBy = current.UserId,
                                    UpdatedBy = current.UserId
                                });
                            }
                            else
                            {
                                rec.Status = status;
                            }
                        }
                    }

                    await feed.AppendAsync("AttendanceSession", session.Id, "Upsert", session.RowVersion + 1,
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
            return Results.Ok(new { results });
        });
    }
}
