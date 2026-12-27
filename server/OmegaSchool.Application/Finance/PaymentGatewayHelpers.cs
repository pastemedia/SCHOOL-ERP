using System.Globalization;
using System.Security.Cryptography;
using System.Text;

namespace OmegaSchool.Application.Finance;

public static class PaymentGatewayHelpers
{
    public static bool VerifyHmacSha256Hex(string payload, string secret, string? providedSignatureHex)
    {
        if (string.IsNullOrEmpty(secret) || string.IsNullOrWhiteSpace(providedSignatureHex))
        {
            return false;
        }

        var normalized = providedSignatureHex.Trim();
        if (normalized.StartsWith("sha256=", StringComparison.OrdinalIgnoreCase))
        {
            normalized = normalized[7..].Trim();
        }

        var expectedBytes = HMACSHA256.HashData(Encoding.UTF8.GetBytes(secret), Encoding.UTF8.GetBytes(payload));
        var expectedHex = Convert.ToHexStringLower(expectedBytes);
        var providedHex = normalized.ToLowerInvariant();

        var expectedUtf8 = Encoding.UTF8.GetBytes(expectedHex);
        var providedUtf8 = Encoding.UTF8.GetBytes(providedHex);
        return expectedUtf8.Length == providedUtf8.Length
               && CryptographicOperations.FixedTimeEquals(expectedUtf8, providedUtf8);
    }

    public static string BuildUpiIntentUri(string vpa, string payeeName, string orderRef, decimal amount, string note)
    {
        var amt = decimal.Round(amount, 2, MidpointRounding.AwayFromZero).ToString("0.00", CultureInfo.InvariantCulture);
        return $"upi://pay?pa={Uri.EscapeDataString(vpa.Trim())}"
               + $"&pn={Uri.EscapeDataString(payeeName.Trim())}"
               + $"&tr={Uri.EscapeDataString(orderRef.Trim())}"
               + $"&am={amt}"
               + "&cu=INR"
               + $"&tn={Uri.EscapeDataString(note.Trim())}";
    }

    public static bool IsValidApaarId(string? apaar)
    {
        if (string.IsNullOrWhiteSpace(apaar)) return false;
        var trimmed = apaar.Trim();
        if (trimmed.Length != 12) return false;
        foreach (var ch in trimmed)
        {
            if (ch is < '0' or > '9') return false;
        }
        return true;
    }
}
