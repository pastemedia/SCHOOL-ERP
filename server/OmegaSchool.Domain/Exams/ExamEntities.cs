using OmegaSchool.Domain.Common;

namespace OmegaSchool.Domain.Exams;

public class GradingScheme : AuditableEntity
{
    public string Code { get; set; } = string.Empty;
    public string Name { get; set; } = string.Empty;
    public string Board { get; set; } = "BSEM";
    public bool IsDefault { get; set; }
    public string BandsJson { get; set; } = "[]";
}

public class GradeBand
{
    public string Grade { get; set; } = string.Empty;
    public decimal MinPercentage { get; set; }
    public decimal MaxPercentage { get; set; }
    public decimal? GradePoint { get; set; }
    public string? Remarks { get; set; }
}

public class Exam : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid? TermId { get; set; }
    public Guid GradeLevelId { get; set; }
    public Guid GradingSchemeId { get; set; }
    public string Name { get; set; } = string.Empty;
    public string ExamType { get; set; } = "TermExam";
    public DateOnly StartDate { get; set; }
    public DateOnly EndDate { get; set; }
    public string Status { get; set; } = "Draft";
    public bool ShowPeerRank { get; set; } = false;

    public ICollection<ExamSubject> Subjects { get; set; } = [];
}

public class ExamSubject : AuditableEntity
{
    public Guid ExamId { get; set; }
    public Guid SubjectId { get; set; }
    public decimal MaxMarks { get; set; } = 100m;
    public decimal PassMarks { get; set; } = 33m;
    public int Version { get; set; } = 1;
}

public class MarkEntry : AuditableEntity
{
    public Guid ExamId { get; set; }
    public Guid ExamSubjectId { get; set; }
    public Guid EnrolmentId { get; set; }
    public Guid StudentId { get; set; }
    public decimal? MarksObtained { get; set; }
    public bool IsAbsent { get; set; }
    public bool IsExempt { get; set; }
    public string? Remarks { get; set; }
    public string State { get; set; } = "Draft";

    public void ValidateAgainst(decimal maxMarks)
    {
        if (IsAbsent && IsExempt)
        {
            throw DomainException.Validation("A mark entry cannot be both Absent and Exempt.");
        }

        if (IsAbsent || IsExempt)
        {
            if (MarksObtained is not null)
            {
                throw DomainException.Validation("Absent or Exempt entries must not have numeric marks.");
            }
            return;
        }

        if (MarksObtained is null)
        {
            throw DomainException.Validation("Numeric marks are required unless marked Absent or Exempt.");
        }

        if (MarksObtained < 0m || MarksObtained > maxMarks)
        {
            throw DomainException.Validation($"Marks must be between 0 and {maxMarks:F2}.");
        }
    }
}

public class ResultRevision : AuditableEntity
{
    public Guid ExamId { get; set; }
    public Guid StudentId { get; set; }
    public Guid EnrolmentId { get; set; }
    public int RevisionNumber { get; set; } = 1;
    public decimal TotalObtained { get; set; }
    public decimal TotalMaxMarks { get; set; }
    public decimal Percentage { get; set; }
    public string Grade { get; set; } = string.Empty;
    public bool Passed { get; set; }
    public string SnapshotJson { get; set; } = "{}";
    public string? CorrectionReason { get; set; }
    public Guid PublishedByUserId { get; set; }
    public DateTimeOffset PublishedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public bool IsCurrent { get; set; } = true;
}

public class QuestionPaper : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid? ExamId { get; set; }
    public Guid GradeLevelId { get; set; }
    public Guid SubjectId { get; set; }
    public string PaperCode { get; set; } = string.Empty;
    public string Title { get; set; } = string.Empty;
    public string SetLabel { get; set; } = "Set A";
    public int DurationMinutes { get; set; } = 180;
    public decimal MaxMarks { get; set; } = 100m;
    public string Instructions { get; set; } = string.Empty;
    public string QuestionsJson { get; set; } = "[]";
    public Guid? AttachmentId { get; set; }
    public string Status { get; set; } = "Draft"; // Draft, Approved, Archived
    public Guid? ApprovedByUserId { get; set; }
    public DateTimeOffset? ApprovedAtUtc { get; set; }
    public bool IsReleasedToStudents { get; set; } = false;
}

public class Assessment : AuditableEntity
{
    public Guid AcademicYearId { get; set; }
    public Guid SectionId { get; set; }
    public Guid SubjectId { get; set; }
    public Guid? ExamId { get; set; }
    public string Title { get; set; } = string.Empty;
    public string AssessmentType { get; set; } = "Quiz"; // Quiz, ClassTest, Oral, Practical, Project, CCE
    public decimal MaxScore { get; set; } = 20m;
    public decimal WeightagePercent { get; set; } = 10m;
    public DateOnly DueDate { get; set; }
    public string QuestionsJson { get; set; } = "[]";
    public bool IsPublished { get; set; } = false;
    public Guid CreatedByTeacherId { get; set; }
}

public class AssessmentAttempt : AuditableEntity
{
    public Guid AssessmentId { get; set; }
    public Guid StudentId { get; set; }
    public string AnswersJson { get; set; } = "[]";
    public decimal? AutoScore { get; set; }
    public decimal? FinalScore { get; set; }
    public string Status { get; set; } = "Submitted"; // Submitted, Graded
    public string? Feedback { get; set; }
    public DateTimeOffset SubmittedAtUtc { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? GradedAtUtc { get; set; }
    public Guid? GradedByUserId { get; set; }

    public void ApplyGrade(decimal score, decimal maxScore, string? feedback, Guid graderUserId)
    {
        if (score < 0m || score > maxScore)
        {
            throw DomainException.Validation($"Score must be between 0 and {maxScore:F2}.");
        }
        FinalScore = decimal.Round(score, 2, MidpointRounding.AwayFromZero);
        Feedback = feedback?.Trim();
        Status = "Graded";
        GradedAtUtc = DateTimeOffset.UtcNow;
        GradedByUserId = graderUserId;
    }
}

public sealed record AssessmentQuestionItem(
    int Number,
    string Prompt,
    string[]? Options,
    int? CorrectOptionIndex,
    decimal Marks);

public sealed record AssessmentAnswerItem(
    int Number,
    int? SelectedOptionIndex,
    string? TextAnswer);

public static class AssessmentScorer
{
    public static (decimal? AutoScore, bool AllQuestionsAutoGraded) ScoreMcq(
        IReadOnlyList<AssessmentQuestionItem> questions,
        IReadOnlyList<AssessmentAnswerItem> answers,
        decimal maxScore)
    {
        if (questions.Count == 0)
        {
            return (null, false);
        }

        var answerByNumber = answers
            .GroupBy(a => a.Number)
            .ToDictionary(g => g.Key, g => g.Last());

        decimal total = 0m;
        var hasAutoGradable = false;
        var allAutoGradable = true;

        foreach (var q in questions)
        {
            if (q.CorrectOptionIndex is null)
            {
                allAutoGradable = false;
                continue;
            }
            hasAutoGradable = true;
            if (answerByNumber.TryGetValue(q.Number, out var ans) &&
                ans.SelectedOptionIndex == q.CorrectOptionIndex)
            {
                total += Math.Max(0m, q.Marks);
            }
        }

        if (!hasAutoGradable)
        {
            return (null, false);
        }

        var bounded = Math.Min(decimal.Round(total, 2, MidpointRounding.AwayFromZero), maxScore);
        return (bounded, allAutoGradable);
    }
}
