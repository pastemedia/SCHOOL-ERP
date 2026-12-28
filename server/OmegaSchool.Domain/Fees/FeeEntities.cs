using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Fees;

public enum InvoiceStatus
{
    Draft = 0,
    Issued = 1,
    PartiallyPaid = 2,
    Paid = 3,
    Voided = 4
}

public enum ApprovalStatus
{
    Pending = 0,
    Approved = 1,
    Rejected = 2
}

public enum PaymentMethod
{
    Cash = 0,
    Upi = 1,
    BankTransfer = 2,
    Cheque = 3
}

public class FeeHead : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public Guid IncomeAccountId { get; set; }
    public bool IsActive { get; set; } = true;
}

public class FeePlan : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid? GradeLevelId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string BillingFrequency { get; set; } = "Monthly";
    public bool IsActive { get; set; } = true;

    public ICollection<FeeRule> Rules { get; set; } = [];
}

public class FeeRule : AuditableEntity
{
    public Guid FeePlanId { get; set; }
    public Guid FeeHeadId { get; set; }
    public decimal Amount { get; set; }
    public int DueDayOfMonth { get; set; } = 10;
}

public class Concession : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Guid EnrolmentId { get; set; }
    public Guid FeeHeadId { get; set; }
    public decimal? FlatAmount { get; set; }
    public decimal? Percentage { get; set; }
    public string Reason { get; set; } = string.Empty;
    public ApprovalStatus Status { get; set; } = ApprovalStatus.Pending;
    public Guid RequestedByUserId { get; set; }
    public Guid? ApprovedByUserId { get; set; }
    public DateTimeOffset? DecidedAtUtc { get; set; }
}

public class Invoice : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid StudentId { get; set; }
    public Guid EnrolmentId { get; set; }
    public string InvoiceNumber { get; set; } = string.Empty;
    public string BillingPeriod { get; set; } = string.Empty;
    public DateOnly IssueDate { get; set; }
    public DateOnly DueDate { get; set; }
    public decimal TotalAmount { get; set; }
    public decimal ConcessionAmount { get; set; }
    public decimal PaidAmount { get; set; }
    public InvoiceStatus Status { get; set; } = InvoiceStatus.Issued;
    public Guid? PostedJournalId { get; set; }

    public decimal BalanceAmount => decimal.Round(TotalAmount - ConcessionAmount - PaidAmount, 2, MidpointRounding.AwayFromZero);

    public ICollection<InvoiceLine> Lines { get; set; } = [];

    public void RecalculateTotals()
    {
        TotalAmount = decimal.Round(Lines.Sum(l => l.Amount), 2, MidpointRounding.AwayFromZero);
        ConcessionAmount = decimal.Round(Lines.Sum(l => l.ConcessionAmount), 2, MidpointRounding.AwayFromZero);
        UpdateStatusFromPaid();
    }

    public void ApplyPayment(decimal amount)
    {
        var payment = Money.Positive(amount, "Allocation amount").Amount;
        if (payment > BalanceAmount)
        {
            throw new DomainException(
                ErrorCodes.InsufficientBalance,
                $"Allocation {payment:F2} exceeds invoice balance {BalanceAmount:F2}.",
                422);
        }

        PaidAmount = decimal.Round(PaidAmount + payment, 2, MidpointRounding.AwayFromZero);
        UpdateStatusFromPaid();
    }

    public void ReversePayment(decimal amount)
    {
        var reversal = Money.Positive(amount, "Reversal amount").Amount;
        if (reversal > PaidAmount)
        {
            throw new DomainException(
                ErrorCodes.InsufficientBalance,
                $"Reversal {reversal:F2} exceeds paid amount {PaidAmount:F2}.",
                422);
        }

        PaidAmount = decimal.Round(PaidAmount - reversal, 2, MidpointRounding.AwayFromZero);
        UpdateStatusFromPaid();
    }

    private void UpdateStatusFromPaid()
    {
        if (Status == InvoiceStatus.Voided) return;
        if (BalanceAmount <= 0m) Status = InvoiceStatus.Paid;
        else if (PaidAmount > 0m) Status = InvoiceStatus.PartiallyPaid;
        else Status = InvoiceStatus.Issued;
    }
}

public class InvoiceLine : AuditableEntity
{
    public Guid InvoiceId { get; set; }
    public Guid EnrolmentId { get; set; }
    public Guid FeeHeadId { get; set; }
    public string BillingPeriod { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public decimal Amount { get; set; }
    public decimal ConcessionAmount { get; set; }
    public decimal NetAmount => decimal.Round(Amount - ConcessionAmount, 2, MidpointRounding.AwayFromZero);
}

public class Payment : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Guid? CashSessionId { get; set; }
    public string PaymentNumber { get; set; } = string.Empty;
    public PaymentMethod Method { get; set; }
    public decimal Amount { get; set; }
    public string? ExternalReference { get; set; }
    public string IdempotencyKey { get; set; } = string.Empty;
    public DateTimeOffset PaidAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public bool IsReversed { get; set; }
    public Guid? ReversalJournalId { get; set; }
    public string? ReversalReason { get; set; }
    public Guid? PostedJournalId { get; set; }
    public string? Notes { get; set; }

    public ICollection<PaymentAllocation> Allocations { get; set; } = [];
    public Receipt? Receipt { get; set; }
}

public class PaymentAllocation : AuditableEntity
{
    public Guid PaymentId { get; set; }
    public Guid InvoiceId { get; set; }
    public decimal AllocatedAmount { get; set; }
}

public class Receipt : AuditableEntity
{
    public Guid PaymentId { get; set; }
    public Payment? Payment { get; set; }
    public string ReceiptNumber { get; set; } = string.Empty;
    public DateTimeOffset IssuedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public bool IsVoided { get; set; }
    public string? VoidReason { get; set; }
    public int PrintCount { get; set; }
    public DateTimeOffset? LastPrintedAtUtc { get; set; }
}

public class Refund : AuditableEntity
{
    public string? ProviderRefundId { get; set; }
    public string ProviderState { get; set; } = "Requested";
    public DateTimeOffset? ProviderUpdatedAtUtc { get; set; }
    public Guid PaymentId { get; set; }
    public Guid StudentId { get; set; }
    public decimal Amount { get; set; }
    public string Reason { get; set; } = string.Empty;
    public ApprovalStatus Status { get; set; } = ApprovalStatus.Pending;
    public Guid RequestedByUserId { get; set; }
    public Guid? ApprovedByUserId { get; set; }
    public Guid? PostedJournalId { get; set; }
    public DateTimeOffset? DecidedAtUtc { get; set; }
}

public enum OnlinePaymentStatus
{
    Created = 0,
    Authorized = 1,
    Captured = 2,
    Failed = 3,
    Refunded = 4,
    Expired = 5
}

public class PaymentGatewayConfig : AuditableEntity
{
    public string Provider { get; set; } = "Razorpay";
    public string? MerchantId { get; set; }
    public string? UpiVpa { get; set; }
    public string? PayeeName { get; set; }
    public string? EncryptedApiSecret { get; set; }
    public string? EncryptedWebhookSecret { get; set; }
    public bool IsEnabled { get; set; }
    public bool IsLiveMode { get; set; }
}

public class OnlinePaymentOrder : AuditableEntity
{
    public Guid StudentId { get; set; }
    public Guid InvoiceId { get; set; }
    public string Provider { get; set; } = "Razorpay";
    public string OrderNumber { get; set; } = string.Empty;
    public string? ProviderOrderId { get; set; }
    public string? ProviderPaymentId { get; set; }
    public decimal Amount { get; set; }
    public string Currency { get; set; } = "INR";
    public OnlinePaymentStatus Status { get; set; } = OnlinePaymentStatus.Created;
    public string? UpiIntentUri { get; set; }
    public Guid? PaymentId { get; set; }
    public Guid? ReceiptId { get; set; }
    public string? RawEventId { get; set; }
    public DateTimeOffset? ReconciledAtUtc { get; set; }
    public string? FailureReason { get; set; }

    public void MarkCaptured(string providerPaymentId, Guid paymentId, Guid receiptId, Guid actorUserId, string? rawEventId = null)
    {
        if (Status == OnlinePaymentStatus.Captured && PaymentId != paymentId)
        {
            throw DomainException.Conflict($"Online payment order '{OrderNumber}' has already been captured.");
        }

        Status = OnlinePaymentStatus.Captured;
        ProviderPaymentId = providerPaymentId.Trim();
        PaymentId = paymentId;
        ReceiptId = receiptId;
        RawEventId = string.IsNullOrWhiteSpace(rawEventId) ? RawEventId : rawEventId.Trim();
        ReconciledAtUtc = DateTimeOffset.UtcNow;
        FailureReason = null;
        UpdatedAtUtc = DateTimeOffset.UtcNow;
        UpdatedBy = actorUserId;
    }

    public void MarkFailed(string reason, Guid actorUserId, string? rawEventId = null)
    {
        if (Status == OnlinePaymentStatus.Captured)
        {
            throw DomainException.Conflict($"Online payment order '{OrderNumber}' is already captured and cannot be marked failed.");
        }

        Status = OnlinePaymentStatus.Failed;
        FailureReason = reason.Trim();
        RawEventId = string.IsNullOrWhiteSpace(rawEventId) ? RawEventId : rawEventId.Trim();
        UpdatedAtUtc = DateTimeOffset.UtcNow;
        UpdatedBy = actorUserId;
    }
}

