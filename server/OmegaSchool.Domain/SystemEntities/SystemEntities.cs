using System.Security.Cryptography;
using System.Text;
using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.SystemEntities;

public class AuditEvent : Entity
{
    public Guid SchoolId { get; set; }
    public Guid? ActorUserId { get; set; }
    public string ActorName { get; set; } = "system";
    public string Action { get; set; } = string.Empty;
    public string ResourceType { get; set; } = string.Empty;
    public string ResourceId { get; set; } = string.Empty;
    public string Outcome { get; set; } = "Success";
    public string? Reason { get; set; }
    public string? TraceId { get; set; }
    public string? DetailsRedactedJson { get; set; }
    public DateTimeOffset OccurredAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public string PrevHash { get; set; } = "GENESIS";
    public string EntryHash { get; set; } = string.Empty;

    public string ComputeExpectedHash(string previousHash)
    {
        var normalizedPrev = string.IsNullOrWhiteSpace(previousHash) ? "GENESIS" : previousHash;
        var timestamp = OccurredAtUtc.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.ffffffZ", System.Globalization.CultureInfo.InvariantCulture);
        var payload = $"{normalizedPrev}|{SchoolId}|{ActorUserId}|{Action}|{ResourceType}|{ResourceId}|{Outcome}|{Reason}|{timestamp}";
        return Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(payload)));
    }

    public void ComputeHash(string previousHash)
    {
        PrevHash = string.IsNullOrWhiteSpace(previousHash) ? "GENESIS" : previousHash;
        EntryHash = ComputeExpectedHash(PrevHash);
    }

    public bool VerifyHash(string expectedPreviousHash)
    {
        var normalizedPrev = string.IsNullOrWhiteSpace(expectedPreviousHash) ? "GENESIS" : expectedPreviousHash;
        if (!string.Equals(PrevHash, normalizedPrev, StringComparison.Ordinal)) return false;
        return string.Equals(EntryHash, ComputeExpectedHash(normalizedPrev), StringComparison.Ordinal);
    }
}

public class OutboxMessage : Entity
{
    public Guid SchoolId { get; set; }
    public string EventType { get; set; } = string.Empty;
    public string PayloadJson { get; set; } = "{}";
    public DateTimeOffset CreatedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? ProcessedAtUtc { get; set; }
    public int RetryCount { get; set; }
    public string? LastError { get; set; }
}

public class BackgroundJob : AuditableEntity
{
    public string JobType { get; set; } = string.Empty;
    public string PayloadJson { get; set; } = "{}";
    public string Status { get; set; } = "Queued"; // Queued, Running, Completed, Failed, DeadLetter
    public int Attempts { get; set; }
    public int MaxAttempts { get; set; } = 3;
    public DateTimeOffset NextRunAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? StartedAtUtc { get; set; }
    public DateTimeOffset? CompletedAtUtc { get; set; }
    public string? ResultPath { get; set; }
    public string? ResultContentType { get; set; }
    public string? ResultFileName { get; set; }
    public string? ErrorMessage { get; set; }
    public Guid? RequestedByUserId { get; set; }
}

public class IdempotencyKey : Entity
{
    public Guid SchoolId { get; set; }
    public string Key { get; set; } = string.Empty;
    public string RequestPath { get; set; } = string.Empty;
    public string RequestHash { get; set; } = string.Empty;
    public int StatusCode { get; set; }
    public string ResponseBodyJson { get; set; } = "{}";
    public string ContentType { get; set; } = "application/json";
    public DateTimeOffset CreatedAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class ChangeFeedEntry
{
    public long SequenceId { get; set; }
    public Guid SchoolId { get; set; }
    public string EntityType { get; set; } = string.Empty;
    public Guid EntityId { get; set; }
    public string Operation { get; set; } = "Upsert"; // Upsert, Delete, Tombstone
    public Guid? ScopeSectionId { get; set; }
    public Guid? ScopeStudentId { get; set; }
    public string? ScopeRole { get; set; }
    public long Version { get; set; } = 1;
    public string PayloadJson { get; set; } = "{}";
    public DateTimeOffset OccurredAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class SyncCursor : AuditableEntity
{
    public Guid UserId { get; set; }
    public Guid DeviceId { get; set; }
    public long LastSequenceId { get; set; }
    public string ScopeHash { get; set; } = string.Empty;
    public DateTimeOffset UpdatedSyncAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class ProcessedSyncCommand : Entity
{
    public Guid SchoolId { get; set; }
    public Guid ClientCommandId { get; set; }
    public Guid UserId { get; set; }
    public Guid DeviceId { get; set; }
    public string CommandType { get; set; } = string.Empty;
    public string Status { get; set; } = "Accepted";
    public string ResponseJson { get; set; } = "{}";
    public DateTimeOffset ProcessedAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class BackupRun : AuditableEntity
{
    public string BackupType { get; set; } = "PortableEncrypted";
    public string DestinationPath { get; set; } = string.Empty;
    public string Status { get; set; } = "Running";
    public long SizeBytes { get; set; }
    public string? BundleSha256 { get; set; }
    public bool IsVerified { get; set; }
    public DateTimeOffset StartedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? CompletedAtUtc { get; set; }
    public DateTimeOffset? VerifiedAtUtc { get; set; }
    public string? SummaryMessage { get; set; }
}
