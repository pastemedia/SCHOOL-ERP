using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Mvc.Testing;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.Inventory;
using OmegaSchool.Domain.Staff;
using OmegaSchool.Infrastructure.Persistence;
using OmegaSchool.Infrastructure.Persistence.Seeding;
using Testcontainers.PostgreSql;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Integration")]
public sealed class P1FullErpIntegrationTests : IAsyncLifetime
{
    private PostgreSqlContainer _pg = null!;
    private WebApplicationFactory<ApiAssemblyMarker> _factory = null!;
    private HttpClient _client = null!;
    private const string BootstrapToken = "P1_TEST_BOOTSTRAP_2026";
    private string _dataDir = string.Empty;

    public async Task InitializeAsync()
    {
        _dataDir = Path.Combine(Path.GetTempPath(), $"omega-p1-data-{Guid.NewGuid():N}");
        Directory.CreateDirectory(_dataDir);

        _pg = new PostgreSqlBuilder($"postgres:{DetectPgMajor()}-alpine")
            .WithDatabase("omega_p1_test")
            .WithUsername("postgres")
            .WithPassword("postgres")
            .Build();
        await _pg.StartAsync();

        _factory = new WebApplicationFactory<ApiAssemblyMarker>().WithWebHostBuilder(builder =>
        {
            builder.UseEnvironment("Testing");
            builder.UseSetting("ConnectionStrings:Default", _pg.GetConnectionString());
            builder.UseSetting("Omega:DataDir", _dataDir);
            builder.UseSetting("Omega:BootstrapToken", BootstrapToken);
            builder.UseSetting("Omega:AllowNonLoopbackBootstrapForTests", "true");
            builder.UseSetting("Omega:DisableBackgroundWorkers", "true");
            builder.UseSetting("Jwt:SigningKey", "P1IntegrationTestSigningKey_MinimumLength48Chars_ABC!");
        });

        using var scope = _factory.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
        await db.Database.MigrateAsync();

        _client = _factory.CreateClient();
    }

    public async Task DisposeAsync()
    {
        _client.Dispose();
        await _factory.DisposeAsync();
        await _pg.DisposeAsync();
        if (Directory.Exists(_dataDir)) Directory.Delete(_dataDir, recursive: true);
    }

    private static int DetectPgMajor()
    {
        try
        {
            var psi = new System.Diagnostics.ProcessStartInfo
            {
                FileName = OperatingSystem.IsWindows() ? "pg_dump.exe" : "pg_dump",
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                UseShellExecute = false,
                CreateNoWindow = true
            };
            psi.ArgumentList.Add("--version");
            using var proc = System.Diagnostics.Process.Start(psi);
            var outStr = proc?.StandardOutput.ReadToEnd() ?? "";
            proc?.WaitForExit(5000);
            var m = System.Text.RegularExpressions.Regex.Match(outStr, @"(\d+)\.\d+");
            if (m.Success && int.TryParse(m.Groups[1].Value, out var maj) && maj >= 14) return maj;
        }
        catch { }
        return 16;
    }

    private void SetBearer(string token) =>
        _client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);

    [Fact]
    public async Task AllP1Modules_EndToEnd_Clashes_PayrollLedger_PayslipPdf_Capacities_Rbac_And_Lms()
    {
        // Bootstrap school & load synthetic Manipur students
        var boot = await _client.PostAsJsonAsync("/api/v1/bootstrap", new
        {
            bootstrapToken = BootstrapToken,
            schoolName = "Kangla Valley P1 Test School",
            board = "BSEM",
            city = "Imphal",
            state = "Manipur",
            academicYearCode = "2026-27",
            academicYearStart = "2026-04-01",
            academicYearEnd = "2027-03-31",
            defaultLanguage = "en",
            adminFullName = "Admin Principal",
            adminEmail = "admin@p1.test",
            adminPassword = "Password123"
        });
        boot.EnsureSuccessStatusCode();
        var bootJson = await boot.Content.ReadFromJsonAsync<JsonElement>();
        var adminToken = bootJson.GetProperty("accessToken").GetString()!;
        var schoolId = bootJson.GetProperty("schoolId").GetGuid();
        var yearId = bootJson.GetProperty("academicYearId").GetGuid();
        var adminId = bootJson.GetProperty("adminUserId").GetGuid();

        Guid sectionAId, subjectId, studentAId, studentBId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var fixture = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../database/test_fixtures/synthetic_manipur_school.json"));
            await ReferenceDataSeeder.LoadSyntheticManipurFixtureAsync(db, schoolId, yearId, adminId, fixture);
            subjectId = (await db.Subjects.FirstAsync(s => s.SchoolId == schoolId)).Id;
            var students = await db.Students.Where(s => s.SchoolId == schoolId).OrderBy(s => s.AdmissionNumber).Take(2).ToListAsync();
            studentAId = students[0].Id;
            studentBId = students[1].Id;
            sectionAId = (await db.Enrolments.FirstAsync(e => e.SchoolId == schoolId && e.StudentId == studentAId && e.IsActive)).SectionId;
        }

        // Update OpenAPI snapshot with P0 + P1 endpoints
        var openApi = await _client.GetStringAsync("/openapi/v1.json");
        Assert.Contains("/api/v1/payroll/runs", openApi);
        Assert.Contains("/api/v1/library/loans/issue", openApi);
        Assert.Contains("/api/v1/hostel/allocations", openApi);
        var contractPath = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "../../../../../packages/api_contract/openapi.v1.json"));
        if (Directory.Exists(Path.GetDirectoryName(contractPath)))
        {
            await File.WriteAllTextAsync(contractPath, openApi);
        }

        SetBearer(adminToken);

        // Create role-scoped Librarian & TransportClerk accounts
        var libUser = await _client.PostAsJsonAsync("/api/v1/users", new { fullName = "Librarian User", email = "lib@p1.test", password = "Password123", roles = new[] { RoleNames.Librarian } });
        libUser.EnsureSuccessStatusCode();
        var libLogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "lib@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var libToken = libLogin.GetProperty("accessToken").GetString()!;

        var trnUser = await _client.PostAsJsonAsync("/api/v1/users", new { fullName = "Transport User", email = "trn@p1.test", password = "Password123", roles = new[] { RoleNames.TransportClerk } });
        trnUser.EnsureSuccessStatusCode();
        var trnLogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "trn@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var trnToken = trnLogin.GetProperty("accessToken").GetString()!;

        // 1. Timetable: clash detection (teacher & room) + substitution
        var slot1 = await _client.PostAsJsonAsync("/api/v1/timetable/slots", new
        {
            academicYearId = yearId, sectionId = sectionAId, subjectId, teacherUserId = adminId,
            dayOfWeek = 1, periodNumber = 1, startTime = "09:00:00", endTime = "09:45:00", roomNumber = "R-101"
        });
        slot1.EnsureSuccessStatusCode();
        var slot1Id = (await slot1.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var teacherClash = await _client.PostAsJsonAsync("/api/v1/timetable/slots", new
        {
            academicYearId = yearId, sectionId = Guid.NewGuid(), subjectId, teacherUserId = adminId,
            dayOfWeek = 1, periodNumber = 1, startTime = "09:00:00", endTime = "09:45:00", roomNumber = "R-202"
        });
        Assert.Equal(HttpStatusCode.Conflict, teacherClash.StatusCode);

        var roomClash = await _client.PostAsJsonAsync("/api/v1/timetable/slots", new
        {
            academicYearId = yearId, sectionId = Guid.NewGuid(), subjectId, teacherUserId = Guid.NewGuid(),
            dayOfWeek = 1, periodNumber = 1, startTime = "09:00:00", endTime = "09:45:00", roomNumber = "R-101"
        });
        Assert.Equal(HttpStatusCode.Conflict, roomClash.StatusCode);

        var subResp = await _client.PostAsJsonAsync("/api/v1/timetable/substitutions", new
        {
            timetableSlotId = slot1Id, substitutionDate = "2026-04-06", substituteTeacherUserId = Guid.NewGuid(), reason = "Sick leave"
        });
        subResp.EnsureSuccessStatusCode();

        // 2. HR & Double-Entry Payroll + Payslip PDF + Mirror Reversal
        var emp = await _client.PostAsJsonAsync("/api/v1/staff/employees", new
        {
            employeeCode = "EMP-001", fullName = "Meera Devi (Demo)", department = "Mathematics",
            designation = "Senior Teacher", basicMonthlySalary = 30000.00m
        });
        emp.EnsureSuccessStatusCode();
        var empId = (await emp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var leave = await _client.PostAsJsonAsync("/api/v1/staff/leaves", new
        {
            employeeId = empId, leaveType = "Casual", startDate = "2026-04-10", endDate = "2026-04-11", reason = "Family event"
        });
        leave.EnsureSuccessStatusCode();
        var leaveId = (await leave.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/staff/leaves/{leaveId}/decide", new { approve = true })).EnsureSuccessStatusCode();

        (await _client.PostAsJsonAsync("/api/v1/payroll/components", new { code = "DA", name = "Dearness Allowance", type = (int)SalaryComponentType.Allowance, percentageOfBasic = 10m })).EnsureSuccessStatusCode();
        (await _client.PostAsJsonAsync("/api/v1/payroll/components", new { code = "PF", name = "Provident Fund", type = (int)SalaryComponentType.Deduction, flatAmount = 1800m })).EnsureSuccessStatusCode();

        var runResp = await _client.PostAsJsonAsync("/api/v1/payroll/runs", new { payPeriodCode = "2026-04" });
        runResp.EnsureSuccessStatusCode();
        var runJson = await runResp.Content.ReadFromJsonAsync<JsonElement>();
        var runId = runJson.GetProperty("id").GetGuid();
        var slipId = runJson.GetProperty("payslips")[0].GetProperty("id").GetGuid();
        Assert.Equal(33000m, runJson.GetProperty("totalGross").GetDecimal());
        Assert.Equal(1800m, runJson.GetProperty("totalDeductions").GetDecimal());
        Assert.Equal(31200m, runJson.GetProperty("totalNet").GetDecimal());

        (await _client.PostAsJsonAsync($"/api/v1/payroll/runs/{runId}/post", new { })).EnsureSuccessStatusCode();
        var tb1 = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tb1.GetProperty("isBalanced").GetBoolean());

        var slipPdf = await _client.GetAsync($"/api/v1/payroll/payslips/{slipId}/pdf");
        slipPdf.EnsureSuccessStatusCode();
        Assert.Equal("%PDF", Encoding.ASCII.GetString((await slipPdf.Content.ReadAsByteArrayAsync())[..4]));

        (await _client.PostAsJsonAsync($"/api/v1/payroll/runs/{runId}/reverse", new { reason = "Re-run adjustment" })).EnsureSuccessStatusCode();
        var tb2 = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tb2.GetProperty("isBalanced").GetBoolean());

        // 3. Library (Librarian role) + RBAC isolation check
        SetBearer(libToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/finance/trial-balance")).StatusCode);
        var titleId = (await (await _client.PostAsJsonAsync("/api/v1/library/titles", new { isbn = "978-0-123456-78-9", title = "Manipuri Grammar", author = "Demo Author" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var copyId = (await (await _client.PostAsJsonAsync("/api/v1/library/copies", new { titleId, barcode = "BK-001" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var loanResp = await _client.PostAsJsonAsync("/api/v1/library/loans/issue", new { copyId, studentId = studentAId, dueDate = "2026-04-01" });
        loanResp.EnsureSuccessStatusCode();
        var loanId = (await loanResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/library/loans/issue", new { copyId, studentId = studentBId, dueDate = "2026-04-15" })).StatusCode);
        var retJson = await (await _client.PostAsJsonAsync($"/api/v1/library/loans/{loanId}/return", new { finePerDay = 5m, condition = "Good" })).Content.ReadFromJsonAsync<JsonElement>();
        Assert.True(retJson.GetProperty("fineAmount").GetDecimal() > 0m);

        // 4. Transport (TransportClerk role) + seat capacity + RBAC check
        SetBearer(trnToken);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync("/api/v1/finance/trial-balance")).StatusCode);
        var routeId = (await (await _client.PostAsJsonAsync("/api/v1/transport/routes", new { code = "RT-1", name = "Lamphel Route", monthlyFee = 800m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var vehicleId = (await (await _client.PostAsJsonAsync("/api/v1/transport/vehicles", new { registrationNumber = "MN-01-DEMO-1", seatCapacity = 1, routeId })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync("/api/v1/transport/assignments", new { studentId = studentAId, vehicleId, routeId })).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/transport/assignments", new { studentId = studentBId, vehicleId, routeId })).StatusCode);

        // 5. Inventory stock ledger & negative stock guard
        SetBearer(adminToken);
        var itemId = (await (await _client.PostAsJsonAsync("/api/v1/inventory/items", new { sku = "NB-A4", name = "A4 Register", unit = "pcs", unitCost = 85m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync("/api/v1/inventory/movements", new { itemId, movementType = (int)StockMovementType.Receipt, quantity = 10m })).EnsureSuccessStatusCode();
        var issueOk = await (await _client.PostAsJsonAsync("/api/v1/inventory/movements", new { itemId, movementType = (int)StockMovementType.Issue, quantity = 4m })).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal(6m, issueOk.GetProperty("balanceAfter").GetDecimal());
        Assert.Equal(HttpStatusCode.UnprocessableEntity, (await _client.PostAsJsonAsync("/api/v1/inventory/movements", new { itemId, movementType = (int)StockMovementType.Issue, quantity = 10m })).StatusCode);

        // 6. Hostel bed capacity & vacate flow
        var bldgId = (await (await _client.PostAsJsonAsync("/api/v1/hostel/buildings", new { name = "Kangla Boys Hostel", genderCategory = "Male" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var roomId = (await (await _client.PostAsJsonAsync("/api/v1/hostel/rooms", new { buildingId = bldgId, roomNumber = "101", bedCapacity = 1, monthlyFee = 3500m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var allocA = (await (await _client.PostAsJsonAsync("/api/v1/hostel/allocations", new { roomId, studentId = studentAId, bedNumber = 1 })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/hostel/allocations", new { roomId, studentId = studentBId, bedNumber = 1 })).StatusCode);
        (await _client.PostAsJsonAsync($"/api/v1/hostel/allocations/{allocA}/vacate", new { })).EnsureSuccessStatusCode();
        (await _client.PostAsJsonAsync("/api/v1/hostel/allocations", new { roomId, studentId = studentBId, bedNumber = 1 })).EnsureSuccessStatusCode();

        // 7. LMS assignment, submission, grading & Events holiday CSV import
        var assignId = (await (await _client.PostAsJsonAsync("/api/v1/lms/assignments", new { sectionId = sectionAId, subjectId, title = "Algebra Homework 1", description = "Solve Q1-Q10", dueDate = "2026-04-20", maxScore = 20m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var subId = (await (await _client.PostAsJsonAsync($"/api/v1/lms/assignments/{assignId}/submissions", new { studentId = studentAId, responseText = "Completed answers" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var graded = await (await _client.PostAsJsonAsync($"/api/v1/lms/submissions/{subId}/grade", new { score = 19m, feedback = "Excellent work" })).Content.ReadFromJsonAsync<JsonElement>();
        Assert.Equal("Graded", graded.GetProperty("status").GetString());

        var csvContent = "Title,StartDate,EndDate,Category\nCheiraoba Holiday,2026-04-14,2026-04-14,Holiday\nSports Day,2026-11-12,2026-11-13,Activity";
        var evtImport = await _client.PostAsync("/api/v1/events/import-csv", new StringContent(csvContent, Encoding.UTF8, "text/csv"));
        evtImport.EnsureSuccessStatusCode();
        Assert.Equal(2, (await evtImport.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("importedCount").GetInt32());

        // 8. Teacher UAT checks: scoped sections, LMS submissions read, staff leave privacy, self payslips, classroom dashboard KPIs
        Guid extraSectionId;
        var gradeId = (await _client.GetFromJsonAsync<JsonElement>("/api/v1/grade-levels"))[0].GetProperty("id").GetGuid();
        var extraSecResp = await _client.PostAsJsonAsync("/api/v1/sections", new { academicYearId = yearId, gradeLevelId = gradeId, name = "Unassigned-Z", capacity = 30 });
        extraSecResp.EnsureSuccessStatusCode();
        extraSectionId = (await extraSecResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var teacherUserResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Teacher One (Demo)", email = "teacher1@p1.test", password = "Password123", roles = new[] { RoleNames.Teacher }
        });
        teacherUserResp.EnsureSuccessStatusCode();
        var teacherUserId = (await teacherUserResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        (await _client.PostAsJsonAsync("/api/v1/teacher-assignments", new
        {
            academicYearId = yearId, sectionId = sectionAId, subjectId, teacherUserId, isClassTeacher = true
        })).EnsureSuccessStatusCode();

        var teacherEmpResp = await _client.PostAsJsonAsync("/api/v1/staff/employees", new
        {
            employeeCode = "EMP-T01", fullName = "Teacher One (Demo)", department = "Mathematics",
            designation = "Assistant Teacher", basicMonthlySalary = 25000.00m, userId = teacherUserId
        });
        teacherEmpResp.EnsureSuccessStatusCode();
        var teacherEmpId = (await teacherEmpResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        var teacherRunResp = await _client.PostAsJsonAsync("/api/v1/payroll/runs", new { payPeriodCode = "2026-05" });
        teacherRunResp.EnsureSuccessStatusCode();
        var teacherRunJson = await teacherRunResp.Content.ReadFromJsonAsync<JsonElement>();
        var teacherSlipId = teacherRunJson.GetProperty("payslips").EnumerateArray()
            .First(p => p.GetProperty("employeeId").GetGuid() == teacherEmpId)
            .GetProperty("id").GetGuid();
        var otherSlipId = teacherRunJson.GetProperty("payslips").EnumerateArray()
            .First(p => p.GetProperty("employeeId").GetGuid() == empId)
            .GetProperty("id").GetGuid();

        var teacherLogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "teacher1@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var teacherToken = teacherLogin.GetProperty("accessToken").GetString()!;
        SetBearer(teacherToken);

        // Scoped sections (only sectionAId, not Unassigned-Z)
        var teacherSections = await _client.GetFromJsonAsync<JsonElement>("/api/v1/sections");
        Assert.Contains(teacherSections.EnumerateArray(), s => s.GetProperty("id").GetGuid() == sectionAId);
        Assert.DoesNotContain(teacherSections.EnumerateArray(), s => s.GetProperty("id").GetGuid() == extraSectionId);

        // LMS submissions read (with student name & grading state)
        var lmsSubs = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/lms/assignments/{assignId}/submissions");
        Assert.Equal(1, lmsSubs.GetArrayLength());
        Assert.Equal("Graded", lmsSubs[0].GetProperty("status").GetString());
        Assert.False(string.IsNullOrWhiteSpace(lmsSubs[0].GetProperty("studentName").GetString()));

        // Staff leave privacy: cannot see other employee's leave, cannot submit for another employee
        var leavesSeen = await _client.GetFromJsonAsync<JsonElement>("/api/v1/staff/leaves");
        Assert.DoesNotContain(leavesSeen.EnumerateArray(), l => l.GetProperty("employeeId").GetGuid() == empId);
        var spoofLeave = await _client.PostAsJsonAsync("/api/v1/staff/leaves", new
        {
            employeeId = empId, leaveType = "Casual", startDate = "2026-05-01", endDate = "2026-05-02", reason = "Spoof attempt"
        });
        Assert.Equal(HttpStatusCode.Forbidden, spoofLeave.StatusCode);

        var selfLeave = await _client.PostAsJsonAsync("/api/v1/staff/leaves", new
        {
            employeeId = Guid.Empty, leaveType = "Casual", startDate = "2026-05-05", endDate = "2026-05-06", reason = "Personal"
        });
        selfLeave.EnsureSuccessStatusCode();
        var leavesAfter = await _client.GetFromJsonAsync<JsonElement>("/api/v1/staff/leaves");
        Assert.Equal(1, leavesAfter.GetArrayLength());
        Assert.Equal(teacherEmpId, leavesAfter[0].GetProperty("employeeId").GetGuid());

        // Self payslips list + own PDF allowed, colleague PDF forbidden
        var mySlips = await _client.GetFromJsonAsync<JsonElement>("/api/v1/payroll/payslips/mine");
        Assert.Equal(1, mySlips.GetArrayLength());
        Assert.Equal(teacherSlipId, mySlips[0].GetProperty("id").GetGuid());

        var ownPdf = await _client.GetAsync($"/api/v1/payroll/payslips/{teacherSlipId}/pdf");
        ownPdf.EnsureSuccessStatusCode();
        Assert.Equal("%PDF", Encoding.ASCII.GetString((await ownPdf.Content.ReadAsByteArrayAsync())[..4]));
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/payroll/payslips/{otherSlipId}/pdf")).StatusCode);

        // Classroom dashboard summary KPIs
        var dash = await _client.GetFromJsonAsync<JsonElement>("/api/v1/dashboard/summary");
        Assert.Equal(1, dash.GetProperty("assignedSectionsCount").GetInt32());
        Assert.True(dash.TryGetProperty("myTimetableSlotsCount", out _));
        Assert.True(dash.TryGetProperty("openAssignmentsCount", out _));

        // 9. Parent/Guardian UAT checks: overview, student attendance & receipts, CanViewFinance fix, scoped LMS/timetable/notices + ack persistence
        SetBearer(adminToken);

        Guid enrolAId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            var enrA = await db.Enrolments.FirstAsync(e => e.SchoolId == schoolId && e.StudentId == studentAId && e.IsActive);
            enrolAId = enrA.Id;

            // Ensure studentB has an open invoice so guardian2's [] result proves CanViewFinance filtering
            var enrB = await db.Enrolments.FirstOrDefaultAsync(e => e.SchoolId == schoolId && e.StudentId == studentBId && e.IsActive);
            if (enrB is null)
            {
                enrB = new OmegaSchool.Domain.Students.Enrolment
                {
                    SchoolId = schoolId,
                    AcademicYearId = yearId,
                    GradeLevelId = gradeId,
                    SectionId = extraSectionId,
                    StudentId = studentBId,
                    RollNumber = "99",
                    IsActive = true,
                    CreatedBy = adminId,
                    UpdatedBy = adminId
                };
                db.Enrolments.Add(enrB);
                await db.SaveChangesAsync();
            }
            db.Invoices.Add(new OmegaSchool.Domain.Fees.Invoice
            {
                SchoolId = schoolId,
                AcademicYearId = yearId,
                StudentId = studentBId,
                EnrolmentId = enrB.Id,
                InvoiceNumber = "INV-TEST-GUARD2",
                BillingPeriod = "2026-04",
                IssueDate = new DateOnly(2026, 4, 1),
                DueDate = new DateOnly(2026, 4, 15),
                TotalAmount = 1500m,
                ConcessionAmount = 0m,
                PaidAmount = 0m,
                Status = OmegaSchool.Domain.Fees.InvoiceStatus.Issued,
                CreatedBy = adminId,
                UpdatedBy = adminId
            });
            await db.SaveChangesAsync();
        }

        // Attendance record for studentA in sectionA
        (await _client.PostAsJsonAsync("/api/v1/attendance/batch", new
        {
            academicYearId = yearId,
            sectionId = sectionAId,
            sessionDate = "2026-04-12",
            sessionSlot = "Morning",
            items = new[] { new { enrolmentId = enrolAId, studentId = studentAId, status = 0 } }
        })).EnsureSuccessStatusCode();

        // Create Guardian 1 (linked to studentA, CanViewFinance = true)
        var g1UserResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Guardian One (Demo)", email = "guardian1@p1.test", password = "Password123", roles = new[] { RoleNames.Guardian }
        });
        g1UserResp.EnsureSuccessStatusCode();
        var g1UserId = (await g1UserResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var g1Resp = await _client.PostAsJsonAsync("/api/v1/guardians", new { fullName = "Guardian One (Demo)", phone = "9800000001", userId = g1UserId });
        g1Resp.EnsureSuccessStatusCode();
        var g1Id = (await g1Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/guardians/{g1Id}/links", new { studentId = studentAId, relationship = "Mother", isPrimary = true, canViewAcademic = true, canViewFinance = true })).EnsureSuccessStatusCode();

        // Create Guardian 2 (linked to studentB, CanViewFinance = false)
        var g2UserResp = await _client.PostAsJsonAsync("/api/v1/users", new
        {
            fullName = "Guardian Two (Demo)", email = "guardian2@p1.test", password = "Password123", roles = new[] { RoleNames.Guardian }
        });
        g2UserResp.EnsureSuccessStatusCode();
        var g2UserId = (await g2UserResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var g2Resp = await _client.PostAsJsonAsync("/api/v1/guardians", new { fullName = "Guardian Two (Demo)", phone = "9800000002", userId = g2UserId });
        g2Resp.EnsureSuccessStatusCode();
        var g2Id = (await g2Resp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/guardians/{g2Id}/links", new { studentId = studentBId, relationship = "Father", isPrimary = true, canViewAcademic = true, canViewFinance = false })).EnsureSuccessStatusCode();

        // Section-scoped notices, LMS assignment, and timetable slot in extraSectionId
        var secANoticeId = (await (await _client.PostAsJsonAsync("/api/v1/notices", new { title = "Section A Meeting", body = "Only for A", priority = "High", targetType = "Section", targetValue = sectionAId.ToString() })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var extraNoticeId = (await (await _client.PostAsJsonAsync("/api/v1/notices", new { title = "Section Z Meeting", body = "Only for Z", priority = "Normal", targetType = "Section", targetValue = extraSectionId.ToString() })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var extraAssignId = (await (await _client.PostAsJsonAsync("/api/v1/lms/assignments", new { sectionId = extraSectionId, subjectId, title = "Other Class HW", description = "Hidden", dueDate = "2026-04-25", maxScore = 10m })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var extraSlotId = (await (await _client.PostAsJsonAsync("/api/v1/timetable/slots", new { academicYearId = yearId, sectionId = extraSectionId, subjectId, teacherUserId = Guid.NewGuid(), dayOfWeek = 3, periodNumber = 4, startTime = "11:00:00", endTime = "11:45:00", roomNumber = "R-999" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        // Log in as Guardian 1
        var g1Login = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "guardian1@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        SetBearer(g1Login.GetProperty("accessToken").GetString()!);

        var overview = await _client.GetFromJsonAsync<JsonElement>("/api/v1/parent/overview");
        var children = overview.GetProperty("children");
        Assert.Equal(1, children.GetArrayLength());
        Assert.Equal(studentAId, children[0].GetProperty("studentId").GetGuid());
        Assert.True(children[0].GetProperty("canViewFinance").GetBoolean());
        Assert.True(children[0].GetProperty("attendanceTotal").GetInt32() >= 1);

        var stuAAtt = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/students/{studentAId}/attendance");
        Assert.True(stuAAtt.GetProperty("records").GetArrayLength() >= 1);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}/attendance")).StatusCode);

        var stuARec = await _client.GetAsync($"/api/v1/students/{studentAId}/receipts");
        stuARec.EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}/receipts")).StatusCode);

        var g1Assigns = await _client.GetFromJsonAsync<JsonElement>("/api/v1/lms/assignments");
        Assert.Contains(g1Assigns.EnumerateArray(), a => a.GetProperty("id").GetGuid() == assignId);
        Assert.DoesNotContain(g1Assigns.EnumerateArray(), a => a.GetProperty("id").GetGuid() == extraAssignId);

        var g1Slots = await _client.GetFromJsonAsync<JsonElement>("/api/v1/timetable/slots");
        Assert.DoesNotContain(g1Slots.EnumerateArray(), s => s.GetProperty("id").GetGuid() == extraSlotId);

        var g1NoticesBefore = await _client.GetFromJsonAsync<JsonElement>("/api/v1/notices");
        var secANotice = g1NoticesBefore.EnumerateArray().FirstOrDefault(n => n.GetProperty("id").GetGuid() == secANoticeId);
        Assert.Equal(JsonValueKind.Object, secANotice.ValueKind);
        Assert.False(secANotice.GetProperty("isAcknowledgedByMe").GetBoolean());
        Assert.DoesNotContain(g1NoticesBefore.EnumerateArray(), n => n.GetProperty("id").GetGuid() == extraNoticeId);

        (await _client.PostAsJsonAsync($"/api/v1/notices/{secANoticeId}/acknowledge", new { })).EnsureSuccessStatusCode();
        var g1NoticesAfter = await _client.GetFromJsonAsync<JsonElement>("/api/v1/notices");
        Assert.True(g1NoticesAfter.EnumerateArray().First(n => n.GetProperty("id").GetGuid() == secANoticeId).GetProperty("isAcknowledgedByMe").GetBoolean());

        // Log in as Guardian 2 (CanViewFinance = false)
        var g2Login = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "guardian2@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        SetBearer(g2Login.GetProperty("accessToken").GetString()!);

        var g2Invoices = await _client.GetFromJsonAsync<JsonElement>("/api/v1/fees/invoices");
        Assert.Equal(0, g2Invoices.GetArrayLength());
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/students/{studentBId}/receipts")).StatusCode);

        // 10. Milestone 11 — Bug fixes, service-scoped billing (Hostel/Bus/Ad-hoc), attachment download, Question Papers & Assessments
        SetBearer(adminToken);

        // 10a. GET /students without pageSize returns 200; malformed query param returns 400 (never 500)
        Assert.Equal(HttpStatusCode.OK, (await _client.GetAsync("/api/v1/students")).StatusCode);
        Assert.Equal(HttpStatusCode.BadRequest, (await _client.GetAsync("/api/v1/students?pageSize=abc")).StatusCode);

        // 10b. Upload & download attachment + QuestionPaper confidentiality gate
        var samplePdf = "%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n"u8.ToArray();
        Guid qpAttId;
        using (var form = new MultipartFormDataContent())
        {
            var fc = new ByteArrayContent(samplePdf);
            fc.Headers.ContentType = new System.Net.Http.Headers.MediaTypeHeaderValue("application/pdf");
            form.Add(fc, "file", "secret-qp.pdf");
            form.Add(new StringContent("QuestionPaper"), "ownerResourceType");
            var up = await _client.PostAsync("/api/v1/attachments", form);
            Assert.Equal(HttpStatusCode.Created, up.StatusCode);
            qpAttId = (await up.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        }
        var dlAdmin = await _client.GetByteArrayAsync($"/api/v1/attachments/{qpAttId}");
        Assert.Equal(samplePdf, dlAdmin);

        var g1Relogin = await (await _client.PostAsJsonAsync("/api/v1/auth/login", new { userNameOrEmail = "guardian1@p1.test", password = "Password123" })).Content.ReadFromJsonAsync<JsonElement>();
        var g1Tok = g1Relogin.GetProperty("accessToken").GetString()!;

        SetBearer(g1Tok);
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/attachments/{qpAttId}")).StatusCode);

        // 10c. Assignment-scoped Hostel & Transport billing + Per-student Ad-hoc invoice
        SetBearer(adminToken);
        var hstRun = await (await _client.PostAsJsonAsync("/api/v1/fees/hostel-invoice-runs", new
        {
            academicYearId = yearId,
            billingPeriod = "2026-04-HST",
            dueDate = "2026-04-15"
        })).Content.ReadFromJsonAsync<JsonElement>();
        // Only studentBId is actively allocated in Hostel (studentAId vacated in section 6)
        Assert.Equal(1, hstRun.GetProperty("createdInvoices").GetInt32());
        Assert.Equal(3500m, hstRun.GetProperty("totalPosted").GetDecimal());

        var trnRun = await (await _client.PostAsJsonAsync("/api/v1/fees/transport-invoice-runs", new
        {
            academicYearId = yearId,
            billingPeriod = "2026-04-TRN",
            dueDate = "2026-04-15"
        })).Content.ReadFromJsonAsync<JsonElement>();
        // Only studentAId is actively assigned to Transport (RT-1, 800/mo)
        Assert.Equal(1, trnRun.GetProperty("createdInvoices").GetInt32());
        Assert.Equal(800m, trnRun.GetProperty("totalPosted").GetDecimal());

        var miscHeadId = (await (await _client.PostAsJsonAsync("/api/v1/fees/heads", new { code = "MISC", name = "Misc Charge" })).Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        var adhocResp = await _client.PostAsJsonAsync("/api/v1/fees/invoices/ad-hoc", new
        {
            studentId = studentAId,
            academicYearId = yearId,
            feeHeadId = miscHeadId,
            billingPeriod = "2026-ADHOC-1",
            amount = 750m,
            dueDate = "2026-04-20",
            description = "Lab Coat Fee"
        });
        Assert.Equal(HttpStatusCode.Created, adhocResp.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, (await _client.PostAsJsonAsync("/api/v1/fees/invoices/ad-hoc", new
        {
            studentId = studentAId,
            academicYearId = yearId,
            feeHeadId = miscHeadId,
            billingPeriod = "2026-ADHOC-1",
            amount = 750m,
            dueDate = "2026-04-20"
        })).StatusCode);

        var tbFinal = await _client.GetFromJsonAsync<JsonElement>("/api/v1/finance/trial-balance");
        Assert.True(tbFinal.GetProperty("isBalanced").GetBoolean());

        // 10d. Question Papers lifecycle & PDF generation
        Guid qpGradeId;
        using (var scope = _factory.Services.CreateScope())
        {
            var db = scope.ServiceProvider.GetRequiredService<OmegaSchoolDbContext>();
            qpGradeId = (await db.Enrolments.FirstAsync(e => e.SchoolId == schoolId && e.StudentId == studentAId && e.IsActive)).GradeLevelId;
        }
        var qpCreate = await _client.PostAsJsonAsync("/api/v1/question-papers", new
        {
            academicYearId = yearId,
            gradeLevelId = qpGradeId,
            subjectId,
            title = "Mid-Term Mathematics",
            setLabel = "Set A",
            durationMinutes = 120,
            maxMarks = 50m,
            instructions = "Show all steps.",
            questionsJson = JsonSerializer.Serialize(new[]
            {
                new { number = 1, prompt = "Solve 2x + 3 = 11.", marks = 5m, options = new[] { "2", "4", "6", "8" } }
            })
        });
        Assert.Equal(HttpStatusCode.Created, qpCreate.StatusCode);
        var qpId = (await qpCreate.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();

        SetBearer(g1Tok);
        Assert.Equal(0, (await _client.GetFromJsonAsync<JsonElement>("/api/v1/question-papers")).GetArrayLength());
        Assert.Equal(HttpStatusCode.Forbidden, (await _client.GetAsync($"/api/v1/question-papers/{qpId}/pdf")).StatusCode);

        SetBearer(adminToken);
        var staffQpPdf = await _client.GetByteArrayAsync($"/api/v1/question-papers/{qpId}/pdf");
        Assert.Equal("%PDF-"u8.ToArray(), staffQpPdf[..5]);

        (await _client.PostAsJsonAsync($"/api/v1/question-papers/{qpId}/approve", new { releaseToStudents = true })).EnsureSuccessStatusCode();
        SetBearer(g1Tok);
        Assert.Single((await _client.GetFromJsonAsync<JsonElement>("/api/v1/question-papers")).EnumerateArray());
        var g1QpPdf = await _client.GetByteArrayAsync($"/api/v1/question-papers/{qpId}/pdf");
        Assert.Equal("%PDF-"u8.ToArray(), g1QpPdf[..5]);

        // 10e. Assessments & Quizzes lifecycle (answer key stripped, server-side auto-grade, teacher override)
        SetBearer(adminToken);
        var asmResp = await _client.PostAsJsonAsync("/api/v1/assessments", new
        {
            academicYearId = yearId,
            sectionId = sectionAId,
            subjectId,
            title = "Chapter 1 MCQ Quiz",
            assessmentType = "Quiz",
            maxScore = 10m,
            weightagePercent = 10m,
            questions = new[]
            {
                new { number = 1, prompt = "2+2?", options = new[] { "3", "4" }, correctOptionIndex = 1, marks = 5m },
                new { number = 2, prompt = "3+3?", options = new[] { "5", "6" }, correctOptionIndex = 1, marks = 5m }
            }
        });
        Assert.Equal(HttpStatusCode.Created, asmResp.StatusCode);
        var asmId = (await asmResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("id").GetGuid();
        (await _client.PostAsJsonAsync($"/api/v1/assessments/{asmId}/publish", new { })).EnsureSuccessStatusCode();

        SetBearer(g1Tok);
        var g1Asms = await _client.GetFromJsonAsync<JsonElement>("/api/v1/assessments");
        var quiz = g1Asms.EnumerateArray().First(a => a.GetProperty("id").GetGuid() == asmId);
        Assert.DoesNotContain("correctOptionIndex", quiz.GetProperty("questionsJson").GetString()!, StringComparison.OrdinalIgnoreCase);

        var submitResp = await _client.PostAsJsonAsync($"/api/v1/assessments/{asmId}/submit", new
        {
            studentId = studentAId,
            answers = new[]
            {
                new { number = 1, selectedOptionIndex = 1, textAnswer = (string?)null },
                new { number = 2, selectedOptionIndex = 0, textAnswer = (string?)null }
            }
        });
        Assert.Equal(HttpStatusCode.Created, submitResp.StatusCode);
        var attemptJson = await submitResp.Content.ReadFromJsonAsync<JsonElement>();
        var attemptId = attemptJson.GetProperty("id").GetGuid();
        Assert.Equal(5m, attemptJson.GetProperty("autoScore").GetDecimal());
        Assert.Equal(5m, attemptJson.GetProperty("finalScore").GetDecimal());
        Assert.Equal("Graded", attemptJson.GetProperty("status").GetString());

        SetBearer(adminToken);
        var attemptsList = await _client.GetFromJsonAsync<JsonElement>($"/api/v1/assessments/{asmId}/attempts");
        Assert.Single(attemptsList.EnumerateArray());
        var overrideResp = await _client.PostAsJsonAsync($"/api/v1/assessments/attempts/{attemptId}/grade", new { finalScore = 7.5m, feedback = "Bonus for step clarity" });
        overrideResp.EnsureSuccessStatusCode();
        Assert.Equal(7.5m, (await overrideResp.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("finalScore").GetDecimal());
    }
}
