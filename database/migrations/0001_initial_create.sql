DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'system') THEN
        CREATE SCHEMA system;
    END IF;
END $EF$;
CREATE TABLE IF NOT EXISTS system.__ef_migrations_history (
    "MigrationId" character varying(150) NOT NULL,
    "ProductVersion" character varying(32) NOT NULL,
    CONSTRAINT "PK___ef_migrations_history" PRIMARY KEY ("MigrationId")
);

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'school') THEN
            CREATE SCHEMA school;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'finance') THEN
            CREATE SCHEMA finance;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'admissions') THEN
            CREATE SCHEMA admissions;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'docs') THEN
            CREATE SCHEMA docs;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'attendance') THEN
            CREATE SCHEMA attendance;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'messages') THEN
            CREATE SCHEMA messages;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'system') THEN
            CREATE SCHEMA system;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'fees') THEN
            CREATE SCHEMA fees;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'students') THEN
            CREATE SCHEMA students;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'exams') THEN
            CREATE SCHEMA exams;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'identity') THEN
            CREATE SCHEMA identity;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.academic_years (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "IsCurrent" boolean NOT NULL,
        "IsArchived" boolean NOT NULL,
        "ArchivedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_academic_years" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE finance.accounts (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "Type" integer NOT NULL,
        "IsSystem" boolean NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_accounts" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE admissions.admission_reviews (
        "Id" uuid NOT NULL,
        "ApplicationId" uuid NOT NULL,
        "ReviewerUserId" uuid NOT NULL,
        "Decision" text NOT NULL,
        "Notes" text,
        "ReviewedAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_admission_reviews" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE admissions.applicants (
        "Id" uuid NOT NULL,
        "FullName" text NOT NULL,
        "LocalScriptName" text,
        "DateOfBirth" date NOT NULL,
        "Gender" text NOT NULL,
        "GuardianName" text NOT NULL,
        "GuardianPhone" text,
        "GuardianEmail" text,
        "Address" text,
        "PreviousSchool" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_applicants" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE admissions.application_documents (
        "Id" uuid NOT NULL,
        "ApplicationId" uuid NOT NULL,
        "AttachmentId" uuid NOT NULL,
        "DocumentType" text NOT NULL,
        "IsVerified" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_application_documents" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE docs.attachments (
        "Id" uuid NOT NULL,
        "OpaqueKey" text NOT NULL,
        "OriginalFileName" text NOT NULL,
        "ContentType" text NOT NULL,
        "SizeBytes" bigint NOT NULL,
        "Sha256" text NOT NULL,
        "OwnerResourceType" text NOT NULL,
        "OwnerResourceId" uuid,
        "IsOrphaned" boolean NOT NULL,
        "DeletedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_attachments" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE attendance.attendance_corrections (
        "Id" uuid NOT NULL,
        "AttendanceRecordId" uuid NOT NULL,
        "PreviousStatus" integer NOT NULL,
        "NewStatus" integer NOT NULL,
        "Reason" text NOT NULL,
        "ApprovedByUserId" uuid NOT NULL,
        "CorrectedAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_attendance_corrections" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE attendance.attendance_sessions (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "SessionDate" date NOT NULL,
        "SessionSlot" text NOT NULL,
        "IsLocked" boolean NOT NULL,
        "SubmittedByUserId" uuid,
        "SubmittedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_attendance_sessions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.audit_events (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "ActorUserId" uuid,
        "ActorName" text NOT NULL,
        "Action" text NOT NULL,
        "ResourceType" text NOT NULL,
        "ResourceId" text NOT NULL,
        "Outcome" text NOT NULL,
        "Reason" text,
        "TraceId" text,
        "DetailsRedactedJson" text,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "PrevHash" text NOT NULL,
        "EntryHash" text NOT NULL,
        CONSTRAINT "PK_audit_events" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.backup_runs (
        "Id" uuid NOT NULL,
        "BackupType" text NOT NULL,
        "DestinationPath" text NOT NULL,
        "Status" text NOT NULL,
        "SizeBytes" bigint NOT NULL,
        "BundleSha256" text,
        "IsVerified" boolean NOT NULL,
        "StartedAtUtc" timestamp with time zone NOT NULL,
        "CompletedAtUtc" timestamp with time zone,
        "VerifiedAtUtc" timestamp with time zone,
        "SummaryMessage" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_backup_runs" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE finance.cash_sessions (
        "Id" uuid NOT NULL,
        "CashierUserId" uuid NOT NULL,
        "OpenedAtUtc" timestamp with time zone NOT NULL,
        "ClosedAtUtc" timestamp with time zone,
        "OpeningCash" numeric(18,2) NOT NULL,
        "ExpectedCash" numeric(18,2) NOT NULL,
        "ExpectedUpi" numeric(18,2) NOT NULL,
        "ExpectedBank" numeric(18,2) NOT NULL,
        "CountedCash" numeric(18,2),
        "VarianceAmount" numeric(18,2),
        "Status" text NOT NULL,
        "Notes" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_cash_sessions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.change_feed (
        "SequenceId" bigint GENERATED BY DEFAULT AS IDENTITY,
        "SchoolId" uuid NOT NULL,
        "EntityType" text NOT NULL,
        "EntityId" uuid NOT NULL,
        "Operation" text NOT NULL,
        "ScopeSectionId" uuid,
        "ScopeStudentId" uuid,
        "ScopeRole" text,
        "Version" bigint NOT NULL,
        "PayloadJson" text NOT NULL,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_change_feed" PRIMARY KEY ("SequenceId")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.concessions (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "EnrolmentId" uuid NOT NULL,
        "FeeHeadId" uuid NOT NULL,
        "FlatAmount" numeric(18,2),
        "Percentage" numeric(5,2),
        "Reason" text NOT NULL,
        "Status" integer NOT NULL,
        "RequestedByUserId" uuid NOT NULL,
        "ApprovedByUserId" uuid,
        "DecidedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_concessions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE students.consents (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "GuardianId" uuid,
        "ConsentType" text NOT NULL,
        "IsGranted" boolean NOT NULL,
        "RecordedAtUtc" timestamp with time zone NOT NULL,
        "Notes" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_consents" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE admissions.csv_import_batches (
        "Id" uuid NOT NULL,
        "ImportType" text NOT NULL,
        "FileName" text NOT NULL,
        "Status" text NOT NULL,
        "TotalRows" integer NOT NULL,
        "ValidRows" integer NOT NULL,
        "DuplicateRows" integer NOT NULL,
        "ErrorRows" integer NOT NULL,
        "StagedRowsJson" text NOT NULL,
        "CommittedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_csv_import_batches" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE docs.document_issues (
        "Id" uuid NOT NULL,
        "DocumentType" text NOT NULL,
        "SourceId" uuid NOT NULL,
        "DocumentNumber" text NOT NULL,
        "TemplateVersionId" uuid NOT NULL,
        "ContentSha256" text NOT NULL,
        "PrintCount" integer NOT NULL,
        "IsCopy" boolean NOT NULL,
        "IssuedAtUtc" timestamp with time zone NOT NULL,
        "IssuedByUserId" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_document_issues" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE docs.document_templates (
        "Id" uuid NOT NULL,
        "TemplateKey" text NOT NULL,
        "Name" text NOT NULL,
        "PageSize" text NOT NULL,
        "Orientation" text NOT NULL,
        "ActiveVersionNumber" integer NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_document_templates" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE exams.exams (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "TermId" uuid,
        "GradeLevelId" uuid NOT NULL,
        "GradingSchemeId" uuid NOT NULL,
        "Name" text NOT NULL,
        "ExamType" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "Status" text NOT NULL,
        "ShowPeerRank" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_exams" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.fee_heads (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "IncomeAccountId" uuid NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_fee_heads" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.fee_plans (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "GradeLevelId" uuid,
        "Name" text NOT NULL,
        "BillingFrequency" text NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_fee_plans" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE finance.fiscal_periods (
        "Id" uuid NOT NULL,
        "Name" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "IsLocked" boolean NOT NULL,
        "LockedAtUtc" timestamp with time zone,
        "LockedByUserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_fiscal_periods" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.grade_levels (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "SortOrder" integer NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_grade_levels" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE exams.grading_schemes (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "Board" text NOT NULL,
        "IsDefault" boolean NOT NULL,
        "BandsJson" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_grading_schemes" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE students.guardians (
        "Id" uuid NOT NULL,
        "FullName" text NOT NULL,
        "Phone" text,
        "Email" text,
        "Occupation" text,
        "Address" text,
        "UserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_guardians" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.idempotency_keys (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "Key" text NOT NULL,
        "RequestPath" text NOT NULL,
        "RequestHash" text NOT NULL,
        "StatusCode" integer NOT NULL,
        "ResponseBodyJson" text NOT NULL,
        "ContentType" text NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_idempotency_keys" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.invoices (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "EnrolmentId" uuid NOT NULL,
        "InvoiceNumber" text NOT NULL,
        "BillingPeriod" text NOT NULL,
        "IssueDate" date NOT NULL,
        "DueDate" date NOT NULL,
        "TotalAmount" numeric(18,2) NOT NULL,
        "ConcessionAmount" numeric(18,2) NOT NULL,
        "PaidAmount" numeric(18,2) NOT NULL,
        "Status" integer NOT NULL,
        "PostedJournalId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_invoices" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.jobs (
        "Id" uuid NOT NULL,
        "JobType" text NOT NULL,
        "PayloadJson" text NOT NULL,
        "Status" text NOT NULL,
        "Attempts" integer NOT NULL,
        "MaxAttempts" integer NOT NULL,
        "NextRunAtUtc" timestamp with time zone NOT NULL,
        "StartedAtUtc" timestamp with time zone,
        "CompletedAtUtc" timestamp with time zone,
        "ResultPath" text,
        "ResultContentType" text,
        "ResultFileName" text,
        "ErrorMessage" text,
        "RequestedByUserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_jobs" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE finance.journals (
        "Id" uuid NOT NULL,
        "FiscalPeriodId" uuid NOT NULL,
        "JournalNumber" text NOT NULL,
        "SourceType" text NOT NULL,
        "SourceId" uuid,
        "Description" text NOT NULL,
        "PostedAtUtc" timestamp with time zone NOT NULL,
        "ReversalOfJournalId" uuid,
        "IsReversed" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_journals" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE exams.mark_entries (
        "Id" uuid NOT NULL,
        "ExamId" uuid NOT NULL,
        "ExamSubjectId" uuid NOT NULL,
        "EnrolmentId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "MarksObtained" numeric(8,2),
        "IsAbsent" boolean NOT NULL,
        "IsExempt" boolean NOT NULL,
        "Remarks" text,
        "State" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_mark_entries" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE messages.messages (
        "Id" uuid NOT NULL,
        "Channel" text NOT NULL,
        "RecipientUserId" uuid,
        "SanitizedTitle" text NOT NULL,
        "SanitizedBody" text NOT NULL,
        "Status" text NOT NULL,
        "AttemptCount" integer NOT NULL,
        "LastError" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_messages" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE messages.notices (
        "Id" uuid NOT NULL,
        "Title" text NOT NULL,
        "Body" text NOT NULL,
        "Priority" text NOT NULL,
        "PublishedAtUtc" timestamp with time zone NOT NULL,
        "ExpiresAtUtc" timestamp with time zone,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_notices" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.numbering_sequences (
        "Id" uuid NOT NULL,
        "SequenceKey" text NOT NULL,
        "Prefix" text NOT NULL,
        "Suffix" text,
        "PaddingLength" integer NOT NULL,
        "NextValue" bigint NOT NULL,
        "IncludeYear" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_numbering_sequences" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.outbox (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "EventType" text NOT NULL,
        "PayloadJson" text NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "ProcessedAtUtc" timestamp with time zone,
        "RetryCount" integer NOT NULL,
        "LastError" text,
        CONSTRAINT "PK_outbox" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.paired_devices (
        "Id" uuid NOT NULL,
        "UserId" uuid,
        "DeviceName" text NOT NULL,
        "Platform" text NOT NULL,
        "AppVersion" text NOT NULL,
        "PushToken" text,
        "PairedAtUtc" timestamp with time zone NOT NULL,
        "LastSeenAtUtc" timestamp with time zone NOT NULL,
        "RevokedAtUtc" timestamp with time zone,
        "RevokedReason" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_paired_devices" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.pairing_tokens (
        "Id" uuid NOT NULL,
        "TokenHash" text NOT NULL,
        "Endpoint" text NOT NULL,
        "CertPinSha256" text NOT NULL,
        "SuggestedLabel" text,
        "ExpiresAtUtc" timestamp with time zone NOT NULL,
        "RedeemedAtUtc" timestamp with time zone,
        "RedeemedDeviceId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_pairing_tokens" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.payments (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "CashSessionId" uuid,
        "PaymentNumber" text NOT NULL,
        "Method" integer NOT NULL,
        "Amount" numeric(18,2) NOT NULL,
        "ExternalReference" text,
        "IdempotencyKey" text NOT NULL,
        "PaidAtUtc" timestamp with time zone NOT NULL,
        "IsReversed" boolean NOT NULL,
        "ReversalJournalId" uuid,
        "ReversalReason" text,
        "PostedJournalId" uuid,
        "Notes" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_payments" PRIMARY KEY ("Id"),
        CONSTRAINT ck_payments_amount_positive CHECK ("Amount" > 0)
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.processed_sync_commands (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "ClientCommandId" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "DeviceId" uuid NOT NULL,
        "CommandType" text NOT NULL,
        "Status" text NOT NULL,
        "ResponseJson" text NOT NULL,
        "ProcessedAtUtc" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_processed_sync_commands" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE finance.reconciliations (
        "Id" uuid NOT NULL,
        "CashSessionId" uuid NOT NULL,
        "SubledgerTotal" numeric(18,2) NOT NULL,
        "LedgerReceivablesTotal" numeric(18,2) NOT NULL,
        "Difference" numeric(18,2) NOT NULL,
        "IsBalanced" boolean NOT NULL,
        "ReconciledAtUtc" timestamp with time zone NOT NULL,
        "ReconciledByUserId" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_reconciliations" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.recovery_events (
        "Id" uuid NOT NULL,
        "ActorUserId" uuid,
        "EventType" text NOT NULL,
        "Summary" text NOT NULL,
        "RecoveryKeyFingerprint" text,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_recovery_events" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.refresh_sessions (
        "Id" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "FamilyId" uuid NOT NULL,
        "DeviceId" uuid,
        "TokenHash" text NOT NULL,
        "ExpiresAtUtc" timestamp with time zone NOT NULL,
        "RevokedAtUtc" timestamp with time zone,
        "RevokedReason" text,
        "ReplacedBySessionId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_refresh_sessions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.refunds (
        "Id" uuid NOT NULL,
        "PaymentId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "Amount" numeric(18,2) NOT NULL,
        "Reason" text NOT NULL,
        "Status" integer NOT NULL,
        "RequestedByUserId" uuid NOT NULL,
        "ApprovedByUserId" uuid,
        "PostedJournalId" uuid,
        "DecidedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_refunds" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE exams.result_revisions (
        "Id" uuid NOT NULL,
        "ExamId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "EnrolmentId" uuid NOT NULL,
        "RevisionNumber" integer NOT NULL,
        "TotalObtained" numeric(10,2) NOT NULL,
        "TotalMaxMarks" numeric(10,2) NOT NULL,
        "Percentage" numeric(6,2) NOT NULL,
        "Grade" text NOT NULL,
        "Passed" boolean NOT NULL,
        "SnapshotJson" text NOT NULL,
        "CorrectionReason" text,
        "PublishedByUserId" uuid NOT NULL,
        "PublishedAtUtc" timestamp with time zone NOT NULL,
        "IsCurrent" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_result_revisions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.roles (
        "Id" uuid NOT NULL,
        "Description" text,
        "Name" character varying(256),
        "NormalizedName" character varying(256),
        "ConcurrencyStamp" text,
        CONSTRAINT "PK_roles" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.schools (
        "Id" uuid NOT NULL,
        "Name" text NOT NULL,
        "ShortName" text,
        "Board" text NOT NULL,
        "AffiliationCode" text,
        "UdiseCode" text,
        "Address" text NOT NULL,
        "City" text NOT NULL,
        "State" text NOT NULL,
        "Country" text NOT NULL,
        "Phone" text,
        "Email" text,
        "DefaultLanguage" text NOT NULL,
        "TimeZoneId" text NOT NULL,
        "CurrencyCode" text NOT NULL,
        "LogoAttachmentId" uuid,
        "IsBootstrapCompleted" boolean NOT NULL,
        "BootstrapCompletedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_schools" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE students.students (
        "Id" uuid NOT NULL,
        "AdmissionNumber" text NOT NULL,
        "FullName" text NOT NULL,
        "LocalScriptName" text,
        "MeiteiMayekName" text,
        "RollNumber" text,
        "DateOfBirth" date NOT NULL,
        "Gender" text NOT NULL,
        "BloodGroup" text,
        "PhotoAttachmentId" uuid,
        "Status" integer NOT NULL,
        "AdmissionDate" date NOT NULL,
        "WithdrawalDate" date,
        "WithdrawalReason" text,
        "PenNumber" text,
        "ApaarNumber" text,
        "MedicalNotes" text,
        "ResidentialAddress" text,
        "EmergencyPhone" text,
        "CategoryCode" text,
        "UserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_students" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.subjects (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "IsOptional" boolean NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_subjects" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE system.sync_cursors (
        "Id" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "DeviceId" uuid NOT NULL,
        "LastSequenceId" bigint NOT NULL,
        "ScopeHash" text NOT NULL,
        "UpdatedSyncAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_sync_cursors" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.teacher_assignments (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "TeacherUserId" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "SubjectId" uuid,
        "IsClassTeacher" boolean NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_teacher_assignments" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE students.transfers (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "FromEnrolmentId" uuid NOT NULL,
        "ToEnrolmentId" uuid NOT NULL,
        "EffectiveDate" date NOT NULL,
        "Reason" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_transfers" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.users (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "FullName" text NOT NULL,
        "IsActive" boolean NOT NULL,
        "MfaEnabled" boolean NOT NULL,
        "TotpSecretProtected" text,
        "AccessExpiresAtUtc" timestamp with time zone,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "LastLoginAtUtc" timestamp with time zone,
        "UserName" character varying(256),
        "NormalizedUserName" character varying(256),
        "Email" character varying(256),
        "NormalizedEmail" character varying(256),
        "EmailConfirmed" boolean NOT NULL,
        "PasswordHash" text,
        "SecurityStamp" text,
        "ConcurrencyStamp" text,
        "PhoneNumber" text,
        "PhoneNumberConfirmed" boolean NOT NULL,
        "TwoFactorEnabled" boolean NOT NULL,
        "LockoutEnd" timestamp with time zone,
        "LockoutEnabled" boolean NOT NULL,
        "AccessFailedCount" integer NOT NULL,
        CONSTRAINT "PK_users" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.sections (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "GradeLevelId" uuid NOT NULL,
        "Name" text NOT NULL,
        "Capacity" integer NOT NULL,
        "RoomNumber" text,
        "ClassTeacherUserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_sections" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_sections_academic_years_AcademicYearId" FOREIGN KEY ("AcademicYearId") REFERENCES school.academic_years ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE school.terms (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "Name" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "DisplayOrder" integer NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_terms" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_terms_academic_years_AcademicYearId" FOREIGN KEY ("AcademicYearId") REFERENCES school.academic_years ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE admissions.applications (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "ApplicantId" uuid NOT NULL,
        "TargetGradeLevelId" uuid NOT NULL,
        "TargetSectionId" uuid,
        "ApplicationNumber" text NOT NULL,
        "AssignedAdmissionNumber" text,
        "EnrolledStudentId" uuid,
        "Status" integer NOT NULL,
        "ChecklistJson" text,
        "ReviewNotes" text,
        "AppliedAtUtc" timestamp with time zone NOT NULL,
        "DecidedAtUtc" timestamp with time zone,
        "DecidedBy" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_applications" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_applications_applicants_ApplicantId" FOREIGN KEY ("ApplicantId") REFERENCES admissions.applicants ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE attendance.attendance_records (
        "Id" uuid NOT NULL,
        "AttendanceSessionId" uuid NOT NULL,
        "EnrolmentId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "Status" integer NOT NULL,
        "Remarks" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_attendance_records" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_attendance_records_attendance_sessions_AttendanceSessionId" FOREIGN KEY ("AttendanceSessionId") REFERENCES attendance.attendance_sessions ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE docs.template_versions (
        "Id" uuid NOT NULL,
        "TemplateId" uuid NOT NULL,
        "VersionNumber" integer NOT NULL,
        "HtmlContent" text NOT NULL,
        "CssContent" text NOT NULL,
        "ContentSha256" text NOT NULL,
        "IsPublished" boolean NOT NULL,
        "DocumentTemplateId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_template_versions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_template_versions_document_templates_DocumentTemplateId" FOREIGN KEY ("DocumentTemplateId") REFERENCES docs.document_templates ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE exams.exam_subjects (
        "Id" uuid NOT NULL,
        "ExamId" uuid NOT NULL,
        "SubjectId" uuid NOT NULL,
        "MaxMarks" numeric(8,2) NOT NULL,
        "PassMarks" numeric(8,2) NOT NULL,
        "Version" integer NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_exam_subjects" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_exam_subjects_exams_ExamId" FOREIGN KEY ("ExamId") REFERENCES exams.exams ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.fee_rules (
        "Id" uuid NOT NULL,
        "FeePlanId" uuid NOT NULL,
        "FeeHeadId" uuid NOT NULL,
        "Amount" numeric(18,2) NOT NULL,
        "DueDayOfMonth" integer NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_fee_rules" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_fee_rules_fee_plans_FeePlanId" FOREIGN KEY ("FeePlanId") REFERENCES fees.fee_plans ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.invoice_lines (
        "Id" uuid NOT NULL,
        "InvoiceId" uuid NOT NULL,
        "EnrolmentId" uuid NOT NULL,
        "FeeHeadId" uuid NOT NULL,
        "BillingPeriod" text NOT NULL,
        "Description" text NOT NULL,
        "Amount" numeric(18,2) NOT NULL,
        "ConcessionAmount" numeric(18,2) NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_invoice_lines" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_invoice_lines_invoices_InvoiceId" FOREIGN KEY ("InvoiceId") REFERENCES fees.invoices ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE finance.journal_lines (
        "Id" uuid NOT NULL,
        "JournalId" uuid NOT NULL,
        "AccountId" uuid NOT NULL,
        "Debit" numeric(18,2) NOT NULL,
        "Credit" numeric(18,2) NOT NULL,
        "Memo" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_journal_lines" PRIMARY KEY ("Id"),
        CONSTRAINT ck_journal_lines_nonnegative CHECK ("Debit" >= 0 AND "Credit" >= 0),
        CONSTRAINT "FK_journal_lines_journals_JournalId" FOREIGN KEY ("JournalId") REFERENCES finance.journals ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE messages.audiences (
        "Id" uuid NOT NULL,
        "NoticeId" uuid NOT NULL,
        "TargetType" text NOT NULL,
        "TargetValue" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_audiences" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_audiences_notices_NoticeId" FOREIGN KEY ("NoticeId") REFERENCES messages.notices ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE messages.notice_acknowledgements (
        "Id" uuid NOT NULL,
        "NoticeId" uuid NOT NULL,
        "UserId" uuid NOT NULL,
        "AcknowledgedAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_notice_acknowledgements" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_notice_acknowledgements_notices_NoticeId" FOREIGN KEY ("NoticeId") REFERENCES messages.notices ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.payment_allocations (
        "Id" uuid NOT NULL,
        "PaymentId" uuid NOT NULL,
        "InvoiceId" uuid NOT NULL,
        "AllocatedAmount" numeric(18,2) NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_payment_allocations" PRIMARY KEY ("Id"),
        CONSTRAINT ck_alloc_amount_positive CHECK ("AllocatedAmount" > 0),
        CONSTRAINT "FK_payment_allocations_payments_PaymentId" FOREIGN KEY ("PaymentId") REFERENCES fees.payments ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE fees.receipts (
        "Id" uuid NOT NULL,
        "PaymentId" uuid NOT NULL,
        "ReceiptNumber" text NOT NULL,
        "IssuedAtUtc" timestamp with time zone NOT NULL,
        "IsVoided" boolean NOT NULL,
        "VoidReason" text,
        "PrintCount" integer NOT NULL,
        "LastPrintedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_receipts" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_receipts_payments_PaymentId" FOREIGN KEY ("PaymentId") REFERENCES fees.payments ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.role_claims (
        "Id" integer GENERATED BY DEFAULT AS IDENTITY,
        "RoleId" uuid NOT NULL,
        "ClaimType" text,
        "ClaimValue" text,
        CONSTRAINT "PK_role_claims" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_role_claims_roles_RoleId" FOREIGN KEY ("RoleId") REFERENCES identity.roles ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE students.enrolments (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "GradeLevelId" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "RollNumber" text,
        "StartDate" date NOT NULL,
        "EndDate" date,
        "IsActive" boolean NOT NULL,
        "EnrolmentStatus" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_enrolments" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_enrolments_students_StudentId" FOREIGN KEY ("StudentId") REFERENCES students.students ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE students.student_guardians (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "GuardianId" uuid NOT NULL,
        "Relationship" text NOT NULL,
        "IsPrimary" boolean NOT NULL,
        "IsEmergencyContact" boolean NOT NULL,
        "CanViewAcademic" boolean NOT NULL,
        "CanViewFinance" boolean NOT NULL,
        "CanReceiveNotices" boolean NOT NULL,
        "IsVerified" boolean NOT NULL,
        "IsRevoked" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_student_guardians" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_student_guardians_guardians_GuardianId" FOREIGN KEY ("GuardianId") REFERENCES students.guardians ("Id") ON DELETE CASCADE,
        CONSTRAINT "FK_student_guardians_students_StudentId" FOREIGN KEY ("StudentId") REFERENCES students.students ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.user_claims (
        "Id" integer GENERATED BY DEFAULT AS IDENTITY,
        "UserId" uuid NOT NULL,
        "ClaimType" text,
        "ClaimValue" text,
        CONSTRAINT "PK_user_claims" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_user_claims_users_UserId" FOREIGN KEY ("UserId") REFERENCES identity.users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.user_logins (
        "LoginProvider" text NOT NULL,
        "ProviderKey" text NOT NULL,
        "ProviderDisplayName" text,
        "UserId" uuid NOT NULL,
        CONSTRAINT "PK_user_logins" PRIMARY KEY ("LoginProvider", "ProviderKey"),
        CONSTRAINT "FK_user_logins_users_UserId" FOREIGN KEY ("UserId") REFERENCES identity.users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.user_roles (
        "UserId" uuid NOT NULL,
        "RoleId" uuid NOT NULL,
        CONSTRAINT "PK_user_roles" PRIMARY KEY ("UserId", "RoleId"),
        CONSTRAINT "FK_user_roles_roles_RoleId" FOREIGN KEY ("RoleId") REFERENCES identity.roles ("Id") ON DELETE CASCADE,
        CONSTRAINT "FK_user_roles_users_UserId" FOREIGN KEY ("UserId") REFERENCES identity.users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE TABLE identity.user_tokens (
        "UserId" uuid NOT NULL,
        "LoginProvider" text NOT NULL,
        "Name" text NOT NULL,
        "Value" text,
        CONSTRAINT "PK_user_tokens" PRIMARY KEY ("UserId", "LoginProvider", "Name"),
        CONSTRAINT "FK_user_tokens_users_UserId" FOREIGN KEY ("UserId") REFERENCES identity.users ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_academic_years_SchoolId_Code" ON school.academic_years ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_accounts_SchoolId_Code" ON finance.accounts ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_applications_ApplicantId" ON admissions.applications ("ApplicantId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_applications_SchoolId_ApplicationNumber" ON admissions.applications ("SchoolId", "ApplicationNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_attachments_OpaqueKey" ON docs.attachments ("OpaqueKey");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_attendance_records_AttendanceSessionId_EnrolmentId" ON attendance.attendance_records ("AttendanceSessionId", "EnrolmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_attendance_sessions_SectionId_SessionDate_SessionSlot" ON attendance.attendance_sessions ("SectionId", "SessionDate", "SessionSlot");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_audiences_NoticeId" ON messages.audiences ("NoticeId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_audit_events_SchoolId_OccurredAtUtc" ON system.audit_events ("SchoolId", "OccurredAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_change_feed_SchoolId_SequenceId" ON system.change_feed ("SchoolId", "SequenceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_document_issues_SchoolId_DocumentType_SourceId" ON docs.document_issues ("SchoolId", "DocumentType", "SourceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_document_templates_SchoolId_TemplateKey" ON docs.document_templates ("SchoolId", "TemplateKey");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_enrolments_AcademicYearId_SectionId_StudentId" ON students.enrolments ("AcademicYearId", "SectionId", "StudentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_enrolments_StudentId" ON students.enrolments ("StudentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_exam_subjects_ExamId_SubjectId" ON exams.exam_subjects ("ExamId", "SubjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_fee_heads_SchoolId_Code" ON fees.fee_heads ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_fee_rules_FeePlanId" ON fees.fee_rules ("FeePlanId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_grade_levels_SchoolId_Code" ON school.grade_levels ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_grading_schemes_SchoolId_Code" ON exams.grading_schemes ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_guardians_SchoolId_UserId" ON students.guardians ("SchoolId", "UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_idempotency_keys_SchoolId_Key_RequestPath" ON system.idempotency_keys ("SchoolId", "Key", "RequestPath");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_invoice_lines_EnrolmentId_FeeHeadId_BillingPeriod" ON fees.invoice_lines ("EnrolmentId", "FeeHeadId", "BillingPeriod");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_invoice_lines_InvoiceId" ON fees.invoice_lines ("InvoiceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_invoices_SchoolId_InvoiceNumber" ON fees.invoices ("SchoolId", "InvoiceNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_invoices_StudentId_Status_DueDate" ON fees.invoices ("StudentId", "Status", "DueDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_jobs_Status_NextRunAtUtc" ON system.jobs ("Status", "NextRunAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_journal_lines_JournalId" ON finance.journal_lines ("JournalId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_journals_FiscalPeriodId_PostedAtUtc" ON finance.journals ("FiscalPeriodId", "PostedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_journals_SchoolId_JournalNumber" ON finance.journals ("SchoolId", "JournalNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_mark_entries_ExamSubjectId_EnrolmentId" ON exams.mark_entries ("ExamSubjectId", "EnrolmentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_notice_acknowledgements_NoticeId_UserId" ON messages.notice_acknowledgements ("NoticeId", "UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_numbering_sequences_SchoolId_SequenceKey" ON school.numbering_sequences ("SchoolId", "SequenceKey");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_outbox_ProcessedAtUtc_CreatedAtUtc" ON system.outbox ("ProcessedAtUtc", "CreatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_paired_devices_SchoolId_UserId" ON identity.paired_devices ("SchoolId", "UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_pairing_tokens_TokenHash" ON identity.pairing_tokens ("TokenHash");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_payment_allocations_PaymentId" ON fees.payment_allocations ("PaymentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_payments_SchoolId_ExternalReference" ON fees.payments ("SchoolId", "ExternalReference") WHERE "ExternalReference" IS NOT NULL;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_payments_SchoolId_IdempotencyKey" ON fees.payments ("SchoolId", "IdempotencyKey");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_payments_SchoolId_PaymentNumber" ON fees.payments ("SchoolId", "PaymentNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_processed_sync_commands_SchoolId_ClientCommandId" ON system.processed_sync_commands ("SchoolId", "ClientCommandId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_receipts_PaymentId" ON fees.receipts ("PaymentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_receipts_SchoolId_ReceiptNumber" ON fees.receipts ("SchoolId", "ReceiptNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_refresh_sessions_TokenHash" ON identity.refresh_sessions ("TokenHash");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_refresh_sessions_UserId_FamilyId" ON identity.refresh_sessions ("UserId", "FamilyId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_result_revisions_ExamId_StudentId_RevisionNumber" ON exams.result_revisions ("ExamId", "StudentId", "RevisionNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_role_claims_RoleId" ON identity.role_claims ("RoleId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "RoleNameIndex" ON identity.roles ("NormalizedName");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_sections_AcademicYearId_GradeLevelId_Name" ON school.sections ("AcademicYearId", "GradeLevelId", "Name");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_student_guardians_GuardianId" ON students.student_guardians ("GuardianId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_student_guardians_StudentId_GuardianId" ON students.student_guardians ("StudentId", "GuardianId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_students_SchoolId_AdmissionNumber" ON students.students ("SchoolId", "AdmissionNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_students_SchoolId_FullName" ON students.students ("SchoolId", "FullName");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_subjects_SchoolId_Code" ON school.subjects ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_sync_cursors_UserId_DeviceId" ON system.sync_cursors ("UserId", "DeviceId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_teacher_assignments_AcademicYearId_TeacherUserId_SectionId_~" ON school.teacher_assignments ("AcademicYearId", "TeacherUserId", "SectionId", "SubjectId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_template_versions_DocumentTemplateId" ON docs.template_versions ("DocumentTemplateId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "IX_template_versions_TemplateId_VersionNumber" ON docs.template_versions ("TemplateId", "VersionNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_terms_AcademicYearId" ON school.terms ("AcademicYearId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_user_claims_UserId" ON identity.user_claims ("UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_user_logins_UserId" ON identity.user_logins ("UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "IX_user_roles_RoleId" ON identity.user_roles ("RoleId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE INDEX "EmailIndex" ON identity.users ("NormalizedEmail");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    CREATE UNIQUE INDEX "UserNameIndex" ON identity.users ("NormalizedUserName");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227080103_InitialCreate') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227080103_InitialCreate', '10.0.16');
    END IF;
END $EF$;
COMMIT;

