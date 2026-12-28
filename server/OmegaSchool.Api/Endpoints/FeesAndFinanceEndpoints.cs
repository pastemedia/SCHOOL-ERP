using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Application.Common;
using OmegaSchool.Application.Finance;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Finance;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Persistence;
using QRCoder;

namespace OmegaSchool.Api.Endpoints;

public sealed record CreateFeeHeadRequest(string Code, string Name, Guid? IncomeAccountId = null);
public sealed record CreateFeePlanRequest(Guid AcademicYearId, Guid? GradeLevelId, string Name, string BillingFrequency, FeeRuleItemDto[] Rules);
public sealed record FeeRuleItemDto(Guid FeeHeadId, decimal Amount, int DueDayOfMonth = 10);
public sealed record RequestConcessionRequest(Guid StudentId, Guid EnrolmentId, Guid FeeHeadId, decimal? FlatAmount, decimal? Percentage, string Reason);
public sealed record RunInvoicesRequest(Guid AcademicYearId, Guid FeePlanId, string BillingPeriod, DateOnly DueDate, bool PreviewOnly = false);
public sealed record PaymentAllocationDto(Guid InvoiceId, decimal Amount);
public sealed record RecordPaymentRequest(Guid StudentId, PaymentMethod Method, decimal Amount, string? ExternalReference, string? IdempotencyKey, PaymentAllocationDto[] Allocations, Guid? CashSessionId = null, string? Notes = null);
public sealed record ReversePaymentRequest(string Reason);
public sealed record RequestRefundRequest(Guid PaymentId, decimal Amount, string Reason);
public sealed record OpenCashSessionRequest(decimal OpeningCash);
public sealed record CloseCashSessionRequest(decimal CountedCash, string? Notes = null);
public sealed record RunServiceInvoicesRequest(Guid AcademicYearId, string BillingPeriod, DateOnly DueDate, bool PreviewOnly = false);
public sealed record CreateAdHocInvoiceRequest(Guid StudentId, Guid AcademicYearId, Guid FeeHeadId, string BillingPeriod, decimal Amount, DateOnly DueDate, string? Description = null);
public sealed record UpsertGatewayConfigRequest(string Provider, string? MerchantId, string? UpiVpa, string? PayeeName, string? ApiSecret, string? WebhookSecret, bool IsEnabled = true, bool IsLiveMode = false);
public sealed record CreateOnlineOrderRequest(Guid StudentId, Guid InvoiceId, string Provider = "Razorpay", decimal? Amount = null);
public sealed record ReconcileOnlineOrderRequest(string ExternalReference, string? Notes = null);

public static class FeesAndFinanceEndpoints
{
    public static void MapFeesAndFinanceEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();
        var live = !app.Environment.IsEnvironment("Testing") && app.Configuration.GetValue<bool>("Omega:LivePayments");
        var sandbox = app.Environment.IsEnvironment("Testing") || app.Configuration.GetValue<bool>("Omega:PaymentSandbox");

        // Fee heads & plans
        api.MapGet("/fees/heads", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.FeeHeads.AsNoTracking().Where(h => h.SchoolId == current.SchoolId).OrderBy(h => h.Code).ToListAsync()));

        api.MapPost("/fees/heads", async (CreateFeeHeadRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();

            var incomeAccId = req.IncomeAccountId ?? (await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeIncome)).Id;
            var head = new FeeHead
            {
                SchoolId = current.SchoolId,
                Code = req.Code.Trim().ToUpperInvariant(),
                Name = req.Name.Trim(),
                IncomeAccountId = incomeAccId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.FeeHeads.Add(head);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/fees/heads/{head.Id}", head);
        });

        api.MapGet("/fees/plans", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
            Results.Ok(await db.FeePlans.AsNoTracking().Include(p => p.Rules).Where(p => p.SchoolId == current.SchoolId).ToListAsync()));

        api.MapPost("/fees/plans", async (CreateFeePlanRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)) throw DomainException.Forbidden();

            if (string.IsNullOrWhiteSpace(req.Name) || string.IsNullOrWhiteSpace(req.BillingFrequency) ||
                req.Rules is not { Length: > 0 } || req.Rules.Any(r => r is null || r.DueDayOfMonth is < 1 or > 28 ||
                    r.Amount <= 0 || decimal.Round(r.Amount, 2) != r.Amount))
                throw DomainException.Validation("Provide a plan name, billing frequency and valid fee rules.");
            var ids = req.Rules.Select(r => r.FeeHeadId).Distinct().ToArray();
            if (ids.Length != req.Rules.Length || await db.FeeHeads.CountAsync(h =>
                h.SchoolId == current.SchoolId && h.IsActive && ids.Contains(h.Id)) != ids.Length)
                throw DomainException.Validation("Choose distinct active fee heads in this school.");
            if (!await db.AcademicYears.AnyAsync(y => y.SchoolId == current.SchoolId && y.Id == req.AcademicYearId && !y.IsArchived) ||
                (req.GradeLevelId is Guid grade && !await db.GradeLevels.AnyAsync(g => g.SchoolId == current.SchoolId && g.Id == grade)))
                throw DomainException.Validation("Select an open year and a valid grade.");

            var plan = new FeePlan
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                GradeLevelId = req.GradeLevelId,
                Name = req.Name.Trim(),
                BillingFrequency = req.BillingFrequency.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            foreach (var r in req.Rules)
            {
                plan.Rules.Add(new FeeRule
                {
                    SchoolId = current.SchoolId,
                    FeePlanId = plan.Id,
                    FeeHeadId = r.FeeHeadId,
                    Amount = Money.Positive(r.Amount, "Fee rule amount").Amount,
                    DueDayOfMonth = Math.Clamp(r.DueDayOfMonth, 1, 28),
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
            }
            db.FeePlans.Add(plan);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/fees/plans/{plan.Id}", plan);
        });

        // Concessions with segregation of duties
        api.MapPost("/fees/concessions", async (RequestConcessionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();

            if (string.IsNullOrWhiteSpace(req.Reason) || req.FlatAmount.HasValue == req.Percentage.HasValue ||
                req.Percentage is <= 0 or > 100 || req.FlatAmount is <= 0 ||
                req.FlatAmount is decimal flat && flat != decimal.Round(flat, 2) ||
                req.Percentage is decimal rate && rate != decimal.Round(rate, 2) ||
                !await db.Enrolments.AnyAsync(e => e.SchoolId == current.SchoolId && e.StudentId == req.StudentId &&
                    e.Id == req.EnrolmentId && e.IsActive) ||
                !await db.FeeHeads.AnyAsync(h => h.SchoolId == current.SchoolId && h.Id == req.FeeHeadId && h.IsActive))
                throw DomainException.Validation("Choose a valid enrolment, fee head and either a positive amount or percentage up to 100.");
            var conc = new Concession
            {
                SchoolId = current.SchoolId,
                StudentId = req.StudentId,
                EnrolmentId = req.EnrolmentId,
                FeeHeadId = req.FeeHeadId,
                FlatAmount = req.FlatAmount is not null ? Money.Positive(req.FlatAmount.Value).Amount : null,
                Percentage = req.Percentage,
                Reason = req.Reason.Trim(),
                Status = ApprovalStatus.Pending,
                RequestedByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Concessions.Add(conc);
            await db.SaveChangesAsync();
            return Results.Created($"/api/v1/fees/concessions/{conc.Id}", conc);
        });

        api.MapPost("/fees/concessions/{id:guid}/approve", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            var conc = await db.Concessions.FirstOrDefaultAsync(c => c.Id == id && c.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Concession", id);
            authz.EnsureCanApproveFinance(conc.RequestedByUserId);
            if (conc.RequestedByUserId == current.UserId) throw DomainException.Forbidden();
            if (conc.Status != ApprovalStatus.Pending) throw DomainException.Conflict("Request already decided.");
            conc.Status = ApprovalStatus.Approved;
            conc.ApprovedByUserId = current.UserId;
            conc.DecidedAtUtc = DateTimeOffset.UtcNow;
            await db.SaveChangesAsync();
            await audit.RecordAsync("ConcessionApproved", "Concession", conc.Id.ToString(), reason: conc.Reason);
            return Results.Ok(conc);
        });

        api.MapGet("/fees/concessions", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
                throw DomainException.Forbidden();
            var list = await db.Concessions.AsNoTracking()
                .Where(c => c.SchoolId == current.SchoolId)
                .OrderByDescending(c => c.CreatedAtUtc)
                .Take(100)
                .ToListAsync();
            return Results.Ok(list);
        });

        // Invoices list (student/guardian scoped, strictly enforcing CanViewFinance)
        api.MapGet("/fees/invoices", async (Guid? studentId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            if (studentId is not null)
            {
                await authz.EnsureCanAccessStudentAsync(studentId.Value, requireFinance: true);
            }
            var allowedStudents = await authz.GetAuthorizedStudentIdsAsync();
            if (studentId is null
                && current.IsInRole(RoleNames.Guardian)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
            {
                var financeAllowedIds = (await db.StudentGuardians.AsNoTracking()
                    .Join(db.Guardians.AsNoTracking(), sg => sg.GuardianId, g => g.Id, (sg, g) => new { sg, g })
                    .Where(x => x.g.SchoolId == current.SchoolId
                                && x.g.UserId == current.UserId
                                && !x.sg.IsRevoked
                                && x.sg.IsVerified
                                && x.sg.CanViewFinance)
                    .Select(x => x.sg.StudentId)
                    .ToListAsync()).ToHashSet();

                if (current.IsInRole(RoleNames.Student))
                {
                    var ownIds = await db.Students.AsNoTracking()
                        .Where(s => s.SchoolId == current.SchoolId && s.UserId == current.UserId)
                        .Select(s => s.Id)
                        .ToListAsync();
                    financeAllowedIds.UnionWith(ownIds);
                }

                allowedStudents = financeAllowedIds;
            }
            var allowedList = allowedStudents.ToList();
            var q = db.Invoices.AsNoTracking()
                .Include(i => i.Lines)
                .Where(i => i.SchoolId == current.SchoolId && allowedList.Contains(i.StudentId));
            if (studentId is not null) q = q.Where(i => i.StudentId == studentId.Value);
            var list = await q.OrderByDescending(i => i.IssueDate).Take(200).ToListAsync();
            return Results.Ok(list.Select(i => new
            {
                i.Id, i.StudentId, i.EnrolmentId, i.InvoiceNumber, i.BillingPeriod,
                i.IssueDate, i.DueDate, i.TotalAmount, i.ConcessionAmount, i.PaidAmount,
                balanceAmount = i.BalanceAmount, i.Status, i.Lines
            }));
        });

        // Student-scoped payment receipts list (strictly requires finance authorization)
        api.MapGet("/students/{studentId:guid}/receipts", async (Guid studentId, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            await authz.EnsureCanAccessStudentAsync(studentId, requireFinance: true);
            var receipts = await db.Receipts.AsNoTracking()
                .Include(r => r.Payment)
                .Where(r => r.SchoolId == current.SchoolId && r.Payment != null && r.Payment.StudentId == studentId)
                .OrderByDescending(r => r.IssuedAtUtc)
                .Take(100)
                .Select(r => new
                {
                    id = r.Id,
                    paymentId = r.PaymentId,
                    receiptNumber = r.ReceiptNumber,
                    amount = r.Payment!.Amount,
                    method = r.Payment.Method.ToString(),
                    externalReference = r.Payment.ExternalReference,
                    issuedAtUtc = r.IssuedAtUtc,
                    isVoided = r.IsVoided,
                    printCount = r.PrintCount
                })
                .ToListAsync();
            return Results.Ok(receipts);
        });

        // Idempotent invoice run + double-entry DR Receivables / CR Fee Income
        api.MapPost("/fees/invoice-runs", async (
            RunInvoicesRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant))
                throw DomainException.Forbidden();

            var plan = await db.FeePlans.Include(p => p.Rules)
                .FirstOrDefaultAsync(p => p.Id == req.FeePlanId && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("FeePlan", req.FeePlanId);

            if (plan.AcademicYearId != req.AcademicYearId || !await db.AcademicYears.AnyAsync(y =>
                y.SchoolId == current.SchoolId && y.Id == req.AcademicYearId && !y.IsArchived))
                throw DomainException.Validation("The plan must belong to the selected open year.");
            if (!DateOnly.TryParseExact(req.BillingPeriod + "-01", "yyyy-MM-dd", System.Globalization.CultureInfo.InvariantCulture,
                System.Globalization.DateTimeStyles.None, out _))
                throw DomainException.Validation("Enter a billing period in YYYY-MM format.");

            await using var tx = await db.Database.BeginTransactionAsync();
            if (!req.PreviewOnly)
            {
                var batch = $"invoice:{current.SchoolId}:{req.BillingPeriod}";
                await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({batch}))");
            }
            var enrolmentsQuery = db.Enrolments.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.AcademicYearId == req.AcademicYearId && e.IsActive);
            if (plan.GradeLevelId is not null) enrolmentsQuery = enrolmentsQuery.Where(e => e.GradeLevelId == plan.GradeLevelId.Value);
            var enrolments = await enrolmentsQuery.Select(e => new { e.Id, e.StudentId }).ToListAsync();
            var enrolled = enrolmentsQuery.Select(e => e.Id);
            var billed = (await db.InvoiceLines.Where(l => l.SchoolId == current.SchoolId &&
                l.BillingPeriod == req.BillingPeriod && enrolled.Contains(l.EnrolmentId))
                .Select(l => new { l.EnrolmentId, l.FeeHeadId }).ToListAsync())
                .Select(l => (l.EnrolmentId, l.FeeHeadId)).ToHashSet();
            var concessions = (await db.Concessions.AsNoTracking().Where(c => c.SchoolId == current.SchoolId &&
                c.Status == ApprovalStatus.Approved && enrolled.Contains(c.EnrolmentId))
                .OrderByDescending(c => c.DecidedAtUtc).ThenBy(c => c.Id).ToListAsync())
                .ToLookup(c => (c.EnrolmentId, c.FeeHeadId));
            var period = req.PreviewOnly ? null : await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var receivables = req.PreviewOnly ? null : await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var incomeAcc = req.PreviewOnly ? null : await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeIncome);
            var feeHeads = await db.FeeHeads.Where(h => h.SchoolId == current.SchoolId).ToDictionaryAsync(h => h.Id);

            var createdInvoices = 0;
            decimal totalPosted = 0m;
            foreach (var e in enrolments)
            {
                var linesToAdd = new List<InvoiceLine>();
                foreach (var rule in plan.Rules)
                {
                    if (billed.Contains((e.Id, rule.FeeHeadId))) continue;
                    var concession = concessions[(e.Id, rule.FeeHeadId)].FirstOrDefault();
                    var concAmount = 0m;
                    if (concession is not null)
                    {
                        concAmount = concession.FlatAmount ?? decimal.Round(rule.Amount * (concession.Percentage ?? 0m) / 100m, 2, MidpointRounding.AwayFromZero);
                        concAmount = Math.Min(concAmount, rule.Amount);
                    }

                    linesToAdd.Add(new InvoiceLine
                    {
                        SchoolId = current.SchoolId,
                        EnrolmentId = e.Id,
                        FeeHeadId = rule.FeeHeadId,
                        BillingPeriod = req.BillingPeriod,
                        Description = $"{feeHeads[rule.FeeHeadId].Name} ({req.BillingPeriod})",
                        Amount = rule.Amount,
                        ConcessionAmount = concAmount,
                        CreatedBy = current.UserId,
                        UpdatedBy = current.UserId
                    });
                }

                if (linesToAdd.Count == 0) continue;
                if (req.PreviewOnly)
                {
                    createdInvoices++;
                    totalPosted += linesToAdd.Sum(line => line.Amount - line.ConcessionAmount);
                    continue;
                }

                var inv = new Invoice
                {
                    SchoolId = current.SchoolId,
                    AcademicYearId = req.AcademicYearId,
                    StudentId = e.StudentId,
                    EnrolmentId = e.Id,
                    InvoiceNumber = await numbering.NextAsync(current.SchoolId, "invoice"),
                    BillingPeriod = req.BillingPeriod,
                    IssueDate = await db.SchoolDateAsync(current.SchoolId),
                    DueDate = req.DueDate,
                    Status = InvoiceStatus.Issued,
                    Lines = linesToAdd,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                inv.RecalculateTotals();
                var netTotal = decimal.Round(inv.TotalAmount - inv.ConcessionAmount, 2, MidpointRounding.AwayFromZero);

                if (netTotal > 0m)
                {
                    var jrn = Journal.CreatePosted(
                        current.SchoolId,
                        period!,
                        await numbering.NextAsync(current.SchoolId, "journal"),
                        "Invoice",
                        inv.Id,
                        $"Invoice {inv.InvoiceNumber} ({req.BillingPeriod})",
                        current.UserId,
                        [
                            (receivables!.Id, netTotal, 0m, $"AR {inv.InvoiceNumber}"),
                            (incomeAcc!.Id, 0m, netTotal, $"Fee Income {inv.InvoiceNumber}")
                        ]);
                    db.Journals.Add(jrn);
                    inv.PostedJournalId = jrn.Id;
                    totalPosted += netTotal;
                }

                db.Invoices.Add(inv);
                createdInvoices++;
            }

            if (req.PreviewOnly)
                return Results.Ok(new { previewOnly = true, eligibleEnrolments = createdInvoices, estimatedTotal = totalPosted });
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("InvoiceRunCompleted", "FeePlan", plan.Id.ToString(), detailsRedacted: new { createdInvoices, totalPosted });
            return Results.Ok(new { createdInvoices, totalPosted });
        });

        // Record confirmed payment + allocation + sequential receipt + balanced journal
        api.MapPost("/payments", async (
            HttpContext http,
            RecordPaymentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit,
            IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();

            var idemKey = req.IdempotencyKey
                ?? http.Request.Headers["Idempotency-Key"].FirstOrDefault()
                ?? Guid.NewGuid().ToString("N");

            if (!Enum.IsDefined(req.Method) || string.IsNullOrWhiteSpace(idemKey) || idemKey.Length > 128 ||
                idemKey.StartsWith("pg:", StringComparison.OrdinalIgnoreCase))
                throw DomainException.Validation("Invalid payment method or payment reference.");
            if (req.Amount != decimal.Round(req.Amount, 2) || req.Allocations is not { Length: > 0 } ||
                req.Allocations.Any(a => a.Amount <= 0 || a.Amount != decimal.Round(a.Amount, 2)))
                throw DomainException.Validation("Payments and allocations require positive amounts in whole paise.");
            var paymentAmount = Money.Positive(req.Amount, "Payment amount").Amount;
            var allocSum = decimal.Round(req.Allocations.Sum(a => a.Amount), 2, MidpointRounding.AwayFromZero);
            if (allocSum != paymentAmount)
            {
                throw DomainException.Validation($"Allocation sum ({allocSum:F2}) must equal payment amount ({paymentAmount:F2}).");
            }

            await using var tx = await db.Database.BeginTransactionAsync();
            var paymentKey = $"{current.SchoolId}:{idemKey}";
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(7414, hashtext({paymentKey}))");
            var existingPay = await db.Payments.Include(p => p.Receipt).Include(p => p.Allocations)
                .FirstOrDefaultAsync(p => p.SchoolId == current.SchoolId && p.IdempotencyKey == idemKey);
            if (existingPay is not null)
            {
                var reference = string.IsNullOrWhiteSpace(req.ExternalReference) ? null : req.ExternalReference.Trim();
                if (existingPay.CreatedBy != current.UserId || existingPay.StudentId != req.StudentId ||
                    existingPay.Amount != req.Amount || existingPay.Method != req.Method ||
                    existingPay.CashSessionId != req.CashSessionId || existingPay.ExternalReference != reference ||
                    existingPay.Notes != req.Notes?.Trim() ||
                    !existingPay.Allocations.Select(x => (x.InvoiceId, x.AllocatedAmount)).Order()
                        .SequenceEqual(req.Allocations.Select(x => (x.InvoiceId, x.Amount)).Order()))
                    throw DomainException.Conflict("This reference was used for a different payment.");
                if (existingPay.IsReversed) throw DomainException.Conflict("This payment was reversed.");
                return Results.Ok(new
                {
                    paymentId = existingPay.Id,
                    existingPay.PaymentNumber,
                    receiptId = existingPay.Receipt?.Id,
                    receiptNumber = existingPay.Receipt?.ReceiptNumber,
                    amount = existingPay.Amount,
                    replayed = true
                });
            }

            if (req.CashSessionId is Guid drawer)
            {
                await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(7415, hashtext({drawer.ToString()}))");
                if (!await db.CashSessions.AnyAsync(session => session.SchoolId == current.SchoolId &&
                    session.Id == drawer && session.CashierUserId == current.UserId && session.Status == "Open" && session.ClosedAtUtc == null))
                    throw DomainException.Conflict("Select your own open cash session and refresh before posting.");
            }
            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var debitCode = req.Method == PaymentMethod.Cash ? DefaultAccountCodes.CashOnHand : DefaultAccountCodes.BankUpiClearing;
            var debitAccount = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == debitCode);
            var receivables = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);

            var payment = new Payment
            {
                SchoolId = current.SchoolId,
                StudentId = req.StudentId,
                CashSessionId = req.CashSessionId,
                PaymentNumber = await numbering.NextAsync(current.SchoolId, "payment"),
                Method = req.Method,
                Amount = paymentAmount,
                ExternalReference = string.IsNullOrWhiteSpace(req.ExternalReference) ? null : req.ExternalReference.Trim(),
                IdempotencyKey = idemKey,
                Notes = req.Notes?.Trim(),
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };

            var invoiceIds = req.Allocations.Select(a => a.InvoiceId).Distinct().Order().ToArray();
            foreach (var invoiceId in invoiceIds)
                await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({invoiceId.ToString()}))");
            var invoices = await db.Invoices.Where(i => invoiceIds.Contains(i.Id) &&
                i.SchoolId == current.SchoolId && i.StudentId == req.StudentId).ToDictionaryAsync(i => i.Id);
            foreach (var a in req.Allocations)
            {
                if (!invoices.TryGetValue(a.InvoiceId, out var inv)) throw DomainException.NotFound("Invoice", a.InvoiceId);
                inv.ApplyPayment(a.Amount);
                payment.Allocations.Add(new PaymentAllocation
                {
                    SchoolId = current.SchoolId,
                    PaymentId = payment.Id,
                    InvoiceId = inv.Id,
                    AllocatedAmount = Money.Positive(a.Amount).Amount,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                });
            }

            var jrn = Journal.CreatePosted(
                current.SchoolId,
                period,
                await numbering.NextAsync(current.SchoolId, "journal"),
                "Payment",
                payment.Id,
                $"Payment {payment.PaymentNumber} ({req.Method})",
                current.UserId,
                [
                    (debitAccount.Id, paymentAmount, 0m, $"{req.Method} received"),
                    (receivables.Id, 0m, paymentAmount, $"AR settled {payment.PaymentNumber}")
                ]);
            payment.PostedJournalId = jrn.Id;

            var receipt = new Receipt
            {
                SchoolId = current.SchoolId,
                PaymentId = payment.Id,
                ReceiptNumber = await numbering.NextAsync(current.SchoolId, "receipt"),
                IssuedAtUtc = DateTimeOffset.UtcNow,
                PrintCount = 0,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            payment.Receipt = receipt;

            db.Journals.Add(jrn);
            db.Payments.Add(payment);
            await db.SaveChangesAsync();
            await audit.RecordAsync("PaymentRecorded", "Payment", payment.Id.ToString(), detailsRedacted: new { payment.Amount, payment.Method, receipt.ReceiptNumber });
            await tx.CommitAsync();
            await hub.BroadcastSchoolEventAsync(current.SchoolId, SchoolHubEvents.PaymentRecorded, new { paymentId = payment.Id, receipt.ReceiptNumber, method = payment.Method.ToString(), occurredAtUtc = DateTimeOffset.UtcNow });
            return Results.Created($"/api/v1/payments/{payment.Id}", new
            {
                paymentId = payment.Id,
                payment.PaymentNumber,
                receiptId = receipt.Id,
                receipt.ReceiptNumber,
                journalId = jrn.Id,
                amount = payment.Amount
            });
        });

        api.MapGet("/fees/refunds", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Accountant, RoleNames.Principal, RoleNames.Cashier, RoleNames.Auditor))
                throw DomainException.Forbidden();
            return Results.Ok(await (from refund in db.Refunds
                join order in db.OnlinePaymentOrders on refund.PaymentId equals order.PaymentId
                where refund.SchoolId == current.SchoolId && order.SchoolId == current.SchoolId
                orderby refund.Status, refund.CreatedAtUtc descending
                select new { refund.Id, refund.Amount, refund.Reason, refund.RequestedByUserId,
                    refund.Status, refund.ProviderState, refund.ProviderRefundId, refund.ProviderUpdatedAtUtc, order.Provider, order.OrderNumber, order.ProviderPaymentId, refund.PaymentId }).Take(200).ToListAsync());
        });

        api.MapPost("/fees/refunds", async (RequestRefundRequest req, ICurrentUserContext current,
            IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Accountant, RoleNames.Principal, RoleNames.Cashier))
                throw DomainException.Forbidden();
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({req.PaymentId.ToString()}))");
            var order = await db.OnlinePaymentOrders.SingleOrDefaultAsync(o => o.SchoolId == current.SchoolId &&
                o.PaymentId == req.PaymentId && o.Status == OnlinePaymentStatus.Captured);
            if (order == null || req.Amount <= 0 || decimal.Round(req.Amount, 2) != req.Amount || string.IsNullOrWhiteSpace(req.Reason))
                throw DomainException.Validation("Select a captured payment, enter a positive refund in rupees and paise and supply a reason.");
            if (await db.Refunds.AnyAsync(r => r.PaymentId == req.PaymentId && r.SchoolId == current.SchoolId && r.Status == ApprovalStatus.Pending))
                throw DomainException.Conflict("This payment already has a pending refund.");
            var posted = await db.Refunds.Where(r => r.SchoolId == current.SchoolId && r.PaymentId == req.PaymentId &&
                r.Status == ApprovalStatus.Approved).SumAsync(r => r.Amount);
            if (posted + req.Amount > order.Amount) throw DomainException.Conflict("Amount exceeds remaining payment.");
            var refund = new Refund { SchoolId = current.SchoolId, StudentId = order.StudentId, Amount = req.Amount,
                PaymentId = req.PaymentId, Reason = req.Reason.Trim(), RequestedByUserId = current.UserId, CreatedBy = current.UserId };
            db.Refunds.Add(refund);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("RefundRequested", "Refund", refund.Id.ToString(), reason: refund.Reason);
            return Results.Ok(refund);
        });

        api.MapPost("/fees/refunds/{refundId:guid}/approve", async (Guid refundId, ReversePaymentRequest req,
            ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, INumberingService numbering, IAuditService audit) =>
        {
            var refund = await db.Refunds.SingleOrDefaultAsync(r => r.Id == refundId && r.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Refund", refundId);
            authz.EnsureCanApproveFinance(refund.RequestedByUserId);
            if (current.UserId == refund.RequestedByUserId) throw DomainException.Forbidden();
            return await ReverseAsync(refund.PaymentId, req, current, db, numbering, audit, refund);
        });

        api.MapPost("/payments/{id:guid}/reverse", async (Guid id, ReversePaymentRequest req,
            ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, INumberingService numbering, IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            return await ReverseAsync(id, req, current, db, numbering, audit, null);
        });

        static async Task<IResult> ReverseAsync(Guid id, ReversePaymentRequest req, ICurrentUserContext current,
            OmegaSchoolDbContext db, INumberingService numbering, IAuditService audit, Refund? refund)
        {
            if (string.IsNullOrWhiteSpace(req.Reason)) throw DomainException.Validation("Enter the reversal reason or confirmed refund reference.");
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({id.ToString()}))");
            var order = await db.OnlinePaymentOrders.SingleOrDefaultAsync(o => o.SchoolId == current.SchoolId && o.PaymentId == id);
            if (order is not null && refund is null) throw DomainException.Conflict("Use the separate online refund approval process.");
            var complete = true;
            if (refund is not null)
            {
                var previous = await db.Refunds.Where(r => r.SchoolId == current.SchoolId && r.PaymentId == id &&
                    r.Status == ApprovalStatus.Approved).SumAsync(r => r.Amount);
                await db.Entry(refund).ReloadAsync();
                if (refund.Status != ApprovalStatus.Pending || order?.Status != OnlinePaymentStatus.Captured || refund.Amount <= 0 || previous + refund.Amount > order.Amount)
                    throw DomainException.Conflict("This refund cannot be posted.");
                if (order.Provider == "Razorpay" && (refund.ProviderState != "Processed" ||
                    refund.ProviderRefundId != req.Reason.Trim()))
                    throw DomainException.Conflict("Wait for a signed processed refund and enter its matching reference.");
                if (order.Provider == "UpiIntent")
                {
                    refund.ProviderState = "Manually confirmed";
                    refund.ProviderRefundId = req.Reason.Trim();
                    refund.ProviderUpdatedAtUtc = DateTimeOffset.UtcNow;
                }
                complete = previous + refund.Amount == order.Amount;
                if (complete) order.Status = OnlinePaymentStatus.Refunded;
                order.UpdatedBy = current.UserId;
                refund.Status = ApprovalStatus.Approved;
                refund.ApprovedByUserId = current.UserId;
                refund.DecidedAtUtc = DateTimeOffset.UtcNow;
                refund.UpdatedBy = current.UserId;
            }
            var payment = await db.Payments.Include(p => p.Allocations).Include(p => p.Receipt)
                .FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Payment", id);
            if (payment.IsReversed) throw DomainException.Conflict("Payment has already been reversed.");

            var origJournal = await db.Journals.Include(j => j.Lines)
                .FirstOrDefaultAsync(j => j.Id == payment.PostedJournalId && j.SchoolId == current.SchoolId)
                ?? throw DomainException.Validation("Original payment journal not found.");

            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var number = await numbering.NextAsync(current.SchoolId, "journal");
            Journal reversal;
            if (refund != null && refund.Amount < payment.Amount)
            {
                if (payment.Allocations.Count != 1 || payment.Allocations.Single().AllocatedAmount != payment.Amount ||
                    origJournal.IsReversed || origJournal.Lines.Count != 2 ||
                    origJournal.Lines.Count(l => l.Debit == payment.Amount) != 1 ||
                    origJournal.Lines.Count(l => l.Credit == payment.Amount) != 1)
                    throw DomainException.Conflict("Review the original payment allocations before refunding.");
                reversal = Journal.CreatePosted(current.SchoolId, period, number, "PartialRefund", refund.Id,
                    $"Refund against {origJournal.JournalNumber}", current.UserId,
                    origJournal.Lines.Select(l => (l.AccountId, l.Credit > 0 ? refund.Amount : 0m,
                        l.Debit > 0 ? refund.Amount : 0m, (string?)req.Reason.Trim())));
                if (complete) origJournal.IsReversed = true;
            }
            else reversal = origJournal.CreateMirrorReversal(period, number, req.Reason.Trim(), current.UserId);
            db.Journals.Add(reversal);

            if (refund is not null) refund.PostedJournalId = reversal.Id;
            foreach (var alloc in payment.Allocations.OrderBy(a => a.InvoiceId))
            {
                await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({alloc.InvoiceId.ToString()}))");
                var inv = await db.Invoices.FirstAsync(i => i.Id == alloc.InvoiceId && i.SchoolId == current.SchoolId);
                inv.ReversePayment(refund?.Amount ?? alloc.AllocatedAmount);
            }

            if (complete)
            {
                payment.IsReversed = true;
                payment.ReversalJournalId = reversal.Id;
                payment.ReversalReason = req.Reason.Trim();
                if (payment.Receipt is not null)
                {
                    payment.Receipt.IsVoided = true;
                    payment.Receipt.VoidReason = req.Reason.Trim();
                }
            }

            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync(complete ? "PaymentReversed" : "PaymentPartiallyRefunded", "Payment", payment.Id.ToString(), reason: req.Reason);
            if (refund is not null) await audit.RecordAsync("RefundPosted", "Refund", refund.Id.ToString(), reason: req.Reason);
            return Results.Ok(new { payment.Id, payment.IsReversed, reversalJournalId = reversal.Id });
        }

        // Cash sessions & reconciliation
        api.MapPost("/finance/cash-sessions/open", async (OpenCashSessionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();

            await using var tx = await db.Database.BeginTransactionAsync();
            var key = $"{current.SchoolId}:{current.UserId}";
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(7416, hashtext({key}))");
            if (await db.CashSessions.AnyAsync(c => c.SchoolId == current.SchoolId && c.CashierUserId == current.UserId && c.Status == "Open"))
                throw DomainException.Conflict("Close your current cash session before opening another.");
            var session = new CashSession
            {
                SchoolId = current.SchoolId,
                CashierUserId = current.UserId,
                OpeningCash = Money.NonNegative(req.OpeningCash).Amount,
                Status = "Open",
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.CashSessions.Add(session);
            await db.SaveChangesAsync();
            await tx.CommitAsync();
            return Results.Created($"/api/v1/finance/cash-sessions/{session.Id}", session);
        });

        api.MapPost("/finance/cash-sessions/{id:guid}/close", async (Guid id, CloseCashSessionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();
            await using var tx = await db.Database.BeginTransactionAsync();
            await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(7415, hashtext({id.ToString()}))");
            var session = await db.CashSessions.FirstOrDefaultAsync(c => c.Id == id && c.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("CashSession", id);
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)
                && session.CashierUserId != current.UserId)
            {
                throw DomainException.Forbidden("Cashiers may only close their own cash session.");
            }
            if (session.Status == "Closed") throw DomainException.Conflict("Cash session is already closed.");

            var totals = await db.Payments.Where(p => p.SchoolId == current.SchoolId && p.CashSessionId == id && !p.IsReversed)
                .GroupBy(p => p.Method).Select(g => new { Method = g.Key, Total = g.Sum(p => p.Amount) })
                .ToDictionaryAsync(x => x.Method, x => x.Total);
            session.ExpectedCash = session.OpeningCash + totals.GetValueOrDefault(PaymentMethod.Cash);
            session.ExpectedUpi = totals.GetValueOrDefault(PaymentMethod.Upi);
            session.ExpectedBank = totals.GetValueOrDefault(PaymentMethod.BankTransfer) + totals.GetValueOrDefault(PaymentMethod.Cheque);
            session.CountedCash = Money.NonNegative(req.CountedCash).Amount;
            session.VarianceAmount = decimal.Round(session.CountedCash.Value - session.ExpectedCash, 2, MidpointRounding.AwayFromZero);
            session.ClosedAtUtc = DateTimeOffset.UtcNow;
            session.Status = "Closed";
            session.Notes = req.Notes;

            // Verify subledger receivables == GL receivables account net balance
            var subledgerTotal = await db.Invoices.Where(i => i.SchoolId == current.SchoolId && i.Status != InvoiceStatus.Voided)
                .SumAsync(i => i.TotalAmount - i.ConcessionAmount - i.PaidAmount);
            var arAccount = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var glArBalance = await db.JournalLines.Where(l => l.AccountId == arAccount.Id).SumAsync(l => l.Debit - l.Credit);

            var recon = new Reconciliation
            {
                SchoolId = current.SchoolId,
                CashSessionId = session.Id,
                SubledgerTotal = subledgerTotal,
                LedgerReceivablesTotal = glArBalance,
                Difference = subledgerTotal - glArBalance,
                IsBalanced = subledgerTotal == glArBalance,
                ReconciledByUserId = current.UserId,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.Reconciliations.Add(recon);
            await db.SaveChangesAsync();
            await audit.RecordAsync("CashSessionClosed", "CashSession", session.Id.ToString(), detailsRedacted: new { session.VarianceAmount, recon.IsBalanced });
            await tx.CommitAsync();
            return Results.Ok(new { session, reconciliation = recon });
        });

        // Trial balance & Ledger
        api.MapGet("/finance/trial-balance", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var accounts = await db.Accounts.AsNoTracking().Where(a => a.SchoolId == current.SchoolId).OrderBy(a => a.Code).ToListAsync();
            var sums = await db.JournalLines.AsNoTracking()
                .Where(l => l.SchoolId == current.SchoolId)
                .GroupBy(l => l.AccountId)
                .Select(g => new { AccountId = g.Key, Debit = g.Sum(x => x.Debit), Credit = g.Sum(x => x.Credit) })
                .ToDictionaryAsync(x => x.AccountId);

            var rows = accounts.Select(a =>
            {
                var d = sums.TryGetValue(a.Id, out var s) ? s.Debit : 0m;
                var c = sums.TryGetValue(a.Id, out var s2) ? s2.Credit : 0m;
                return new { a.Id, a.Code, a.Name, type = a.Type.ToString(), debit = d, credit = c, net = d - c };
            }).ToList();

            var totalDebit = rows.Sum(r => r.debit);
            var totalCredit = rows.Sum(r => r.credit);
            decimal Net(AccountType type) => rows.Where(r => r.type == type.ToString()).Sum(r => r.net);
            var income = -Net(AccountType.Income);
            var expenses = Net(AccountType.Expense);
            var assets = Net(AccountType.Asset);
            var liabilities = -Net(AccountType.Liability);
            var equity = -Net(AccountType.Equity);
            var surplus = income - expenses;
            var statements = new { income, expenses, surplus, assets, liabilities, equity,
                reconciles = assets == liabilities + equity + surplus };
            return Results.Ok(new { accounts = rows, totalDebit, totalCredit, isBalanced = totalDebit == totalCredit, statements });
        });

        api.MapGet("/finance/ledger", async (Guid? accountId, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var q = db.Journals.AsNoTracking().Include(j => j.Lines).Where(j => j.SchoolId == current.SchoolId);
            if (accountId is not null) q = q.Where(j => j.Lines.Any(l => l.AccountId == accountId.Value));
            return Results.Ok(await q.OrderByDescending(j => j.PostedAtUtc).Take(200).ToListAsync());
        });

        api.MapPost("/finance/fiscal-periods/open/{start:int}", async (int start, ICurrentUserContext current,
            IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            var today = await db.SchoolDateAsync(current.SchoolId);
            var year = today.Month >= 4 ? today.Year : today.Year - 1;
            if (start != year && start != year + 1) throw DomainException.Validation("Select the current or next financial year.");
            await using var tx = await db.Database.BeginTransactionAsync();
            await PeriodLock(db, current.SchoolId);
            var first = new DateOnly(start, 4, 1);
            var last = first.AddYears(1).AddDays(-1);
            if (await db.FiscalPeriods.AnyAsync(p => p.SchoolId == current.SchoolId && p.StartDate <= last && p.EndDate >= first))
                throw DomainException.Conflict("An existing fiscal period overlaps these dates.");
            var period = new FiscalPeriod { SchoolId = current.SchoolId, Name = $"FY {start}-{(start + 1) % 100:D2}",
                StartDate = first, EndDate = last, CreatedBy = current.UserId, UpdatedBy = current.UserId };
            db.FiscalPeriods.Add(period);
            await db.SaveChangesAsync();
            await audit.RecordAsync("FiscalPeriodOpened", "FiscalPeriod", period.Id.ToString());
            await tx.CommitAsync();
            return Results.Ok(period);
        });
        api.MapPost("/finance/fiscal-periods/{id:guid}/lock", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            await using var tx = await db.Database.BeginTransactionAsync();
            await PeriodLock(db, current.SchoolId);
            var period = await db.FiscalPeriods.FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("FiscalPeriod", id);
            period.IsLocked = true;
            period.LockedAtUtc = DateTimeOffset.UtcNow;
            period.LockedByUserId = current.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("FiscalPeriodLocked", "FiscalPeriod", id.ToString());
            await tx.CommitAsync();
            return Results.Ok(period);
        });

        api.MapGet("/finance/cash-sessions", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
                throw DomainException.Forbidden();
            var list = await db.CashSessions.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId)
                .OrderByDescending(s => s.CashierUserId == current.UserId && s.Status == "Open").ThenByDescending(s => s.OpenedAtUtc)
                .Take(50)
                .ToListAsync();
            return Results.Ok(list);
        });

        api.MapGet("/finance/fiscal-periods", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
                throw DomainException.Forbidden();
            var list = await db.FiscalPeriods.AsNoTracking()
                .Where(p => p.SchoolId == current.SchoolId)
                .OrderByDescending(p => p.StartDate)
                .ToListAsync();
            return Results.Ok(list);
        });

        // Assignment-scoped Hostel Fee billing (only actively allocated hostellers at their room's MonthlyFee)
        api.MapPost("/fees/hostel-invoice-runs", async (
            RunServiceInvoicesRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant))
                throw DomainException.Forbidden();

            var allocations = await db.HostelAllocations.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId && a.IsActive)
                .Join(
                    db.HostelRooms.AsNoTracking().Where(r => r.SchoolId == current.SchoolId && r.MonthlyFee > 0m),
                    a => a.RoomId,
                    r => r.Id,
                    (a, r) => new { a.StudentId, r.RoomNumber, r.MonthlyFee })
                .Join(
                    db.Enrolments.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.AcademicYearId == req.AcademicYearId && e.IsActive),
                    x => x.StudentId,
                    e => e.StudentId,
                    (x, e) => new { e.StudentId, EnrolmentId = e.Id, x.RoomNumber, x.MonthlyFee })
                .ToListAsync();

            if (req.PreviewOnly)
            {
                return Results.Ok(new
                {
                    previewOnly = true,
                    eligibleStudents = allocations.Count,
                    estimatedTotal = decimal.Round(allocations.Sum(a => a.MonthlyFee), 2, MidpointRounding.AwayFromZero)
                });
            }

            await using var tx = await db.Database.BeginTransactionAsync();
            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var receivables = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var incomeAcc = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeIncome);
            var hstHead = await EnsureFeeHeadAsync(db, current.SchoolId, current.UserId, "HST", "Hostel Fee");

            var createdInvoices = 0;
            decimal totalPosted = 0m;
            foreach (var item in allocations)
            {
                var exists = await db.InvoiceLines.AnyAsync(l =>
                    l.EnrolmentId == item.EnrolmentId && l.FeeHeadId == hstHead.Id && l.BillingPeriod == req.BillingPeriod);
                if (exists) continue;

                var concAmount = await ComputeConcessionAsync(db, item.EnrolmentId, hstHead.Id, item.MonthlyFee);
                var inv = new Invoice
                {
                    SchoolId = current.SchoolId,
                    AcademicYearId = req.AcademicYearId,
                    StudentId = item.StudentId,
                    EnrolmentId = item.EnrolmentId,
                    InvoiceNumber = await numbering.NextAsync(current.SchoolId, "invoice"),
                    BillingPeriod = req.BillingPeriod,
                    IssueDate = await db.SchoolDateAsync(current.SchoolId),
                    DueDate = req.DueDate,
                    Status = InvoiceStatus.Issued,
                    Lines =
                    [
                        new InvoiceLine
                        {
                            SchoolId = current.SchoolId,
                            EnrolmentId = item.EnrolmentId,
                            FeeHeadId = hstHead.Id,
                            BillingPeriod = req.BillingPeriod,
                            Description = $"Hostel Fee - Room {item.RoomNumber} ({req.BillingPeriod})",
                            Amount = item.MonthlyFee,
                            ConcessionAmount = concAmount,
                            CreatedBy = current.UserId,
                            UpdatedBy = current.UserId
                        }
                    ],
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                inv.RecalculateTotals();
                var netTotal = decimal.Round(inv.TotalAmount - inv.ConcessionAmount, 2, MidpointRounding.AwayFromZero);
                if (netTotal > 0m)
                {
                    var jrn = Journal.CreatePosted(
                        current.SchoolId,
                        period,
                        await numbering.NextAsync(current.SchoolId, "journal"),
                        "Invoice",
                        inv.Id,
                        $"Hostel Invoice {inv.InvoiceNumber} ({req.BillingPeriod})",
                        current.UserId,
                        [
                            (receivables.Id, netTotal, 0m, $"AR {inv.InvoiceNumber}"),
                            (incomeAcc.Id, 0m, netTotal, $"Hostel Fee Income {inv.InvoiceNumber}")
                        ]);
                    db.Journals.Add(jrn);
                    inv.PostedJournalId = jrn.Id;
                    totalPosted += netTotal;
                }
                db.Invoices.Add(inv);
                createdInvoices++;
            }

            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("HostelInvoiceRunCompleted", "FeeHead", hstHead.Id.ToString(), detailsRedacted: new { req.BillingPeriod, createdInvoices, totalPosted });
            return Results.Ok(new { createdInvoices, totalPosted, feeHeadId = hstHead.Id });
        });

        // Assignment-scoped School Van / Bus Fee billing (only actively assigned transport riders at their route's MonthlyFee)
        api.MapPost("/fees/transport-invoice-runs", async (
            RunServiceInvoicesRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant))
                throw DomainException.Forbidden();

            var assignments = await db.TransportAssignments.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId && a.IsActive)
                .Join(
                    db.TransportRoutes.AsNoTracking().Where(r => r.SchoolId == current.SchoolId && r.MonthlyFee > 0m),
                    a => a.RouteId,
                    r => r.Id,
                    (a, r) => new { a.StudentId, r.Code, r.Name, r.MonthlyFee })
                .Join(
                    db.Enrolments.AsNoTracking().Where(e => e.SchoolId == current.SchoolId && e.AcademicYearId == req.AcademicYearId && e.IsActive),
                    x => x.StudentId,
                    e => e.StudentId,
                    (x, e) => new { e.StudentId, EnrolmentId = e.Id, x.Code, x.Name, x.MonthlyFee })
                .ToListAsync();

            if (req.PreviewOnly)
            {
                return Results.Ok(new
                {
                    previewOnly = true,
                    eligibleStudents = assignments.Count,
                    estimatedTotal = decimal.Round(assignments.Sum(a => a.MonthlyFee), 2, MidpointRounding.AwayFromZero)
                });
            }

            await using var tx = await db.Database.BeginTransactionAsync();
            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var receivables = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var incomeAcc = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeIncome);
            var trnHead = await EnsureFeeHeadAsync(db, current.SchoolId, current.UserId, "TRN", "School Van / Bus Fee");

            var createdInvoices = 0;
            decimal totalPosted = 0m;
            foreach (var item in assignments)
            {
                var exists = await db.InvoiceLines.AnyAsync(l =>
                    l.EnrolmentId == item.EnrolmentId && l.FeeHeadId == trnHead.Id && l.BillingPeriod == req.BillingPeriod);
                if (exists) continue;

                var concAmount = await ComputeConcessionAsync(db, item.EnrolmentId, trnHead.Id, item.MonthlyFee);
                var inv = new Invoice
                {
                    SchoolId = current.SchoolId,
                    AcademicYearId = req.AcademicYearId,
                    StudentId = item.StudentId,
                    EnrolmentId = item.EnrolmentId,
                    InvoiceNumber = await numbering.NextAsync(current.SchoolId, "invoice"),
                    BillingPeriod = req.BillingPeriod,
                    IssueDate = await db.SchoolDateAsync(current.SchoolId),
                    DueDate = req.DueDate,
                    Status = InvoiceStatus.Issued,
                    Lines =
                    [
                        new InvoiceLine
                        {
                            SchoolId = current.SchoolId,
                            EnrolmentId = item.EnrolmentId,
                            FeeHeadId = trnHead.Id,
                            BillingPeriod = req.BillingPeriod,
                            Description = $"Transport Fee - {item.Code} ({item.Name}) ({req.BillingPeriod})",
                            Amount = item.MonthlyFee,
                            ConcessionAmount = concAmount,
                            CreatedBy = current.UserId,
                            UpdatedBy = current.UserId
                        }
                    ],
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                inv.RecalculateTotals();
                var netTotal = decimal.Round(inv.TotalAmount - inv.ConcessionAmount, 2, MidpointRounding.AwayFromZero);
                if (netTotal > 0m)
                {
                    var jrn = Journal.CreatePosted(
                        current.SchoolId,
                        period,
                        await numbering.NextAsync(current.SchoolId, "journal"),
                        "Invoice",
                        inv.Id,
                        $"Transport Invoice {inv.InvoiceNumber} ({req.BillingPeriod})",
                        current.UserId,
                        [
                            (receivables.Id, netTotal, 0m, $"AR {inv.InvoiceNumber}"),
                            (incomeAcc.Id, 0m, netTotal, $"Transport Fee Income {inv.InvoiceNumber}")
                        ]);
                    db.Journals.Add(jrn);
                    inv.PostedJournalId = jrn.Id;
                    totalPosted += netTotal;
                }
                db.Invoices.Add(inv);
                createdInvoices++;
            }

            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("TransportInvoiceRunCompleted", "FeeHead", trnHead.Id.ToString(), detailsRedacted: new { req.BillingPeriod, createdInvoices, totalPosted });
            return Results.Ok(new { createdInvoices, totalPosted, feeHeadId = trnHead.Id });
        });

        // Per-student ad-hoc invoice (e.g., mid-year Admission Fee, lost book fine, exam re-test fee)
        api.MapPost("/fees/invoices/ad-hoc", async (
            CreateAdHocInvoiceRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant))
                throw DomainException.Forbidden();

            var amount = Money.Positive(req.Amount, "Amount").Amount;
            var billingPeriod = req.BillingPeriod.Trim();
            if (string.IsNullOrWhiteSpace(billingPeriod))
                throw DomainException.Validation("BillingPeriod is required.");

            var enrolment = await db.Enrolments.AsNoTracking()
                .FirstOrDefaultAsync(e => e.SchoolId == current.SchoolId && e.StudentId == req.StudentId && e.AcademicYearId == req.AcademicYearId && e.IsActive)
                ?? throw DomainException.NotFound("ActiveEnrolment", req.StudentId);
            var feeHead = await db.FeeHeads.AsNoTracking()
                .FirstOrDefaultAsync(h => h.Id == req.FeeHeadId && h.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("FeeHead", req.FeeHeadId);

            var duplicate = await db.InvoiceLines.AnyAsync(l =>
                l.EnrolmentId == enrolment.Id && l.FeeHeadId == feeHead.Id && l.BillingPeriod == billingPeriod);
            if (duplicate)
            {
                throw DomainException.Conflict($"An invoice line for '{feeHead.Name}' in period '{billingPeriod}' already exists for this student.");
            }

            await using var tx = await db.Database.BeginTransactionAsync();
            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var receivables = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var incomeAcc = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeIncome);

            var desc = string.IsNullOrWhiteSpace(req.Description)
                ? $"{feeHead.Name} ({billingPeriod})"
                : req.Description.Trim();

            var inv = new Invoice
            {
                SchoolId = current.SchoolId,
                AcademicYearId = req.AcademicYearId,
                StudentId = req.StudentId,
                EnrolmentId = enrolment.Id,
                InvoiceNumber = await numbering.NextAsync(current.SchoolId, "invoice"),
                BillingPeriod = billingPeriod,
                IssueDate = await db.SchoolDateAsync(current.SchoolId),
                DueDate = req.DueDate,
                Status = InvoiceStatus.Issued,
                Lines =
                [
                    new InvoiceLine
                    {
                        SchoolId = current.SchoolId,
                        EnrolmentId = enrolment.Id,
                        FeeHeadId = feeHead.Id,
                        BillingPeriod = billingPeriod,
                        Description = desc,
                        Amount = amount,
                        ConcessionAmount = 0m,
                        CreatedBy = current.UserId,
                        UpdatedBy = current.UserId
                    }
                ],
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            inv.RecalculateTotals();
            var jrn = Journal.CreatePosted(
                current.SchoolId,
                period,
                await numbering.NextAsync(current.SchoolId, "journal"),
                "Invoice",
                inv.Id,
                $"Ad-hoc Invoice {inv.InvoiceNumber} ({billingPeriod})",
                current.UserId,
                [
                    (receivables.Id, amount, 0m, $"AR {inv.InvoiceNumber}"),
                    (incomeAcc.Id, 0m, amount, $"{feeHead.Name} {inv.InvoiceNumber}")
                ]);
            db.Journals.Add(jrn);
            inv.PostedJournalId = jrn.Id;
            db.Invoices.Add(inv);

            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("AdHocInvoiceCreated", "Invoice", inv.Id.ToString(), detailsRedacted: new { inv.InvoiceNumber, feeHead.Code, billingPeriod, amount });
            return Results.Created($"/api/v1/fees/invoices/{inv.Id}", new
            {
                inv.Id,
                inv.InvoiceNumber,
                inv.StudentId,
                inv.BillingPeriod,
                inv.TotalAmount,
                inv.ConcessionAmount,
                inv.PaidAmount,
                balanceAmount = inv.BalanceAmount,
                status = inv.Status.ToString()
            });
        });

        // ---- Milestone 12: Tally Prime / Tally.ERP 9 XML Export ----
        api.MapGet("/finance/exports/tally-xml", async (
            DateOnly? fromDate,
            DateOnly? toDate,
            ICurrentUserContext current,
            OmegaSchoolDbContext db,
            IAuditService audit) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var school = await db.Schools.AsNoTracking().FirstOrDefaultAsync(s => s.Id == current.SchoolId);
            var accounts = await db.Accounts.AsNoTracking()
                .Where(a => a.SchoolId == current.SchoolId)
                .OrderBy(a => a.Code)
                .Select(a => new TallyAccountRecord(a.Id, a.Code, a.Name, a.Type))
                .ToListAsync();

            var jq = db.Journals.AsNoTracking()
                .Include(j => j.Lines)
                .Where(j => j.SchoolId == current.SchoolId);
            if (fromDate is not null)
            {
                var startUtc = new DateTimeOffset(fromDate.Value.ToDateTime(TimeOnly.MinValue), TimeSpan.Zero);
                jq = jq.Where(j => j.PostedAtUtc >= startUtc);
            }
            if (toDate is not null)
            {
                var endUtc = new DateTimeOffset(toDate.Value.ToDateTime(TimeOnly.MaxValue), TimeSpan.Zero);
                jq = jq.Where(j => j.PostedAtUtc <= endUtc);
            }

            var journals = await jq.OrderBy(j => j.PostedAtUtc).Take(5000).ToListAsync();
            var records = journals
                .Select(j => new TallyJournalRecord(
                    j.Id,
                    j.JournalNumber,
                    j.SourceType,
                    j.Description,
                    j.PostedAtUtc,
                    j.Lines.Select(l => new TallyJournalLineRecord(l.AccountId, l.Debit, l.Credit, l.Memo)).ToList()))
                .ToList();

            var xml = TallyXmlExporter.BuildXml(school?.Name ?? "Omega School", accounts, records);
            var fileName = $"TallyExport-{DateTime.UtcNow:yyyyMMdd}.xml";
            await audit.RecordAsync("TallyXmlExported", "Journal", current.SchoolId.ToString(), detailsRedacted: new { journalCount = records.Count, fromDate, toDate });
            return Results.File(Encoding.UTF8.GetBytes(xml), "application/xml; charset=utf-8", fileName);
        });

        // ---- Milestone 12: Online Payment Gateway Config (secrets encrypted at rest, never returned) ----
        api.MapGet("/fees/gateway-config", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var configs = await db.PaymentGatewayConfigs.AsNoTracking()
                .Where(c => c.SchoolId == current.SchoolId)
                .OrderBy(c => c.Provider)
                .Select(c => new
                {
                    c.Id,
                    c.Provider,
                    c.MerchantId,
                    c.UpiVpa,
                    c.PayeeName,
                    c.IsEnabled,
                    c.IsLiveMode,
                    hasApiSecret = !string.IsNullOrEmpty(c.EncryptedApiSecret),
                    hasWebhookSecret = !string.IsNullOrEmpty(c.EncryptedWebhookSecret),
                    c.UpdatedAtUtc
                })
                .ToListAsync();
            return Results.Ok(configs);
        });

        api.MapPut("/fees/gateway-config", async (
            UpsertGatewayConfigRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            ISecretProtector protector,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant))
                throw DomainException.Forbidden();

            var provider = string.IsNullOrWhiteSpace(req.Provider) ? "Razorpay" : req.Provider.Trim();
            if (provider is not ("Razorpay" or "UpiIntent"))
                throw DomainException.Validation("Supported providers are 'Razorpay' and 'UpiIntent'.");

            if (provider == "Razorpay" && req.IsEnabled && req.IsLiveMode &&
                (!live || sandbox || req.MerchantId?.StartsWith("rzp_live_", StringComparison.Ordinal) != true))
                throw DomainException.Validation("Live payments require an isolated live server and a live key.");
            var cfg = await db.PaymentGatewayConfigs
                .FirstOrDefaultAsync(c => c.SchoolId == current.SchoolId && c.Provider == provider);
            if (cfg is null)
            {
                cfg = new PaymentGatewayConfig
                {
                    SchoolId = current.SchoolId,
                    Provider = provider,
                    CreatedBy = current.UserId,
                    UpdatedBy = current.UserId
                };
                db.PaymentGatewayConfigs.Add(cfg);
            }

            if (provider == "Razorpay" && cfg.IsLiveMode != req.IsLiveMode)
            {
                if (await db.OnlinePaymentOrders.AnyAsync(o => o.SchoolId == current.SchoolId && o.Provider == "Razorpay"))
                    throw DomainException.Conflict("Do not mix sandbox and live payment history.");
                cfg.EncryptedApiSecret = null;
                cfg.EncryptedWebhookSecret = null;
            }
            cfg.MerchantId = string.IsNullOrWhiteSpace(req.MerchantId) ? null : req.MerchantId.Trim();
            cfg.UpiVpa = string.IsNullOrWhiteSpace(req.UpiVpa) ? null : req.UpiVpa.Trim();
            cfg.PayeeName = string.IsNullOrWhiteSpace(req.PayeeName) ? null : req.PayeeName.Trim();
            cfg.IsEnabled = req.IsEnabled;
            cfg.IsLiveMode = req.IsLiveMode;
            cfg.UpdatedBy = current.UserId;
            if (!string.IsNullOrWhiteSpace(req.ApiSecret))
            {
                cfg.EncryptedApiSecret = protector.Protect(req.ApiSecret.Trim());
            }
            if (!string.IsNullOrWhiteSpace(req.WebhookSecret))
            {
                cfg.EncryptedWebhookSecret = protector.Protect(req.WebhookSecret.Trim());
            }

            await db.SaveChangesAsync();
            await audit.RecordAsync("PaymentGatewayConfigured", "PaymentGatewayConfig", cfg.Id.ToString(), detailsRedacted: new { cfg.Provider, cfg.IsEnabled, cfg.IsLiveMode, hasUpiVpa = cfg.UpiVpa is not null });
            return Results.Ok(new
            {
                cfg.Id,
                cfg.Provider,
                cfg.MerchantId,
                cfg.UpiVpa,
                cfg.PayeeName,
                cfg.IsEnabled,
                cfg.IsLiveMode,
                hasApiSecret = !string.IsNullOrEmpty(cfg.EncryptedApiSecret),
                hasWebhookSecret = !string.IsNullOrEmpty(cfg.EncryptedWebhookSecret)
            });
        });

        // ---- Milestone 12: Online Payment Orders (UPI Intent + Razorpay Order Creation) ----
        api.MapPost("/fees/online-orders", async (
            CreateOnlineOrderRequest req,
            RazorpayOrders gateway,
            CancellationToken ct,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(
                RoleNames.SchoolAdmin,
                RoleNames.Principal,
                RoleNames.Accountant,
                RoleNames.Cashier,
                RoleNames.Guardian,
                RoleNames.Student))
            {
                throw DomainException.Forbidden();
            }

            await authz.EnsureCanAccessStudentAsync(req.StudentId, requireFinance: true);

            var inv = await db.Invoices.FirstOrDefaultAsync(i => i.Id == req.InvoiceId && i.SchoolId == current.SchoolId && i.StudentId == req.StudentId)
                ?? throw DomainException.NotFound("Invoice", req.InvoiceId);
            if (inv.Status is InvoiceStatus.Paid or InvoiceStatus.Voided || inv.BalanceAmount <= 0m)
                throw DomainException.Conflict("Invoice has no open balance to pay online.");

            if (req.Amount is decimal requested && requested != decimal.Round(requested, 2))
                throw DomainException.Validation("Enter a payment in whole paise.");
            var amount = req.Amount is null ? inv.BalanceAmount : Money.Positive(req.Amount.Value, "Order amount").Amount;
            if (amount > inv.BalanceAmount)
                throw DomainException.Validation($"Order amount ({amount:F2}) exceeds invoice balance ({inv.BalanceAmount:F2}).");

            var provider = string.IsNullOrWhiteSpace(req.Provider) ? "Razorpay" : req.Provider.Trim();
            if (provider is not ("Razorpay" or "UpiIntent"))
                throw DomainException.Validation("Supported providers are 'Razorpay' and 'UpiIntent'.");

            var school = await db.Schools.AsNoTracking().FirstAsync(s => s.Id == current.SchoolId);
            var cfg = await db.PaymentGatewayConfigs.AsNoTracking()
                .FirstOrDefaultAsync(c => c.SchoolId == current.SchoolId && c.Provider == provider && c.IsEnabled);

            if (cfg is null) throw DomainException.Validation("Enable this payment provider first.");
            if (provider == "Razorpay" && (live == sandbox || cfg.IsLiveMode != live)) throw DomainException.Validation("Enable exactly one matching payment mode on the school server.");
            var upiVpa = provider == "UpiIntent" ? cfg.UpiVpa : null;
            if (provider == "UpiIntent" && string.IsNullOrWhiteSpace(upiVpa))
                throw DomainException.Validation("Configure the school UPI address first.");
            var payeeName = cfg.PayeeName ?? school.Name;
            var orderNumber = await numbering.NextAsync(current.SchoolId, "pgorder");
            var providerId = provider == "Razorpay" ? await gateway.CreateAsync(cfg, amount, orderNumber, ct) : orderNumber;
            var upiUri = string.IsNullOrWhiteSpace(upiVpa)
                ? null
                : PaymentGatewayHelpers.BuildUpiIntentUri(upiVpa, payeeName, orderNumber, amount, $"Fee {inv.InvoiceNumber}");

            string? qrDataUri = null;
            if (!string.IsNullOrWhiteSpace(upiUri))
            {
                using var qrGen = new QRCodeGenerator();
                using var qrData = qrGen.CreateQrCode(upiUri, QRCodeGenerator.ECCLevel.M);
                var qrPng = new PngByteQRCode(qrData).GetGraphic(4);
                qrDataUri = $"data:image/png;base64,{Convert.ToBase64String(qrPng)}";
            }

            var order = new OnlinePaymentOrder
            {
                SchoolId = current.SchoolId,
                StudentId = req.StudentId,
                InvoiceId = inv.Id,
                Provider = provider,
                OrderNumber = orderNumber,
                ProviderOrderId = providerId,
                Amount = amount,
                Currency = "INR",
                Status = OnlinePaymentStatus.Created,
                UpiIntentUri = upiUri,
                CreatedBy = current.UserId,
                UpdatedBy = current.UserId
            };
            db.OnlinePaymentOrders.Add(order);
            await db.SaveChangesAsync();
            await audit.RecordAsync("OnlineOrderCreated", "OnlinePaymentOrder", order.Id.ToString(), detailsRedacted: new { order.OrderNumber, order.Provider, order.Amount, inv.InvoiceNumber });

            return Results.Created($"/api/v1/fees/online-orders/{order.Id}", new
            {
                order.Id,
                order.OrderNumber,
                order.ProviderOrderId,
                cfg.IsLiveMode,
                order.Provider,
                order.StudentId,
                order.InvoiceId,
                invoiceNumber = inv.InvoiceNumber,
                order.Amount,
                order.Currency,
                status = order.Status.ToString(),
                order.UpiIntentUri,
                qrCodeDataUri = qrDataUri,
                order.CreatedAtUtc
            });
        });

        api.MapPost("/fees/online-orders/{id:guid}/verify", async (Guid id, ICurrentUserContext current,
            OmegaSchoolDbContext db, RazorpayOrders gateway, IAuditService audit, CancellationToken ct) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Accountant, RoleNames.Principal) ||
                current.IsInRole(RoleNames.Auditor)) throw DomainException.Forbidden();
            var order = await db.OnlinePaymentOrders.AsNoTracking().SingleOrDefaultAsync(o =>
                o.Id == id && o.SchoolId == current.SchoolId && o.Provider == "Razorpay", ct);
            if (order?.PaymentId == null || order.Status is not (OnlinePaymentStatus.Captured or OnlinePaymentStatus.Refunded))
                throw DomainException.Validation("Select a reconciled Razorpay payment.");
            var cfg = await db.PaymentGatewayConfigs.AsNoTracking().SingleOrDefaultAsync(c =>
                c.SchoolId == current.SchoolId && c.Provider == "Razorpay" && c.IsEnabled, ct);
            if (live == sandbox || cfg == null || cfg.IsLiveMode != live)
                throw DomainException.Validation("Enable exactly one matching payment mode.");
            var refunds = await db.Refunds.Where(r => r.SchoolId == current.SchoolId && r.PaymentId == order.PaymentId &&
                r.Status == ApprovalStatus.Approved).SumAsync(r => r.Amount, ct);
            var matches = await gateway.VerifyAsync(cfg, order, refunds, ct);
            await audit.RecordAsync(matches ? "ProviderPaymentMatched" : "ProviderPaymentMismatch",
                "OnlinePaymentOrder", id.ToString(), detailsRedacted: new { live, matches });
            return Results.Ok(new { matches, mode = live ? "Live" : "Sandbox", checkedAtUtc = DateTimeOffset.UtcNow });
        });

        api.MapGet("/fees/online-orders", async (
            Guid? studentId,
            string? status,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db) =>
        {
            if (studentId is not null)
            {
                await authz.EnsureCanAccessStudentAsync(studentId.Value, requireFinance: true);
            }
            var allowedStudents = await authz.GetAuthorizedStudentIdsAsync();
            if (studentId is null
                && current.IsInRole(RoleNames.Guardian)
                && !current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
            {
                var financeAllowedIds = (await db.StudentGuardians.AsNoTracking()
                    .Join(db.Guardians.AsNoTracking(), sg => sg.GuardianId, g => g.Id, (sg, g) => new { sg, g })
                    .Where(x => x.g.SchoolId == current.SchoolId
                                && x.g.UserId == current.UserId
                                && !x.sg.IsRevoked
                                && x.sg.IsVerified
                                && x.sg.CanViewFinance)
                    .Select(x => x.sg.StudentId)
                    .ToListAsync()).ToHashSet();
                allowedStudents = financeAllowedIds;
            }
            var allowedList = allowedStudents.ToList();
            var q = db.OnlinePaymentOrders.AsNoTracking()
                .Where(o => o.SchoolId == current.SchoolId && allowedList.Contains(o.StudentId));
            if (studentId is not null) q = q.Where(o => o.StudentId == studentId.Value);
            if (!string.IsNullOrWhiteSpace(status) && Enum.TryParse<OnlinePaymentStatus>(status.Trim(), ignoreCase: true, out var parsedSt))
            {
                q = q.Where(o => o.Status == parsedSt);
            }
            var orders = await q.OrderByDescending(o => o.CreatedAtUtc).Take(200).ToListAsync();
            var paymentIds = orders.Where(o => o.PaymentId != null).Select(o => o.PaymentId!.Value).ToArray();
            var refunds = await db.Refunds.Where(r => r.SchoolId == current.SchoolId && paymentIds.Contains(r.PaymentId) &&
                r.Status == ApprovalStatus.Approved).GroupBy(r => r.PaymentId)
                .Select(g => new { id = g.Key, amount = g.Sum(r => r.Amount) }).ToDictionaryAsync(x => x.id, x => x.amount);
            return Results.Ok(orders.Select(o => new
            {
                refundableAmount = o.Status == OnlinePaymentStatus.Captured && o.PaymentId.HasValue
                    ? o.Amount - refunds.GetValueOrDefault(o.PaymentId.Value) : 0m,
                o.Id,
                o.OrderNumber,
                o.ProviderOrderId,
                o.ProviderPaymentId,
                o.Provider,
                o.StudentId,
                o.InvoiceId,
                o.Amount,
                o.Currency,
                status = o.Status.ToString(),
                o.UpiIntentUri,
                o.PaymentId,
                o.ReceiptId,
                o.ReconciledAtUtc,
                o.FailureReason,
                o.CreatedAtUtc
            }));
        });

        // Manual UTR / bank statement reconciliation for online payment orders
        api.MapPost("/fees/online-orders/{id:guid}/reconcile", async (
            Guid id,
            ReconcileOnlineOrderRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit,
            IHubContext<SchoolHub> hub) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();
            if (string.IsNullOrWhiteSpace(req.ExternalReference))
                throw DomainException.Validation("ExternalReference (UTR / transaction ID) is required.");

            var order = await db.OnlinePaymentOrders.FirstOrDefaultAsync(o => o.Id == id && o.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("OnlinePaymentOrder", id);

            if (order.Provider != "UpiIntent") throw DomainException.Validation("Razorpay requires a signed capture.");
            if (order.Status == OnlinePaymentStatus.Captured && order.PaymentId is not null)
            {
                return Results.Ok(new
                {
                    status = "already_reconciled",
                    order.Id,
                    order.OrderNumber,
                    order.PaymentId,
                    order.ReceiptId,
                    order.ProviderPaymentId
                });
            }

            var result = await PostOnlinePaymentSettlementAsync(
                db, numbering, hub, order, req.ExternalReference.Trim(), current.UserId, rawEventId: null, notes: req.Notes);
            await audit.RecordAsync("OnlineOrderReconciled", "OnlinePaymentOrder", order.Id.ToString(), detailsRedacted: new { order.OrderNumber, req.ExternalReference, result.ReceiptNumber, result.Amount });
            return Results.Ok(result);
        });

        // Anonymous HMAC-SHA256 signed Razorpay webhook (NOT inside RequireAuthorization group!)
        app.MapPost("/api/v1/fees/webhooks/razorpay", async (
            HttpContext http,
            OmegaSchoolDbContext db,
            ISecretProtector protector,
            INumberingService numbering,
            IHubContext<SchoolHub> hub) =>
        {
            const int maxWebhookBytes = 256 * 1024;
            using var ms = new MemoryStream();
            var buf = new byte[16384];
            int read;
            long total = 0;
            while ((read = await http.Request.Body.ReadAsync(buf)) > 0)
            {
                total += read;
                if (total > maxWebhookBytes)
                {
                    return Results.StatusCode(StatusCodes.Status413PayloadTooLarge);
                }
                ms.Write(buf, 0, read);
            }
            var rawBody = Encoding.UTF8.GetString(ms.ToArray());
            if (string.IsNullOrWhiteSpace(rawBody))
            {
                return Results.BadRequest(new { error = "Empty webhook payload." });
            }

            JsonDocument doc;
            try
            {
                doc = JsonDocument.Parse(rawBody);
            }
            catch (JsonException)
            {
                return Results.BadRequest(new { error = "Invalid JSON payload." });
            }

            using (doc)
            {
                var root = doc.RootElement;
                var eventType = root.TryGetProperty("event", out var evProp) ? evProp.GetString() ?? "" : "";
                var isRefund = eventType is "refund.created" or "refund.processed" or "refund.failed";
                if (!root.TryGetProperty("payload", out var payloadProp)
                    || !payloadProp.TryGetProperty(isRefund ? "refund" : "payment", out var payWrap)
                    || !payWrap.TryGetProperty("entity", out var entity))
                    return Results.BadRequest(new { error = "Missing provider entity." });

                var providerPaymentId = entity.TryGetProperty(isRefund ? "payment_id" : "id", out var pidProp) ? pidProp.GetString() ?? "" : "";
                var providerOrderId = entity.TryGetProperty("order_id", out var oidProp) ? oidProp.GetString() : null;
                if (string.IsNullOrWhiteSpace(providerPaymentId) || (!isRefund && string.IsNullOrWhiteSpace(providerOrderId)))
                    return Results.BadRequest();
                var order = await db.OnlinePaymentOrders.SingleOrDefaultAsync(o =>
                    o.Provider == "Razorpay" && (isRefund ? o.ProviderPaymentId == providerPaymentId : o.ProviderOrderId == providerOrderId));
                if (order is null)
                {
                    return Results.NotFound(new { error = "Matching online payment order not found." });
                }

                var cfg = await db.PaymentGatewayConfigs.AsNoTracking()
                    .FirstOrDefaultAsync(c => c.SchoolId == order.SchoolId && c.Provider == "Razorpay" && c.IsEnabled);
                if (live == sandbox || cfg is null || cfg.IsLiveMode != live || string.IsNullOrEmpty(cfg.EncryptedWebhookSecret))
                {
                    return Results.Unauthorized();
                }

                string webhookSecret;
                try
                {
                    webhookSecret = protector.Unprotect(cfg.EncryptedWebhookSecret);
                }
                catch
                {
                    return Results.Unauthorized();
                }

                var sig = http.Request.Headers["X-Razorpay-Signature"].FirstOrDefault();
                if (!PaymentGatewayHelpers.VerifyHmacSha256Hex(rawBody, webhookSecret, sig))
                {
                    return Results.Unauthorized();
                }

                if (order.Status == OnlinePaymentStatus.Refunded) return Results.Ok(new { status = "already_refunded" });
                if (isRefund)
                {
                    if (order.PaymentId is not Guid paymentKey || order.Status != OnlinePaymentStatus.Captured ||
                        !entity.TryGetProperty("id", out var reference) || string.IsNullOrWhiteSpace(reference.GetString()) ||
                        !entity.TryGetProperty("amount", out var minor) || !minor.TryGetInt64(out var paise) || paise <= 0 || paise > order.Amount * 100 ||
                        !entity.TryGetProperty("currency", out var currencyCode) || currencyCode.GetString() != "INR" ||
                        !entity.TryGetProperty("status", out var providerStatus) ||
                        providerStatus.GetString() != (eventType == "refund.created" ? "pending" : eventType[7..]))
                        return Results.BadRequest(new { error = "Refund details do not match the payment." });
                    await using var refundTx = await db.Database.BeginTransactionAsync();
                    await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({paymentKey.ToString()}))");
                    var pending = await db.Refunds.SingleOrDefaultAsync(r => r.SchoolId == order.SchoolId &&
                        r.PaymentId == paymentKey && r.Status == ApprovalStatus.Pending);
                    if (await db.Refunds.AnyAsync(r => r.SchoolId == order.SchoolId && r.PaymentId == paymentKey &&
                        r.Status == ApprovalStatus.Approved && r.ProviderRefundId == reference.GetString()))
                        return Results.Ok(new { status = "already_posted" });
                    if (pending != null && pending.Amount * 100 != paise)
                        return Results.BadRequest(new { error = "Amount differs from requested refund." });
                    if (pending == null) return Results.Conflict(new { error = "Request the refund within ERP first." });
                    var refundKey = reference.GetString()!;
                    if (pending.ProviderRefundId != null && pending.ProviderRefundId != refundKey && pending.ProviderState != "Failed")
                        return Results.Conflict(new { error = "Another refund is already in progress." });
                    var nextState = eventType switch { "refund.created" => "Submitted", "refund.failed" => "Failed", _ => "Processed" };
                    if (pending.ProviderRefundId == refundKey && (pending.ProviderState == nextState ||
                        pending.ProviderState is "Processed" or "Failed"))
                        return Results.Ok(new { status = pending.ProviderState });
                    pending.ProviderState = nextState;
                    pending.ProviderRefundId = refundKey;
                    pending.ProviderUpdatedAtUtc = DateTimeOffset.UtcNow;
                    await db.SaveChangesAsync();
                    await refundTx.CommitAsync();
                    return Results.Ok(new { status = nextState });
                }
                var rawEventId = http.Request.Headers["X-Razorpay-Event-Id"].FirstOrDefault() ?? providerPaymentId;

                if (string.Equals(eventType, "payment.captured", StringComparison.OrdinalIgnoreCase))
                {
                    if (order.Status == OnlinePaymentStatus.Captured && order.PaymentId is not null)
                    {
                        return Results.Ok(new
                        {
                            status = "already_reconciled",
                            order.Id,
                            order.OrderNumber,
                            order.PaymentId,
                            order.ReceiptId,
                            order.ProviderPaymentId
                        });
                    }

                    if (!entity.TryGetProperty("currency", out var currency) || currency.GetString() != "INR")
                        throw DomainException.Validation("Expected payment in INR.");
                    if (!entity.TryGetProperty("amount", out var amtProp) || !amtProp.TryGetInt64(out var amountPaise))
                    {
                        throw DomainException.Validation("Webhook payload missing integer 'amount' in paise.");
                    }
                    var paidInr = decimal.Round(amountPaise / 100m, 2, MidpointRounding.AwayFromZero);
                    if (paidInr != order.Amount)
                    {
                        throw DomainException.Validation($"Captured amount ({paidInr:F2}) does not match order amount ({order.Amount:F2}).");
                    }

                    var settled = await PostOnlinePaymentSettlementAsync(
                        db, numbering, hub, order, providerPaymentId, order.CreatedBy ?? Guid.Empty, rawEventId, "Captured via signed Razorpay webhook");
                    await RecordSystemAuditAsync(db, order.SchoolId, order.CreatedBy, "razorpay-webhook", "RazorpayPaymentCaptured", "OnlinePaymentOrder", order.Id.ToString(),
                        new { order.OrderNumber, providerPaymentId, settled.ReceiptNumber, settled.Amount });
                    return Results.Ok(settled);
                }

                if (string.Equals(eventType, "payment.failed", StringComparison.OrdinalIgnoreCase))
                {
                    var errDesc = entity.TryGetProperty("error_description", out var edProp)
                        ? edProp.GetString() ?? "Payment failed"
                        : "Payment failed";
                    order.MarkFailed(errDesc, order.CreatedBy ?? Guid.Empty, rawEventId);
                    await db.SaveChangesAsync();
                    await RecordSystemAuditAsync(db, order.SchoolId, order.CreatedBy, "razorpay-webhook", "RazorpayPaymentFailed", "OnlinePaymentOrder", order.Id.ToString(),
                        new { order.OrderNumber, errDesc });
                    return Results.Ok(new { status = "failed_recorded", order.Id, order.OrderNumber });
                }

                return Results.Ok(new { status = "ignored", eventType });
            }
        }).AllowAnonymous().RequireRateLimiting("webhooks");
    }

    private sealed record OnlineSettlementResult(
        string Status,
        Guid OrderId,
        string OrderNumber,
        Guid PaymentId,
        string PaymentNumber,
        Guid ReceiptId,
        string ReceiptNumber,
        Guid JournalId,
        decimal Amount);

    private static async Task<OnlineSettlementResult> PostOnlinePaymentSettlementAsync(
        OmegaSchoolDbContext db,
        INumberingService numbering,
        IHubContext<SchoolHub> hub,
        OnlinePaymentOrder order,
        string externalReference,
        Guid actorUserId,
        string? rawEventId,
        string? notes)
    {
        await using var tx = await db.Database.BeginTransactionAsync();
        var idemKey = $"pg:{order.Provider}:{externalReference}";
        await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({idemKey}))");
        await db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({order.InvoiceId.ToString()}))");
        await db.Entry(order).ReloadAsync();
        if (order.Status == OnlinePaymentStatus.Refunded)
            throw DomainException.Conflict("Already refunded.");
        var existingPay = await db.Payments.Include(p => p.Receipt)
            .FirstOrDefaultAsync(p => p.SchoolId == order.SchoolId && p.IdempotencyKey == idemKey);
        if (existingPay is not null)
        {
            if (order.PaymentId != existingPay.Id)
                throw DomainException.Conflict("Transaction reference belongs to another order.");
            return new OnlineSettlementResult(
                "already_reconciled",
                order.Id,
                order.OrderNumber,
                existingPay.Id,
                existingPay.PaymentNumber,
                existingPay.Receipt?.Id ?? Guid.Empty,
                existingPay.Receipt?.ReceiptNumber ?? "",
                existingPay.PostedJournalId ?? Guid.Empty,
                existingPay.Amount);
        }

        if (order.PaymentId.HasValue) throw DomainException.Conflict("Order already settled.");
        var period = await EnsureOpenFiscalPeriodAsync(db, order.SchoolId, actorUserId);
        var bankAcc = await db.Accounts.FirstAsync(a => a.SchoolId == order.SchoolId && a.Code == DefaultAccountCodes.BankUpiClearing);
        var receivables = await db.Accounts.FirstAsync(a => a.SchoolId == order.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);

        var inv = await db.Invoices.FirstOrDefaultAsync(i => i.Id == order.InvoiceId && i.SchoolId == order.SchoolId)
            ?? throw DomainException.NotFound("Invoice", order.InvoiceId);
        inv.ApplyPayment(order.Amount);

        var payment = new Payment
        {
            SchoolId = order.SchoolId,
            StudentId = order.StudentId,
            PaymentNumber = await numbering.NextAsync(order.SchoolId, "payment"),
            Method = PaymentMethod.Upi,
            Amount = order.Amount,
            ExternalReference = externalReference,
            IdempotencyKey = idemKey,
            Notes = string.IsNullOrWhiteSpace(notes) ? $"Online payment {order.OrderNumber}" : notes.Trim(),
            CreatedBy = actorUserId,
            UpdatedBy = actorUserId
        };
        payment.Allocations.Add(new PaymentAllocation
        {
            SchoolId = order.SchoolId,
            PaymentId = payment.Id,
            InvoiceId = inv.Id,
            AllocatedAmount = order.Amount,
            CreatedBy = actorUserId,
            UpdatedBy = actorUserId
        });

        var jrn = Journal.CreatePosted(
            order.SchoolId,
            period,
            await numbering.NextAsync(order.SchoolId, "journal"),
            "Payment",
            payment.Id,
            $"Online Payment {payment.PaymentNumber} ({order.Provider}/{externalReference})",
            actorUserId,
            [
                (bankAcc.Id, order.Amount, 0m, $"Online {order.Provider} received"),
                (receivables.Id, 0m, order.Amount, $"AR settled {payment.PaymentNumber}")
            ]);
        payment.PostedJournalId = jrn.Id;

        var receipt = new Receipt
        {
            SchoolId = order.SchoolId,
            PaymentId = payment.Id,
            ReceiptNumber = await numbering.NextAsync(order.SchoolId, "receipt"),
            IssuedAtUtc = DateTimeOffset.UtcNow,
            PrintCount = 0,
            CreatedBy = actorUserId,
            UpdatedBy = actorUserId
        };
        payment.Receipt = receipt;

        order.MarkCaptured(externalReference, payment.Id, receipt.Id, actorUserId, rawEventId);

        db.Journals.Add(jrn);
        db.Payments.Add(payment);
        await db.SaveChangesAsync();
        await tx.CommitAsync();

        await hub.BroadcastSchoolEventAsync(order.SchoolId, SchoolHubEvents.PaymentRecorded, new
        {
            paymentId = payment.Id,
            receipt.ReceiptNumber,
            method = payment.Method.ToString(),
            occurredAtUtc = DateTimeOffset.UtcNow
        });

        return new OnlineSettlementResult(
            "reconciled",
            order.Id,
            order.OrderNumber,
            payment.Id,
            payment.PaymentNumber,
            receipt.Id,
            receipt.ReceiptNumber,
            jrn.Id,
            payment.Amount);
    }

    internal static async Task RecordSystemAuditAsync(
        OmegaSchoolDbContext db,
        Guid schoolId,
        Guid? actorUserId,
        string actorName,
        string action,
        string resourceType,
        string resourceId,
        object? detailsRedacted = null)
    {
        var evt = new AuditEvent
        {
            SchoolId = schoolId,
            ActorUserId = actorUserId == Guid.Empty ? null : actorUserId,
            ActorName = actorName,
            Action = action,
            ResourceType = resourceType,
            ResourceId = resourceId,
            Outcome = "Success",
            DetailsRedactedJson = detailsRedacted is null ? null : JsonSerializer.Serialize(detailsRedacted),
        };
        await OmegaSchool.Infrastructure.Services.AuditService.AppendAsync(db, evt);
    }

    private static async Task<FeeHead> EnsureFeeHeadAsync(OmegaSchoolDbContext db, Guid schoolId, Guid actorUserId, string code, string name)
    {
        var head = await db.FeeHeads.FirstOrDefaultAsync(h => h.SchoolId == schoolId && h.Code == code);
        if (head is not null) return head;

        head = new FeeHead
        {
            SchoolId = schoolId,
            Code = code,
            Name = name,
            IsActive = true,
            CreatedBy = actorUserId,
            UpdatedBy = actorUserId
        };
        db.FeeHeads.Add(head);
        await db.SaveChangesAsync();
        return head;
    }

    private static async Task<decimal> ComputeConcessionAsync(OmegaSchoolDbContext db, Guid enrolmentId, Guid feeHeadId, decimal baseAmount)
    {
        var concession = await db.Concessions.FirstOrDefaultAsync(c =>
            c.EnrolmentId == enrolmentId && c.FeeHeadId == feeHeadId && c.Status == ApprovalStatus.Approved);
        if (concession is null) return 0m;
        var concAmount = concession.FlatAmount ?? decimal.Round(baseAmount * (concession.Percentage ?? 0m) / 100m, 2, MidpointRounding.AwayFromZero);
        return Math.Min(concAmount, baseAmount);
    }

    internal static Task PeriodLock(OmegaSchoolDbContext db, Guid schoolId) =>
        db.Database.ExecuteSqlInterpolatedAsync($"SELECT pg_advisory_xact_lock(hashtext({"fiscal-" + schoolId}))");

    internal static async Task<FiscalPeriod> EnsureOpenFiscalPeriodAsync(OmegaSchoolDbContext db, Guid schoolId, Guid actorUserId)
    {
        await PeriodLock(db, schoolId);
        var today = await db.SchoolDateAsync(schoolId);
        var periods = await db.FiscalPeriods.Where(p => p.SchoolId == schoolId &&
            p.StartDate <= today && p.EndDate >= today).Take(2).ToListAsync();
        if (periods.Count != 1 || periods[0].IsLocked)
            throw new DomainException(ErrorCodes.FiscalPeriodLocked,
                $"Exactly one open fiscal period must cover the school date {today:yyyy-MM-dd}.", 409);
        return periods[0];
    }
}
