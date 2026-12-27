using System.Text;
using System.Text.Json;
using ClosedXML.Excel;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Worker.Jobs;

public sealed class BackgroundJobDispatcher : BackgroundService
{
    private readonly IServiceScopeFactory _scopeFactory;
    private readonly ILogger<BackgroundJobDispatcher> _logger;
    private readonly string _exportsDir;

    public BackgroundJobDispatcher(IServiceScopeFactory scopeFactory, ILogger<BackgroundJobDispatcher> logger)
    {
        _scopeFactory = scopeFactory;
        _logger = logger;
        _exportsDir = Path.Combine(
            Environment.GetEnvironmentVariable("OMEGA_DATA_DIR")
            ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Omega", "SchoolERP"),
            "staging", "exports");
        Directory.CreateDirectory(_exportsDir);
    }

    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        // Reconcile orphaned in-flight jobs after abrupt shutdown / power outage
        await ReconcileStaleJobsAsync(stoppingToken);

        while (!stoppingToken.IsCancellationRequested)
        {
            try
            {
                await ProcessNextQueuedJobAsync(stoppingToken);
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested)
            {
                break;
            }
            catch (Exception ex)
            {
                _logger.LogError(ex, "Background job dispatcher loop error.");
            }

            await Task.Delay(TimeSpan.FromSeconds(2), stoppingToken);
        }
    }

    public async Task ReconcileStaleJobsAsync(CancellationToken ct)
    {
        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
        var stale = await db.BackgroundJobs
            .Where(j => j.Status == "Running")
            .ToListAsync(ct);

        foreach (var job in stale)
        {
            if (job.Attempts >= job.MaxAttempts)
            {
                job.Status = "DeadLetter";
                job.ErrorMessage = "Exceeded max attempts after abrupt server restart.";
            }
            else
            {
                job.Status = "Queued";
                job.NextRunAtUtc = DateTimeOffset.UtcNow;
                job.ErrorMessage = "Re-queued after server restart.";
            }
        }

        if (stale.Count > 0)
        {
            await db.SaveChangesAsync(ct);
            _logger.LogWarning("Reconciled {Count} interrupted background jobs after startup.", stale.Count);
        }
    }

    public async Task<bool> ProcessNextQueuedJobAsync(CancellationToken ct)
    {
        using var scope = _scopeFactory.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();

        var now = DateTimeOffset.UtcNow;
        var job = await db.BackgroundJobs
            .Where(j => j.Status == "Queued" && j.NextRunAtUtc <= now)
            .OrderBy(j => j.CreatedAtUtc)
            .FirstOrDefaultAsync(ct);

        if (job is null) return false;

        job.Status = "Running";
        job.StartedAtUtc = now;
        job.Attempts++;
        await db.SaveChangesAsync(ct);

        try
        {
            switch (job.JobType)
            {
                case "ReportExport":
                    await HandleReportExportAsync(db, job, ct);
                    break;
                case "OrphanCleanup":
                    await HandleOrphanCleanupAsync(db, scope.ServiceProvider.GetRequiredService<IAttachmentStore>(), ct);
                    break;
                default:
                    throw new InvalidOperationException($"Unsupported job type '{job.JobType}'.");
            }

            job.Status = "Completed";
            job.CompletedAtUtc = DateTimeOffset.UtcNow;
            job.ErrorMessage = null;
        }
        catch (Exception ex)
        {
            job.ErrorMessage = ex.Message;
            if (job.Attempts >= job.MaxAttempts)
            {
                job.Status = "DeadLetter";
            }
            else
            {
                job.Status = "Queued";
                job.NextRunAtUtc = DateTimeOffset.UtcNow.AddSeconds(Math.Pow(2, job.Attempts) * 5);
            }
            _logger.LogWarning(ex, "Job {JobId} ({JobType}) failed on attempt {Attempt}.", job.Id, job.JobType, job.Attempts);
        }

        await db.SaveChangesAsync(ct);
        return true;
    }

    private async Task HandleReportExportAsync(OmegaSchoolDbContext db, BackgroundJob job, CancellationToken ct)
    {
        using var doc = JsonDocument.Parse(job.PayloadJson);
        var root = doc.RootElement;
        var reportType = root.TryGetProperty("reportType", out var rt) ? rt.GetString() ?? "StudentStrength" : "StudentStrength";
        var format = root.TryGetProperty("format", out var fmt) ? (fmt.GetString() ?? "csv").ToLowerInvariant() : "csv";

        var headers = new List<string>();
        var rows = new List<string[]>();

        switch (reportType)
        {
            case "StudentStrength":
                headers.AddRange(["AdmissionNumber", "FullName", "LocalScriptName", "Gender", "Status"]);
                var students = await db.Students
                    .Where(s => s.SchoolId == job.SchoolId)
                    .OrderBy(s => s.AdmissionNumber)
                    .Take(5000)
                    .ToListAsync(ct);
                rows.AddRange(students.Select(s => new[] { s.AdmissionNumber, s.FullName, s.LocalScriptName ?? "", s.Gender, s.Status.ToString() }));
                break;

            case "FeeDues":
                headers.AddRange(["InvoiceNumber", "BillingPeriod", "TotalAmount", "Concession", "PaidAmount", "Balance", "Status"]);
                var invoices = await db.Invoices
                    .Where(i => i.SchoolId == job.SchoolId)
                    .OrderByDescending(i => i.IssueDate)
                    .Take(5000)
                    .ToListAsync(ct);
                rows.AddRange(invoices.Select(i => new[]
                {
                    i.InvoiceNumber, i.BillingPeriod, i.TotalAmount.ToString("F2"),
                    i.ConcessionAmount.ToString("F2"), i.PaidAmount.ToString("F2"),
                    i.BalanceAmount.ToString("F2"), i.Status.ToString()
                }));
                break;

            case "TrialBalance":
                headers.AddRange(["AccountCode", "AccountName", "Type", "Debit", "Credit"]);
                var accounts = await db.Accounts.Where(a => a.SchoolId == job.SchoolId).OrderBy(a => a.Code).ToListAsync(ct);
                var totals = await db.JournalLines
                    .Where(l => l.SchoolId == job.SchoolId)
                    .GroupBy(l => l.AccountId)
                    .Select(g => new { AccountId = g.Key, Debit = g.Sum(x => x.Debit), Credit = g.Sum(x => x.Credit) })
                    .ToDictionaryAsync(x => x.AccountId, ct);
                foreach (var a in accounts)
                {
                    var d = totals.TryGetValue(a.Id, out var t) ? t.Debit : 0m;
                    var c = totals.TryGetValue(a.Id, out var t2) ? t2.Credit : 0m;
                    rows.Add([a.Code, a.Name, a.Type.ToString(), d.ToString("F2"), c.ToString("F2")]);
                }
                break;

            default:
                headers.AddRange(["ReceiptNumber", "IssuedAtUtc", "IsVoided", "PrintCount"]);
                var receipts = await db.Receipts
                    .Where(r => r.SchoolId == job.SchoolId)
                    .OrderByDescending(r => r.IssuedAtUtc)
                    .Take(5000)
                    .ToListAsync(ct);
                rows.AddRange(receipts.Select(r => new[] { r.ReceiptNumber, r.IssuedAtUtc.ToString("O"), r.IsVoided.ToString(), r.PrintCount.ToString() }));
                break;
        }

        if (format == "xlsx")
        {
            var fileName = $"{reportType}_{DateTime.UtcNow:yyyyMMddHHmmss}.xlsx";
            var path = Path.Combine(_exportsDir, $"{job.Id:N}.xlsx");
            using var wb = new XLWorkbook();
            var ws = wb.AddWorksheet(reportType);
            for (var c = 0; c < headers.Count; c++) ws.Cell(1, c + 1).Value = headers[c];
            for (var r = 0; r < rows.Count; r++)
            {
                for (var c = 0; c < rows[r].Length; c++)
                {
                    ws.Cell(r + 2, c + 1).Value = CsvSanitizer.SanitizeCell(rows[r][c]);
                }
            }
            wb.SaveAs(path);
            job.ResultPath = path;
            job.ResultContentType = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet";
            job.ResultFileName = fileName;
        }
        else
        {
            var fileName = $"{reportType}_{DateTime.UtcNow:yyyyMMddHHmmss}.csv";
            var path = Path.Combine(_exportsDir, $"{job.Id:N}.csv");
            var sb = new StringBuilder();
            sb.AppendLine(string.Join(",", headers.Select(EscapeCsv)));
            foreach (var row in rows)
            {
                sb.AppendLine(string.Join(",", row.Select(v => EscapeCsv(CsvSanitizer.SanitizeCell(v)))));
            }
            await File.WriteAllTextAsync(path, sb.ToString(), Encoding.UTF8, ct);
            job.ResultPath = path;
            job.ResultContentType = "text/csv; charset=utf-8";
            job.ResultFileName = fileName;
        }
    }

    private static string EscapeCsv(string value)
    {
        if (value.Contains(',') || value.Contains('"') || value.Contains('\n') || value.Contains('\r'))
        {
            return "\"" + value.Replace("\"", "\"\"") + "\"";
        }
        return value;
    }

    private static async Task HandleOrphanCleanupAsync(OmegaSchoolDbContext db, IAttachmentStore store, CancellationToken ct)
    {
        var cutoff = DateTimeOffset.UtcNow.AddDays(-7);
        var orphans = await db.Attachments
            .Where(a => a.IsOrphaned && a.DeletedAtUtc == null && a.UpdatedAtUtc < cutoff)
            .ToListAsync(ct);

        foreach (var o in orphans)
        {
            await store.DeleteAsync(o.OpaqueKey, ct);
            o.DeletedAtUtc = DateTimeOffset.UtcNow;
        }
    }
}
