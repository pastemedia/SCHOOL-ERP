using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Application.Common;

namespace OmegaSchool.Api.Endpoints;

public sealed class RazorpayOrders(HttpClient client, ISecretProtector protector)
{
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
