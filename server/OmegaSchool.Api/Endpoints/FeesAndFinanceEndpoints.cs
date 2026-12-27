using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Api.Hosting;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Finance;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Infrastructure.Persistence;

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

public static class FeesAndFinanceEndpoints
{
    public static void MapFeesAndFinanceEndpoints(this WebApplication app)
    {
        var api = app.MapGroup("/api/v1").RequireAuthorization();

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

            var enrolmentsQuery = db.Enrolments.Where(e => e.SchoolId == current.SchoolId && e.AcademicYearId == req.AcademicYearId && e.IsActive);
            if (plan.GradeLevelId is not null) enrolmentsQuery = enrolmentsQuery.Where(e => e.GradeLevelId == plan.GradeLevelId.Value);
            var enrolments = await enrolmentsQuery.ToListAsync();

            if (req.PreviewOnly)
            {
                var estimated = enrolments.Count * plan.Rules.Sum(r => r.Amount);
                return Results.Ok(new { previewOnly = true, eligibleEnrolments = enrolments.Count, estimatedTotal = estimated });
            }

            await using var tx = await db.Database.BeginTransactionAsync();
            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var receivables = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var incomeAcc = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeIncome);
            var feeHeads = await db.FeeHeads.Where(h => h.SchoolId == current.SchoolId).ToDictionaryAsync(h => h.Id);

            var createdInvoices = 0;
            decimal totalPosted = 0m;
            foreach (var e in enrolments)
            {
                var linesToAdd = new List<InvoiceLine>();
                foreach (var rule in plan.Rules)
                {
                    var exists = await db.InvoiceLines.AnyAsync(l =>
                        l.EnrolmentId == e.Id && l.FeeHeadId == rule.FeeHeadId && l.BillingPeriod == req.BillingPeriod);
                    if (exists) continue;

                    var concession = await db.Concessions.FirstOrDefaultAsync(c =>
                        c.EnrolmentId == e.Id && c.FeeHeadId == rule.FeeHeadId && c.Status == ApprovalStatus.Approved);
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

                var inv = new Invoice
                {
                    SchoolId = current.SchoolId,
                    AcademicYearId = req.AcademicYearId,
                    StudentId = e.StudentId,
                    EnrolmentId = e.Id,
                    InvoiceNumber = await numbering.NextAsync(current.SchoolId, "invoice"),
                    BillingPeriod = req.BillingPeriod,
                    IssueDate = DateOnly.FromDateTime(DateTime.UtcNow),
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
                        period,
                        await numbering.NextAsync(current.SchoolId, "journal"),
                        "Invoice",
                        inv.Id,
                        $"Invoice {inv.InvoiceNumber} ({req.BillingPeriod})",
                        current.UserId,
                        [
                            (receivables.Id, netTotal, 0m, $"AR {inv.InvoiceNumber}"),
                            (incomeAcc.Id, 0m, netTotal, $"Fee Income {inv.InvoiceNumber}")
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

            var existingPay = await db.Payments.Include(p => p.Receipt).Include(p => p.Allocations)
                .FirstOrDefaultAsync(p => p.SchoolId == current.SchoolId && p.IdempotencyKey == idemKey);
            if (existingPay is not null)
            {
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

            var paymentAmount = Money.Positive(req.Amount, "Payment amount").Amount;
            var allocSum = decimal.Round(req.Allocations.Sum(a => a.Amount), 2, MidpointRounding.AwayFromZero);
            if (allocSum != paymentAmount)
            {
                throw DomainException.Validation($"Allocation sum ({allocSum:F2}) must equal payment amount ({paymentAmount:F2}).");
            }

            await using var tx = await db.Database.BeginTransactionAsync();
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

            foreach (var a in req.Allocations)
            {
                var inv = await db.Invoices.FirstOrDefaultAsync(i => i.Id == a.InvoiceId && i.SchoolId == current.SchoolId && i.StudentId == req.StudentId)
                    ?? throw DomainException.NotFound("Invoice", a.InvoiceId);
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
            await tx.CommitAsync();

            await audit.RecordAsync("PaymentRecorded", "Payment", payment.Id.ToString(), detailsRedacted: new { payment.Amount, payment.Method, receipt.ReceiptNumber });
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

        // Approved mirror reversal (never hard-deletes)
        api.MapPost("/payments/{id:guid}/reverse", async (
            Guid id,
            ReversePaymentRequest req,
            ICurrentUserContext current,
            IResourceAuthorizationService authz,
            OmegaSchoolDbContext db,
            INumberingService numbering,
            IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            await using var tx = await db.Database.BeginTransactionAsync();

            var payment = await db.Payments.Include(p => p.Allocations).Include(p => p.Receipt)
                .FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("Payment", id);
            if (payment.IsReversed) throw DomainException.Conflict("Payment has already been reversed.");

            var origJournal = await db.Journals.Include(j => j.Lines)
                .FirstOrDefaultAsync(j => j.Id == payment.PostedJournalId)
                ?? throw DomainException.Validation("Original payment journal not found.");

            var period = await EnsureOpenFiscalPeriodAsync(db, current.SchoolId, current.UserId);
            var reversal = origJournal.CreateMirrorReversal(
                period,
                await numbering.NextAsync(current.SchoolId, "journal"),
                req.Reason.Trim(),
                current.UserId);
            db.Journals.Add(reversal);

            foreach (var alloc in payment.Allocations)
            {
                var inv = await db.Invoices.FirstAsync(i => i.Id == alloc.InvoiceId);
                inv.ReversePayment(alloc.AllocatedAmount);
            }

            payment.IsReversed = true;
            payment.ReversalJournalId = reversal.Id;
            payment.ReversalReason = req.Reason.Trim();
            if (payment.Receipt is not null)
            {
                payment.Receipt.IsVoided = true;
                payment.Receipt.VoidReason = req.Reason.Trim();
            }

            await db.SaveChangesAsync();
            await tx.CommitAsync();
            await audit.RecordAsync("PaymentReversed", "Payment", payment.Id.ToString(), reason: req.Reason);
            return Results.Ok(new { payment.Id, payment.IsReversed, reversalJournalId = reversal.Id });
        });

        // Cash sessions & reconciliation
        api.MapPost("/finance/cash-sessions/open", async (OpenCashSessionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();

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
            return Results.Created($"/api/v1/finance/cash-sessions/{session.Id}", session);
        });

        api.MapPost("/finance/cash-sessions/{id:guid}/close", async (Guid id, CloseCashSessionRequest req, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureNotAuditorWrite();
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier))
                throw DomainException.Forbidden();
            var session = await db.CashSessions.FirstOrDefaultAsync(c => c.Id == id && c.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("CashSession", id);
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant)
                && session.CashierUserId != current.UserId)
            {
                throw DomainException.Forbidden("Cashiers may only close their own cash session.");
            }
            if (session.Status == "Closed") throw DomainException.Conflict("Cash session is already closed.");

            var payments = await db.Payments.Where(p => p.CashSessionId == id && !p.IsReversed).ToListAsync();
            session.ExpectedCash = session.OpeningCash + payments.Where(p => p.Method == PaymentMethod.Cash).Sum(p => p.Amount);
            session.ExpectedUpi = payments.Where(p => p.Method == PaymentMethod.Upi).Sum(p => p.Amount);
            session.ExpectedBank = payments.Where(p => p.Method is PaymentMethod.BankTransfer or PaymentMethod.Cheque).Sum(p => p.Amount);
            session.CountedCash = Money.NonNegative(req.CountedCash).Amount;
            session.VarianceAmount = decimal.Round(session.CountedCash.Value - session.ExpectedCash, 2, MidpointRounding.AwayFromZero);
            session.ClosedAtUtc = DateTimeOffset.UtcNow;
            session.Status = "Closed";
            session.Notes = req.Notes;

            // Verify subledger receivables == GL receivables account net balance
            var openInvoices = await db.Invoices.Where(i => i.SchoolId == current.SchoolId && i.Status != InvoiceStatus.Voided).ToListAsync();
            var subledgerTotal = openInvoices.Sum(i => i.BalanceAmount);
            var arAccount = await db.Accounts.FirstAsync(a => a.SchoolId == current.SchoolId && a.Code == DefaultAccountCodes.FeeReceivables);
            var arDebit = await db.JournalLines.Where(l => l.AccountId == arAccount.Id).SumAsync(l => l.Debit);
            var arCredit = await db.JournalLines.Where(l => l.AccountId == arAccount.Id).SumAsync(l => l.Credit);
            var glArBalance = decimal.Round(arDebit - arCredit, 2, MidpointRounding.AwayFromZero);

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
            return Results.Ok(new { accounts = rows, totalDebit, totalCredit, isBalanced = totalDebit == totalCredit });
        });

        api.MapGet("/finance/ledger", async (Guid? accountId, ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Auditor))
                throw DomainException.Forbidden();

            var q = db.Journals.AsNoTracking().Include(j => j.Lines).Where(j => j.SchoolId == current.SchoolId);
            if (accountId is not null) q = q.Where(j => j.Lines.Any(l => l.AccountId == accountId.Value));
            return Results.Ok(await q.OrderByDescending(j => j.PostedAtUtc).Take(200).ToListAsync());
        });

        api.MapPost("/finance/fiscal-periods/{id:guid}/lock", async (Guid id, ICurrentUserContext current, IResourceAuthorizationService authz, OmegaSchoolDbContext db, IAuditService audit) =>
        {
            authz.EnsureCanApproveFinance();
            var period = await db.FiscalPeriods.FirstOrDefaultAsync(p => p.Id == id && p.SchoolId == current.SchoolId)
                ?? throw DomainException.NotFound("FiscalPeriod", id);
            period.IsLocked = true;
            period.LockedAtUtc = DateTimeOffset.UtcNow;
            period.LockedByUserId = current.UserId;
            await db.SaveChangesAsync();
            await audit.RecordAsync("FiscalPeriodLocked", "FiscalPeriod", id.ToString());
            return Results.Ok(period);
        });

        api.MapGet("/finance/cash-sessions", async (ICurrentUserContext current, OmegaSchoolDbContext db) =>
        {
            if (!current.IsInAnyRole(RoleNames.SchoolAdmin, RoleNames.Principal, RoleNames.Accountant, RoleNames.Cashier, RoleNames.Auditor))
                throw DomainException.Forbidden();
            var list = await db.CashSessions.AsNoTracking()
                .Where(s => s.SchoolId == current.SchoolId)
                .OrderByDescending(s => s.OpenedAtUtc)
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
                    IssueDate = DateOnly.FromDateTime(DateTime.UtcNow),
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
                    IssueDate = DateOnly.FromDateTime(DateTime.UtcNow),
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
                IssueDate = DateOnly.FromDateTime(DateTime.UtcNow),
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

    private static async Task<FiscalPeriod> EnsureOpenFiscalPeriodAsync(OmegaSchoolDbContext db, Guid schoolId, Guid actorUserId)
    {
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var period = await db.FiscalPeriods
            .Where(p => p.SchoolId == schoolId && p.StartDate <= today && p.EndDate >= today)
            .FirstOrDefaultAsync();
        if (period is null)
        {
            period = await db.FiscalPeriods.Where(p => p.SchoolId == schoolId && !p.IsLocked).OrderByDescending(p => p.StartDate).FirstOrDefaultAsync();
        }
        if (period is null)
        {
            throw new DomainException(ErrorCodes.FiscalPeriodLocked, "No open fiscal period is available for posting.", 409);
        }
        if (period.IsLocked)
        {
            throw new DomainException(ErrorCodes.FiscalPeriodLocked, $"Fiscal period '{period.Name}' is locked.", 409);
        }
        return period;
    }
}
