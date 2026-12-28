using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Application.Common;

namespace OmegaSchool.Api.Endpoints;

public sealed class RazorpayOrders(HttpClient client, ISecretProtector protector)
{
    public async Task<bool> VerifyAsync(PaymentGatewayConfig config, OnlinePaymentOrder order,
        decimal postedRefunds, CancellationToken ct)
    {
        if (config.MerchantId?.StartsWith(config.IsLiveMode ? "rzp_live_" : "rzp_test_", StringComparison.Ordinal) != true ||
            string.IsNullOrWhiteSpace(config.EncryptedApiSecret) || string.IsNullOrWhiteSpace(order.ProviderOrderId) ||
            string.IsNullOrWhiteSpace(order.ProviderPaymentId) ||
            !System.Text.RegularExpressions.Regex.IsMatch(order.ProviderPaymentId, "^pay_[A-Za-z0-9_]+$"))
            throw DomainException.Validation("Check provider credentials and payment identifiers.");
        var credentials = $"{config.MerchantId}:{protector.Unprotect(config.EncryptedApiSecret)}";
        using var request = new HttpRequestMessage(HttpMethod.Get, $"https://api.razorpay.com/v1/payments/{order.ProviderPaymentId}");
        request.Headers.Authorization = new AuthenticationHeaderValue("Basic", Convert.ToBase64String(Encoding.UTF8.GetBytes(credentials)));
        using var response = await client.SendAsync(request, ct);
        if (!response.IsSuccessStatusCode) throw DomainException.Conflict("Provider lookup failed. No ledger changes made.");
        var data = await response.Content.ReadFromJsonAsync<JsonElement>(ct);
        bool Same(string key, string value) => data.TryGetProperty(key, out var field) &&
            field.ValueKind == JsonValueKind.String && field.GetString() == value;
        bool Amount(string key, decimal rupees) => data.TryGetProperty(key, out var field) &&
            field.ValueKind == JsonValueKind.Number && field.TryGetInt64(out var paise) && paise == rupees * 100m;
        return data.ValueKind == JsonValueKind.Object && Same("id", order.ProviderPaymentId) &&
            Same("order_id", order.ProviderOrderId) && Same("currency", "INR") && order.Currency == "INR" &&
            Same("status", order.Status == OnlinePaymentStatus.Refunded ? "refunded" : "captured") &&
            data.TryGetProperty("captured", out var captured) && captured.ValueKind == JsonValueKind.True &&
            Amount("amount", order.Amount) && Amount("amount_refunded", postedRefunds);
    }

    public async Task<string> CreateAsync(PaymentGatewayConfig config, decimal amount, string number, CancellationToken ct)
    {
        if (config.MerchantId?.StartsWith(config.IsLiveMode ? "rzp_live_" : "rzp_test_", StringComparison.Ordinal) != true ||
            string.IsNullOrWhiteSpace(config.EncryptedApiSecret) || string.IsNullOrWhiteSpace(config.EncryptedWebhookSecret))
            throw DomainException.Validation("Configure a matching Razorpay key, API secret and webhook secret.");
        var credentials = $"{config.MerchantId}:{protector.Unprotect(config.EncryptedApiSecret)}";
        using var request = new HttpRequestMessage(HttpMethod.Post, "https://api.razorpay.com/v1/orders");
        request.Headers.Authorization = new AuthenticationHeaderValue("Basic", Convert.ToBase64String(Encoding.UTF8.GetBytes(credentials)));
        var paise = checked((long)(amount * 100));
        request.Content = JsonContent.Create(new { amount = paise, currency = "INR", receipt = number });
        using var response = await client.SendAsync(request, ct);
        if (!response.IsSuccessStatusCode) throw DomainException.Conflict("Razorpay did not confirm the order. Check the provider dashboard before retrying.");
        var order = await response.Content.ReadFromJsonAsync<JsonElement>(ct);
        if (!order.TryGetProperty("id", out var id) || id.GetString()?.StartsWith("order_", StringComparison.Ordinal) != true ||
            order.GetProperty("amount").GetInt64() != paise || order.GetProperty("currency").GetString() != "INR" ||
            order.GetProperty("receipt").GetString() != number || order.GetProperty("status").GetString() != "created")
            throw DomainException.Conflict("Provider confirmation does not match this order.");
        return id.GetString()!;
    }
}
