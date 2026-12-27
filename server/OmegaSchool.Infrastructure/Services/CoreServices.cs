using System.Collections.Concurrent;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Storage;
using Microsoft.Extensions.Logging;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Persistence;
using Scriban;

namespace OmegaSchool.Infrastructure.Services;

public sealed class CrossPlatformSecretProtector : ISecretProtector
{
    private readonly byte[] _fallbackKey;

    public CrossPlatformSecretProtector(string? keyFilePath = null)
    {
        var path = keyFilePath ?? Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Omega", "SchoolERP", ".local_secret.key");

        if (OperatingSystem.IsWindows())
        {
            _fallbackKey = [];
            return;
        }

        if (File.Exists(path))
        {
            _fallbackKey = Convert.FromBase64String(File.ReadAllText(path).Trim());
        }
        else
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            _fallbackKey = RandomNumberGenerator.GetBytes(32);
            File.WriteAllText(path, Convert.ToBase64String(_fallbackKey));
            try
            {
                if (!OperatingSystem.IsWindows())
                {
                    File.SetUnixFileMode(path, UnixFileMode.UserRead | UnixFileMode.UserWrite);
                }
            }
            catch { /* Ignore filesystem permission errors on mounts */ }
        }
    }

    public string Protect(string plaintext)
    {
        var bytes = Encoding.UTF8.GetBytes(plaintext);
        if (OperatingSystem.IsWindows())
        {
            var protectedBytes = ProtectedData.Protect(bytes, null, DataProtectionScope.LocalMachine);
            return "dpapi:" + Convert.ToBase64String(protectedBytes);
        }

        var nonce = RandomNumberGenerator.GetBytes(12);
        var tag = new byte[16];
        var ciphertext = new byte[bytes.Length];
        using var aes = new AesGcm(_fallbackKey, 16);
        aes.Encrypt(nonce, bytes, ciphertext, tag);
        var combined = new byte[nonce.Length + tag.Length + ciphertext.Length];
        Buffer.BlockCopy(nonce, 0, combined, 0, nonce.Length);
        Buffer.BlockCopy(tag, 0, combined, nonce.Length, tag.Length);
        Buffer.BlockCopy(ciphertext, 0, combined, nonce.Length + tag.Length, ciphertext.Length);
        return "aes:" + Convert.ToBase64String(combined);
    }

    public string Unprotect(string ciphertext)
    {
        if (ciphertext.StartsWith("dpapi:", StringComparison.Ordinal) && OperatingSystem.IsWindows())
        {
            var data = Convert.FromBase64String(ciphertext[6..]);
            return Encoding.UTF8.GetString(ProtectedData.Unprotect(data, null, DataProtectionScope.LocalMachine));
        }

        if (ciphertext.StartsWith("aes:", StringComparison.Ordinal))
        {
            var combined = Convert.FromBase64String(ciphertext[4..]);
            var nonce = combined[..12];
            var tag = combined[12..28];
            var cipher = combined[28..];
            var plain = new byte[cipher.Length];
            using var aes = new AesGcm(_fallbackKey, 16);
            aes.Decrypt(nonce, cipher, tag, plain);
            return Encoding.UTF8.GetString(plain);
        }

        throw new InvalidOperationException("Unsupported protected secret format or platform mismatch.");
    }
}

public sealed class LocalAttachmentStore : IAttachmentStore
{
    private const long MaxBytes = 10 * 1024 * 1024; // 10 MB per file

    private static readonly Dictionary<string, string[]> AllowedExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        [".pdf"] = ["application/pdf"],
        [".png"] = ["image/png"],
        [".jpg"] = ["image/jpeg"],
        [".jpeg"] = ["image/jpeg"],
        [".webp"] = ["image/webp"],
        [".csv"] = ["text/csv", "text/plain", "application/csv"]
    };

    private static readonly HashSet<string> BlockedExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        ".exe", ".dll", ".bat", ".cmd", ".ps1", ".sh", ".js", ".msi", ".zip", ".rar", ".7z", ".tar", ".gz", ".html", ".htm", ".svg"
    };

    private readonly string _rootPath;

    public LocalAttachmentStore(string rootPath)
    {
        _rootPath = Path.GetFullPath(rootPath);
        Directory.CreateDirectory(_rootPath);
    }

    public async Task<(string OpaqueKey, string Sha256, long SizeBytes, string ContentType)> SaveAsync(
        Stream stream,
        string originalFileName,
        string declaredContentType,
        CancellationToken ct = default)
    {
        var ext = Path.GetExtension(Path.GetFileName(originalFileName ?? string.Empty));
        if (BlockedExtensions.Contains(ext) || !AllowedExtensions.TryGetValue(ext, out var allowedMimes))
        {
            throw DomainException.Validation($"File extension '{ext}' is not allowed for upload.");
        }

        var normalizedMime = (declaredContentType ?? string.Empty).Split(';')[0].Trim().ToLowerInvariant();
        if (!allowedMimes.Contains(normalizedMime, StringComparer.OrdinalIgnoreCase))
        {
            throw DomainException.Validation($"Content type '{normalizedMime}' does not match allowed types for '{ext}'.");
        }

        using var ms = new MemoryStream();
        var buffer = new byte[81920];
        long totalRead = 0;
        int read;
        while ((read = await stream.ReadAsync(buffer, ct)) > 0)
        {
            totalRead += read;
            if (totalRead > MaxBytes)
            {
                throw DomainException.Validation($"Attachment size must be between 1 byte and {MaxBytes / (1024 * 1024)} MB.");
            }
            ms.Write(buffer, 0, read);
        }
        if (totalRead == 0)
        {
            throw DomainException.Validation($"Attachment size must be between 1 byte and {MaxBytes / (1024 * 1024)} MB.");
        }
        var bytes = ms.ToArray();

        // Magic-byte validation for binaries
        if (!ValidateMagicBytes(ext, bytes))
        {
            throw DomainException.Validation($"File content signature does not match extension '{ext}'.");
        }

        var opaqueKey = $"{Guid.NewGuid():N}{ext.ToLowerInvariant()}";
        var target = ResolveSafePath(opaqueKey);
        var temp = target + ".tmp";
        await File.WriteAllBytesAsync(temp, bytes, ct);
        File.Move(temp, target, overwrite: true);

        return (opaqueKey, CryptoHelpers.Sha256Hex(bytes), bytes.LongLength, normalizedMime);
    }

    public Task<Stream> OpenReadAsync(string opaqueKey, CancellationToken ct = default)
    {
        var path = ResolveSafePath(opaqueKey);
        if (!File.Exists(path))
        {
            throw DomainException.NotFound("Attachment", opaqueKey);
        }
        return Task.FromResult<Stream>(File.OpenRead(path));
    }

    public Task DeleteAsync(string opaqueKey, CancellationToken ct = default)
    {
        var path = ResolveSafePath(opaqueKey);
        if (File.Exists(path)) File.Delete(path);
        return Task.CompletedTask;
    }

    private string ResolveSafePath(string opaqueKey)
    {
        if (string.IsNullOrWhiteSpace(opaqueKey) || opaqueKey.Contains("..") || opaqueKey.Contains('/') || opaqueKey.Contains('\\'))
        {
            throw DomainException.Validation("Invalid attachment key.");
        }
        var combined = Path.GetFullPath(Path.Combine(_rootPath, opaqueKey));
        if (!combined.StartsWith(_rootPath, StringComparison.Ordinal))
        {
            throw DomainException.Forbidden("Path traversal blocked.");
        }
        return combined;
    }

    private static bool ValidateMagicBytes(string ext, byte[] bytes) => ext.ToLowerInvariant() switch
    {
        ".pdf" => bytes.Length >= 4 && bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46,
        ".png" => bytes.Length >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47,
        ".jpg" or ".jpeg" => bytes.Length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF,
        ".webp" => bytes.Length >= 12 && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46 && bytes[3] == 0x46,
        ".csv" => !(bytes.Length >= 2 && bytes[0] == 0x4D && bytes[1] == 0x5A), // reject MZ executables
        _ => false
    };
}

public sealed class ChromiumPdfRenderer : IPdfRenderer
{
    private static readonly SemaphoreSlim RenderSemaphore = new(2, 2); // Max 2 concurrent renders
    private readonly ILogger<ChromiumPdfRenderer> _logger;

    public ChromiumPdfRenderer(ILogger<ChromiumPdfRenderer> logger)
    {
        _logger = logger;
    }

    public async Task<byte[]> RenderHtmlToPdfAsync(
        string htmlTemplate,
        object model,
        string pageSize = "A4",
        bool landscape = false,
        string? customWidthMm = null,
        string? customHeightMm = null,
        CancellationToken ct = default)
    {
        var sanitizedTemplate = HtmlTemplateSanitizer.Sanitize(htmlTemplate);
        var scribanTemplate = Template.Parse(sanitizedTemplate);
        if (scribanTemplate.HasErrors)
        {
            throw DomainException.Validation($"Template parse error: {string.Join("; ", scribanTemplate.Messages)}");
        }

        var renderedHtml = HtmlTemplateSanitizer.Sanitize(await scribanTemplate.RenderAsync(model, m => ToSnakeCase(m.Name)));

        await RenderSemaphore.WaitAsync(ct);
        try
        {
            var chromePath = ResolveChromeExecutable();
            if (chromePath is not null)
            {
                var pagedHtml = InjectPageCss(renderedHtml, pageSize, landscape, customWidthMm, customHeightMm);
                return await RenderWithHeadlessChromeCliAsync(chromePath, pagedHtml, ct);
            }

            _logger.LogWarning("Chromium executable not found; using Playwright runtime fallback.");
            using var playwright = await Microsoft.Playwright.Playwright.CreateAsync();
            await using var browser = await playwright.Chromium.LaunchAsync(new() { Headless = true });
            var context = await browser.NewContextAsync();
            await context.RouteAsync("**/*", route =>
            {
                var url = route.Request.Url;
                if (url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) ||
                    url.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
                {
                    return route.AbortAsync();
                }
                return route.ContinueAsync();
            });
            var page = await context.NewPageAsync();
            await page.SetContentAsync(renderedHtml, new() { WaitUntil = Microsoft.Playwright.WaitUntilState.DOMContentLoaded });
            return await page.PdfAsync(new()
            {
                Format = customWidthMm is null ? pageSize : null,
                Width = customWidthMm is not null ? $"{customWidthMm}mm" : null,
                Height = customHeightMm is not null ? $"{customHeightMm}mm" : null,
                Landscape = landscape,
                PrintBackground = true,
                PreferCSSPageSize = true
            });
        }
        finally
        {
            RenderSemaphore.Release();
        }
    }

    private static string InjectPageCss(string html, string pageSize, bool landscape, string? customWidthMm, string? customHeightMm)
    {
        var sizeSpec = (!string.IsNullOrWhiteSpace(customWidthMm) && !string.IsNullOrWhiteSpace(customHeightMm))
            ? $"{customWidthMm}mm {customHeightMm}mm"
            : $"{(string.IsNullOrWhiteSpace(pageSize) ? "A4" : pageSize)}{(landscape ? " landscape" : string.Empty)}";
        var styleTag = $"<style>@page {{ size: {sizeSpec}; }}</style>";
        var headClose = html.IndexOf("</head>", StringComparison.OrdinalIgnoreCase);
        if (headClose >= 0)
        {
            return html.Insert(headClose, styleTag);
        }
        return styleTag + html;
    }

    private static string? ResolveChromeExecutable()
    {
        var env = Environment.GetEnvironmentVariable("OMEGA_CHROME_PATH");
        if (!string.IsNullOrWhiteSpace(env) && File.Exists(env)) return env;

        var candidates = new[]
        {
            "/usr/bin/google-chrome",
            "/usr/bin/chromium",
            "/usr/bin/chromium-browser",
            Path.Combine(AppContext.BaseDirectory, "chromium", "chrome.exe"),
            Path.Combine(AppContext.BaseDirectory, "..", "chromium", "chrome-headless-shell.exe"),
            @"C:\Program Files\Google\Chrome\Application\chrome.exe",
            @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
        };

        return candidates.FirstOrDefault(File.Exists);
    }

    private static async Task<byte[]> RenderWithHeadlessChromeCliAsync(string chromePath, string html, CancellationToken ct)
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"omega-pdf-{Guid.NewGuid():N}");
        Directory.CreateDirectory(tempDir);
        var htmlFile = Path.Combine(tempDir, "doc.html");
        var pdfFile = Path.Combine(tempDir, "doc.pdf");
        try
        {
            await File.WriteAllTextAsync(htmlFile, html, Encoding.UTF8, ct);
            using var cts = CancellationTokenSource.CreateLinkedTokenSource(ct);
            cts.CancelAfter(TimeSpan.FromSeconds(30));

            var psi = new System.Diagnostics.ProcessStartInfo
            {
                FileName = chromePath,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            psi.ArgumentList.Add($"--user-data-dir={Path.Combine(tempDir, "profile")}");
            psi.ArgumentList.Add("--headless=new");
            psi.ArgumentList.Add("--disable-gpu");
            psi.ArgumentList.Add("--no-sandbox");
            psi.ArgumentList.Add("--disable-background-networking");
            psi.ArgumentList.Add("--disable-sync");
            psi.ArgumentList.Add("--no-pdf-header-footer");
            psi.ArgumentList.Add("--host-resolver-rules=MAP * ~NOTFOUND");
            psi.ArgumentList.Add($"--print-to-pdf={pdfFile}");
            psi.ArgumentList.Add(new Uri(htmlFile).AbsoluteUri);

            using var proc = System.Diagnostics.Process.Start(psi)
                ?? throw new InvalidOperationException("Failed to launch Chromium process.");
            var stdout = proc.StandardOutput.ReadToEndAsync(cts.Token);
            var stderr = proc.StandardError.ReadToEndAsync(cts.Token);
            try
            {
                await proc.WaitForExitAsync(cts.Token);
                await Task.WhenAll(stdout, stderr);
            }
            catch (OperationCanceledException)
            {
                if (!proc.HasExited) proc.Kill(entireProcessTree: true);
                throw;
            }

            if (proc.ExitCode != 0 || !File.Exists(pdfFile))
            {
                var err = await stderr;
                throw new InvalidOperationException($"PDF generation failed (exit {proc.ExitCode}): {err}");
            }

            return await File.ReadAllBytesAsync(pdfFile, ct);
        }
        finally
        {
            try { Directory.Delete(tempDir, recursive: true); } catch { /* ignore cleanup error */ }
        }
    }

    private static string ToSnakeCase(string name)
    {
        var sb = new StringBuilder();
        for (var i = 0; i < name.Length; i++)
        {
            var c = name[i];
            if (char.IsUpper(c) && i > 0) sb.Append('_');
            sb.Append(char.ToLowerInvariant(c));
        }
        return sb.ToString();
    }
}

public sealed class AuditService : IAuditService
{
    private readonly OmegaSchoolDbContext _db;
    private readonly ICurrentUserContext _current;

    public AuditService(OmegaSchoolDbContext db, ICurrentUserContext current)
    {
        _db = db;
        _current = current;
    }

    public async Task RecordAsync(
        string action,
        string resourceType,
        string resourceId,
        string outcome = "Success",
        string? reason = null,
        object? detailsRedacted = null,
        CancellationToken ct = default)
    {
        var schoolId = _current.SchoolId;
        var evt = new AuditEvent
        {
            SchoolId = schoolId,
            ActorUserId = _current.IsAuthenticated ? _current.UserId : null,
            ActorName = _current.IsAuthenticated ? _current.UserName : "system",
            Action = action,
            ResourceType = resourceType,
            ResourceId = resourceId,
            Outcome = outcome,
            Reason = reason,
            TraceId = _current.TraceId,
            DetailsRedactedJson = detailsRedacted is null ? null : JsonSerializer.Serialize(detailsRedacted)
        };
        await AppendAsync(_db, evt, ct);
    }

    // Hold the same lock for user and background writes, through the caller's commit.
    public static async Task AppendAsync(OmegaSchoolDbContext db, AuditEvent evt, CancellationToken ct = default)
    {
        await using var tx = db.Database.CurrentTransaction is null
            ? await db.Database.BeginTransactionAsync(ct) : null;
        await db.Database.ExecuteSqlInterpolatedAsync(
            $"SELECT pg_advisory_xact_lock(7412, hashtext({evt.SchoolId.ToString()}))", ct);
        var previous = await db.AuditEvents.AsNoTracking()
            .Where(a => a.SchoolId == evt.SchoolId)
            .OrderByDescending(a => a.OccurredAtUtc).ThenByDescending(a => a.Id)
            .Select(a => new { a.EntryHash, a.OccurredAtUtc }).FirstOrDefaultAsync(ct);
        var now = DateTimeOffset.UtcNow;
        var timestamp = now.AddTicks(-(now.Ticks % 10));
        evt.OccurredAtUtc = previous != null && previous.OccurredAtUtc >= timestamp
            ? previous.OccurredAtUtc.AddTicks(10) : timestamp;
        evt.ComputeHash(previous?.EntryHash ?? "GENESIS");
        db.AuditEvents.Add(evt);
        await db.SaveChangesAsync(ct);
        if (tx != null) await tx.CommitAsync(ct);
    }
}

public sealed class ChangeFeedWriter : IChangeFeedWriter
{
    private readonly OmegaSchoolDbContext _db;
    private readonly ICurrentUserContext _current;

    public ChangeFeedWriter(OmegaSchoolDbContext db, ICurrentUserContext current)
    {
        _db = db;
        _current = current;
    }

    public Task AppendAsync(
        string entityType,
        Guid entityId,
        string operation,
        long version,
        object payload,
        Guid? scopeSectionId = null,
        Guid? scopeStudentId = null,
        string? scopeRole = null,
        CancellationToken ct = default)
    {
        _db.ChangeFeedEntries.Add(new ChangeFeedEntry
        {
            SchoolId = _current.SchoolId,
            EntityType = entityType,
            EntityId = entityId,
            Operation = operation,
            Version = version,
            ScopeSectionId = scopeSectionId,
            ScopeStudentId = scopeStudentId,
            ScopeRole = scopeRole,
            PayloadJson = JsonSerializer.Serialize(payload),
            OccurredAtUtc = DateTimeOffset.UtcNow
        });
        return Task.CompletedTask;
    }
}

public sealed class NumberingService : INumberingService
{
    private static readonly ConcurrentDictionary<string, SemaphoreSlim> SequenceLocks = new(StringComparer.Ordinal);
    private readonly OmegaSchoolDbContext _db;

    public NumberingService(OmegaSchoolDbContext db)
    {
        _db = db;
    }

    public async Task<string> NextAsync(Guid schoolId, string sequenceKey, int? year = null, CancellationToken ct = default)
    {
        var gate = SequenceLocks.GetOrAdd($"{schoolId:N}:{sequenceKey}", _ => new SemaphoreSlim(1, 1));
        await gate.WaitAsync(ct);
        try
        {
            var effectiveYear = year ?? DateTime.UtcNow.Year;
            if (_db.Database.IsNpgsql())
            {
                var conn = _db.Database.GetDbConnection();
                var openedHere = conn.State != System.Data.ConnectionState.Open;
                if (openedHere)
                {
                    await conn.OpenAsync(ct);
                }
                try
                {
                    var dbTx = _db.Database.CurrentTransaction?.GetDbTransaction();
                    var nowUtc = DateTimeOffset.UtcNow;

                    await using (var insertCmd = conn.CreateCommand())
                    {
                        insertCmd.Transaction = dbTx;
                        insertCmd.CommandText = """
                            INSERT INTO school.numbering_sequences
                                ("Id", "SchoolId", "SequenceKey", "Prefix", "PaddingLength", "NextValue", "IncludeYear", "RowVersion", "CreatedAtUtc", "UpdatedAtUtc")
                            VALUES
                                (@id, @schoolId, @seqKey, @prefix, 5, 1, TRUE, 0, @now, @now)
                            ON CONFLICT ("SchoolId", "SequenceKey") DO NOTHING
                            """;
                        AddParam(insertCmd, "id", Guid.NewGuid());
                        AddParam(insertCmd, "schoolId", schoolId);
                        AddParam(insertCmd, "seqKey", sequenceKey);
                        AddParam(insertCmd, "prefix", $"{sequenceKey.ToUpperInvariant()}-");
                        AddParam(insertCmd, "now", nowUtc);
                        await insertCmd.ExecuteNonQueryAsync(ct);
                    }

                    await using var updateCmd = conn.CreateCommand();
                    updateCmd.Transaction = dbTx;
                    updateCmd.CommandText = """
                        UPDATE school.numbering_sequences
                        SET "NextValue" = "NextValue" + 1,
                            "RowVersion" = "RowVersion" + 1,
                            "UpdatedAtUtc" = @now
                        WHERE "SchoolId" = @schoolId AND "SequenceKey" = @seqKey
                        RETURNING "NextValue" - 1, "Prefix", "Suffix", "PaddingLength", "IncludeYear"
                        """;
                    AddParam(updateCmd, "schoolId", schoolId);
                    AddParam(updateCmd, "seqKey", sequenceKey);
                    AddParam(updateCmd, "now", nowUtc);

                    await using var reader = await updateCmd.ExecuteReaderAsync(ct);
                    if (await reader.ReadAsync(ct))
                    {
                        var current = reader.GetInt64(0);
                        var prefix = reader.GetString(1);
                        var suffix = reader.IsDBNull(2) ? null : reader.GetString(2);
                        var padding = reader.GetInt32(3);
                        var includeYear = reader.GetBoolean(4);
                        var padded = current.ToString().PadLeft(padding, '0');
                        var yearPart = includeYear ? $"{effectiveYear}-" : string.Empty;
                        return $"{prefix}{yearPart}{padded}{suffix}";
                    }
                }
                finally
                {
                    if (openedHere)
                    {
                        await conn.CloseAsync();
                    }
                }
            }

            var seq = await _db.NumberingSequences
                .FirstOrDefaultAsync(s => s.SchoolId == schoolId && s.SequenceKey == sequenceKey, ct);
            if (seq is null)
            {
                seq = new Domain.School.NumberingSequence
                {
                    SchoolId = schoolId,
                    SequenceKey = sequenceKey,
                    Prefix = $"{sequenceKey.ToUpperInvariant()}-",
                    PaddingLength = 5,
                    IncludeYear = true,
                    NextValue = 1
                };
                _db.NumberingSequences.Add(seq);
            }

            var value = seq.FormatNext(effectiveYear);
            await _db.SaveChangesAsync(ct);
            return value;
        }
        finally
        {
            gate.Release();
        }
    }

    private static void AddParam(System.Data.Common.DbCommand cmd, string name, object value)
    {
        var p = cmd.CreateParameter();
        p.ParameterName = name;
        p.Value = value;
        cmd.Parameters.Add(p);
    }
}

public sealed class ResourceAuthorizationService : IResourceAuthorizationService
{
    private readonly OmegaSchoolDbContext _db;
    private readonly ICurrentUserContext _current;

    public ResourceAuthorizationService(OmegaSchoolDbContext db, ICurrentUserContext current)
    {
        _db = db;
        _current = current;
    }

    public void EnsureNotAuditorWrite()
    {
        if (_current.IsInRole(RoleNames.Auditor) &&
            !_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
        {
            throw DomainException.Forbidden("Auditor accounts are strictly read-only.");
        }
    }

    public void EnsureNoStudentPiiForSupport()
    {
        if (_current.IsInRole(RoleNames.TechnicalSupport) &&
            !_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk, RoleNames.Teacher, RoleNames.Accountant, RoleNames.Cashier))
        {
            throw DomainException.Forbidden("Technical support accounts cannot access student or finance records by default.");
        }
    }

    public void EnsureCanApproveFinance(Guid? requesterUserId = null)
    {
        EnsureNotAuditorWrite();
        if (!_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant))
        {
            throw DomainException.Forbidden("Finance approval requires SchoolAdmin, Principal, or Accountant role.");
        }
        if (requesterUserId is not null && requesterUserId == _current.UserId && !_current.IsInRole(RoleNames.SchoolAdmin))
        {
            throw DomainException.Forbidden("Segregation of duties: the requester cannot approve their own concession or refund.");
        }
    }

    public async Task<IReadOnlySet<Guid>> GetAuthorizedStudentIdsAsync(CancellationToken ct = default)
    {
        if (_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.AdmissionClerk, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
        {
            return (await _db.Students
                .Where(s => s.SchoolId == _current.SchoolId)
                .Select(s => s.Id)
                .ToListAsync(ct)).ToHashSet();
        }

        var ids = new HashSet<Guid>();
        if (_current.IsInRole(RoleNames.Guardian))
        {
            var linked = await _db.StudentGuardians
                .Join(_db.Guardians, sg => sg.GuardianId, g => g.Id, (sg, g) => new { sg, g })
                .Where(x => x.g.SchoolId == _current.SchoolId && x.g.UserId == _current.UserId && !x.sg.IsRevoked && x.sg.IsVerified)
                .Select(x => x.sg.StudentId)
                .ToListAsync(ct);
            ids.UnionWith(linked);
        }

        if (_current.IsInRole(RoleNames.Student))
        {
            var own = await _db.Students
                .Where(s => s.SchoolId == _current.SchoolId && s.UserId == _current.UserId)
                .Select(s => s.Id)
                .ToListAsync(ct);
            ids.UnionWith(own);
        }

        if (_current.IsInRole(RoleNames.Teacher))
        {
            var sections = await GetAssignedSectionIdsAsync(ct);
            var inSections = await _db.Enrolments
                .Where(e => e.SchoolId == _current.SchoolId && e.IsActive && sections.Contains(e.SectionId))
                .Select(e => e.StudentId)
                .ToListAsync(ct);
            ids.UnionWith(inSections);
        }

        return ids;
    }

    public async Task<bool> CanAccessStudentAsync(Guid studentId, bool requireFinance = false, CancellationToken ct = default)
    {
        if (_current.IsInRole(RoleNames.TechnicalSupport) &&
            !_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
        {
            return false;
        }

        if (_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
        {
            return await _db.Students.AnyAsync(s => s.Id == studentId && s.SchoolId == _current.SchoolId, ct);
        }

        if (_current.IsInRole(RoleNames.AdmissionClerk) && !requireFinance)
        {
            return await _db.Students.AnyAsync(s => s.Id == studentId && s.SchoolId == _current.SchoolId, ct);
        }

        if (_current.IsInRole(RoleNames.Guardian))
        {
            var allowed = await _db.StudentGuardians
                .Join(_db.Guardians, sg => sg.GuardianId, g => g.Id, (sg, g) => new { sg, g })
                .AnyAsync(x => x.g.SchoolId == _current.SchoolId
                               && x.g.UserId == _current.UserId
                               && x.sg.StudentId == studentId
                               && !x.sg.IsRevoked
                               && x.sg.IsVerified
                               && (!requireFinance || x.sg.CanViewFinance), ct);
            if (allowed) return true;
        }

        if (_current.IsInRole(RoleNames.Student))
        {
            var own = await _db.Students.AnyAsync(s => s.Id == studentId && s.SchoolId == _current.SchoolId && s.UserId == _current.UserId, ct);
            if (own) return true;
        }

        if (_current.IsInRole(RoleNames.Teacher) && !requireFinance)
        {
            var sections = await GetAssignedSectionIdsAsync(ct);
            return await _db.Enrolments.AnyAsync(
                e => e.SchoolId == _current.SchoolId && e.StudentId == studentId && e.IsActive && sections.Contains(e.SectionId), ct);
        }

        return false;
    }

    public async Task EnsureCanAccessStudentAsync(Guid studentId, bool requireFinance = false, CancellationToken ct = default)
    {
        EnsureNoStudentPiiForSupport();
        if (!await CanAccessStudentAsync(studentId, requireFinance, ct))
        {
            throw DomainException.Forbidden("You do not have permission to access this student record.");
        }
    }

    public async Task<IReadOnlySet<Guid>> GetAssignedSectionIdsAsync(CancellationToken ct = default)
    {
        if (_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
        {
            return (await _db.Sections
                .Where(s => s.SchoolId == _current.SchoolId)
                .Select(s => s.Id)
                .ToListAsync(ct)).ToHashSet();
        }

        return (await _db.TeacherAssignments
            .Where(t => t.SchoolId == _current.SchoolId && t.TeacherUserId == _current.UserId && t.IsActive)
            .Select(t => t.SectionId)
            .ToListAsync(ct)).ToHashSet();
    }

    public async Task EnsureCanAccessSectionAsync(Guid sectionId, bool requireWrite = false, CancellationToken ct = default)
    {
        EnsureNoStudentPiiForSupport();
        if (requireWrite) EnsureNotAuditorWrite();

        if (_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) return;
        if (!requireWrite && _current.IsInRole(RoleNames.Auditor)) return;

        if (_current.IsInRole(RoleNames.Teacher))
        {
            var assigned = await _db.TeacherAssignments.AnyAsync(
                t => t.SchoolId == _current.SchoolId && t.TeacherUserId == _current.UserId && t.SectionId == sectionId && t.IsActive, ct);
            if (assigned) return;
        }

        throw DomainException.Forbidden("You are not assigned to this section.");
    }

    public async Task EnsureCanEnterMarksAsync(Guid sectionId, Guid subjectId, CancellationToken ct = default)
    {
        EnsureNotAuditorWrite();
        if (_current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal)) return;

        if (_current.IsInRole(RoleNames.Teacher))
        {
            var assigned = await _db.TeacherAssignments.AnyAsync(
                t => t.SchoolId == _current.SchoolId
                     && t.TeacherUserId == _current.UserId
                     && t.SectionId == sectionId
                     && t.IsActive
                     && (t.SubjectId == subjectId || t.IsClassTeacher), ct);
            if (assigned) return;
        }

        throw DomainException.Forbidden("You are not assigned to enter marks for this class and subject.");
    }

    public string ComputeScopeHash(IReadOnlySet<string> roles, IReadOnlySet<Guid> studentIds, IReadOnlySet<Guid> sectionIds)
    {
        var raw = string.Join("|", roles.OrderBy(r => r))
                  + "::S:" + string.Join(",", studentIds.OrderBy(x => x))
                  + "::C:" + string.Join(",", sectionIds.OrderBy(x => x));
        return CryptoHelpers.Sha256Hex(raw);
    }
}
