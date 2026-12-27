using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Docs;

public class Attachment : AuditableEntity
{
    public string OpaqueKey { get; set; } = string.Empty;
    public string OriginalFileName { get; set; } = string.Empty;
    public string ContentType { get; set; } = string.Empty;
    public long SizeBytes { get; set; }
    public string Sha256 { get; set; } = string.Empty;
    public string OwnerResourceType { get; set; } = string.Empty;
    public Guid? OwnerResourceId { get; set; }
    public bool IsOrphaned { get; set; }
    public DateTimeOffset? DeletedAtUtc { get; set; }
}

public class DocumentTemplate : AuditableEntity
{
    public string TemplateKey { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string PageSize { get; set; } = "A4";
    public string Orientation { get; set; } = "Portrait";
    public int ActiveVersionNumber { get; set; } = 1;
    public ICollection<TemplateVersion> Versions { get; set; } = [];
}

public class TemplateVersion : AuditableEntity
{
    public Guid TemplateId { get; set; }
    public int VersionNumber { get; set; } = 1;
    public string HtmlContent { get; set; } = string.Empty;
    public string CssContent { get; set; } = string.Empty;
    public string ContentSha256 { get; set; } = string.Empty;
    public bool IsPublished { get; set; } = true;
}

public class DocumentIssue : AuditableEntity
{
    public string DocumentType { get; set; } = string.Empty;
    public Guid SourceId { get; set; }
    public string DocumentNumber { get; set; } = string.Empty;
    public Guid TemplateVersionId { get; set; }
    public string ContentSha256 { get; set; } = string.Empty;
    public int PrintCount { get; set; } = 1;
    public bool IsCopy { get; set; }
    public DateTimeOffset IssuedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public Guid IssuedByUserId { get; set; }
}
