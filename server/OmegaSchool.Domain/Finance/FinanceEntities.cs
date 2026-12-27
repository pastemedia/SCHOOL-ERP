using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Finance;

public enum AccountType
{
    Asset = 0,
    Liability = 1,
    Equity = 2,
    Income = 3,
    Expense = 4
}

public static class DefaultAccountCodes
{
    public const string CashOnHand = "1000";
    public const string BankUpiClearing = "1010";
    public const string FeeReceivables = "1100";
    public const string FeeRefundsPayable = "2100";
    public const string FeeIncome = "4000";
    public const string FeeConcessions = "4100";
    public const string PayrollExpense = "5000";
    public const string PayrollPayable = "2200";
    public const string StatutoryDeductionsPayable = "2210";
}

public class Account : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public AccountType Type { get; set; }
    public bool IsSystem { get; set; }
    public bool IsActive { get; set; } = true;
}

public class FiscalPeriod : AuditableEntity
{
    public string Name { get; set; } = string.Empty;
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public bool IsLocked { get; set; }
    public DateTimeOffset? LockedAtUtc { get; set; }
    public Guid? LockedByUserId { get; set; }
}

public class JournalLine : AuditableEntity
{
    public Guid JournalId { get; set; }
    public Guid AccountId { get; set; }
    public decimal Debit { get; set; }
    public decimal Credit { get; set; }
    public string? Memo { get; set; }
}

public class Journal : AuditableEntity
{
    public Guid FiscalPeriodId { get; set; }
    public string JournalNumber { get; set; } = string.Empty;
    public string SourceType { get; set; } = string.Empty;
    public Guid? SourceId { get; set; }
    public string Description { get; set; } = string.Empty;
    public DateTimeOffset PostedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public Guid? ReversalOfJournalId { get; set; }
    public bool IsReversed { get; set; }

    public ICollection<JournalLine> Lines { get; set; } = [];

    /// <summary>
    /// Enforces double-entry invariants: open period, >= 2 lines, nonnegative amounts,
    /// XOR debit/credit per line, and exact SUM(Debit) == SUM(Credit).
    /// </summary>
    public static Journal CreatePosted(
        Guid schoolId,
        FiscalPeriod period,
        string journalNumber,
        string sourceType,
        Guid? sourceId,
        string description,
        Guid actorUserId,
        IEnumerable<(Guid AccountId, decimal Debit, decimal Credit, string? Memo)> lines,
        Guid? reversalOfJournalId = null)
    {
        if (period.IsLocked)
        {
            throw new DomainException(
                ErrorCodes.FiscalPeriodLocked,
                $"Fiscal period '{period.Name}' is locked and cannot accept new postings.",
                409);
        }

        var materialized = lines.ToList();
        if (materialized.Count < 2)
        {
            throw new DomainException(
                ErrorCodes.UnbalancedJournal,
                "A double-entry journal must contain at least two lines.",
                422);
        }

        decimal totalDebit = 0m;
        decimal totalCredit = 0m;
        var journal = new Journal
        {
            SchoolId = schoolId,
            FiscalPeriodId = period.Id,
            JournalNumber = journalNumber,
            SourceType = sourceType,
            SourceId = sourceId,
            Description = description,
            PostedAtUtc = DateTimeOffset.UtcNow,
            ReversalOfJournalId = reversalOfJournalId,
            CreatedBy = actorUserId,
            UpdatedBy = actorUserId
        };

        foreach (var (accountId, rawDebit, rawCredit, memo) in materialized)
        {
            var debit = Money.NonNegative(rawDebit, "Debit").Amount;
            var credit = Money.NonNegative(rawCredit, "Credit").Amount;

            if ((debit > 0m && credit > 0m) || (debit == 0m && credit == 0m))
            {
                throw new DomainException(
                    ErrorCodes.UnbalancedJournal,
                    "Each journal line must have either a positive debit or a positive credit (not both or zero).",
                    422);
            }

            totalDebit += debit;
            totalCredit += credit;
            journal.Lines.Add(new JournalLine
            {
                SchoolId = schoolId,
                JournalId = journal.Id,
                AccountId = accountId,
                Debit = debit,
                Credit = credit,
                Memo = memo,
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            });
        }

        totalDebit = decimal.Round(totalDebit, 2, MidpointRounding.AwayFromZero);
        totalCredit = decimal.Round(totalCredit, 2, MidpointRounding.AwayFromZero);

        if (totalDebit != totalCredit)
        {
            throw new DomainException(
                ErrorCodes.UnbalancedJournal,
                $"Journal is unbalanced: Debit={totalDebit:F2}, Credit={totalCredit:F2}.",
                422);
        }

        return journal;
    }

    public Journal CreateMirrorReversal(
        FiscalPeriod targetPeriod,
        string reversalJournalNumber,
        string reason,
        Guid actorUserId)
    {
        if (IsReversed)
        {
            throw DomainException.Conflict($"Journal '{JournalNumber}' has already been reversed.");
        }

        var mirrorLines = Lines.Select(l => (l.AccountId, l.Credit, l.Debit, (string?)$"Reversal: {reason}"));
        var reversal = CreatePosted(
            SchoolId,
            targetPeriod,
            reversalJournalNumber,
            "JournalReversal",
            Id,
            $"Reversal of {JournalNumber}: {reason}",
            actorUserId,
            mirrorLines,
            reversalOfJournalId: Id);

        IsReversed = true;
        UpdatedAtUtc = DateTimeOffset.UtcNow;
        UpdatedBy = actorUserId;
        return reversal;
    }
}

public class CashSession : AuditableEntity
{
    public Guid CashierUserId { get; set; }
    public DateTimeOffset OpenedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? ClosedAtUtc { get; set; }
    public decimal OpeningCash { get; set; }
    public decimal ExpectedCash { get; set; }
    public decimal ExpectedUpi { get; set; }
    public decimal ExpectedBank { get; set; }
    public decimal? CountedCash { get; set; }
    public decimal? VarianceAmount { get; set; }
    public string Status { get; set; } = "Open";
    public string? Notes { get; set; }
}

public class Reconciliation : AuditableEntity
{
    public Guid CashSessionId { get; set; }
    public decimal SubledgerTotal { get; set; }
    public decimal LedgerReceivablesTotal { get; set; }
    public decimal Difference { get; set; }
    public bool IsBalanced { get; set; }
    public DateTimeOffset ReconciledAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public Guid ReconciledByUserId { get; set; }
}
