using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace OmegaSchool.Application.Common;

public interface ICurrentUserContext
{
    bool IsAuthenticated { get; }
    Guid UserId { get; }
    Guid SchoolId { get; }
    Guid? DeviceId { get; }
    string UserName { get; }
    string? TraceId { get; }
    bool IsRemoteRequest { get; }
    IReadOnlySet<string> Roles { get; }
    bool IsInRole(string role);
    bool IsInAnyRole(params string[] roles);
}

public interface IResourceAuthorizationService
{
    Task<bool> CanAccessStudentAsync(Guid studentId, bool requireFinance = false, CancellationToken ct = default);
    Task EnsureCanAccessStudentAsync(Guid studentId, bool requireFinance = false, CancellationToken ct = default);
    Task<IReadOnlySet<Guid>> GetAuthorizedStudentIdsAsync(CancellationToken ct = default);
    Task<IReadOnlySet<Guid>> GetAssignedSectionIdsAsync(CancellationToken ct = default);
    Task EnsureCanAccessSectionAsync(Guid sectionId, bool requireWrite = false, CancellationToken ct = default);
    Task EnsureCanEnterMarksAsync(Guid sectionId, Guid subjectId, CancellationToken ct = default);
    void EnsureNotAuditorWrite();
    void EnsureNoStudentPiiForSupport();
    void EnsureCanApproveFinance(Guid? requesterUserId = null);
    string ComputeScopeHash(IReadOnlySet<string> roles, IReadOnlySet<Guid> studentIds, IReadOnlySet<Guid> sectionIds);
}

public interface IAuditService
{
    Task RecordAsync(
        string action,
        string resourceType,
        string resourceId,
        string outcome = "Success",
        string? reason = null,
        object? detailsRedacted = null,
        CancellationToken ct = default);
}

public interface IChangeFeedWriter
{
    Task AppendAsync(
        string entityType,
        Guid entityId,
        string operation,
        long version,
        object payload,
        Guid? scopeSectionId = null,
        Guid? scopeStudentId = null,
        string? scopeRole = null,
        CancellationToken ct = default);
}

public interface INumberingService
{
    Task<string> NextAsync(Guid schoolId, string sequenceKey, int? year = null, CancellationToken ct = default);
}

public interface ISecretProtector
{
    string Protect(string plaintext);
    string Unprotect(string ciphertext);
}

public interface IAttachmentStore
{
    Task<(string OpaqueKey, string Sha256, long SizeBytes, string ContentType)> SaveAsync(
        Stream stream,
        string originalFileName,
        string declaredContentType,
        CancellationToken ct = default);
    Task<Stream> OpenReadAsync(string opaqueKey, CancellationToken ct = default);
    Task DeleteAsync(string opaqueKey, CancellationToken ct = default);
}

public interface IPdfRenderer
{
    Task<byte[]> RenderHtmlToPdfAsync(
        string htmlTemplate,
        object model,
        string pageSize = "A4",
        bool landscape = false,
        string? customWidthMm = null,
        string? customHeightMm = null,
        CancellationToken ct = default);
}

public static partial class CsvSanitizer
{
    public static string SanitizeCell(string? value)
    {
        if (string.IsNullOrEmpty(value)) return string.Empty;
        var first = value[0];
        if (first is '=' or '+' or '-' or '@' or '\t' or '\r')
        {
            return "'" + value;
        }
        return value;
    }
}

public static partial class HtmlTemplateSanitizer
{
    [GeneratedRegex(@"<script\b[^>]*>.*?</script>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex ScriptTagRegex();

    [GeneratedRegex(@"<script\b[^>]*>.*$", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex UnclosedScriptTagRegex();

    [GeneratedRegex(@"<iframe\b[^>]*>.*?</iframe>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex IframeTagRegex();

    [GeneratedRegex(@"<svg\b[^>]*>.*?</svg>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex SvgTagRegex();

    [GeneratedRegex(@"<object\b[^>]*>.*?</object>", RegexOptions.IgnoreCase | RegexOptions.Singleline)]
    private static partial Regex ObjectPairRegex();

    [GeneratedRegex(@"<(object|embed|meta|base|link|svg)\b[^>]*>", RegexOptions.IgnoreCase)]
    private static partial Regex DangerousVoidTagRegex();

    [GeneratedRegex(@"\s+on[a-z]+\s*=\s*(?:""[^""]*""|'[^']*'|[^\s>]+)", RegexOptions.IgnoreCase)]
    private static partial Regex InlineEventHandlerRegex();

    [GeneratedRegex(@"(?:javascript|vbscript)\s*:", RegexOptions.IgnoreCase)]
    private static partial Regex DangerousSchemeRegex();

    [GeneratedRegex(@"data\s*:(?!image/(?:png|jpeg|jpg|webp);base64,)", RegexOptions.IgnoreCase)]
    private static partial Regex UnsafeDataUriRegex();

    [GeneratedRegex(@"(\b(?:src|href|action|formaction|poster|background)\s*=\s*(?:""|')?)\s*https?://[^""'\s>]*", RegexOptions.IgnoreCase)]
    private static partial Regex ExternalAttrUrlRegex();

    [GeneratedRegex(@"url\(\s*(?:""|')?\s*https?://[^""'\)]*(?:""|')?\s*\)", RegexOptions.IgnoreCase)]
    private static partial Regex ExternalCssUrlRegex();

    public static string Sanitize(string rawHtml)
    {
        if (string.IsNullOrEmpty(rawHtml)) return string.Empty;
        var clean = ScriptTagRegex().Replace(rawHtml, string.Empty);
        clean = UnclosedScriptTagRegex().Replace(clean, string.Empty);
        clean = IframeTagRegex().Replace(clean, string.Empty);
        clean = SvgTagRegex().Replace(clean, string.Empty);
        clean = ObjectPairRegex().Replace(clean, string.Empty);
        clean = DangerousVoidTagRegex().Replace(clean, string.Empty);
        clean = InlineEventHandlerRegex().Replace(clean, string.Empty);
        clean = DangerousSchemeRegex().Replace(clean, "blocked:");
        clean = UnsafeDataUriRegex().Replace(clean, "blocked:");
        clean = ExternalAttrUrlRegex().Replace(clean, "$1blocked:");
        clean = ExternalCssUrlRegex().Replace(clean, "none");
        return clean;
    }
}

public static class CryptoHelpers
{
    public static string Sha256Hex(string input) =>
        Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(input)));

    public static string Sha256Hex(byte[] input) =>
        Convert.ToHexStringLower(SHA256.HashData(input));

    public static string GenerateSecureToken(int byteLength = 32)
    {
        var bytes = RandomNumberGenerator.GetBytes(byteLength);
        return Convert.ToBase64String(bytes)
            .Replace('+', '-')
            .Replace('/', '_')
            .TrimEnd('=');
    }

    public static string FormatIndianRupees(decimal amount)
    {
        var rounded = decimal.Round(amount, 2, MidpointRounding.AwayFromZero);
        var negative = rounded < 0m;
        var abs = Math.Abs(rounded);
        var parts = abs.ToString("0.00", System.Globalization.CultureInfo.InvariantCulture).Split('.');
        var intPart = parts[0];
        var decPart = parts[1];

        if (intPart.Length <= 3)
        {
            return $"{(negative ? "-" : "")}{intPart}.{decPart}";
        }

        var last3 = intPart[^3..];
        var rest = intPart[..^3];
        var grouped = new StringBuilder();
        var count = 0;
        for (var i = rest.Length - 1; i >= 0; i--)
        {
            grouped.Insert(0, rest[i]);
            count++;
            if (count == 2 && i > 0)
            {
                grouped.Insert(0, ',');
                count = 0;
            }
        }

        return $"{(negative ? "-" : "")}{grouped},{last3}.{decPart}";
    }
}
