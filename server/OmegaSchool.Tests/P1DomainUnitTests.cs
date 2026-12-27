using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Inventory;
using OmegaSchool.Domain.Library;
using OmegaSchool.Domain.Lms;
using OmegaSchool.Domain.Staff;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Unit")]
public sealed class P1DomainUnitTests
{
    [Fact]
    public void Payslip_ComputeNetValidatesNonNegativeNetPay()
    {
        Assert.Equal(28500.00m, Payslip.ComputeNet(25000m, 5000m, 1500m));
        Assert.Throws<DomainException>(() => Payslip.ComputeNet(1000m, 0m, 1500m));
    }

    [Fact]
    public void LibraryLoan_GuardsAvailabilityAndComputesOverdueFine()
    {
        var copy = new LibraryCopy { Barcode = "LIB-001", Status = CopyStatus.Available };
        var schoolId = Guid.NewGuid();
        var actor = Guid.NewGuid();
        var loan = LibraryLoan.Issue(schoolId, copy, actor, Guid.NewGuid(), null, new DateOnly(2026, 4, 10));
        Assert.Equal(CopyStatus.Issued, copy.Status);

        // Cannot double-issue
        Assert.Throws<DomainException>(() => LibraryLoan.Issue(schoolId, copy, actor, Guid.NewGuid(), null, new DateOnly(2026, 4, 20)));

        // Returned 3 days overdue at ₹5/day => ₹15.00
        var fine = loan.Return(copy, new DateTimeOffset(2026, 4, 13, 10, 0, 0, TimeSpan.Zero), 5m, "Good");
        Assert.Equal(15.00m, fine);
        Assert.Equal(CopyStatus.Available, copy.Status);

        // Cannot return twice
        Assert.Throws<DomainException>(() => loan.Return(copy, DateTimeOffset.UtcNow, 5m));
    }

    [Fact]
    public void InventoryItem_PreventsNegativeStockAndTracksBalanceAfter()
    {
        var item = new InventoryItem { SchoolId = Guid.NewGuid(), Sku = "CHK-01", Name = "Chalk Box", QuantityOnHand = 0m };
        var r = item.ApplyMovement(StockMovementType.Receipt, 10m, Guid.NewGuid(), "Opening stock");
        Assert.Equal(10m, r.BalanceAfter);

        var i = item.ApplyMovement(StockMovementType.Issue, 4m, Guid.NewGuid(), "Class VIII");
        Assert.Equal(6m, i.BalanceAfter);
        Assert.Equal(6m, item.QuantityOnHand);

        Assert.Throws<DomainException>(() => item.ApplyMovement(StockMovementType.Issue, 7m, Guid.NewGuid(), "Too many"));
        Assert.Equal(6m, item.QuantityOnHand);
    }

    [Fact]
    public void AssignmentSubmission_ValidatesScoreRange()
    {
        var sub = new AssignmentSubmission { AssignmentId = Guid.NewGuid(), StudentId = Guid.NewGuid() };
        sub.Grade(18.5m, 20m, "Well written", Guid.NewGuid());
        Assert.Equal("Graded", sub.Status);
        Assert.Equal(18.50m, sub.Score);

        Assert.Throws<DomainException>(() => sub.Grade(21m, 20m, "Overflow", Guid.NewGuid()));
        Assert.Throws<DomainException>(() => sub.Grade(-1m, 20m, "Negative", Guid.NewGuid()));
    }
}
