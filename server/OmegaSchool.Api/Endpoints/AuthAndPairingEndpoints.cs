using System.Net;
using System.Text.Json;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using OtpNet;
using QRCoder;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Api.Middleware;
using OmegaSchool.Api.Security;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Admissions;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.School;
using OmegaSchool.Domain.Students;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Identity;
using OmegaSchool.Infrastructure.Persistence;
using OmegaSchool.Infrastructure.Persistence.Seeding;
using OmegaSchool.Worker.Backups;

namespace OmegaSchool.Api.Endpoints;

public sealed record BootstrapRequest(
    string BootstrapToken,
    string SchoolName,
    string Board,
    string City,
    string State,
    string AcademicYearCode,
    DateOnly AcademicYearStart,
    DateOnly AcademicYearEnd,
    string DefaultLanguage,
    string AdminFullName,
    string AdminEmail,
    string AdminPassword);

public sealed record LoginRequest(string UserNameOrEmail, string Password, string? TotpCode = null, Guid? DeviceId = null);
public sealed record RefreshRequest(string RefreshToken);
public sealed record VerifyMfaRequest(string TotpCode);
public sealed record RunBackupRequest(string RecoveryPassphrase);
public sealed record CreatePairingTokenRequest(string? Endpoint, string? SuggestedLabel, int ValidMinutes = 10);
public sealed record RedeemPairingRequest(string Token, string DeviceName, string Platform, string AppVersion);

public static class AuthAndPairingEndpoints
{
    public static void MapAuthAndPairingEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1");

        // Health probes
        api.MapGet("/health/live", (IConfiguration config) => Results.Ok(new
        {
            status = "live", timestampUtc = DateTimeOffset.UtcNow,
            originFingerprint = config["Omega:CertPinSha256"]
        }));
        api.MapGet("/health/ready", async (OmegaSchoolDbContext db, HttpContext requestContext) =>
        {
            var canConnect = await db.Database.CanConnectAsync();
            if (requestContext.Items.ContainsKey("RemoteSchoolRequest"))
                return Results.Json(new { status = canConnect ? "ready" : "unhealthy", remote = true }, statusCode: canConnect ? 200 : 503);
            var lastBackup = canConnect
                ? await db.BackupRuns.OrderByDescending(b => b.CompletedAtUtc).Select(b => new { b.CompletedAtUtc, b.IsVerified, b.Status }).FirstOrDefaultAsync()
                : null;
            var bootstrapped = canConnect && await db.Schools.AnyAsync(s => s.IsBootstrapCompleted);
            var status = canConnect ? 200 : 503;
            return Results.Json(new
            {
                status = canConnect ? "ready" : "unhealthy",
                database = canConnect ? "up" : "down",
                bootstrapped,
                lastBackup = lastBackup is null ? "none" : (lastBackup.IsVerified ? "verified" : lastBackup.Status),
                timestampUtc = DateTimeOffset.UtcNow
            }, statusCode: status);
        });

        // Accurate server-side dashboard summary KPIs (no 200-student pagination cap)
        api.MapGet("/dashboard/summary", async (
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            var activeStudents = await db.Students.AsNoTracking()
                .CountAsync(s => s.SchoolId == current.SchoolId && s.Status == StudentStatus.Active);
            var activeNotices = await (await ExamsDocsNoticesReportsSyncEndpoints
                .VisibleNoticesAsync(current, authz, db)).CountAsync();
            var pendingApplications = await db.AdmissionApplications.AsNoTracking()
                .CountAsync(a => a.SchoolId == current.SchoolId && a.Status == ApplicationStatus.Applied);

            var assignedSectionIds = await authz.GetAssignedSectionIdsAsync();
            var assignedSectionsCount = assignedSectionIds.Count;
            var myTimetableSlotsCount = await db.TimetableSlots.AsNoTracking()
                .CountAsync(t => t.SchoolId == current.SchoolId && t.IsActive && t.TeacherUserId == current.UserId);
            var today = await db.SchoolDateAsync(current.SchoolId);
            var openAssignmentsQ = db.Assignments.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId && a.DueDate >= today);
            if (current.IsInRole(RoleNames.Teacher) && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                var assignedList = assignedSectionIds.ToList();
                openAssignmentsQ = openAssignmentsQ.Where(a => a.CreatedByTeacherId == current.UserId || assignedList.Contains(a.SectionId));
            }
            var openAssignmentsCount = await openAssignmentsQ.CountAsync();

            var openInvoicesCount = 0;
            var totalReceivables = 0m;
            if (current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
            {
                var openQ = db.Invoices.AsNoTracking()
                    .Where(i => i.SchoolId == current.SchoolId && i.Status != InvoiceStatus.Paid && i.Status != InvoiceStatus.Voided);
                openInvoicesCount = await openQ.CountAsync();
                totalReceivables = await openQ.SumAsync(i => (decimal?)(i.TotalAmount - i.ConcessionAmount - i.PaidAmount)) ?? 0m;
            }

            var currentYear = await db.AcademicYears.AsNoTracking()
                .Where(y => y.SchoolId == current.SchoolId && y.IsCurrent)
                .Select(y => y.Code)
                .FirstOrDefaultAsync() ?? string.Empty;

            var lastBackup = await db.BackupRuns.AsNoTracking()
                .Where(b => b.SchoolId == current.SchoolId)
                .OrderByDescending(b => b.CompletedAtUtc)
                .Select(b => new { b.Status, b.IsVerified, b.CompletedAtUtc })
                .FirstOrDefaultAsync();

            return Results.Ok(new
            {
                dbStatus = "up",
                academicYearCode = currentYear,
                activeStudents,
                activeNotices,
                pendingApplications,
                assignedSectionsCount,
                myTimetableSlotsCount,
                openAssignmentsCount,
                openInvoicesCount,
                totalReceivables,
                lastBackupStatus = lastBackup?.Status ?? "none",
                lastBackupVerified = lastBackup?.IsVerified == true
            });
        }).RequireAuthorization();

        // Loopback-only one-time bootstrap
        api.MapPost("/bootstrap", async (
            HttpContext http,
            BootstrapRequest req,
            OmegaSchoolDbContext db,
            UserManager<AppUser> userManager,
            RoleManager<AppRole> roleManager,
            JwtTokenService jwt,
            IConfiguration config,
            IAuditService audit) =>
        {
            var ip = http.Connection.RemoteIpAddress;
            var allowNonLoopback = config.GetValue<bool>("Omega:AllowNonLoopbackBootstrapForTests");
            if (!allowNonLoopback && ip is not null && !IPAddress.IsLoopback(ip))
            {
                throw DomainException.Forbidden("Initial bootstrap is restricted to local loopback access only.");
            }

            if (await db.Schools.AnyAsync(s => s.IsBootstrapCompleted))
            {
                throw new DomainException(ErrorCodes.BootstrapLocked, "School server is already initialized and bootstrap is locked.", 409);
            }

            var expectedToken = Environment.GetEnvironmentVariable("OMEGA_BOOTSTRAP_TOKEN")
                ?? config["Omega:BootstrapToken"];
            if (string.IsNullOrWhiteSpace(expectedToken))
            {
                var dataDir = Environment.GetEnvironmentVariable("OMEGA_DATA_DIR")
                    ?? config["Omega:DataDir"]
                    ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Omega", "SchoolERP");
                var tokenFile = Path.Combine(dataDir, "config", "bootstrap.token");
                if (File.Exists(tokenFile))
                {
                    expectedToken = File.ReadAllText(tokenFile).Trim();
                    if (OperatingSystem.IsWindows() && expectedToken.StartsWith("dpapi:", StringComparison.Ordinal))
                        expectedToken = http.RequestServices.GetRequiredService<ISecretProtector>().Unprotect(expectedToken);
                }
            }
            if (string.IsNullOrWhiteSpace(expectedToken) || !string.Equals(req.BootstrapToken, expectedToken, StringComparison.Ordinal))
            {
                throw DomainException.Forbidden("Invalid or missing bootstrap token.");
            }

            await ReferenceDataSeeder.SeedRolesAsync(roleManager);

            var schoolId = Guid.CreateVersion7();
            var school = new SchoolProfile
            {
                Id = schoolId,
                SchoolId = schoolId,
                Name = req.SchoolName.Trim(),
                Board = string.IsNullOrWhiteSpace(req.Board) ? "BSEM" : req.Board.Trim(),
                City = string.IsNullOrWhiteSpace(req.City) ? "Imphal" : req.City.Trim(),
                State = string.IsNullOrWhiteSpace(req.State) ? "Manipur" : req.State.Trim(),
                DefaultLanguage = string.IsNullOrWhiteSpace(req.DefaultLanguage) ? "en" : req.DefaultLanguage.Trim(),
                IsBootstrapCompleted = true,
                BootstrapCompletedAtUtc = DateTimeOffset.UtcNow
            };
            db.Schools.Add(school);

            var admin = new AppUser
            {
                Id = Guid.CreateVersion7(),
                SchoolId = schoolId,
                UserName = req.AdminEmail.Trim(),
                Email = req.AdminEmail.Trim(),
                FullName = req.AdminFullName.Trim(),
                EmailConfirmed = true,
                IsActive = true
            };

            var createRes = await userManager.CreateAsync(admin, req.AdminPassword);
            if (!createRes.Succeeded)
            {
                throw DomainException.Validation(string.Join("; ", createRes.Errors.Select(e => e.Description)));
            }

            await userManager.AddToRoleAsync(admin, RoleNames.SchoolAdmin);
            await userManager.AddToRoleAsync(admin, RoleNames.Principal);

            var year = new AcademicYear
            {
                SchoolId = schoolId,
                Code = req.AcademicYearCode.Trim(),
                Name = $"Academic Session {req.AcademicYearCode.Trim()}",
                StartDate = req.AcademicYearStart,
                EndDate = req.AcademicYearEnd,
                IsCurrent = true,
                CreatedBy = admin.Id,
                UpdatedBy = admin.Id
            };
            db.AcademicYears.Add(year);
            await db.SaveChangesAsync();

            await ReferenceDataSeeder.SeedSchoolDefaultsAsync(db, schoolId, admin.Id);

            var roles = await userManager.GetRolesAsync(admin);
            var (accessToken, accessExp) = jwt.IssueAccessToken(admin.Id, schoolId, admin.UserName!, roles);
            var rawRefresh = CryptoHelpers.GenerateSecureToken(48);
            db.RefreshSessions.Add(new RefreshSession
            {
                SchoolId = schoolId,
                UserId = admin.Id,
                TokenHash = CryptoHelpers.Sha256Hex(rawRefresh),
                ExpiresAtUtc = DateTimeOffset.UtcNow.AddDays(14),
                CreatedBy = admin.Id,
                UpdatedBy = admin.Id
            });
            await db.SaveChangesAsync();

            return Results.Ok(new
            {
                schoolId,
                academicYearId = year.Id,
                adminUserId = admin.Id,
                accessToken,
                accessTokenExpiresAtUtc = accessExp,
                refreshToken = rawRefresh
            });
        }).AllowAnonymous();

        // Login
        api.MapPost("/auth/login", async (
            LoginRequest req,
            HttpContext loginContext,
            UserManager<AppUser> userManager,
            OmegaSchoolDbContext db,
            JwtTokenService jwt,
            ICurrentUserContext current,
            ISecretProtector protector) =>
        {
            if (loginContext.Items.ContainsKey("RemoteSchoolRequest") && req.DeviceId == null)
                return Results.Json(new { code = "PAIRING_REQUIRED", message = "Pair this device with the school QR before remote sign-in." }, statusCode: 401);
            var user = await userManager.FindByNameAsync(req.UserNameOrEmail)
                       ?? await userManager.FindByEmailAsync(req.UserNameOrEmail);

            if (user is null || !user.IsActive)
            {
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Invalid credentials." }, statusCode: 401);
            }

            if (user.AccessExpiresAtUtc is not null && user.AccessExpiresAtUtc <= DateTimeOffset.UtcNow)
            {
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Account access window has expired." }, statusCode: 401);
            }

            if (await userManager.IsLockedOutAsync(user))
            {
                return Results.Json(new { code = ErrorCodes.RateLimited, message = "Account temporarily locked due to failed attempts." }, statusCode: 429);
            }

            if (!await userManager.CheckPasswordAsync(user, req.Password))
            {
                await userManager.AccessFailedAsync(user);
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Invalid credentials." }, statusCode: 401);
            }

            await userManager.ResetAccessFailedCountAsync(user);
            var roles = await userManager.GetRolesAsync(user);

            // Enforce TOTP MFA when enabled (or required for privileged remote access)
            var isPrivileged = roles.Any(r => r is RoleNames.SchoolAdmin or RoleNames.Principal or RoleNames.Accountant);
            if (user.MfaEnabled || (current.IsRemoteRequest && isPrivileged && !string.IsNullOrEmpty(user.TotpSecretProtected)))
            {
                if (string.IsNullOrWhiteSpace(req.TotpCode) || string.IsNullOrEmpty(user.TotpSecretProtected))
                {
                    return Results.Json(new { code = "MFA_REQUIRED", message = "Multi-factor authentication code is required." }, statusCode: 401);
                }

                var secretBase32 = protector.Unprotect(user.TotpSecretProtected);
                var totp = new Totp(Base32Encoding.ToBytes(secretBase32));
                if (!totp.VerifyTotp(req.TotpCode.Trim(), out _, VerificationWindow.RfcSpecifiedNetworkDelay))
                {
                    return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Invalid MFA verification code." }, statusCode: 401);
                }
            }

            if (req.DeviceId is not null)
            {
                var dev = await db.PairedDevices.FirstOrDefaultAsync(d => d.Id == req.DeviceId && d.SchoolId == user.SchoolId);
                if (dev is null || !dev.IsActive)
                {
                    return Results.Json(new { code = "DEVICE_REVOKED", message = "Device access revoked. Ask your school administrator to restore access." }, statusCode: 401);
                }
                dev.UserId = user.Id;
                dev.LastSeenAtUtc = DateTimeOffset.UtcNow;
            }

            user.LastLoginAtUtc = DateTimeOffset.UtcNow;
            await userManager.UpdateAsync(user);

            var family = Guid.CreateVersion7();
            var (accessToken, accessExp) = jwt.IssueAccessToken(user.Id, user.SchoolId, user.UserName!, roles, req.DeviceId, familyId: family, accessVersion: user.AccessVersion);
            var rawRefresh = CryptoHelpers.GenerateSecureToken(48);
            db.RefreshSessions.Add(new RefreshSession
            {
                SchoolId = user.SchoolId,
                UserId = user.Id,
                FamilyId = family,
                DeviceId = req.DeviceId,
                TokenHash = CryptoHelpers.Sha256Hex(rawRefresh),
                ExpiresAtUtc = req.DeviceId.HasValue ? DateTimeOffset.MaxValue : DateTimeOffset.UtcNow.AddDays(14),
                CreatedBy = user.Id,
                UpdatedBy = user.Id
            });
            await db.SaveChangesAsync();

            return Results.Ok(new
            {
                userId = user.Id,
                schoolId = user.SchoolId,
                fullName = user.FullName,
                roles,
                accessToken,
                accessTokenExpiresAtUtc = accessExp,
                refreshToken = rawRefresh
            });
        }).AllowAnonymous().RequireRateLimiting("auth");

        // Rotating refresh token with reuse detection
        api.MapPost("/auth/refresh", async (
            RefreshRequest req,
            OmegaSchoolDbContext db,
            UserManager<AppUser> userManager,
            JwtTokenService jwt) =>
        {
            var hash = CryptoHelpers.Sha256Hex(req.RefreshToken);
            var session = await db.RefreshSessions.FirstOrDefaultAsync(s => s.TokenHash == hash);
            if (session is null)
            {
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Invalid refresh token." }, statusCode: 401);
            }

            if (session.DeviceId.HasValue && !await db.PairedDevices.AsNoTracking().AnyAsync(d =>
                d.Id == session.DeviceId && d.SchoolId == session.SchoolId && d.RevokedAtUtc == null))
                return Results.Json(new { code = "DEVICE_REVOKED", message = "School administrator revoked this device." }, statusCode: 401);

            // Token reuse detection: revoke entire token family
            if (session.RevokedAtUtc is not null)
            {
                var family = await db.RefreshSessions
                    .Where(s => s.FamilyId == session.FamilyId && s.RevokedAtUtc == null)
                    .ToListAsync();
                foreach (var s in family)
                {
                    s.RevokedAtUtc = DateTimeOffset.UtcNow;
                    s.RevokedReason = "RefreshTokenReuseDetected";
                }
                await db.SaveChangesAsync();
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Refresh session revoked due to reuse." }, statusCode: 401);
            }

            if (session.ExpiresAtUtc <= DateTimeOffset.UtcNow)
            {
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Refresh token expired." }, statusCode: 401);
            }

            var user = await userManager.FindByIdAsync(session.UserId.ToString());
            if (user is null || !user.IsActive || user.AccessExpiresAtUtc <= DateTimeOffset.UtcNow)
            {
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "User inactive." }, statusCode: 401);
            }

            var rawNext = CryptoHelpers.GenerateSecureToken(48);
            var next = new RefreshSession
            {
                SchoolId = session.SchoolId,
                UserId = session.UserId,
                FamilyId = session.FamilyId,
                DeviceId = session.DeviceId,
                TokenHash = CryptoHelpers.Sha256Hex(rawNext),
                ExpiresAtUtc = session.DeviceId.HasValue ? DateTimeOffset.MaxValue : DateTimeOffset.UtcNow.AddDays(14),
                CreatedBy = session.UserId,
                UpdatedBy = session.UserId
            };
            session.RevokedAtUtc = DateTimeOffset.UtcNow;
            session.RevokedReason = "Rotated";
            session.ReplacedBySessionId = next.Id;
            db.RefreshSessions.Add(next);
            await db.SaveChangesAsync();

            var roles = await userManager.GetRolesAsync(user);
            var (accessToken, accessExp) = jwt.IssueAccessToken(user.Id, user.SchoolId, user.UserName!, roles, session.DeviceId, familyId: session.FamilyId, accessVersion: user.AccessVersion);
            return Results.Ok(new
            {
                accessToken,
                accessTokenExpiresAtUtc = accessExp,
                refreshToken = rawNext
            });
        }).AllowAnonymous();

        // Logout
        api.MapPost("/auth/logout", async (
            RefreshRequest req,
            ICurrentUserContext current,
            OmegaSchoolDbContext db) =>
        {
            var hash = CryptoHelpers.Sha256Hex(req.RefreshToken);
            var session = await db.RefreshSessions.FirstOrDefaultAsync(s => s.TokenHash == hash);
            if (session is not null && session.RevokedAtUtc is null)
            {
                if (session.UserId != current.UserId || session.SchoolId != current.SchoolId)
                {
                    throw DomainException.Forbidden("Cannot revoke another user's session.");
                }
                session.RevokedAtUtc = DateTimeOffset.UtcNow;
                session.RevokedReason = "Logout";
                await db.SaveChangesAsync();
            }
            return Results.Ok(new { loggedOut = true });
        }).RequireAuthorization();

        // TOTP MFA enrollment (generates secret and QR code; enabled only after /auth/mfa/verify)
        api.MapPost("/auth/mfa/enroll", async (
            ICurrentUserContext current,
            UserManager<AppUser> userManager,
            ISecretProtector protector) =>
        {
            var user = await userManager.FindByIdAsync(current.UserId.ToString())
                ?? throw DomainException.NotFound("User", current.UserId);

            var keyBytes = KeyGeneration.GenerateRandomKey(20);
            var secretBase32 = Base32Encoding.ToString(keyBytes);
            user.TotpSecretProtected = protector.Protect(secretBase32);
            var updateRes = await userManager.UpdateAsync(user);
            if (!updateRes.Succeeded)
            {
                throw DomainException.Validation(string.Join("; ", updateRes.Errors.Select(e => e.Description)));
            }

            var accountLabel = Uri.EscapeDataString(user.Email ?? user.UserName ?? user.Id.ToString());
            var otpAuthUri = $"otpauth://totp/OmegaSchoolERP:{accountLabel}?secret={secretBase32}&issuer=OmegaSchoolERP";

            using var qrGen = new QRCodeGenerator();
            using var qrData = qrGen.CreateQrCode(otpAuthUri, QRCodeGenerator.ECCLevel.M);
            var pngQr = new PngByteQRCode(qrData).GetGraphic(6);

            return Results.Ok(new
            {
                secretBase32,
                otpAuthUri,
                qrPngBase64 = Convert.ToBase64String(pngQr)
            });
        }).RequireAuthorization();

        // TOTP MFA verification (activates MFA on the account)
        api.MapPost("/auth/mfa/verify", async (
            VerifyMfaRequest req,
            ICurrentUserContext current,
            UserManager<AppUser> userManager,
            ISecretProtector protector,
            IAuditService audit) =>
        {
            if (string.IsNullOrWhiteSpace(req.TotpCode))
            {
                throw DomainException.Validation("TOTP verification code is required.");
            }

            var user = await userManager.FindByIdAsync(current.UserId.ToString())
                ?? throw DomainException.NotFound("User", current.UserId);
            if (string.IsNullOrEmpty(user.TotpSecretProtected))
            {
                throw DomainException.Validation("MFA enrollment has not been initiated for this account.");
            }

            var secretBase32 = protector.Unprotect(user.TotpSecretProtected);
            var totp = new Totp(Base32Encoding.ToBytes(secretBase32));
            if (!totp.VerifyTotp(req.TotpCode.Trim(), out _, VerificationWindow.RfcSpecifiedNetworkDelay))
            {
                throw DomainException.Validation("Invalid TOTP verification code.");
            }

            user.MfaEnabled = true;
            var updateRes = await userManager.UpdateAsync(user);
            if (!updateRes.Succeeded)
            {
                throw DomainException.Validation(string.Join("; ", updateRes.Errors.Select(e => e.Description)));
            }

            await audit.RecordAsync("MfaEnabled", "User", user.Id.ToString());
            return Results.Ok(new { mfaEnabled = true });
        }).RequireAuthorization();

        // Tamper-evident audit hash-chain verifier (Admin, Principal, Auditor)
        api.MapGet("/audit-events/verify-chain", async (
            ICurrentUserContext current,
            OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }

            var events = await db.AuditEvents.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId)
                .OrderBy(a => a.OccurredAtUtc)
                .ThenBy(a => a.Id)
                .ToListAsync();

            var expectedPrev = "GENESIS";
            Guid? brokenEventId = null;
            string message = "Audit hash chain verified intact.";

            foreach (var evt in events)
            {
                if (!evt.VerifyHash(expectedPrev))
                {
                    brokenEventId = evt.Id;
                    message = $"Audit hash chain broken at event {evt.Id} ({evt.Action}).";
                    break;
                }
                expectedPrev = evt.EntryHash;
            }

            return Results.Ok(new
            {
                valid = brokenEventId is null,
                totalEvents = events.Count,
                brokenEventId,
                message
            });
        }).RequireAuthorization();

        // Recent audit events listing (Admin, Principal, Auditor)
        api.MapGet("/audit-events", async (
            int? limit,
            ICurrentUserContext current,
            OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }

            var take = Math.Clamp(limit ?? 50, 1, 200);
            var items = await db.AuditEvents.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId)
                .OrderByDescending(a => a.OccurredAtUtc)
                .ThenByDescending(a => a.Id)
                .Take(take)
                .Select(a => new
                {
                    a.Id,
                    a.ActorName,
                    a.Action,
                    a.ResourceType,
                    a.ResourceId,
                    a.Outcome,
                    a.Reason,
                    a.OccurredAtUtc,
                    a.EntryHash
                })
                .ToListAsync();
            return Results.Ok(items);
        }).RequireAuthorization();

        // Backup history listing (Admin, Principal, Auditor)
        api.MapGet("/backups", async (
            ICurrentUserContext current,
            OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Auditor))
            {
                throw DomainException.Forbidden();
            }

            var rows = await db.BackupRuns.AsNoTracking()
                .Where(b => b.SchoolId == current.SchoolId)
                .OrderByDescending(b => b.StartedAtUtc)
                .Take(100)
                .ToListAsync();

            var result = rows.Select(b => new
            {
                b.Id,
                b.BackupType,
                b.Status,
                b.SizeBytes,
                b.BundleSha256,
                b.IsVerified,
                b.StartedAtUtc,
                b.CompletedAtUtc,
                b.VerifiedAtUtc,
                b.SummaryMessage,
                fileName = string.IsNullOrEmpty(b.DestinationPath) ? "" : Path.GetFileName(b.DestinationPath)
            });
            return Results.Ok(result);
        }).RequireAuthorization();

        // Trigger encrypted portable backup (Admin, Principal; passphrase is never logged or persisted)
        api.MapPost("/backups/run", async (
            RunBackupRequest req,
            ICurrentUserContext current,
            OmegaSchoolDbContext db,
            BackupRestoreService backupService,
            IConfiguration config,
            IAuditService audit,
            IHubContext<SchoolHub> hub,
            CancellationToken ct) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
            {
                throw DomainException.Forbidden();
            }

            if (string.IsNullOrWhiteSpace(req.RecoveryPassphrase) || req.RecoveryPassphrase.Length < 10)
            {
                throw DomainException.Validation("Recovery passphrase must be at least 10 characters.");
            }

            var dataDir = Environment.GetEnvironmentVariable("OMEGA_DATA_DIR")
                ?? config["Omega:DataDir"]
                ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Omega", "SchoolERP");
            var connStr = config.GetConnectionString("Default")
                ?? Environment.GetEnvironmentVariable("OMEGA_DB_CONNECTION")
                ?? throw new DomainException("CONFIG_ERROR", "Database connection string is not configured.", 500);

            var run = new BackupRun
            {
                SchoolId = current.SchoolId,
                BackupType = "PortableEncrypted",
                Status = "Running",
                StartedAtUtc = DateTimeOffset.UtcNow,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.BackupRuns.Add(run);
            await db.SaveChangesAsync(ct);

            try
            {
                var res = await backupService.CreateEncryptedBackupAsync(
                    connStr,
                    Path.Combine(dataDir, "files"),
                    Path.Combine(dataDir, "backups"),
                    req.RecoveryPassphrase,
                    current.SchoolId,
                    ct);

                var now = DateTimeOffset.UtcNow;
                run.Status = "Completed";
                run.DestinationPath = res.BundlePath;
                run.SizeBytes = res.SizeBytes;
                run.BundleSha256 = res.BundleSha256;
                run.CompletedAtUtc = now;
                run.IsVerified = false;
                try
                {
                    var check = await backupService.VerifyBackupByDisposableRestoreAsync(res.BundlePath, req.RecoveryPassphrase, connStr, ct);
                    run.IsVerified = check.Success;
                }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    // The bundle was created. Never mark it verified when the drill could not finish.
                    run.IsVerified = false;
                }
                run.VerifiedAtUtc = run.IsVerified ? DateTimeOffset.UtcNow : null;
                run.SummaryMessage = run.IsVerified ? $"Restore tested with {res.Manifest.AttachmentCount} attachments."
                    : "Backup created. Restore verification did not pass. Check database creation privileges and run the recovery tool.";
                run.UpdatedAtUtc = now;
                await db.SaveChangesAsync(ct);

                await audit.RecordAsync("BackupCreated", "BackupRun", run.Id.ToString(),
                    detailsRedacted: new { run.SizeBytes, run.BundleSha256 });
                await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.BackupCompleted, new { backupRunId = run.Id, run.Status, run.IsVerified, run.CompletedAtUtc }, ct);

                return Results.Created($"/api/v1/backups/{run.Id}", new
                {
                    run.Id,
                    run.Status,
                    run.SizeBytes,
                    run.BundleSha256,
                    run.IsVerified,
                    fileName = Path.GetFileName(run.DestinationPath),
                    run.CompletedAtUtc,
                    run.SummaryMessage
                });
            }
            catch (Exception ex)
            {
                run.Status = "Failed";
                run.CompletedAtUtc = DateTimeOffset.UtcNow;
                run.SummaryMessage = ex.Message;
                await db.SaveChangesAsync(CancellationToken.None);
                throw;
            }
        }).RequireAuthorization();

        // Me (identity + effective scopes)
        api.MapGet("/me", async (
            HttpRequest request,
            ICurrentUserContext current,
            OmegaSchoolDbContext db,
            IResourceAuthorizationService authz) =>
        {
            // JWT validation already checked the paired device. Avoid loading the roster on each heartbeat.
            if (request.Query["sessionOnly"] == "true") return Results.Ok(new { active = true });
            var school = await db.Schools.AsNoTracking().FirstOrDefaultAsync(s => s.Id == current.SchoolId);
            var studentIds = await authz.GetAuthorizedStudentIdsAsync();
            var sectionIds = await authz.GetAssignedSectionIdsAsync();
            return Results.Ok(new
            {
                userId = current.UserId,
                userName = current.UserName,
                schoolId = current.SchoolId,
                schoolName = school?.Name ?? "",
                board = school?.Board ?? "",
                defaultLanguage = school?.DefaultLanguage ?? "en",
                roles = current.Roles,
                authorizedStudentCount = studentIds.Count,
                assignedSectionIds = sectionIds,
                scopeHash = authz.ComputeScopeHash(current.Roles, studentIds, sectionIds)
            });
        }).RequireAuthorization();

        // Pairing QR token generation (admin only)
        api.MapPost("/pairing/tokens", async (
            CreatePairingTokenRequest req,
            ICurrentUserContext current,
            OmegaSchoolDbContext db,
            IConfiguration config,
            IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
            {
                throw DomainException.Forbidden();
            }

            var rawToken = CryptoHelpers.GenerateSecureToken(24);
            var endpoint = string.IsNullOrWhiteSpace(req.Endpoint)
                ? (config["Omega:AdvertisedEndpoint"] ?? "https://127.0.0.1:54800")
                : req.Endpoint.Trim();
            var certPin = config["Omega:CertPinSha256"] ?? "local-dev-pin";
            var expires = DateTimeOffset.UtcNow.AddMinutes(Math.Clamp(req.ValidMinutes, 1, 60));

            var pairing = new PairingToken
            {
                SchoolId = current.SchoolId,
                TokenHash = CryptoHelpers.Sha256Hex(rawToken),
                Endpoint = endpoint,
                CertPinSha256 = certPin,
                SuggestedLabel = req.SuggestedLabel,
                ExpiresAtUtc = expires,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.PairingTokens.Add(pairing);
            await db.SaveChangesAsync();

            var qrPayload = JsonSerializer.Serialize(new
            {
                v = 1,
                instanceId = current.SchoolId,
                endpoint,
                certPinSha256 = certPin,
                token = rawToken,
                expiresAtUtc = expires
            });

            using var qrGen = new QRCodeGenerator();
            using var qrData = qrGen.CreateQrCode(qrPayload, QRCodeGenerator.ECCLevel.M);
            var pngQr = new PngByteQRCode(qrData).GetGraphic(6);

            await audit.RecordAsync("PairingTokenCreated", "PairingToken", pairing.Id.ToString());
            return Results.Ok(new
            {
                pairingTokenId = pairing.Id,
                token = rawToken,
                qrPayload,
                qrPngBase64 = Convert.ToBase64String(pngQr),
                expiresAtUtc = expires
            });
        }).RequireAuthorization();

        // Single-use pairing token redemption
        api.MapPost("/pairing/redeem", async (
            RedeemPairingRequest req,
            OmegaSchoolDbContext db) =>
        {
            var hash = CryptoHelpers.Sha256Hex(req.Token.Trim());
            var token = await db.PairingTokens.FirstOrDefaultAsync(t => t.TokenHash == hash);
            if (token is null || !token.IsRedeemable)
            {
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Pairing token is invalid, expired, or already redeemed." }, statusCode: 401);
            }

            var device = new PairedDevice
            {
                SchoolId = token.SchoolId,
                DeviceName = req.DeviceName.Trim(),
                Platform = req.Platform.Trim(),
                AppVersion = req.AppVersion.Trim(),
                PairedAtUtc = DateTimeOffset.UtcNow,
                LastSeenAtUtc = DateTimeOffset.UtcNow
            };
            token.RedeemedAtUtc = DateTimeOffset.UtcNow;
            token.RedeemedDeviceId = device.Id;
            db.PairedDevices.Add(device);
            try
            {
                await db.SaveChangesAsync();
            }
            catch (DbUpdateConcurrencyException)
            {
                // The competing request redeemed the token. EF rolls back this device.
                return Results.Json(new { code = ErrorCodes.Unauthorized, message = "Pairing code already used. Request a new code." }, statusCode: 401);
            }

            return Results.Ok(new
            {
                deviceId = device.Id,
                schoolId = token.SchoolId,
                endpoint = token.Endpoint,
                certPinSha256 = token.CertPinSha256
            });
        }).AllowAnonymous().RequireRateLimiting("pairing");

        api.MapPost("/pairing/devices/{id:guid}/restore", async (
            Guid id, ICurrentUserContext current, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
                throw DomainException.Forbidden();

            var device = await db.PairedDevices.SingleOrDefaultAsync(d =>
                d.Id == id && d.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("PairedDevice", id);
            if (!device.IsActive)
            {
                device.RevokedAtUtc = null;
                device.RevokedReason = null;
                await db.SaveChangesAsync();
                await audit.RecordAsync("DeviceRestored", "PairedDevice", id.ToString());
            }
            return Results.Ok(new { restored = true, deviceId = id });
        }).RequireAuthorization();

        // Revoke paired device
        api.MapPost("/pairing/devices/{id:guid}/revoke", async (
            Guid id,
            ICurrentUserContext current,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
            {
                throw DomainException.Forbidden();
            }

            var dev = await db.PairedDevices.FirstOrDefaultAsync(d => d.Id == id && d.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("PairedDevice", id);
            dev.RevokedAtUtc = DateTimeOffset.UtcNow;
            dev.RevokedReason = "RevokedByAdmin";

            var sessions = await db.RefreshSessions
                .Where(s => s.DeviceId == id && s.RevokedAtUtc == null)
                .ToListAsync();
            foreach (var s in sessions)
            {
                s.RevokedAtUtc = DateTimeOffset.UtcNow;
                s.RevokedReason = "DeviceRevoked";
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("DeviceRevoked", "PairedDevice", id.ToString());
            return Results.Ok(new { revoked = true, deviceId = id });
        }).RequireAuthorization();

        api.MapGet("/pairing/devices", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal))
            {
                throw DomainException.Forbidden();
            }
            var devices = await db.PairedDevices.AsNoTracking()
                .Where(d => d.SchoolId == current.SchoolId)
                .OrderByDescending(d => d.PairedAtUtc)
                .ToListAsync();
            return Results.Ok(devices);
        }).RequireAuthorization();
    }
}
