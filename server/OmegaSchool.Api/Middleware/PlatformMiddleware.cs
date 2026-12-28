using System.Net;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Persistence;

namespace OmegaSchool.Api.Middleware;

public sealed class GlobalExceptionMiddleware
{
    private readonly RequestDelegate _next;
    private readonly ILogger<GlobalExceptionMiddleware> _logger;

    public GlobalExceptionMiddleware(RequestDelegate next, ILogger<GlobalExceptionMiddleware> logger)
    {
        _next = next;
        _logger = logger;
    }

    public async Task InvokeAsync(HttpContext context)
    {
        try
        {
            await _next(context);
        }
        catch (DomainException ex)
        {
            await WriteErrorAsync(context, ex.StatusCode, ex.Code, ex.Message, ex.Details);
        }
        catch (DbUpdateConcurrencyException)
        {
            await WriteErrorAsync(
                context,
                StatusCodes.Status409Conflict,
                ErrorCodes.Conflict,
                "The record was modified by another user. Please refresh and try again.",
                null);
        }
        catch (DbUpdateException ex)
        {
            _logger.LogWarning(ex, "Database constraint conflict on {Path}", context.Request.Path);
            await WriteErrorAsync(
                context,
                StatusCodes.Status409Conflict,
                ErrorCodes.DuplicateRecord,
                "A duplicate or conflicting record already exists.",
                null);
        }
        catch (BadHttpRequestException ex)
        {
            await WriteErrorAsync(
                context,
                ex.StatusCode is >= 400 and < 500 ? ex.StatusCode : StatusCodes.Status400BadRequest,
                ErrorCodes.ValidationFailed,
                ex.Message,
                null);
        }
        catch (Exception ex)
        {
            _logger.LogError(ex, "Unhandled exception on {Method} {Path} (TraceId={TraceId})",
                context.Request.Method, context.Request.Path, context.TraceIdentifier);
            await WriteErrorAsync(
                context,
                StatusCodes.Status500InternalServerError,
                ErrorCodes.InternalError,
                "An unexpected server error occurred. Provide the trace ID to your school administrator.",
                null);
        }
    }

    private static async Task WriteErrorAsync(
        HttpContext context,
        int statusCode,
        string code,
        string message,
        IReadOnlyDictionary<string, object?>? details)
    {
        if (context.Response.HasStarted) return;
        context.Response.StatusCode = statusCode;
        context.Response.ContentType = "application/json";
        var payload = new
        {
            code,
            messageKey = $"error.{code.ToLowerInvariant()}",
            message,
            traceId = context.TraceIdentifier,
            details
        };
        await context.Response.WriteAsync(JsonSerializer.Serialize(payload));
    }
}

public sealed class IdempotencyMiddleware
{
    private readonly RequestDelegate _next;

    public IdempotencyMiddleware(RequestDelegate next)
    {
        _next = next;
    }

    public async Task InvokeAsync(HttpContext context, OmegaSchoolDbContext db, ICurrentUserContext current)
    {
        if (!HttpMethods.IsPost(context.Request.Method) && !HttpMethods.IsPut(context.Request.Method))
        {
            await _next(context);
            return;
        }

        // Chat handles retries per sender after checking current room membership.
        if (context.Request.Path.StartsWithSegments("/api/v1/chat") || context.Request.Path.StartsWithSegments("/api/v1/access"))
        {
            await _next(context);
            return;
        }

        if (!context.Request.Headers.TryGetValue("Idempotency-Key", out var rawKey) ||
            string.IsNullOrWhiteSpace(rawKey))
        {
            await _next(context);
            return;
        }

        // Skip idempotency cache on unauthenticated endpoints, multipart uploads, or bodies > 1 MB
        const int maxBufferedBytes = 1_048_576;
        if (!current.IsAuthenticated || current.SchoolId == Guid.Empty ||
            (context.Request.ContentType?.StartsWith("multipart/", StringComparison.OrdinalIgnoreCase) ?? false) ||
            (context.Request.ContentLength is > maxBufferedBytes))
        {
            await _next(context);
            return;
        }

        var key = rawKey.ToString().Trim();
        var path = context.Request.Path.Value ?? "/";

        context.Request.EnableBuffering(bufferThreshold: maxBufferedBytes, bufferLimit: maxBufferedBytes * 2);
        string bodyText;
        using (var ms = new MemoryStream())
        {
            var chunk = new byte[16 * 1024];
            var totalRead = 0;
            int read;
            var exceeded = false;
            while ((read = await context.Request.Body.ReadAsync(chunk, context.RequestAborted)) > 0)
            {
                totalRead += read;
                if (totalRead > maxBufferedBytes)
                {
                    exceeded = true;
                    break;
                }
                ms.Write(chunk, 0, read);
            }
            context.Request.Body.Position = 0;
            if (exceeded)
            {
                await _next(context);
                return;
            }
            bodyText = Encoding.UTF8.GetString(ms.ToArray());
        }

        // Never serve another account's cached result, including after a role change.
        var roles = string.Join(",", current.Roles.Order(StringComparer.Ordinal));
        var requestHash = CryptoHelpers.Sha256Hex($"{current.UserId}|{roles}|{context.Request.Method}|{path}|{context.Request.QueryString}|{bodyText}");
        var existing = await db.IdempotencyKeys.AsNoTracking()
            .FirstOrDefaultAsync(x => x.SchoolId == current.SchoolId && x.Key == key && x.RequestPath == path);

        if (existing is not null)
        {
            if (!string.Equals(existing.RequestHash, requestHash, StringComparison.Ordinal))
            {
                throw new DomainException(
                    ErrorCodes.IdempotencyMismatch,
                    "This Idempotency-Key was already used with a different request payload.",
                    409);
            }

            context.Response.StatusCode = existing.StatusCode;
            context.Response.ContentType = existing.ContentType;
            context.Response.Headers["X-Idempotency-Replayed"] = "true";
            await context.Response.WriteAsync(existing.ResponseBodyJson);
            return;
        }

        var originalBody = context.Response.Body;
        using var buffer = new MemoryStream();
        context.Response.Body = buffer;
        try
        {
            await _next(context);
            buffer.Position = 0;
            var responseText = await new StreamReader(buffer, Encoding.UTF8, leaveOpen: true).ReadToEndAsync();
            buffer.Position = 0;
            await buffer.CopyToAsync(originalBody);

            if (context.Response.StatusCode is >= 200 and < 300)
            {
                db.IdempotencyKeys.Add(new IdempotencyKey
                {
                    SchoolId = current.SchoolId,
                    Key = key,
                    RequestPath = path,
                    RequestHash = requestHash,
                    StatusCode = context.Response.StatusCode,
                    ResponseBodyJson = responseText,
                    ContentType = context.Response.ContentType ?? "application/json",
                    CreatedAtUtc = DateTimeOffset.UtcNow
                });
                await db.SaveChangesAsync();
            }
        }
        finally
        {
            context.Response.Body = originalBody;
        }
    }
}

public static class LanTlsCertificateManager
{
    public static (X509Certificate2 Cert, string CertPinSha256) LoadOrCreateServerCert(string configDir)
    {
        Directory.CreateDirectory(configDir);
        var pfxPath = Path.Combine(configDir, "omega-lan-tls.pfx");
        if (File.Exists(pfxPath))
        {
            var existing = X509CertificateLoader.LoadPkcs12FromFile(pfxPath, password: null);
            return (existing, ComputeCertPinSha256(existing));
        }

        using var rsa = RSA.Create(2048);
        var req = new CertificateRequest("CN=OmegaSchoolERP-Local", rsa, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
        var san = new SubjectAlternativeNameBuilder();
        san.AddDnsName("localhost");
        san.AddIpAddress(IPAddress.Loopback);
        req.CertificateExtensions.Add(san.Build());
        req.CertificateExtensions.Add(new X509BasicConstraintsExtension(false, false, 0, true));
        req.CertificateExtensions.Add(new X509KeyUsageExtension(X509KeyUsageFlags.DigitalSignature | X509KeyUsageFlags.KeyEncipherment, true));

        var cert = req.CreateSelfSigned(DateTimeOffset.UtcNow.AddDays(-1), DateTimeOffset.UtcNow.AddYears(3));
        var exported = cert.Export(X509ContentType.Pfx);
        File.WriteAllBytes(pfxPath, exported);
        return (X509CertificateLoader.LoadPkcs12(exported, password: null), ComputeCertPinSha256(cert));
    }

    public static string ComputeCertPinSha256(X509Certificate2 cert)
    {
        return Convert.ToHexStringLower(cert.GetCertHash(HashAlgorithmName.SHA256));
    }
}
