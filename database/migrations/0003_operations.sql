START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    CREATE TABLE exams.assessment_attempts (
        "Id" uuid NOT NULL,
        "AssessmentId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "AnswersJson" text NOT NULL,
        "AutoScore" numeric(18,2),
        "FinalScore" numeric(18,2),
        "Status" text NOT NULL,
        "Feedback" text,
        "SubmittedAtUtc" timestamp with time zone NOT NULL,
        "GradedAtUtc" timestamp with time zone,
        "GradedByUserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_assessment_attempts" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    CREATE TABLE exams.assessments (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "SubjectId" uuid NOT NULL,
        "ExamId" uuid,
        "Title" text NOT NULL,
        "AssessmentType" text NOT NULL,
        "MaxScore" numeric(18,2) NOT NULL,
        "WeightagePercent" numeric(5,2) NOT NULL,
        "DueDate" date NOT NULL,
        "QuestionsJson" text NOT NULL,
        "IsPublished" boolean NOT NULL,
        "CreatedByTeacherId" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_assessments" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    CREATE TABLE exams.question_papers (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "ExamId" uuid,
        "GradeLevelId" uuid NOT NULL,
        "SubjectId" uuid NOT NULL,
        "PaperCode" text NOT NULL,
        "Title" text NOT NULL,
        "SetLabel" text NOT NULL,
        "DurationMinutes" integer NOT NULL,
        "MaxMarks" numeric(18,2) NOT NULL,
        "Instructions" text NOT NULL,
        "QuestionsJson" text NOT NULL,
        "AttachmentId" uuid,
        "Status" text NOT NULL,
        "ApprovedByUserId" uuid,
        "ApprovedAtUtc" timestamp with time zone,
        "IsReleasedToStudents" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_question_papers" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    CREATE UNIQUE INDEX "IX_assessment_attempts_AssessmentId_StudentId" ON exams.assessment_attempts ("AssessmentId", "StudentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    CREATE INDEX "IX_assessments_SchoolId_SectionId_DueDate" ON exams.assessments ("SchoolId", "SectionId", "DueDate");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    CREATE UNIQUE INDEX "IX_question_papers_SchoolId_PaperCode" ON exams.question_papers ("SchoolId", "PaperCode");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227113345_Milestone11QuestionPapersAssessments') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227113345_Milestone11QuestionPapersAssessments', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE TABLE attendance.biometric_devices (
        "Id" uuid NOT NULL,
        "DeviceCode" text NOT NULL,
        "Name" text NOT NULL,
        "Vendor" text NOT NULL,
        "Location" text,
        "LateCutoffTime" time without time zone NOT NULL,
        "DefaultSessionSlot" text NOT NULL,
        "EncryptedWebhookSecret" text,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_biometric_devices" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE TABLE attendance.biometric_import_logs (
        "Id" uuid NOT NULL,
        "SourceType" text NOT NULL,
        "DeviceCode" text NOT NULL,
        "TotalPunches" integer NOT NULL,
        "MatchedStudents" integer NOT NULL,
        "UnmatchedIdentifiers" integer NOT NULL,
        "SessionsUpdated" integer NOT NULL,
        "SkippedLockedSessions" integer NOT NULL,
        "ErrorsJson" text,
        "ImportedAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_biometric_import_logs" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE TABLE fees.online_payment_orders (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "InvoiceId" uuid NOT NULL,
        "Provider" text NOT NULL,
        "OrderNumber" text NOT NULL,
        "ProviderOrderId" text,
        "ProviderPaymentId" text,
        "Amount" numeric(18,2) NOT NULL,
        "Currency" text NOT NULL,
        "Status" integer NOT NULL,
        "UpiIntentUri" text,
        "PaymentId" uuid,
        "ReceiptId" uuid,
        "RawEventId" text,
        "ReconciledAtUtc" timestamp with time zone,
        "FailureReason" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_online_payment_orders" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE TABLE fees.payment_gateway_configs (
        "Id" uuid NOT NULL,
        "Provider" text NOT NULL,
        "MerchantId" text,
        "UpiVpa" text,
        "PayeeName" text,
        "EncryptedApiSecret" text,
        "EncryptedWebhookSecret" text,
        "IsEnabled" boolean NOT NULL,
        "IsLiveMode" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_payment_gateway_configs" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE UNIQUE INDEX "IX_biometric_devices_SchoolId_DeviceCode" ON attendance.biometric_devices ("SchoolId", "DeviceCode");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE INDEX "IX_biometric_import_logs_SchoolId_ImportedAtUtc" ON attendance.biometric_import_logs ("SchoolId", "ImportedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE UNIQUE INDEX "IX_online_payment_orders_SchoolId_OrderNumber" ON fees.online_payment_orders ("SchoolId", "OrderNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE INDEX "IX_online_payment_orders_SchoolId_ProviderOrderId" ON fees.online_payment_orders ("SchoolId", "ProviderOrderId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    CREATE UNIQUE INDEX "IX_payment_gateway_configs_SchoolId_Provider" ON fees.payment_gateway_configs ("SchoolId", "Provider");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227114752_Milestone12ComplianceGatewayBiometricHpc') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227114752_Milestone12ComplianceGatewayBiometricHpc', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE school.campuses (
        "Id" uuid NOT NULL,
        "Name" text NOT NULL,
        "Address" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_campuses" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE lms.courses (
        "Id" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "SubjectId" uuid NOT NULL,
        "Title" text NOT NULL,
        "Published" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_courses" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE staff.staff_presence (
        "Id" uuid NOT NULL,
        "EmployeeId" uuid NOT NULL,
        "Day" date NOT NULL,
        "Status" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_staff_presence" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE school.student_cases (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "Category" text NOT NULL,
        "Notes" text NOT NULL,
        "Resolution" text,
        "ResolvedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_student_cases" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE inventory.assets (
        "Id" uuid NOT NULL,
        "CampusId" uuid NOT NULL,
        "AssetTag" text NOT NULL,
        "Name" text NOT NULL,
        "Location" text NOT NULL,
        "CustodianId" uuid,
        "RetiredAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_assets" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_assets_campuses_CampusId" FOREIGN KEY ("CampusId") REFERENCES school.campuses ("Id") ON DELETE RESTRICT
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE school.visits (
        "Id" uuid NOT NULL,
        "CampusId" uuid NOT NULL,
        "Visitor" text NOT NULL,
        "Purpose" text NOT NULL,
        "Host" text NOT NULL,
        "CheckedOutAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_visits" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_visits_campuses_CampusId" FOREIGN KEY ("CampusId") REFERENCES school.campuses ("Id") ON DELETE RESTRICT
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE lms.lessons (
        "Id" uuid NOT NULL,
        "CourseId" uuid NOT NULL,
        "Position" integer NOT NULL,
        "Title" text NOT NULL,
        "Content" text NOT NULL,
        "Competency" text NOT NULL,
        "ResourceUrl" text,
        "PlannedDate" date,
        "RequiresPrevious" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_lessons" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_lessons_courses_CourseId" FOREIGN KEY ("CourseId") REFERENCES lms.courses ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE TABLE lms.lesson_completions (
        "Id" uuid NOT NULL,
        "LessonId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_lesson_completions" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_lesson_completions_lessons_LessonId" FOREIGN KEY ("LessonId") REFERENCES lms.lessons ("Id") ON DELETE RESTRICT
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE INDEX "IX_assets_CampusId" ON inventory.assets ("CampusId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE UNIQUE INDEX "IX_assets_SchoolId_AssetTag" ON inventory.assets ("SchoolId", "AssetTag");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE UNIQUE INDEX "IX_campuses_SchoolId_Name" ON school.campuses ("SchoolId", "Name");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE UNIQUE INDEX "IX_courses_SchoolId_SectionId_SubjectId_Title" ON lms.courses ("SchoolId", "SectionId", "SubjectId", "Title");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE INDEX "IX_lesson_completions_LessonId" ON lms.lesson_completions ("LessonId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE UNIQUE INDEX "IX_lesson_completions_SchoolId_LessonId_StudentId" ON lms.lesson_completions ("SchoolId", "LessonId", "StudentId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE INDEX "IX_lessons_CourseId" ON lms.lessons ("CourseId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE UNIQUE INDEX "IX_lessons_SchoolId_CourseId_Position" ON lms.lessons ("SchoolId", "CourseId", "Position");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE UNIQUE INDEX "IX_staff_presence_SchoolId_EmployeeId_Day" ON staff.staff_presence ("SchoolId", "EmployeeId", "Day");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE INDEX "IX_student_cases_SchoolId_StudentId_Category" ON school.student_cases ("SchoolId", "StudentId", "Category");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE INDEX "IX_visits_CampusId" ON school.visits ("CampusId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    CREATE INDEX "IX_visits_SchoolId_CampusId_CreatedAtUtc" ON school.visits ("SchoolId", "CampusId", "CreatedAtUtc");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227135836_CourseDeliveryAndCampusRegisters') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227135836_CourseDeliveryAndCampusRegisters', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227171033_Smartboards') THEN
    CREATE TABLE lms.board_files (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "OwnerId" uuid NOT NULL,
        "Title" text NOT NULL,
        "Pages" text NOT NULL,
        "Revision" integer NOT NULL,
        "Updated" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_board_files" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227171033_Smartboards') THEN
    CREATE TABLE lms.classroom_displays (
        "Id" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "Room" text NOT NULL,
        "Asset" text NOT NULL,
        "TokenHash" text NOT NULL,
        "Blanked" boolean NOT NULL,
        "Maintenance" boolean NOT NULL,
        "Version" uuid NOT NULL,
        CONSTRAINT "PK_classroom_displays" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227171033_Smartboards') THEN
    CREATE INDEX "IX_board_files_SchoolId_OwnerId_Updated" ON lms.board_files ("SchoolId", "OwnerId", "Updated");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227171033_Smartboards') THEN
    CREATE UNIQUE INDEX "IX_classroom_displays_SchoolId_Asset" ON lms.classroom_displays ("SchoolId", "Asset");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227171033_Smartboards') THEN
    CREATE UNIQUE INDEX "IX_classroom_displays_TokenHash" ON lms.classroom_displays ("TokenHash");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227171033_Smartboards') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227171033_Smartboards', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    ALTER TABLE lms.classroom_displays ADD "Expires" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    ALTER TABLE lms.classroom_displays ADD "Model" text NOT NULL DEFAULT '';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    ALTER TABLE lms.classroom_displays ADD "SectionId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    ALTER TABLE lms.classroom_displays ADD "ServiceNotes" text NOT NULL DEFAULT '';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    ALTER TABLE lms.board_files ADD "Archived" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    CREATE TABLE lms.board_revisions (
        "FileId" uuid NOT NULL,
        "Revision" integer NOT NULL,
        "Title" text NOT NULL,
        "Pages" text NOT NULL,
        "Updated" timestamp with time zone NOT NULL,
        CONSTRAINT "PK_board_revisions" PRIMARY KEY ("FileId", "Revision"),
        CONSTRAINT "FK_board_revisions_board_files_FileId" FOREIGN KEY ("FileId") REFERENCES lms.board_files ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227175132_ClassroomRecovery') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227175132_ClassroomRecovery', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228040703_StaffChat') THEN
    CREATE TABLE "ChatMessages" (
        "Id" uuid NOT NULL,
        "Room" text NOT NULL,
        "SenderId" uuid NOT NULL,
        "SenderName" text NOT NULL,
        "Body" character varying(2000) NOT NULL,
        "ClientId" uuid NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_ChatMessages" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228040703_StaffChat') THEN
    CREATE INDEX "IX_ChatMessages_SchoolId_Room_CreatedAtUtc_Id" ON "ChatMessages" ("SchoolId", "Room", "CreatedAtUtc", "Id");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228040703_StaffChat') THEN
    CREATE UNIQUE INDEX "IX_ChatMessages_SchoolId_SenderId_ClientId" ON "ChatMessages" ("SchoolId", "SenderId", "ClientId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228040703_StaffChat') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261228040703_StaffChat', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    UPDATE system.backup_runs SET "IsVerified" = false, "VerifiedAtUtc" = NULL WHERE "IsVerified";
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE identity.users ADD "AccessVersion" integer NOT NULL DEFAULT 0;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE students.student_guardians ADD "CanChat" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE staff.salary_components ADD "EmployeeId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE inventory.purchase_requests ADD "ReceivedQuantity" numeric NOT NULL DEFAULT 0.0;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    UPDATE inventory.purchase_requests SET "ReceivedQuantity" = "RequestedQuantity" WHERE "Status" = 3;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE inventory.purchase_requests ADD "SupplierInvoice" text;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE messages.messages ADD "NextAttempt" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE messages.messages ADD "NoticeId" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE "ChatMessages" ADD "RemovedAt" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE "ChatMessages" ADD "ReplyTo" uuid;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    ALTER TABLE "ChatMessages" ADD "Reported" boolean NOT NULL DEFAULT FALSE;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    CREATE TABLE "ChatPolicies" (
        "Id" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "AnnouncementsOnly" boolean NOT NULL,
        "RetentionDays" integer,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_ChatPolicies" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    CREATE TABLE "ChatReads" (
        "Id" uuid NOT NULL,
        "Room" text NOT NULL,
        "UserId" uuid NOT NULL,
        "SeenThrough" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_ChatReads" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    CREATE UNIQUE INDEX "IX_ChatPolicies_SchoolId_SectionId" ON "ChatPolicies" ("SchoolId", "SectionId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    CREATE UNIQUE INDEX "IX_ChatReads_SchoolId_Room_UserId" ON "ChatReads" ("SchoolId", "Room", "UserId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228042832_SchoolOperations') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261228042832_SchoolOperations', '10.0.16');
    END IF;
END $EF$;
COMMIT;

START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228044051_RefundEvidence') THEN
    ALTER TABLE fees.refunds ADD "ProviderRefundId" text;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228044051_RefundEvidence') THEN
    ALTER TABLE fees.refunds ADD "ProviderState" text NOT NULL DEFAULT 'Legacy';
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228044051_RefundEvidence') THEN
    ALTER TABLE fees.refunds ADD "ProviderUpdatedAtUtc" timestamp with time zone;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228044051_RefundEvidence') THEN
    CREATE UNIQUE INDEX "IX_refunds_SchoolId_ProviderRefundId" ON fees.refunds ("SchoolId", "ProviderRefundId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261228044051_RefundEvidence') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261228044051_RefundEvidence', '10.0.16');
    END IF;
END $EF$;
COMMIT;
