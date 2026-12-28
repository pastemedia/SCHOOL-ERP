using System.Net.Http.Headers;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Hosting;

// Single-school API worker. The relay must honor the same idempotency key as manual sends.
public sealed class SchoolDeliveryWorker(IServiceScopeFactory scopes, IConfiguration settings,
    IHttpClientFactory clients, ILogger<SchoolDeliveryWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stop)
    {
        var cleanup = DateTimeOffset.MinValue;
        while (!stop.IsCancellationRequested)
        {
            try
            {
                using var scope = scopes.CreateScope();
                var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
                if (cleanup <= DateTimeOffset.UtcNow)
                {
                    foreach (var rule in await db.ChatPolicies.AsNoTracking().Where(p => p.RetentionDays != null).ToListAsync(stop))
                    {
                        var cutoff = DateTimeOffset.UtcNow.AddDays(-rule.RetentionDays!.Value);
                        var room = "class-" + rule.SectionId;
                        await db.ChatMessages.Where(m => m.SchoolId == rule.SchoolId && m.Room == room && m.CreatedAtUtc < cutoff)
                            .ExecuteDeleteAsync(stop);
                    }
                    cleanup = DateTimeOffset.UtcNow.AddHours(1);
                }
                if (settings.GetValue<bool>("Omega:AutomaticNoticePush") &&
                    Uri.TryCreate(settings["Omega:AlertRelay"], UriKind.Absolute, out var relay) &&
                    relay.Scheme == "https" && relay.UserInfo.Length == 0 &&
                    !string.IsNullOrWhiteSpace(settings["Omega:AlertToken"]))
                    await Dispatch(db, relay, stop);
            }
            catch (Exception ex) when (!stop.IsCancellationRequested)
            {
                logger.LogWarning("Delivery maintenance failed ({Error})", ex.GetType().Name);
            }
            await Task.Delay(TimeSpan.FromSeconds(10),stop);
        }
    }

    private async Task Dispatch(OmegaSchoolDbContext db, Uri relay, CancellationToken ct)
    {
        var queue = await db.MessageOutboxes.Where(m => m.NoticeId != null && m.Channel == "Push" &&
            m.Status == "Pending" && (m.NextAttempt == null || m.NextAttempt <= DateTimeOffset.UtcNow))
            .OrderBy(m => m.CreatedAtUtc).Take(10).ToListAsync(ct);
        foreach (var entry in queue)
        {
            var notice = await db.Notices.AsNoTracking().Include(n => n.Audiences)
                .SingleOrDefaultAsync(n => n.Id == entry.NoticeId && n.SchoolId == entry.SchoolId, ct);
            var audience = notice?.Audiences.Count == 1 ? notice.Audiences.Single() : null;
            if (notice == null || !notice.IsActive || notice.ExpiresAtUtc <= DateTimeOffset.UtcNow ||
                audience == null || audience.TargetType is not ("School" or "Section") ||
                (audience.TargetType == "Section" && (!Guid.TryParse(audience.TargetValue, out var section) ||
                    !await db.Sections.AnyAsync(s => s.SchoolId == entry.SchoolId && s.Id == section, ct))))
                entry.Status = "Cancelled";
            else if (notice.PublishedAtUtc > DateTimeOffset.UtcNow) entry.NextAttempt = notice.PublishedAtUtc;
            else if (await db.AuditEvents.AnyAsync(a => a.SchoolId == entry.SchoolId && a.Action == "AlertAcceptedPush" &&
                     a.ResourceId == notice.Id.ToString(), ct)) entry.Status = "Accepted";
            else
            {
                entry.AttemptCount++;
                using var request = new HttpRequestMessage(HttpMethod.Post, relay);
                request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", settings["Omega:AlertToken"]);
                request.Headers.Add("Idempotency-Key", $"{entry.SchoolId:N}-{notice.Id:N}-Push");
                request.Content = JsonContent.Create(new { entry.SchoolId, noticeId = notice.Id, channel = "Push",
                    audience.TargetType, audience.TargetValue, message = "Open Omega School ERP to read a new notice." });
                try
                {
                    using var client = clients.CreateClient("school-integrations");
                    using var response = await client.SendAsync(request,ct);
                    response.EnsureSuccessStatusCode();
                    entry.Status = "Accepted";
                    entry.LastError = null;
                }
                catch (Exception ex) when (!ct.IsCancellationRequested)
                {
                    entry.LastError = ex.GetType().Name;
                    entry.NextAttempt = DateTimeOffset.UtcNow.AddMinutes(1 << Math.Min(6,entry.AttemptCount));
                    if (entry.AttemptCount >= 6) entry.Status = "DeadLetter";
                }
            }
            await db.SaveChangesAsync(ct);
        }
    }
}
