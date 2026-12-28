using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Identity.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Domain.Admissions;
using OmegaSchool.Domain.Attendance;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Docs;
using OmegaSchool.Domain.Events;
using OmegaSchool.Domain.Exams;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Finance;
using OmegaSchool.Domain.Hostel;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Inventory;
using OmegaSchool.Domain.Library;
using OmegaSchool.Domain.Lms;
using OmegaSchool.Domain.Messages;
using OmegaSchool.Domain.School;
using OmegaSchool.Domain.Staff;
using OmegaSchool.Domain.Students;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Domain.Timetable;
using OmegaSchool.Domain.Transport;
using OmegaSchool.Infrastructure.Identity;

namespace OmegaSchool.Infrastructure.Persistence;

public class OmegaSchoolDbContext : IdentityDbContext<AppUser, AppRole, Guid>
{
    public OmegaSchoolDbContext(DbContextOptions<OmegaSchoolDbContext> options) : base(options) { }

    private readonly Dictionary<Guid,DateOnly> _businessDates = new();

    public static DateOnly LocalDate(DateTimeOffset instant, string zone) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(instant, TimeZoneInfo.FindSystemTimeZoneById(zone)).DateTime);

    public async Task<DateOnly> SchoolDateAsync(Guid id)
    {
        if (_businessDates.TryGetValue(id, out var date)) return date;
        var zone = await Schools.Where(s => s.Id == id).Select(s => s.TimeZoneId).SingleAsync();
        return _businessDates[id] = LocalDate(DateTimeOffset.UtcNow, zone);
    }

    // identity
    public DbSet<RefreshSession> RefreshSessions => Set<RefreshSession>();
    public DbSet<PairedDevice> PairedDevices => Set<PairedDevice>();
    public DbSet<PairingToken> PairingTokens => Set<PairingToken>();
    public DbSet<RecoveryEvent> RecoveryEvents => Set<RecoveryEvent>();

    // school
    public DbSet<SchoolProfile> Schools => Set<SchoolProfile>();
    public DbSet<AcademicYear> AcademicYears => Set<AcademicYear>();
    public DbSet<Term> Terms => Set<Term>();
    public DbSet<GradeLevel> GradeLevels => Set<GradeLevel>();
    public DbSet<Course> Courses => Set<Course>();
    public DbSet<Lesson> Lessons => Set<Lesson>();
    public DbSet<LessonCompletion> LessonCompletions => Set<LessonCompletion>();
    public DbSet<Campus> Campuses => Set<Campus>();
    public DbSet<CampusVisit> CampusVisits => Set<CampusVisit>();
    public DbSet<StudentCase> StudentCases => Set<StudentCase>();
    public DbSet<StaffPresence> StaffPresences => Set<StaffPresence>();
    public DbSet<CampusAsset> CampusAssets => Set<CampusAsset>();
    public DbSet<Section> Sections => Set<Section>();
    public DbSet<Subject> Subjects => Set<Subject>();
    public DbSet<TeacherAssignment> TeacherAssignments => Set<TeacherAssignment>();
    public DbSet<NumberingSequence> NumberingSequences => Set<NumberingSequence>();

    // admissions
    public DbSet<Applicant> Applicants => Set<Applicant>();
    public DbSet<AdmissionApplication> AdmissionApplications => Set<AdmissionApplication>();
    public DbSet<ApplicationDocument> ApplicationDocuments => Set<ApplicationDocument>();
    public DbSet<AdmissionReview> AdmissionReviews => Set<AdmissionReview>();
    public DbSet<CsvImportBatch> CsvImportBatches => Set<CsvImportBatch>();

    // students
    public DbSet<Student> Students => Set<Student>();
    public DbSet<Guardian> Guardians => Set<Guardian>();
    public DbSet<StudentGuardian> StudentGuardians => Set<StudentGuardian>();
    public DbSet<Enrolment> Enrolments => Set<Enrolment>();
    public DbSet<StudentTransfer> StudentTransfers => Set<StudentTransfer>();
    public DbSet<ConsentRecord> ConsentRecords => Set<ConsentRecord>();

    // attendance
    public DbSet<AttendanceSession> AttendanceSessions => Set<AttendanceSession>();
    public DbSet<AttendanceRecord> AttendanceRecords => Set<AttendanceRecord>();
    public DbSet<AttendanceCorrection> AttendanceCorrections => Set<AttendanceCorrection>();
    public DbSet<BiometricDeviceConfig> BiometricDeviceConfigs => Set<BiometricDeviceConfig>();
    public DbSet<BiometricImportLog> BiometricImportLogs => Set<BiometricImportLog>();

    // fees
    public DbSet<FeeHead> FeeHeads => Set<FeeHead>();
    public DbSet<FeePlan> FeePlans => Set<FeePlan>();
    public DbSet<FeeRule> FeeRules => Set<FeeRule>();
    public DbSet<Concession> Concessions => Set<Concession>();
    public DbSet<Invoice> Invoices => Set<Invoice>();
    public DbSet<InvoiceLine> InvoiceLines => Set<InvoiceLine>();
    public DbSet<Payment> Payments => Set<Payment>();
    public DbSet<PaymentAllocation> PaymentAllocations => Set<PaymentAllocation>();
    public DbSet<Receipt> Receipts => Set<Receipt>();
    public DbSet<Refund> Refunds => Set<Refund>();
    public DbSet<PaymentGatewayConfig> PaymentGatewayConfigs => Set<PaymentGatewayConfig>();
    public DbSet<OnlinePaymentOrder> OnlinePaymentOrders => Set<OnlinePaymentOrder>();

    // finance
    public DbSet<Account> Accounts => Set<Account>();
    public DbSet<FiscalPeriod> FiscalPeriods => Set<FiscalPeriod>();
    public DbSet<Journal> Journals => Set<Journal>();
    public DbSet<JournalLine> JournalLines => Set<JournalLine>();
    public DbSet<CashSession> CashSessions => Set<CashSession>();
    public DbSet<Reconciliation> Reconciliations => Set<Reconciliation>();

    // exams
    public DbSet<GradingScheme> GradingSchemes => Set<GradingScheme>();
    public DbSet<Exam> Exams => Set<Exam>();
    public DbSet<ExamSubject> ExamSubjects => Set<ExamSubject>();
    public DbSet<MarkEntry> MarkEntries => Set<MarkEntry>();
    public DbSet<ResultRevision> ResultRevisions => Set<ResultRevision>();
    public DbSet<QuestionPaper> QuestionPapers => Set<QuestionPaper>();
    public DbSet<Assessment> Assessments => Set<Assessment>();
    public DbSet<AssessmentAttempt> AssessmentAttempts => Set<AssessmentAttempt>();

    // docs
    public DbSet<Attachment> Attachments => Set<Attachment>();
    public DbSet<DocumentTemplate> DocumentTemplates => Set<DocumentTemplate>();
    public DbSet<TemplateVersion> TemplateVersions => Set<TemplateVersion>();
    public DbSet<DocumentIssue> DocumentIssues => Set<DocumentIssue>();

    // messages
    public DbSet<Notice> Notices => Set<Notice>();
    public DbSet<NoticeAudience> NoticeAudiences => Set<NoticeAudience>();
    public DbSet<NoticeAcknowledgement> NoticeAcknowledgements => Set<NoticeAcknowledgement>();
    public DbSet<ChatMessage> ChatMessages => Set<ChatMessage>();
    public DbSet<ChatRead> ChatReads => Set<ChatRead>();
    public DbSet<ChatPolicy> ChatPolicies => Set<ChatPolicy>();
    public DbSet<MessageOutbox> MessageOutboxes => Set<MessageOutbox>();

    // system
    public DbSet<AuditEvent> AuditEvents => Set<AuditEvent>();
    public DbSet<OutboxMessage> OutboxMessages => Set<OutboxMessage>();
    public DbSet<BackgroundJob> BackgroundJobs => Set<BackgroundJob>();
    public DbSet<IdempotencyKey> IdempotencyKeys => Set<IdempotencyKey>();
    public DbSet<ChangeFeedEntry> ChangeFeedEntries => Set<ChangeFeedEntry>();
    public DbSet<SyncCursor> SyncCursors => Set<SyncCursor>();
    public DbSet<ProcessedSyncCommand> ProcessedSyncCommands => Set<ProcessedSyncCommand>();
    public DbSet<BackupRun> BackupRuns => Set<BackupRun>();

    // timetable (P1)
    public DbSet<TimetableSlot> TimetableSlots => Set<TimetableSlot>();
    public DbSet<TimetableSubstitution> TimetableSubstitutions => Set<TimetableSubstitution>();

    // staff & payroll (P1)
    public DbSet<Employee> Employees => Set<Employee>();
    public DbSet<EmployeeContract> EmployeeContracts => Set<EmployeeContract>();
    public DbSet<StaffLeave> StaffLeaves => Set<StaffLeave>();
    public DbSet<SalaryComponent> SalaryComponents => Set<SalaryComponent>();
    public DbSet<PayPeriod> PayPeriods => Set<PayPeriod>();
    public DbSet<PayrollRun> PayrollRuns => Set<PayrollRun>();
    public DbSet<Payslip> Payslips => Set<Payslip>();

    // library (P1)
    public DbSet<LibraryTitle> LibraryTitles => Set<LibraryTitle>();
    public DbSet<LibraryCopy> LibraryCopies => Set<LibraryCopy>();
    public DbSet<LibraryLoan> LibraryLoans => Set<LibraryLoan>();
    public DbSet<LibraryReservation> LibraryReservations => Set<LibraryReservation>();

    // transport (P1)
    public DbSet<TransportRoute> TransportRoutes => Set<TransportRoute>();
    public DbSet<TransportStop> TransportStops => Set<TransportStop>();
    public DbSet<TransportVehicle> TransportVehicles => Set<TransportVehicle>();
    public DbSet<TransportAssignment> TransportAssignments => Set<TransportAssignment>();

    // inventory (P1)
    public DbSet<InventoryLocation> InventoryLocations => Set<InventoryLocation>();
    public DbSet<InventoryItem> InventoryItems => Set<InventoryItem>();
    public DbSet<StockMovement> StockMovements => Set<StockMovement>();
    public DbSet<PurchaseRequest> PurchaseRequests => Set<PurchaseRequest>();

    // hostel (P1)
    public DbSet<HostelBuilding> HostelBuildings => Set<HostelBuilding>();
    public DbSet<HostelRoom> HostelRooms => Set<HostelRoom>();
    public DbSet<HostelAllocation> HostelAllocations => Set<HostelAllocation>();

    // lms (P1)
    public DbSet<Assignment> Assignments => Set<Assignment>();
    public DbSet<AssignmentSubmission> AssignmentSubmissions => Set<AssignmentSubmission>();

    // events (P1)
    public DbSet<SchoolEvent> SchoolEvents => Set<SchoolEvent>();

    protected override void OnModelCreating(ModelBuilder b)
    {
        base.OnModelCreating(b);
        b.Entity<BoardRevision>(e => {
            e.ToTable("board_revisions", "lms");
            e.HasKey(x => new { x.FileId, x.Revision });
            e.HasOne<BoardFile>().WithMany().HasForeignKey(x => x.FileId);
        });
        b.Entity<BoardFile>(e => {
            e.ToTable("board_files", "lms");
            e.HasIndex(x => new { x.SchoolId, x.OwnerId, x.Updated });
            e.Property(x => x.Revision).IsConcurrencyToken();
        });
        b.Entity<ClassroomDisplay>(e => {
            e.ToTable("classroom_displays", "lms");
            e.HasIndex(x => new { x.SchoolId, x.Asset }).IsUnique();
            e.HasIndex(x => x.TokenHash).IsUnique();
            e.Property(x => x.Version).IsConcurrencyToken();
        });

        // Configure Identity tables under schema 'identity'
        b.Entity<AppUser>().ToTable("users", "identity");
        b.Entity<AppRole>().ToTable("roles", "identity");
        b.Entity<IdentityUserRole<Guid>>().ToTable("user_roles", "identity");
        b.Entity<IdentityUserClaim<Guid>>().ToTable("user_claims", "identity");
        b.Entity<IdentityUserLogin<Guid>>().ToTable("user_logins", "identity");
        b.Entity<IdentityRoleClaim<Guid>>().ToTable("role_claims", "identity");
        b.Entity<IdentityUserToken<Guid>>().ToTable("user_tokens", "identity");

        b.Entity<RefreshSession>(e =>
        {
            e.ToTable("refresh_sessions", "identity");
            e.HasIndex(x => x.TokenHash).IsUnique();
            e.HasIndex(x => new { x.UserId, x.FamilyId });
        });
        b.Entity<PairedDevice>(e =>
        {
            e.ToTable("paired_devices", "identity");
            e.HasIndex(x => new { x.SchoolId, x.UserId });
        });
        b.Entity<PairingToken>(e =>
        {
            e.ToTable("pairing_tokens", "identity");
            e.HasIndex(x => x.TokenHash).IsUnique();
        });
        b.Entity<RecoveryEvent>().ToTable("recovery_events", "identity");

        // school schema
        b.Entity<SchoolProfile>().ToTable("schools", "school");
        b.Entity<AcademicYear>(e =>
        {
            e.ToTable("academic_years", "school");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<Term>().ToTable("terms", "school");
        b.Entity<GradeLevel>(e =>
        {
            e.ToTable("grade_levels", "school");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<Section>(e =>
        {
            e.ToTable("sections", "school");
            e.HasIndex(x => new { x.AcademicYearId, x.GradeLevelId, x.Name }).IsUnique();
        });
        b.Entity<Subject>(e =>
        {
            e.ToTable("subjects", "school");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<TeacherAssignment>(e =>
        {
            e.ToTable("teacher_assignments", "school");
            e.HasIndex(x => new { x.AcademicYearId, x.TeacherUserId, x.SectionId, x.SubjectId });
        });
        b.Entity<NumberingSequence>(e =>
        {
            e.ToTable("numbering_sequences", "school");
            e.HasIndex(x => new { x.SchoolId, x.SequenceKey }).IsUnique();
        });

        // admissions schema
        b.Entity<Applicant>().ToTable("applicants", "admissions");
        b.Entity<AdmissionApplication>(e =>
        {
            e.ToTable("applications", "admissions");
            e.HasIndex(x => new { x.SchoolId, x.ApplicationNumber }).IsUnique();
        });
        b.Entity<ApplicationDocument>().ToTable("application_documents", "admissions");
        b.Entity<AdmissionReview>().ToTable("admission_reviews", "admissions");
        b.Entity<CsvImportBatch>().ToTable("csv_import_batches", "admissions");

        // students schema
        b.Entity<Student>(e =>
        {
            e.ToTable("students", "students");
            e.HasIndex(x => new { x.SchoolId, x.AdmissionNumber }).IsUnique();
            e.HasIndex(x => new { x.SchoolId, x.FullName });
        });
        b.Entity<Guardian>(e =>
        {
            e.ToTable("guardians", "students");
            e.HasIndex(x => new { x.SchoolId, x.UserId });
        });
        b.Entity<StudentGuardian>(e =>
        {
            e.ToTable("student_guardians", "students");
            e.HasIndex(x => new { x.StudentId, x.GuardianId }).IsUnique();
        });
        b.Entity<Enrolment>(e =>
        {
            e.ToTable("enrolments", "students");
            e.HasIndex(x => new { x.AcademicYearId, x.SectionId, x.StudentId });
        });
        b.Entity<StudentTransfer>().ToTable("transfers", "students");
        b.Entity<ConsentRecord>().ToTable("consents", "students");

        // attendance schema
        b.Entity<AttendanceSession>(e =>
        {
            e.ToTable("attendance_sessions", "attendance");
            e.HasIndex(x => new { x.SectionId, x.SessionDate, x.SessionSlot }).IsUnique();
        });
        b.Entity<AttendanceRecord>(e =>
        {
            e.ToTable("attendance_records", "attendance");
            e.HasIndex(x => new { x.AttendanceSessionId, x.EnrolmentId }).IsUnique();
        });
        b.Entity<AttendanceCorrection>().ToTable("attendance_corrections", "attendance");
        b.Entity<BiometricDeviceConfig>(e =>
        {
            e.ToTable("biometric_devices", "attendance");
            e.HasIndex(x => new { x.SchoolId, x.DeviceCode }).IsUnique();
        });
        b.Entity<BiometricImportLog>(e =>
        {
            e.ToTable("biometric_import_logs", "attendance");
            e.HasIndex(x => new { x.SchoolId, x.ImportedAtUtc });
        });

        // fees schema
        b.Entity<FeeHead>(e =>
        {
            e.ToTable("fee_heads", "fees");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<FeePlan>().ToTable("fee_plans", "fees");
        b.Entity<FeeRule>(e =>
        {
            e.ToTable("fee_rules", "fees");
            e.Property(x => x.Amount).HasPrecision(18, 2);
        });
        b.Entity<Concession>(e =>
        {
            e.ToTable("concessions", "fees");
            e.Property(x => x.FlatAmount).HasPrecision(18, 2);
            e.Property(x => x.Percentage).HasPrecision(5, 2);
        });
        b.Entity<Invoice>(e =>
        {
            e.ToTable("invoices", "fees");
            e.HasIndex(x => new { x.SchoolId, x.InvoiceNumber }).IsUnique();
            e.HasIndex(x => new { x.StudentId, x.Status, x.DueDate });
            e.Property(x => x.TotalAmount).HasPrecision(18, 2);
            e.Property(x => x.ConcessionAmount).HasPrecision(18, 2);
            e.Property(x => x.PaidAmount).HasPrecision(18, 2);
            e.Ignore(x => x.BalanceAmount);
        });
        b.Entity<InvoiceLine>(e =>
        {
            e.ToTable("invoice_lines", "fees");
            e.HasIndex(x => new { x.EnrolmentId, x.FeeHeadId, x.BillingPeriod }).IsUnique();
            e.Property(x => x.Amount).HasPrecision(18, 2);
            e.Property(x => x.ConcessionAmount).HasPrecision(18, 2);
            e.Ignore(x => x.NetAmount);
        });
        b.Entity<Payment>(e =>
        {
            e.ToTable("payments", "fees");
            e.HasIndex(x => new { x.SchoolId, x.PaymentNumber }).IsUnique();
            e.HasIndex(x => new { x.SchoolId, x.IdempotencyKey }).IsUnique();
            e.HasIndex(x => new { x.SchoolId, x.ExternalReference })
                .IsUnique()
                .HasFilter("\"ExternalReference\" IS NOT NULL");
            e.Property(x => x.Amount).HasPrecision(18, 2);
            e.ToTable(t => t.HasCheckConstraint("ck_payments_amount_positive", "\"Amount\" > 0"));
        });
        b.Entity<PaymentAllocation>(e =>
        {
            e.ToTable("payment_allocations", "fees");
            e.Property(x => x.AllocatedAmount).HasPrecision(18, 2);
            e.ToTable(t => t.HasCheckConstraint("ck_alloc_amount_positive", "\"AllocatedAmount\" > 0"));
        });
        b.Entity<Receipt>(e =>
        {
            e.ToTable("receipts", "fees");
            e.HasIndex(x => new { x.SchoolId, x.ReceiptNumber }).IsUnique();
            e.HasOne(x => x.Payment).WithOne(p => p.Receipt).HasForeignKey<Receipt>(x => x.PaymentId);
        });
        b.Entity<Refund>(e =>
        {
            e.ToTable("refunds", "fees");
            e.HasIndex(x => new { x.SchoolId, x.ProviderRefundId }).IsUnique();
            e.Property(x => x.Amount).HasPrecision(18, 2);
        });
        b.Entity<PaymentGatewayConfig>(e =>
        {
            e.ToTable("payment_gateway_configs", "fees");
            e.HasIndex(x => new { x.SchoolId, x.Provider }).IsUnique();
        });
        b.Entity<OnlinePaymentOrder>(e =>
        {
            e.ToTable("online_payment_orders", "fees");
            e.HasIndex(x => new { x.SchoolId, x.OrderNumber }).IsUnique();
            e.HasIndex(x => new { x.SchoolId, x.ProviderOrderId });
            e.Property(x => x.Amount).HasPrecision(18, 2);
        });

        // finance schema
        b.Entity<Account>(e =>
        {
            e.ToTable("accounts", "finance");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<FiscalPeriod>().ToTable("fiscal_periods", "finance");
        b.Entity<Journal>(e =>
        {
            e.ToTable("journals", "finance");
            e.HasIndex(x => new { x.SchoolId, x.JournalNumber }).IsUnique();
            e.HasIndex(x => new { x.FiscalPeriodId, x.PostedAtUtc });
        });
        b.Entity<JournalLine>(e =>
        {
            e.ToTable("journal_lines", "finance");
            e.Property(x => x.Debit).HasPrecision(18, 2);
            e.Property(x => x.Credit).HasPrecision(18, 2);
            e.ToTable(t => t.HasCheckConstraint("ck_journal_lines_nonnegative", "\"Debit\" >= 0 AND \"Credit\" >= 0"));
        });
        b.Entity<CashSession>(e =>
        {
            e.ToTable("cash_sessions", "finance");
            e.Property(x => x.OpeningCash).HasPrecision(18, 2);
            e.Property(x => x.ExpectedCash).HasPrecision(18, 2);
            e.Property(x => x.ExpectedUpi).HasPrecision(18, 2);
            e.Property(x => x.ExpectedBank).HasPrecision(18, 2);
            e.Property(x => x.CountedCash).HasPrecision(18, 2);
            e.Property(x => x.VarianceAmount).HasPrecision(18, 2);
        });
        b.Entity<Reconciliation>(e =>
        {
            e.ToTable("reconciliations", "finance");
            e.Property(x => x.SubledgerTotal).HasPrecision(18, 2);
            e.Property(x => x.LedgerReceivablesTotal).HasPrecision(18, 2);
            e.Property(x => x.Difference).HasPrecision(18, 2);
        });

        // exams schema
        b.Entity<GradingScheme>(e =>
        {
            e.ToTable("grading_schemes", "exams");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<Exam>().ToTable("exams", "exams");
        b.Entity<ExamSubject>(e =>
        {
            e.ToTable("exam_subjects", "exams");
            e.HasIndex(x => new { x.ExamId, x.SubjectId }).IsUnique();
            e.Property(x => x.MaxMarks).HasPrecision(8, 2);
            e.Property(x => x.PassMarks).HasPrecision(8, 2);
        });
        b.Entity<MarkEntry>(e =>
        {
            e.ToTable("mark_entries", "exams");
            e.HasIndex(x => new { x.ExamSubjectId, x.EnrolmentId }).IsUnique();
            e.Property(x => x.MarksObtained).HasPrecision(8, 2);
        });
        b.Entity<ResultRevision>(e =>
        {
            e.ToTable("result_revisions", "exams");
            e.HasIndex(x => new { x.ExamId, x.StudentId, x.RevisionNumber }).IsUnique();
            e.Property(x => x.TotalObtained).HasPrecision(10, 2);
            e.Property(x => x.TotalMaxMarks).HasPrecision(10, 2);
            e.Property(x => x.Percentage).HasPrecision(6, 2);
        });
        b.Entity<QuestionPaper>(e =>
        {
            e.ToTable("question_papers", "exams");
            e.HasIndex(x => new { x.SchoolId, x.PaperCode }).IsUnique();
            e.Property(x => x.MaxMarks).HasPrecision(18, 2);
        });
        b.Entity<Assessment>(e =>
        {
            e.ToTable("assessments", "exams");
            e.HasIndex(x => new { x.SchoolId, x.SectionId, x.DueDate });
            e.Property(x => x.MaxScore).HasPrecision(18, 2);
            e.Property(x => x.WeightagePercent).HasPrecision(5, 2);
        });
        b.Entity<AssessmentAttempt>(e =>
        {
            e.ToTable("assessment_attempts", "exams");
            e.HasIndex(x => new { x.AssessmentId, x.StudentId }).IsUnique();
            e.Property(x => x.AutoScore).HasPrecision(18, 2);
            e.Property(x => x.FinalScore).HasPrecision(18, 2);
        });

        // docs schema
        b.Entity<Attachment>(e =>
        {
            e.ToTable("attachments", "docs");
            e.HasIndex(x => x.OpaqueKey).IsUnique();
        });
        b.Entity<DocumentTemplate>(e =>
        {
            e.ToTable("document_templates", "docs");
            e.HasIndex(x => new { x.SchoolId, x.TemplateKey }).IsUnique();
        });
        b.Entity<TemplateVersion>(e =>
        {
            e.ToTable("template_versions", "docs");
            e.HasIndex(x => new { x.TemplateId, x.VersionNumber }).IsUnique();
        });
        b.Entity<DocumentIssue>(e =>
        {
            e.ToTable("document_issues", "docs");
            e.HasIndex(x => new { x.SchoolId, x.DocumentType, x.SourceId });
        });

        // messages schema
        b.Entity<Notice>().ToTable("notices", "messages");
        b.Entity<NoticeAudience>().ToTable("audiences", "messages");
        b.Entity<NoticeAcknowledgement>(e =>
        {
            e.ToTable("notice_acknowledgements", "messages");
            e.HasIndex(x => new { x.NoticeId, x.UserId }).IsUnique();
        });
        b.Entity<MessageOutbox>().ToTable("messages", "messages");

        // system schema
        b.Entity<AuditEvent>(e =>
        {
            e.ToTable("audit_events", "system");
            e.HasIndex(x => new { x.SchoolId, x.OccurredAtUtc });
        });
        b.Entity<OutboxMessage>(e =>
        {
            e.ToTable("outbox", "system");
            e.HasIndex(x => new { x.ProcessedAtUtc, x.CreatedAtUtc });
        });
        b.Entity<BackgroundJob>(e =>
        {
            e.ToTable("jobs", "system");
            e.HasIndex(x => new { x.Status, x.NextRunAtUtc });
        });
        b.Entity<IdempotencyKey>(e =>
        {
            e.ToTable("idempotency_keys", "system");
            e.HasIndex(x => new { x.SchoolId, x.Key, x.RequestPath }).IsUnique();
        });
        b.Entity<ChangeFeedEntry>(e =>
        {
            e.ToTable("change_feed", "system");
            e.HasKey(x => x.SequenceId);
            e.Property(x => x.SequenceId).UseIdentityByDefaultColumn();
            e.HasIndex(x => new { x.SchoolId, x.SequenceId });
        });
        b.Entity<SyncCursor>(e =>
        {
            e.ToTable("sync_cursors", "system");
            e.HasIndex(x => new { x.UserId, x.DeviceId }).IsUnique();
        });
        b.Entity<ProcessedSyncCommand>(e =>
        {
            e.ToTable("processed_sync_commands", "system");
            e.HasIndex(x => new { x.SchoolId, x.ClientCommandId }).IsUnique();
        });
        b.Entity<BackupRun>().ToTable("backup_runs", "system");

        // timetable schema (P1)
        b.Entity<TimetableSlot>(e =>
        {
            e.ToTable("slots", "timetable");
            e.HasIndex(x => new { x.AcademicYearId, x.SectionId, x.DayOfWeek, x.PeriodNumber }).IsUnique();
            e.HasIndex(x => new { x.AcademicYearId, x.TeacherUserId, x.DayOfWeek, x.PeriodNumber });
            e.HasIndex(x => new { x.AcademicYearId, x.RoomNumber, x.DayOfWeek, x.PeriodNumber });
        });
        b.Entity<TimetableSubstitution>().ToTable("substitutions", "timetable");

        // staff & payroll schema (P1)
        b.Entity<Employee>(e =>
        {
            e.ToTable("employees", "staff");
            e.HasIndex(x => new { x.SchoolId, x.EmployeeCode }).IsUnique();
            e.Property(x => x.BasicMonthlySalary).HasPrecision(18, 2);
        });
        b.Entity<EmployeeContract>(e =>
        {
            e.ToTable("contracts", "staff");
            e.Property(x => x.BasicMonthlySalary).HasPrecision(18, 2);
        });
        b.Entity<StaffLeave>().ToTable("leaves", "staff");
        b.Entity<SalaryComponent>(e =>
        {
            e.ToTable("salary_components", "staff");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
            e.Property(x => x.FlatAmount).HasPrecision(18, 2);
            e.Property(x => x.PercentageOfBasic).HasPrecision(6, 2);
        });
        b.Entity<PayPeriod>(e =>
        {
            e.ToTable("pay_periods", "staff");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
        });
        b.Entity<PayrollRun>(e =>
        {
            e.ToTable("payroll_runs", "staff");
            e.HasIndex(x => new { x.SchoolId, x.PayPeriodCode }).IsUnique();
            e.Property(x => x.TotalGross).HasPrecision(18, 2);
            e.Property(x => x.TotalDeductions).HasPrecision(18, 2);
            e.Property(x => x.TotalNet).HasPrecision(18, 2);
        });
        b.Entity<Payslip>(e =>
        {
            e.ToTable("payslips", "staff");
            e.Property(x => x.BasicPay).HasPrecision(18, 2);
            e.Property(x => x.TotalAllowances).HasPrecision(18, 2);
            e.Property(x => x.TotalDeductions).HasPrecision(18, 2);
            e.Property(x => x.NetPay).HasPrecision(18, 2);
            e.ToTable(t => t.HasCheckConstraint("ck_payslips_net_nonnegative", "\"NetPay\" >= 0"));
        });

        // library schema (P1)
        b.Entity<LibraryTitle>().ToTable("titles", "library");
        b.Entity<LibraryCopy>(e =>
        {
            e.ToTable("copies", "library");
            e.HasIndex(x => new { x.SchoolId, x.Barcode }).IsUnique();
        });
        b.Entity<LibraryLoan>(e =>
        {
            e.ToTable("loans", "library");
            e.Property(x => x.FineAmount).HasPrecision(18, 2);
        });
        b.Entity<LibraryReservation>().ToTable("reservations", "library");

        // transport schema (P1)
        b.Entity<TransportRoute>(e =>
        {
            e.ToTable("routes", "transport");
            e.HasIndex(x => new { x.SchoolId, x.Code }).IsUnique();
            e.Property(x => x.MonthlyFee).HasPrecision(18, 2);
        });
        b.Entity<TransportStop>().ToTable("stops", "transport");
        b.Entity<TransportVehicle>(e =>
        {
            e.ToTable("vehicles", "transport");
            e.HasIndex(x => new { x.SchoolId, x.RegistrationNumber }).IsUnique();
            e.ToTable(t => t.HasCheckConstraint("ck_vehicles_capacity_pos", "\"SeatCapacity\" > 0"));
        });
        b.Entity<TransportAssignment>().ToTable("assignments", "transport");

        // inventory schema (P1)
        b.Entity<InventoryLocation>().ToTable("locations", "inventory");
        b.Entity<InventoryItem>(e =>
        {
            e.ToTable("items", "inventory");
            e.HasIndex(x => new { x.SchoolId, x.Sku }).IsUnique();
            e.Property(x => x.UnitCost).HasPrecision(18, 2);
            e.Property(x => x.QuantityOnHand).HasPrecision(18, 2);
            e.Property(x => x.ReorderLevel).HasPrecision(18, 2);
            e.ToTable(t => t.HasCheckConstraint("ck_inventory_qty_nonnegative", "\"QuantityOnHand\" >= 0"));
        });
        b.Entity<StockMovement>(e =>
        {
            e.ToTable("stock_movements", "inventory");
            e.Property(x => x.Quantity).HasPrecision(18, 2);
            e.Property(x => x.BalanceAfter).HasPrecision(18, 2);
        });
        b.Entity<PurchaseRequest>(e =>
        {
            e.ToTable("purchase_requests", "inventory");
            e.Property(x => x.RequestedQuantity).HasPrecision(18, 2);
            e.Property(x => x.EstimatedTotalCost).HasPrecision(18, 2);
        });

        // hostel schema (P1)
        b.Entity<HostelBuilding>().ToTable("buildings", "hostel");
        b.Entity<HostelRoom>(e =>
        {
            e.ToTable("rooms", "hostel");
            e.HasIndex(x => new { x.BuildingId, x.RoomNumber }).IsUnique();
            e.Property(x => x.MonthlyFee).HasPrecision(18, 2);
            e.ToTable(t => t.HasCheckConstraint("ck_hostel_bed_capacity_pos", "\"BedCapacity\" > 0"));
        });
        b.Entity<HostelAllocation>().ToTable("allocations", "hostel");

        // lms schema (P1)
        b.Entity<Assignment>(e =>
        {
            e.ToTable("assignments", "lms");
            e.Property(x => x.MaxScore).HasPrecision(8, 2);
        });
        b.Entity<AssignmentSubmission>(e =>
        {
            e.ToTable("submissions", "lms");
            e.Property(x => x.Score).HasPrecision(8, 2);
        });

        // events schema (P1)
        b.Entity<SchoolEvent>().ToTable("school_events", "events");

        b.Entity<Course>(e =>
        {
            e.ToTable("courses", "lms");
            e.HasIndex(x => new { x.SchoolId, x.SectionId, x.SubjectId, x.Title }).IsUnique();
        });
        b.Entity<Lesson>(e =>
        {
            e.ToTable("lessons", "lms");
            e.HasIndex(x => new { x.SchoolId, x.CourseId, x.Position }).IsUnique();
        });
        b.Entity<LessonCompletion>(e =>
        {
            e.ToTable("lesson_completions", "lms");
            e.HasIndex(x => new { x.SchoolId, x.LessonId, x.StudentId }).IsUnique();
        });
        b.Entity<Campus>(e =>
        {
            e.ToTable("campuses", "school");
            e.HasIndex(x => new { x.SchoolId, x.Name }).IsUnique();
        });
        b.Entity<CampusVisit>(e =>
        {
            e.ToTable("visits", "school");
            e.HasIndex(x => new { x.SchoolId, x.CampusId, x.CreatedAtUtc });
        });
        b.Entity<StudentCase>(e =>
        {
            e.ToTable("student_cases", "school");
            e.HasIndex(x => new { x.SchoolId, x.StudentId, x.Category });
        });
        b.Entity<StaffPresence>(e =>
        {
            e.ToTable("staff_presence", "staff");
            e.HasIndex(x => new { x.SchoolId, x.EmployeeId, x.Day }).IsUnique();
        });
        b.Entity<CampusAsset>(e =>
        {
            e.ToTable("assets", "inventory");
            e.HasIndex(x => new { x.SchoolId, x.AssetTag }).IsUnique();
        });
        b.Entity<LessonCompletion>().HasOne<Lesson>().WithMany().HasForeignKey(c => c.LessonId).OnDelete(DeleteBehavior.Restrict);
        b.Entity<CampusVisit>().HasOne<Campus>().WithMany().HasForeignKey(c => c.CampusId).OnDelete(DeleteBehavior.Restrict);
        b.Entity<CampusAsset>().HasOne<Campus>().WithMany().HasForeignKey(c => c.CampusId).OnDelete(DeleteBehavior.Restrict);
        b.Entity<ChatMessage>().HasIndex(x => new { x.SchoolId, x.Room, x.CreatedAtUtc, x.Id });
        b.Entity<ChatMessage>().HasIndex(x => new { x.SchoolId, x.SenderId, x.ClientId }).IsUnique();
        b.Entity<ChatRead>().HasIndex(r => new { r.SchoolId, r.Room, r.UserId }).IsUnique();
        b.Entity<ChatPolicy>().HasIndex(r => new { r.SchoolId, r.SectionId }).IsUnique();
        b.Entity<ChatMessage>().Property(x => x.Body).HasMaxLength(2000);
        // Configure optimistic concurrency token on all AuditableEntity types
        foreach (var entityType in b.Model.GetEntityTypes())
        {
            if (typeof(AuditableEntity).IsAssignableFrom(entityType.ClrType))
            {
                b.Entity(entityType.ClrType)
                    .Property(nameof(AuditableEntity.RowVersion))
                    .IsConcurrencyToken();
            }
        }
    }

    public override Task<int> SaveChangesAsync(CancellationToken cancellationToken = default)
    {
        var now = DateTimeOffset.UtcNow;
        foreach (var entry in ChangeTracker.Entries<AuditableEntity>())
        {
            if (entry.State == EntityState.Added)
            {
                if (entry.Entity.CreatedAtUtc == default) entry.Entity.CreatedAtUtc = now;
                entry.Entity.UpdatedAtUtc = now;
                if (entry.Entity.RowVersion <= 0) entry.Entity.RowVersion = 1;
            }
            else if (entry.State == EntityState.Modified)
            {
                entry.Entity.UpdatedAtUtc = now;
                entry.Entity.RowVersion++;
            }
        }

        return base.SaveChangesAsync(cancellationToken);
    }
}
