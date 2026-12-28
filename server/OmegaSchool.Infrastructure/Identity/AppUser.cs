using Microsoft.AspNetCore.Identity;

namespace OmegaSchool.Infrastructure.Identity;

public class AppUser : IdentityUser<Guid>
{
    public Guid SchoolId { get; set; }
    public string FullName { get; set; } = string.Empty;
    public int AccessVersion { get; set; }
    public bool IsActive { get; set; } = true;
    public bool MfaEnabled { get; set; }
    public string? TotpSecretProtected { get; set; }
    public DateTimeOffset? AccessExpiresAtUtc { get; set; } // Used for time-limited Auditor / Support access
    public DateTimeOffset CreatedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? LastLoginAtUtc { get; set; }
}

public class AppRole : IdentityRole<Guid>
{
    public string? Description { get; set; }
}
