START TRANSACTION;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'hostel') THEN
            CREATE SCHEMA hostel;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'lms') THEN
            CREATE SCHEMA lms;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'transport') THEN
            CREATE SCHEMA transport;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'staff') THEN
            CREATE SCHEMA staff;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'library') THEN
            CREATE SCHEMA library;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'inventory') THEN
            CREATE SCHEMA inventory;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'events') THEN
            CREATE SCHEMA events;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
        IF NOT EXISTS(SELECT 1 FROM pg_namespace WHERE nspname = 'timetable') THEN
            CREATE SCHEMA timetable;
        END IF;
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE hostel.allocations (
        "Id" uuid NOT NULL,
        "RoomId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "BedNumber" integer NOT NULL,
        "CheckInDate" date NOT NULL,
        "CheckOutDate" date,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_allocations" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE lms.assignments (
        "Id" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "SubjectId" uuid NOT NULL,
        "CreatedByTeacherId" uuid NOT NULL,
        "Title" text NOT NULL,
        "Description" text NOT NULL,
        "DueDate" date NOT NULL,
        "MaxScore" numeric(8,2) NOT NULL,
        "AttachmentId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_assignments" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE transport.assignments (
        "Id" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "VehicleId" uuid NOT NULL,
        "RouteId" uuid NOT NULL,
        "StopId" uuid,
        "StartDate" date NOT NULL,
        "EndDate" date,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_assignments1" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE hostel.buildings (
        "Id" uuid NOT NULL,
        "Name" text NOT NULL,
        "GenderCategory" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_buildings" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.contracts (
        "Id" uuid NOT NULL,
        "EmployeeId" uuid NOT NULL,
        "ContractType" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date,
        "BasicMonthlySalary" numeric(18,2) NOT NULL,
        "IsCurrent" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_contracts" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.employees (
        "Id" uuid NOT NULL,
        "EmployeeCode" text NOT NULL,
        "FullName" text NOT NULL,
        "Department" text NOT NULL,
        "Designation" text NOT NULL,
        "Email" text,
        "Phone" text,
        "JoinDate" date NOT NULL,
        "TerminationDate" date,
        "BasicMonthlySalary" numeric(18,2) NOT NULL,
        "IsActive" boolean NOT NULL,
        "UserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_employees" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE inventory.items (
        "Id" uuid NOT NULL,
        "Sku" text NOT NULL,
        "Name" text NOT NULL,
        "Unit" text NOT NULL,
        "UnitCost" numeric(18,2) NOT NULL,
        "QuantityOnHand" numeric(18,2) NOT NULL,
        "ReorderLevel" numeric(18,2) NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_items" PRIMARY KEY ("Id"),
        CONSTRAINT ck_inventory_qty_nonnegative CHECK ("QuantityOnHand" >= 0)
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.leaves (
        "Id" uuid NOT NULL,
        "EmployeeId" uuid NOT NULL,
        "LeaveType" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "Reason" text NOT NULL,
        "Status" integer NOT NULL,
        "DecidedByUserId" uuid,
        "DecidedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_leaves" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE library.loans (
        "Id" uuid NOT NULL,
        "CopyId" uuid NOT NULL,
        "StudentId" uuid,
        "EmployeeId" uuid,
        "IssuedAtUtc" timestamp with time zone NOT NULL,
        "DueDate" date NOT NULL,
        "ReturnedAtUtc" timestamp with time zone,
        "FineAmount" numeric(18,2) NOT NULL,
        "ReturnCondition" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_loans" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE inventory.locations (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_locations" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.pay_periods (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "IsClosed" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_pay_periods" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.payroll_runs (
        "Id" uuid NOT NULL,
        "RunNumber" text NOT NULL,
        "PayPeriodCode" text NOT NULL,
        "Status" integer NOT NULL,
        "TotalGross" numeric(18,2) NOT NULL,
        "TotalDeductions" numeric(18,2) NOT NULL,
        "TotalNet" numeric(18,2) NOT NULL,
        "PostedJournalId" uuid,
        "ReversalJournalId" uuid,
        "ReversalReason" text,
        "PostedAtUtc" timestamp with time zone,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_payroll_runs" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE inventory.purchase_requests (
        "Id" uuid NOT NULL,
        "ItemId" uuid NOT NULL,
        "RequestedQuantity" numeric(18,2) NOT NULL,
        "EstimatedTotalCost" numeric(18,2) NOT NULL,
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
        CONSTRAINT "PK_purchase_requests" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE library.reservations (
        "Id" uuid NOT NULL,
        "TitleId" uuid NOT NULL,
        "StudentId" uuid,
        "EmployeeId" uuid,
        "ReservedAtUtc" timestamp with time zone NOT NULL,
        "IsFulfilled" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_reservations" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE transport.routes (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "MonthlyFee" numeric(18,2) NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_routes" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.salary_components (
        "Id" uuid NOT NULL,
        "Code" text NOT NULL,
        "Name" text NOT NULL,
        "Type" integer NOT NULL,
        "FlatAmount" numeric(18,2),
        "PercentageOfBasic" numeric(6,2),
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_salary_components" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE events.school_events (
        "Id" uuid NOT NULL,
        "Title" text NOT NULL,
        "Category" text NOT NULL,
        "Description" text,
        "StartDate" date NOT NULL,
        "EndDate" date NOT NULL,
        "IsHoliday" boolean NOT NULL,
        "Audience" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_school_events" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE timetable.slots (
        "Id" uuid NOT NULL,
        "AcademicYearId" uuid NOT NULL,
        "SectionId" uuid NOT NULL,
        "SubjectId" uuid NOT NULL,
        "TeacherUserId" uuid NOT NULL,
        "DayOfWeek" integer NOT NULL,
        "PeriodNumber" integer NOT NULL,
        "StartTime" time without time zone NOT NULL,
        "EndTime" time without time zone NOT NULL,
        "RoomNumber" text NOT NULL,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_slots" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE inventory.stock_movements (
        "Id" uuid NOT NULL,
        "ItemId" uuid NOT NULL,
        "LocationId" uuid,
        "MovementType" integer NOT NULL,
        "Quantity" numeric(18,2) NOT NULL,
        "BalanceAfter" numeric(18,2) NOT NULL,
        "Reason" text,
        "OccurredAtUtc" timestamp with time zone NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_stock_movements" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE lms.submissions (
        "Id" uuid NOT NULL,
        "AssignmentId" uuid NOT NULL,
        "StudentId" uuid NOT NULL,
        "ResponseText" text NOT NULL,
        "AttachmentId" uuid,
        "SubmittedAtUtc" timestamp with time zone NOT NULL,
        "Status" text NOT NULL,
        "Score" numeric(8,2),
        "Feedback" text,
        "GradedAtUtc" timestamp with time zone,
        "GradedByUserId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_submissions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE timetable.substitutions (
        "Id" uuid NOT NULL,
        "TimetableSlotId" uuid NOT NULL,
        "SubstitutionDate" date NOT NULL,
        "SubstituteTeacherUserId" uuid NOT NULL,
        "Reason" text NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_substitutions" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE library.titles (
        "Id" uuid NOT NULL,
        "Isbn" text NOT NULL,
        "Title" text NOT NULL,
        "Author" text NOT NULL,
        "Category" text NOT NULL,
        "Publisher" text,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_titles" PRIMARY KEY ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE transport.vehicles (
        "Id" uuid NOT NULL,
        "RegistrationNumber" text NOT NULL,
        "SeatCapacity" integer NOT NULL,
        "DriverName" text,
        "DriverPhone" text,
        "RouteId" uuid,
        "IsActive" boolean NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_vehicles" PRIMARY KEY ("Id"),
        CONSTRAINT ck_vehicles_capacity_pos CHECK ("SeatCapacity" > 0)
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE hostel.rooms (
        "Id" uuid NOT NULL,
        "BuildingId" uuid NOT NULL,
        "RoomNumber" text NOT NULL,
        "BedCapacity" integer NOT NULL,
        "MonthlyFee" numeric(18,2) NOT NULL,
        "HostelBuildingId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_rooms" PRIMARY KEY ("Id"),
        CONSTRAINT ck_hostel_bed_capacity_pos CHECK ("BedCapacity" > 0),
        CONSTRAINT "FK_rooms_buildings_HostelBuildingId" FOREIGN KEY ("HostelBuildingId") REFERENCES hostel.buildings ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE staff.payslips (
        "Id" uuid NOT NULL,
        "PayrollRunId" uuid NOT NULL,
        "EmployeeId" uuid NOT NULL,
        "EmployeeNameSnapshot" text NOT NULL,
        "EmployeeCodeSnapshot" text NOT NULL,
        "BasicPay" numeric(18,2) NOT NULL,
        "TotalAllowances" numeric(18,2) NOT NULL,
        "TotalDeductions" numeric(18,2) NOT NULL,
        "NetPay" numeric(18,2) NOT NULL,
        "BreakdownJson" text NOT NULL,
        "PrintCount" integer NOT NULL,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_payslips" PRIMARY KEY ("Id"),
        CONSTRAINT ck_payslips_net_nonnegative CHECK ("NetPay" >= 0),
        CONSTRAINT "FK_payslips_payroll_runs_PayrollRunId" FOREIGN KEY ("PayrollRunId") REFERENCES staff.payroll_runs ("Id") ON DELETE CASCADE
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE transport.stops (
        "Id" uuid NOT NULL,
        "RouteId" uuid NOT NULL,
        "Name" text NOT NULL,
        "StopOrder" integer NOT NULL,
        "PickupTime" time without time zone,
        "TransportRouteId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_stops" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_stops_routes_TransportRouteId" FOREIGN KEY ("TransportRouteId") REFERENCES transport.routes ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE TABLE library.copies (
        "Id" uuid NOT NULL,
        "TitleId" uuid NOT NULL,
        "Barcode" text NOT NULL,
        "ShelfLocation" text,
        "Status" integer NOT NULL,
        "LibraryTitleId" uuid,
        "SchoolId" uuid NOT NULL,
        "CreatedAtUtc" timestamp with time zone NOT NULL,
        "CreatedBy" uuid,
        "UpdatedAtUtc" timestamp with time zone NOT NULL,
        "UpdatedBy" uuid,
        "RowVersion" bigint NOT NULL,
        CONSTRAINT "PK_copies" PRIMARY KEY ("Id"),
        CONSTRAINT "FK_copies_titles_LibraryTitleId" FOREIGN KEY ("LibraryTitleId") REFERENCES library.titles ("Id")
    );
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE INDEX "IX_copies_LibraryTitleId" ON library.copies ("LibraryTitleId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_copies_SchoolId_Barcode" ON library.copies ("SchoolId", "Barcode");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_employees_SchoolId_EmployeeCode" ON staff.employees ("SchoolId", "EmployeeCode");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_items_SchoolId_Sku" ON inventory.items ("SchoolId", "Sku");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_pay_periods_SchoolId_Code" ON staff.pay_periods ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_payroll_runs_SchoolId_PayPeriodCode" ON staff.payroll_runs ("SchoolId", "PayPeriodCode");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE INDEX "IX_payslips_PayrollRunId" ON staff.payslips ("PayrollRunId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_rooms_BuildingId_RoomNumber" ON hostel.rooms ("BuildingId", "RoomNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE INDEX "IX_rooms_HostelBuildingId" ON hostel.rooms ("HostelBuildingId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_routes_SchoolId_Code" ON transport.routes ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_salary_components_SchoolId_Code" ON staff.salary_components ("SchoolId", "Code");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE INDEX "IX_slots_AcademicYearId_RoomNumber_DayOfWeek_PeriodNumber" ON timetable.slots ("AcademicYearId", "RoomNumber", "DayOfWeek", "PeriodNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_slots_AcademicYearId_SectionId_DayOfWeek_PeriodNumber" ON timetable.slots ("AcademicYearId", "SectionId", "DayOfWeek", "PeriodNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE INDEX "IX_slots_AcademicYearId_TeacherUserId_DayOfWeek_PeriodNumber" ON timetable.slots ("AcademicYearId", "TeacherUserId", "DayOfWeek", "PeriodNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE INDEX "IX_stops_TransportRouteId" ON transport.stops ("TransportRouteId");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    CREATE UNIQUE INDEX "IX_vehicles_SchoolId_RegistrationNumber" ON transport.vehicles ("SchoolId", "RegistrationNumber");
    END IF;
END $EF$;

DO $EF$
BEGIN
    IF NOT EXISTS(SELECT 1 FROM system.__ef_migrations_history WHERE "MigrationId" = '20261227083321_P1FullErpModules') THEN
    INSERT INTO system.__ef_migrations_history ("MigrationId", "ProductVersion")
    VALUES ('20261227083321_P1FullErpModules', '10.0.16');
    END IF;
END $EF$;
COMMIT;

