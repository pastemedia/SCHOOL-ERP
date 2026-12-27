using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Lms;

public class Assignment : AuditableEntity
{
    public Guid SectionId { get; set; }
    public Guid SubjectId { get; set; }
    public Guid CreatedByTeacherId { get; set; }
    public string Title { get; set; } = string.Empty;
    public string Description { get; set; } = string.Empty;
    public DateOnly DueDate { get; set; }
    public decimal MaxScore { get; set; } = 100m;
    public Guid? AttachmentId { get; set; }
}

public class AssignmentSubmission : AuditableEntity
{
    public Guid AssignmentId { get; set; }
    public Guid StudentId { get; set; }
    public string ResponseText { get; set; } = string.Empty;
    public Guid? AttachmentId { get; set; }
    public DateTimeOffset SubmittedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public string Status { get; set; } = "Submitted"; // Submitted, Graded
    public decimal? Score { get; set; }
    public string? Feedback { get; set; }
    public DateTimeOffset? GradedAtUtc { get; set; }
    public Guid? GradedByUserId { get; set; }

    public void Grade(decimal score, decimal maxScore, string? feedback, Guid graderUserId)
    {
        if (score < 0m || score > maxScore)
        {
            throw DomainException.Validation($"Submission score must be between 0 and {maxScore:F2}.");
        }
        Score = decimal.Round(score, 2, MidpointRounding.AwayFromZero);
        Feedback = feedback?.Trim();
        Status = "Graded";
        GradedAtUtc = DateTimeOffset.UtcNow;
        GradedByUserId = graderUserId;
    }
}
