using System.Security.Claims;
using OmegaSchool.Application.Common;

namespace OmegaSchool.Api.Security;

public sealed class HttpCurrentUserContext : ICurrentUserContext
{
    private readonly IHttpContextAccessor _accessor;

    public HttpCurrentUserContext(IHttpContextAccessor accessor)
    {
        _accessor = accessor;
    }

    private ClaimsPrincipal? Principal => _accessor.HttpContext?.User;

    public bool IsAuthenticated => Principal?.Identity?.IsAuthenticated == true;

    public Guid UserId =>
        Guid.TryParse(Principal?.FindFirstValue(ClaimTypes.NameIdentifier) ?? Principal?.FindFirstValue("sub"), out var id)
            ? id
            : Guid.Empty;

    public Guid SchoolId =>
        Guid.TryParse(Principal?.FindFirstValue("school_id"), out var id)
            ? id
            : Guid.Empty;

    public Guid? DeviceId =>
        Guid.TryParse(Principal?.FindFirstValue("device_id"), out var id)
            ? id
            : null;

    public string UserName => Principal?.FindFirstValue(ClaimTypes.Name) ?? Principal?.FindFirstValue("unique_name") ?? "anonymous";

    public string? TraceId => _accessor.HttpContext?.TraceIdentifier;

    public bool IsRemoteRequest
    {
        get
        {
            var http = _accessor.HttpContext;
            if (http is null) return false;
            if (http.Request.Headers.ContainsKey("CF-Connecting-IP") || http.Request.Headers.ContainsKey("X-Omega-Remote"))
                return true;
            var ip = http.Connection.RemoteIpAddress;
            if (ip is null) return false;
            return !System.Net.IPAddress.IsLoopback(ip) && !IsPrivateLan(ip);
        }
    }

    public IReadOnlySet<string> Roles =>
        Principal?.FindAll(ClaimTypes.Role).Select(c => c.Value).ToHashSet(StringComparer.OrdinalIgnoreCase)
        ?? new HashSet<string>(StringComparer.OrdinalIgnoreCase);

    public bool IsInRole(string role) => Roles.Contains(role);
    public bool IsInAnyRole(params string[] roles) => roles.Any(r => Roles.Contains(r));

    private static bool IsPrivateLan(System.Net.IPAddress ip)
    {
        if (ip.IsIPv4MappedToIPv6) ip = ip.MapToIPv4();
        var bytes = ip.GetAddressBytes();
        if (bytes.Length != 4) return false;
        return bytes[0] == 10
               || (bytes[0] == 172 && bytes[1] >= 16 && bytes[1] <= 31)
               || (bytes[0] == 192 && bytes[1] == 168);
    }
}

public sealed class JwtTokenService
{
    private readonly byte[] _signingKey;
    private readonly string _issuer;
    private readonly string _audience;

    public JwtTokenService(IConfiguration config, string? dataDir = null, bool isProduction = false)
    {
        var configured = config["Jwt:SigningKey"] ?? Environment.GetEnvironmentVariable("OMEGA_JWT_KEY");
        string secret;
        if (!string.IsNullOrWhiteSpace(configured))
        {
            if (isProduction && configured.Length < 32)
            {
                throw new InvalidOperationException("Jwt:SigningKey / OMEGA_JWT_KEY must be at least 32 characters in Production.");
            }
            secret = configured;
        }
        else if (!string.IsNullOrWhiteSpace(dataDir))
        {
            var keyPath = Path.Combine(dataDir, "config", ".jwt.key");
            if (File.Exists(keyPath))
            {
                secret = File.ReadAllText(keyPath).Trim();
            }
            else
            {
                Directory.CreateDirectory(Path.GetDirectoryName(keyPath)!);
                secret = Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(48));
                File.WriteAllText(keyPath, secret);
                try
                {
                    if (!OperatingSystem.IsWindows())
                    {
                        File.SetUnixFileMode(keyPath, UnixFileMode.UserRead | UnixFileMode.UserWrite);
                    }
                }
                catch { /* ignore filesystem permission errors on mounts */ }
            }
        }
        else
        {
            secret = Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(48));
        }

        _signingKey = System.Text.Encoding.UTF8.GetBytes(secret.PadRight(48, '0'));
        _issuer = config["Jwt:Issuer"] ?? "OmegaSchoolERP";
        _audience = config["Jwt:Audience"] ?? "OmegaSchoolERP.Clients";
    }

    public byte[] SigningKeyBytes => _signingKey;
    public string Issuer => _issuer;
    public string Audience => _audience;

    public (string Token, DateTimeOffset ExpiresAtUtc) IssueAccessToken(
        Guid userId,
        Guid schoolId,
        string userName,
        IEnumerable<string> roles,
        Guid? deviceId = null,
        int lifetimeMinutes = 30, Guid? familyId = null, int accessVersion = 0)
    {
        var now = DateTimeOffset.UtcNow;
        var expires = now.AddMinutes(lifetimeMinutes);

        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, userId.ToString()),
            new(ClaimTypes.Name, userName),
            new("school_id", schoolId.ToString()),
            new("account_version", accessVersion.ToString()),
            new("jti", Guid.NewGuid().ToString("N"))
        };

        if (deviceId is not null)
        {
            if (familyId.HasValue) claims.Add(new Claim("session_family", familyId.Value.ToString()));
            claims.Add(new Claim("device_id", deviceId.Value.ToString()));
        }

        foreach (var role in roles.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            claims.Add(new Claim(ClaimTypes.Role, role));
        }

        var creds = new Microsoft.IdentityModel.Tokens.SigningCredentials(
            new Microsoft.IdentityModel.Tokens.SymmetricSecurityKey(_signingKey),
            Microsoft.IdentityModel.Tokens.SecurityAlgorithms.HmacSha256);

        var token = new System.IdentityModel.Tokens.Jwt.JwtSecurityToken(
            issuer: _issuer,
            audience: _audience,
            claims: claims,
            notBefore: now.UtcDateTime,
            expires: expires.UtcDateTime,
            signingCredentials: creds);

        return (new System.IdentityModel.Tokens.Jwt.JwtSecurityTokenHandler().WriteToken(token), expires);
    }
}
