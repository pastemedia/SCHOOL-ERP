using System.Net.Http.Headers;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Endpoints;

public static class SchoolIntegrations
{
    public static void MapIntegrations(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1/office").RequireAuthorization();
        api.AddEndpointFilter(async (ctx, next) =>
        {
            var user = ctx.HttpContext.RequestServices.GetRequiredService<ICurrentUserContext>();
            if (user.IsInRole(RoleNames.Auditor) || !user.IsInAnyRole(RoleNames.Principal, RoleNames.SchoolAdmin))
                throw DomainException.Forbidden();
            return await next(ctx);
        });

        // A school-controlled relay manages verified subscriptions, opt-outs and provider credentials.
        api.MapPost("/notices/{id:guid}/alerts/{channel}", async (Guid id, string channel, ICurrentUserContext user,
            OmegaSchoolDbContext db, IAuditService audit, IConfiguration settings, IHttpClientFactory factory, CancellationToken ct) =>
        {
            if (channel is not ("Push" or "SMS" or "WhatsApp")) throw DomainException.Validation("Unsupported channel.");
            if (!Uri.TryCreate(settings["Omega:AlertRelay"], UriKind.Absolute, out var url) || url.Scheme != "https" ||
                !string.IsNullOrEmpty(url.UserInfo) || string.IsNullOrWhiteSpace(settings["Omega:AlertToken"]))
                throw DomainException.Validation("Configure an HTTPS alert relay and token before sending.");
            var notice = await db.Notices.Include(n => n.Audiences).SingleOrDefaultAsync(n =>
                n.SchoolId == user.SchoolId && n.Id == id && n.IsActive, ct) ?? throw DomainException.NotFound("Notice", id);
            var audience = notice.Audiences.Count == 1 ? notice.Audiences.Single() : null;
            if (notice.ExpiresAtUtc <= DateTimeOffset.UtcNow || audience == null ||
                audience.TargetType is not ("School" or "Section") ||
                (audience.TargetType == "Section" && (!Guid.TryParse(audience.TargetValue, out var sectionId) ||
                    !await db.Sections.AnyAsync(s => s.SchoolId == user.SchoolId && s.Id == sectionId, ct))))
                throw DomainException.Conflict("Check the notice audience and expiry.");
            var action = "AlertAccepted" + channel;
            if (channel == "Push" && await db.MessageOutboxes.AnyAsync(m => m.SchoolId == user.SchoolId && m.NoticeId == id && m.Status == "Accepted", ct))
                return Results.Ok(new { status = "Already accepted" });
            if (await db.AuditEvents.AnyAsync(e => e.SchoolId == user.SchoolId && e.Action == action && e.ResourceId == id.ToString(), ct))
                return Results.Ok(new { status = "Already accepted" });
            using var request = new HttpRequestMessage(HttpMethod.Post, url);
            request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", settings["Omega:AlertToken"]);
            request.Headers.Add("Idempotency-Key", $"{user.SchoolId:N}-{id:N}-{channel}");
            request.Content = JsonContent.Create(new { schoolId = user.SchoolId, noticeId = id, channel,
                audience.TargetType, audience.TargetValue, message = "Open Omega School ERP to read a new notice." });
            using var client = factory.CreateClient("school-integrations");
            using var response = await client.SendAsync(request, ct);
            if (!response.IsSuccessStatusCode) throw DomainException.Conflict("Relay did not accept the alert.");
            await audit.RecordAsync(action, "Notice", id.ToString());
            return Results.Ok(new { status = "Accepted by relay" });
        });

        api.MapPost("/brief", async (ICurrentUserContext user, OmegaSchoolDbContext db, IConfiguration settings,
            IHttpClientFactory factory, CancellationToken ct) =>
        {
            var now = await db.SchoolDateAsync(user.SchoolId);
            var school = user.SchoolId;
            var facts = new
            {
                overdueInvoices = await db.Invoices.CountAsync(i => i.SchoolId == school && i.DueDate < now &&
                    (i.Status == InvoiceStatus.Issued || i.Status == InvoiceStatus.PartiallyPaid), ct),
                openCases = await db.StudentCases.CountAsync(c => c.SchoolId == school && c.ResolvedAtUtc == null, ct),
                ungradedHomework = await db.AssignmentSubmissions.CountAsync(s => s.SchoolId == school && s.Status == "Submitted", ct),
                ungradedQuizzes = await db.AssessmentAttempts.CountAsync(a => a.SchoolId == school && a.Status == "Submitted", ct)
            };
            var model = settings["Omega:LocalBriefModel"];
            if (string.IsNullOrWhiteSpace(model))
                return Results.Ok(new { facts, draft = (string?)null });
            using var client = factory.CreateClient("school-integrations");
            var prompt = "Draft up to three short priorities for a principal using only these school-wide counts. " +
                "Mention learning feedback if grading is pending. No individual predictions or invented facts. " + JsonSerializer.Serialize(facts);
            using var response = await client.PostAsJsonAsync("http://127.0.0.1:11434/api/generate",
                new { model, prompt, stream = false, options = new { num_predict = 220 } }, ct);
            if (!response.IsSuccessStatusCode) throw DomainException.Conflict("Local report model unavailable.");
            var result = await response.Content.ReadFromJsonAsync<JsonElement>(ct);
            return Results.Ok(new { facts, draft = result.GetProperty("response").GetString() });
        });
    }
}
