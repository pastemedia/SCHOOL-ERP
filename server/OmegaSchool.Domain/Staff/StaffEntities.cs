using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Staff;

public enum LeaveStatus
{
    Pending = 0,
    Approved = 1,
    Rejected = 2
}

public enum SalaryComponentType
{
    Allowance = 0,
    Deduction = 1
}

public enum PayrollRunStatus
{
    Draft = 0,
    Posted = 1,
    Reversed = 2
}

public class Employee : AuditableEntity
{
    public string EmployeeCode { get; set; } = string.Empty;
    public string FullName { get; set; } = string.Empty;
    public string Department { get; set; } = "Academics";
    public string Designation { get; set; } = "Teacher";
    public string? Email { get; set; }
    public string? Phone { get; set; }
    public DateOnly JoinDate { get; set; } = DateOnly.FromDateTime(DateTime.UtcNow);
    public DateOnly? TerminationDate { get; set; }
    public decimal BasicMonthlySalary { get; set; }
    public bool IsActive { get; set; } = true;
    public Guid? UserId { get; set; }
}

public class EmployeeContract : AuditableEntity
{
    public Guid EmployeeId { get; set; }
    public string ContractType { get; set; } = "FullTime";
    public DateOnly StartDate { get; set; }
    public DateOnly? EndDate { get; set; }
    public decimal BasicMonthlySalary { get; set; }
    public bool IsCurrent { get; set; } = true;
}

public class StaffLeave : AuditableEntity
{
    public Guid EmployeeId { get; set; }
    public string LeaveType { get; set; } = "Casual";
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public string Reason { get; set; } = string.Empty;
    public LeaveStatus Status { get; set; } = LeaveStatus.Pending;
    public Guid? DecidedByUserId { get; set; }
    public DateTimeOffset? DecidedAtUtc { get; set; }
}

public class SalaryComponent : AuditableEntity
{
    public Guid? EmployeeId { get; set; }
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public SalaryComponentType Type { get; set; }
    public decimal? FlatAmount { get; set; }
    public decimal? PercentageOfBasic { get; set; }
    public bool IsActive { get; set; } = true;
}

public class PayPeriod : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public bool IsClosed { get; set; }
}

public class PayrollRun : AuditableEntity
{
    public string RunNumber { get; set; } = string.Empty;
    public string PayPeriodCode { get; set; } = string.Empty;
    public PayrollRunStatus Status { get; set; } = PayrollRunStatus.Draft;
    public decimal TotalGross { get; set; }
    public decimal TotalDeductions { get; set; }
    public decimal TotalNet { get; set; }
    public Guid? PostedJournalId { get; set; }
    public Guid? ReversalJournalId { get; set; }
    public string? ReversalReason { get; set; }
    public DateTimeOffset? PostedAtUtc { get; set; }

    public ICollection<Payslip> Payslips { get; set; } = [];
}

public class Payslip : AuditableEntity
{
    public Guid PayrollRunId { get; set; }
    public Guid EmployeeId { get; set; }
    public string EmployeeNameSnapshot { get; set; } = string.Empty;
    public string EmployeeCodeSnapshot { get; set; } = string.Empty;
    public decimal BasicPay { get; set; }
    public decimal TotalAllowances { get; set; }
    public decimal TotalDeductions { get; set; }
    public decimal NetPay { get; set; }
    public string BreakdownJson { get; set; } = "[]";
    public int PrintCount { get; set; }

    public static decimal ComputeNet(decimal basicPay, decimal totalAllowances, decimal totalDeductions)
    {
        var basic = Money.NonNegative(basicPay, "Basic pay").Amount;
        var allow = Money.NonNegative(totalAllowances, "Allowances").Amount;
        var ded = Money.NonNegative(totalDeductions, "Deductions").Amount;
        var net = decimal.Round(basic + allow - ded, 2, MidpointRounding.AwayFromZero);
        if (net < 0m)
        {
            throw DomainException.Validation($"Net pay cannot be negative ({net:F2}). Check salary deductions.");
        }
        return net;
    }
}
