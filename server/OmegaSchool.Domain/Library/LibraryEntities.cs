using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Library;

public enum CopyStatus
{
    Available = 0,
    Issued = 1,
    Reserved = 2,
    Damaged = 3,
    Lost = 4
}

public class LibraryTitle : AuditableEntity
{
    public string Isbn { get; set; } = string.Empty;
    public string Title { get; set; } = string.Empty;
    public string Author { get; set; } = string.Empty;
    public string Category { get; set; } = "General";
    public string? Publisher { get; set; }
    public ICollection<LibraryCopy> Copies { get; set; } = [];
}

public class LibraryCopy : AuditableEntity
{
    public Guid TitleId { get; set; }
    public string Barcode { get; set; } = string.Empty;
    public string? ShelfLocation { get; set; }
    public CopyStatus Status { get; set; } = CopyStatus.Available;
}

public class LibraryLoan : AuditableEntity
{
    public Guid CopyId { get; set; }
    public Guid? StudentId { get; set; }
    public Guid? EmployeeId { get; set; }
    public DateTimeOffset IssuedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateOnly DueDate { get; set; }
    public DateTimeOffset? ReturnedAtUtc { get; set; }
    public decimal FineAmount { get; set; }
    public string ReturnCondition { get; set; } = "Good";

    public static LibraryLoan Issue(Guid schoolId, LibraryCopy copy, Guid actorId, Guid? studentId, Guid? employeeId, DateOnly dueDate)
    {
        if (copy.Status != CopyStatus.Available)
        {
            throw DomainException.Conflict($"Library copy '{copy.Barcode}' is not available (current status: {copy.Status}).");
        }
        if (studentId is null && employeeId is null)
        {
            throw DomainException.Validation("Either a student or an employee borrower must be specified.");
        }
        copy.Status = CopyStatus.Issued;
        return new LibraryLoan
        {
            SchoolId = schoolId,
            CopyId = copy.Id,
            StudentId = studentId,
            EmployeeId = employeeId,
            IssuedAtUtc = DateTimeOffset.UtcNow,
            DueDate = dueDate,
            CreatedBy = actorId,
            UpdatedBy = actorId
        };
    }

    public decimal Return(LibraryCopy copy, DateTimeOffset returnedUtc, decimal finePerDay, string condition = "Good")
    {
        if (ReturnedAtUtc is not null)
        {
            throw DomainException.Conflict("This loan has already been returned.");
        }
        ReturnedAtUtc = returnedUtc;
        ReturnCondition = condition;
        var returnDate = DateOnly.FromDateTime(returnedUtc.UtcDateTime);
        var overdueDays = Math.Max(0, returnDate.DayNumber - DueDate.DayNumber);
        FineAmount = decimal.Round(overdueDays * Money.NonNegative(finePerDay, "Fine per day").Amount, 2, MidpointRounding.AwayFromZero);

        copy.Status = condition.ToLowerInvariant() switch
        {
            "damaged" => CopyStatus.Damaged,
            "lost" => CopyStatus.Lost,
            _ => CopyStatus.Available
        };
        return FineAmount;
    }
}

public class LibraryReservation : AuditableEntity
{
    public Guid TitleId { get; set; }
    public Guid? StudentId { get; set; }
    public Guid? EmployeeId { get; set; }
    public DateTimeOffset ReservedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public bool IsFulfilled { get; set; }
}
