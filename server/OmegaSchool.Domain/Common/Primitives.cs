namespace OmegaSchool.Domain.Common;

public abstract class Entity
{
    public Guid Id { get; set; } = Guid.CreateVersion7();
}

public abstract class AuditableEntity : Entity
{
    public Guid SchoolId { get; set; }
    public DateTimeOffset CreatedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public Guid? CreatedBy { get; set; }
    public DateTimeOffset UpdatedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public Guid? UpdatedBy { get; set; }
    public long RowVersion { get; set; } = 1;
}

public static class ErrorCodes
{
    public const string ValidationFailed = "VALIDATION_FAILED";
    public const string Unauthorized = "UNAUTHORIZED";
    public const string Forbidden = "FORBIDDEN";
    public const string NotFound = "NOT_FOUND";
    public const string Conflict = "CONFLICT";
    public const string PreconditionFailed = "PRECONDITION_FAILED";
    public const string IdempotencyMismatch = "IDEMPOTENCY_MISMATCH";
    public const string RateLimited = "RATE_LIMITED";
    public const string BootstrapLocked = "BOOTSTRAP_LOCKED";
    public const string FiscalPeriodLocked = "FISCAL_PERIOD_LOCKED";
    public const string UnbalancedJournal = "UNBALANCED_JOURNAL";
    public const string InsufficientBalance = "INSUFFICIENT_BALANCE";
    public const string DuplicateRecord = "DUPLICATE_RECORD";
    public const string InvalidWorkflowTransition = "INVALID_WORKFLOW_TRANSITION";
    public const string InternalError = "INTERNAL_ERROR";
}

public class DomainException : Exception
{
    public string Code { get; }
    public int StatusCode { get; }
    public IReadOnlyDictionary<string, object?>? Details { get; }

    public DomainException(
        string code,
        string message,
        int statusCode = 422,
        IReadOnlyDictionary<string, object?>? details = null) : base(message)
    {
        Code = code;
        StatusCode = statusCode;
        Details = details;
    }

    public static DomainException NotFound(string resource, object id) =>
        new(ErrorCodes.NotFound, $"{resource} '{id}' was not found.", 404);

    public static DomainException Forbidden(string message = "You do not have permission to access this resource.") =>
        new(ErrorCodes.Forbidden, message, 403);

    public static DomainException Conflict(string message, IReadOnlyDictionary<string, object?>? details = null) =>
        new(ErrorCodes.Conflict, message, 409, details);

    public static DomainException Precondition(string message, IReadOnlyDictionary<string, object?>? details = null) =>
        new(ErrorCodes.PreconditionFailed, message, 412, details);

    public static DomainException Validation(string message, IReadOnlyDictionary<string, object?>? details = null) =>
        new(ErrorCodes.ValidationFailed, message, 422, details);
}

public readonly record struct Money
{
    public const string DefaultCurrency = "INR";

    public decimal Amount { get; }
    public string Currency { get; }

    public Money(decimal amount, string currency = DefaultCurrency)
    {
        if (string.IsNullOrWhiteSpace(currency))
        {
            throw DomainException.Validation("Currency code is required.");
        }

        Amount = decimal.Round(amount, 2, MidpointRounding.AwayFromZero);
        Currency = currency.ToUpperInvariant();
    }

    public static Money Zero(string currency = DefaultCurrency) => new(0m, currency);

    public static Money NonNegative(decimal amount, string fieldName = "Amount", string currency = DefaultCurrency)
    {
        var rounded = decimal.Round(amount, 2, MidpointRounding.AwayFromZero);
        if (rounded < 0m)
        {
            throw DomainException.Validation($"{fieldName} cannot be negative.");
        }

        return new Money(rounded, currency);
    }

    public static Money Positive(decimal amount, string fieldName = "Amount", string currency = DefaultCurrency)
    {
        var rounded = decimal.Round(amount, 2, MidpointRounding.AwayFromZero);
        if (rounded <= 0m)
        {
            throw DomainException.Validation($"{fieldName} must be greater than zero.");
        }

        return new Money(rounded, currency);
    }

    public Money Add(Money other)
    {
        EnsureSameCurrency(other);
        return new Money(Amount + other.Amount, Currency);
    }

    public Money Subtract(Money other)
    {
        EnsureSameCurrency(other);
        return new Money(Amount - other.Amount, Currency);
    }

    private void EnsureSameCurrency(Money other)
    {
        if (!string.Equals(Currency, other.Currency, StringComparison.OrdinalIgnoreCase))
        {
            throw DomainException.Validation($"Currency mismatch: '{Currency}' vs '{other.Currency}'.");
        }
    }

    public static Money operator +(Money a, Money b) => a.Add(b);
    public static Money operator -(Money a, Money b) => a.Subtract(b);

    public override string ToString() => $"{Currency} {Amount:F2}";
}
