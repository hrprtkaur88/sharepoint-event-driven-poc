using System.Security.Cryptography.X509Certificates;
using Azure.Core;
using Azure.Identity;
using Azure.Messaging.ServiceBus;
using Microsoft.Extensions.Configuration;

var config = BuildConfiguration();
var settings = config.GetSection("ServiceBus").Get<ServiceBusSettings>() ?? throw new InvalidOperationException("Missing ServiceBus settings.");
var auth = config.GetSection("Auth").Get<AuthSettings>() ?? new AuthSettings();

if (string.IsNullOrWhiteSpace(settings.FullyQualifiedNamespace) || string.IsNullOrWhiteSpace(settings.QueueName))
{
    throw new InvalidOperationException("ServiceBus:FullyQualifiedNamespace and ServiceBus:QueueName are required.");
}

var argsMap = ParseArgs(args);
var mode = argsMap.TryGetValue("mode", out var modeValue) ? modeValue : "mock";
var count = argsMap.TryGetValue("count", out var countValue) && int.TryParse(countValue, out var parsedCount) ? parsedCount : 1;
var delaySeconds = argsMap.TryGetValue("delaySeconds", out var delayValue) && int.TryParse(delayValue, out var parsedDelay) ? parsedDelay : 0;
var invalidPayload = argsMap.TryGetValue("invalid", out var invalidValue) && bool.TryParse(invalidValue, out var parsedInvalid) && parsedInvalid;

TokenCredential credential = BuildCredential(auth);
await using var client = new ServiceBusClient(settings.FullyQualifiedNamespace, credential);
await using var sender = client.CreateSender(settings.QueueName);

Console.WriteLine($"Publishing mode={mode}, count={count}, queue={settings.QueueName}, namespace={settings.FullyQualifiedNamespace}");

for (var i = 1; i <= count; i++)
{
    var payload = BuildMockPayload(i);
    var body = invalidPayload
        ? BinaryData.FromString("{\"bad\":\"payload\"}")
        : BinaryData.FromObjectAsJson(payload);

    var message = new ServiceBusMessage(body)
    {
        MessageId = payload.CorrelationId,
        Subject = payload.EventType,
        ContentType = "application/json",
        CorrelationId = payload.CorrelationId
    };

    if (!invalidPayload)
    {
        message.ApplicationProperties["eventType"] = payload.EventType;
        message.ApplicationProperties["siteUrl"] = payload.SiteUrl;
        message.ApplicationProperties["listId"] = payload.ListId;
        message.ApplicationProperties["itemId"] = payload.ItemId;
    }

    await sender.SendMessageAsync(message);
    Console.WriteLine($"[{DateTimeOffset.UtcNow:O}] Sent message: id={payload.CorrelationId}, eventType={payload.EventType}, itemId={payload.ItemId}, invalid={invalidPayload}");

    if (delaySeconds > 0 && i < count)
    {
        await Task.Delay(TimeSpan.FromSeconds(delaySeconds));
    }
}

Console.WriteLine("Publish complete.");

static IConfigurationRoot BuildConfiguration()
{
    return new ConfigurationBuilder()
        .SetBasePath(AppContext.BaseDirectory)
        .AddJsonFile("appsettings.json", optional: true, reloadOnChange: false)
        .AddEnvironmentVariables()
        .Build();
}

static Dictionary<string, string> ParseArgs(string[] args)
{
    var output = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
    for (var i = 0; i < args.Length; i++)
    {
        var token = args[i];
        if (!token.StartsWith("--", StringComparison.Ordinal))
        {
            continue;
        }

        var key = token[2..];
        var nextValue = i + 1 < args.Length && !args[i + 1].StartsWith("--", StringComparison.Ordinal)
            ? args[++i]
            : "true";

        output[key] = nextValue;
    }

    return output;
}

static TokenCredential BuildCredential(AuthSettings auth)
{
    if (auth.Mode.Equals("ClientCertificate", StringComparison.OrdinalIgnoreCase))
    {
        if (string.IsNullOrWhiteSpace(auth.TenantId) || string.IsNullOrWhiteSpace(auth.ClientId) || string.IsNullOrWhiteSpace(auth.CertificatePath))
        {
            throw new InvalidOperationException("ClientCertificate mode requires Auth:TenantId, Auth:ClientId, Auth:CertificatePath.");
        }

        var cert = string.IsNullOrWhiteSpace(auth.CertificatePassword)
            ? new X509Certificate2(auth.CertificatePath)
            : new X509Certificate2(auth.CertificatePath, auth.CertificatePassword);

        return new ClientCertificateCredential(auth.TenantId, auth.ClientId, cert);
    }

    if (auth.Mode.Equals("ManagedIdentity", StringComparison.OrdinalIgnoreCase))
    {
        return string.IsNullOrWhiteSpace(auth.ClientId)
            ? new ManagedIdentityCredential()
            : new ManagedIdentityCredential(auth.ClientId);
    }

    if (auth.Mode.Equals("AzureCli", StringComparison.OrdinalIgnoreCase))
    {
        return new AzureCliCredential();
    }

    return new DefaultAzureCredential();
}

static SharePointEventPayload BuildMockPayload(int index)
{
    var eventType = index % 2 == 0 ? "ItemModified" : "ItemCreated";
    return new SharePointEventPayload(
        EventType: eventType,
        SiteUrl: "https://onprem.contoso.local/sites/workflows",
        ListId: "Tasks",
        ItemId: index,
        CorrelationId: Guid.NewGuid().ToString("N"),
        EventTimestampUtc: DateTimeOffset.UtcNow
    );
}

internal sealed record SharePointEventPayload(
    string EventType,
    string SiteUrl,
    string ListId,
    int ItemId,
    string CorrelationId,
    DateTimeOffset EventTimestampUtc
);

internal sealed class ServiceBusSettings
{
    public string FullyQualifiedNamespace { get; init; } = string.Empty;
    public string QueueName { get; init; } = string.Empty;
}

internal sealed class AuthSettings
{
    public string Mode { get; init; } = "Default";
    public string TenantId { get; init; } = string.Empty;
    public string ClientId { get; init; } = string.Empty;
    public string CertificatePath { get; init; } = string.Empty;
    public string CertificatePassword { get; init; } = string.Empty;
}
