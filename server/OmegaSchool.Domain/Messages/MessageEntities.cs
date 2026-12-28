using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Messages;

public class Notice : AuditableEntity
{
    public string Title { get; set; } = string.Empty;
    public string Body { get; set; } = string.Empty;
    public string Priority { get; set; } = "Normal";
    public DateTimeOffset PublishedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? ExpiresAtUtc { get; set; }
    public bool IsActive { get; set; } = true;
    public ICollection<NoticeAudience> Audiences { get; set; } = [];
    public ICollection<NoticeAcknowledgement> Acknowledgements { get; set; } = [];
}

public class NoticeAudience : AuditableEntity
{
    public Guid NoticeId { get; set; }
    public string TargetType { get; set; } = "School"; // School, Grade, Section, Role, User
    public string? TargetValue { get; set; }
}

public class NoticeAcknowledgement : AuditableEntity
{
    public Guid NoticeId { get; set; }
    public Guid UserId { get; set; }
    public DateTimeOffset AcknowledgedAtUtc { get; set; } = DateTimeOffset.UtcNow;
}

public class MessageOutbox : AuditableEntity
{
    public string Channel { get; set; } = "Push";
    public Guid? RecipientUserId { get; set; }
    public Guid? NoticeId { get; set; }
    public DateTimeOffset? NextAttempt { get; set; }
    public string SanitizedTitle { get; set; } = "New school notice";
    public string SanitizedBody { get; set; } = "Open Omega School ERP to view details.";
    public string Status { get; set; } = "Pending";
    public int AttemptCount { get; set; }
    public string? LastError { get; set; }
}

public sealed class ChatMessage : AuditableEntity
{
    public string Room { get; set; } = "";
    public Guid SenderId { get; set; }
    public string SenderName { get; set; } = "";
    public string Body { get; set; } = "";
    public Guid ClientId { get; set; }
    public DateTimeOffset? RemovedAt { get; set; }
    public Guid? ReplyTo { get; set; }
    public bool Reported { get; set; }
}

public sealed class ChatRead : AuditableEntity
{
    public string Room { get; set; } = "";
    public Guid UserId { get; set; }
    public DateTimeOffset SeenThrough { get; set; }
}

public sealed class ChatPolicy : AuditableEntity
{
    public Guid SectionId { get; set; }
    public bool AnnouncementsOnly { get; set; }
    public int? RetentionDays { get; set; }
}
