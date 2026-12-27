using System.Text.Json;
using Microsoft.AspNetCore.Identity;
using Microsoft.EntityFrameworkCore;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Docs;
using OmegaSchool.Domain.Exams;
using OmegaSchool.Domain.Finance;
using OmegaSchool.Domain.Identity;
using OmegaSchool.Domain.School;
using OmegaSchool.Domain.Students;
using OmegaSchool.Infrastructure.Identity;

namespace OmegaSchool.Infrastructure.Persistence.Seeding;

public static class ReferenceDataSeeder
{
    public static async Task SeedRolesAsync(RoleManager<AppRole> roleManager, CancellationToken ct = default)
    {
        foreach (var roleName in RoleNames.All)
        {
            if (!await roleManager.RoleExistsAsync(roleName))
            {
                await roleManager.CreateAsync(new AppRole
                {
                    Id = Guid.CreateVersion7(),
                    Name = roleName,
                    NormalizedName = roleName.ToUpperInvariant(),
                    Description = $"Built-in {roleName} role"
                });
            }
        }
    }

    public static async Task SeedSchoolDefaultsAsync(
        OmegaSchoolDbContext db,
        Guid schoolId,
        Guid actorUserId,
        string? templatesRootPath = null,
        CancellationToken ct = default)
    {
        // 1. Default Chart of Accounts (Double-entry ledger)
        var defaultAccounts = new[]
        {
            (DefaultAccountCodes.CashOnHand, "Cash on Hand", AccountType.Asset),
            (DefaultAccountCodes.BankUpiClearing, "Bank / UPI Clearing", AccountType.Asset),
            (DefaultAccountCodes.FeeReceivables, "Fee Receivables", AccountType.Asset),
            (DefaultAccountCodes.FeeRefundsPayable, "Fee Refunds Payable", AccountType.Liability),
            (DefaultAccountCodes.FeeIncome, "Tuition & Fee Income", AccountType.Income),
            (DefaultAccountCodes.FeeConcessions, "Fee Concessions", AccountType.Expense),
            (DefaultAccountCodes.PayrollExpense, "Payroll & Staff Expense", AccountType.Expense),
            (DefaultAccountCodes.PayrollPayable, "Payroll Payable", AccountType.Liability),
            (DefaultAccountCodes.StatutoryDeductionsPayable, "Statutory Deductions Payable", AccountType.Liability)
        };

        foreach (var (code, name, type) in defaultAccounts)
        {
            if (!await db.Accounts.AnyAsync(a => a.SchoolId == schoolId && a.Code == code, ct))
            {
                db.Accounts.Add(new Account
                {
                    SchoolId = schoolId,
                    Code = code,
                    Name = name,
                    Type = type,
                    IsSystem = true,
                    IsActive = true,
                    CreatedBy = actorUserId,
                    UpdatedBy = actorUserId
                });
            }
        }

        // 2. Default Numbering Sequences
        var sequences = new[]
        {
            ("admission", "ADM-", 5, true),
            ("application", "APP-", 5, true),
            ("invoice", "INV-", 5, true),
            ("payment", "PAY-", 5, true),
            ("receipt", "RCP-", 5, true),
            ("journal", "JRN-", 6, true),
            ("tc", "TC-", 4, true),
            ("payroll", "PAYRUN-", 4, true),
            ("qpaper", "QP-", 5, true),
            ("pgorder", "PGO-", 6, true)
        };

        foreach (var (key, prefix, pad, includeYear) in sequences)
        {
            if (!await db.NumberingSequences.AnyAsync(s => s.SchoolId == schoolId && s.SequenceKey == key, ct))
            {
                db.NumberingSequences.Add(new NumberingSequence
                {
                    SchoolId = schoolId,
                    SequenceKey = key,
                    Prefix = prefix,
                    PaddingLength = pad,
                    IncludeYear = includeYear,
                    NextValue = 1,
                    CreatedBy = actorUserId,
                    UpdatedBy = actorUserId
                });
            }
        }

        // 3. Default Board Grading Schemes (BSEM, COHSEM, CBSE, ICSE templates)
        var standardBands = JsonSerializer.Serialize(new[]
        {
            new GradeBand { Grade = "A1", MinPercentage = 91, MaxPercentage = 100, GradePoint = 10, Remarks = "Outstanding" },
            new GradeBand { Grade = "A2", MinPercentage = 81, MaxPercentage = 90.99m, GradePoint = 9, Remarks = "Excellent" },
            new GradeBand { Grade = "B1", MinPercentage = 71, MaxPercentage = 80.99m, GradePoint = 8, Remarks = "Very Good" },
            new GradeBand { Grade = "B2", MinPercentage = 61, MaxPercentage = 70.99m, GradePoint = 7, Remarks = "Good" },
            new GradeBand { Grade = "C1", MinPercentage = 51, MaxPercentage = 60.99m, GradePoint = 6, Remarks = "Above Average" },
            new GradeBand { Grade = "C2", MinPercentage = 41, MaxPercentage = 50.99m, GradePoint = 5, Remarks = "Average" },
            new GradeBand { Grade = "D", MinPercentage = 33, MaxPercentage = 40.99m, GradePoint = 4, Remarks = "Pass" },
            new GradeBand { Grade = "E", MinPercentage = 0, MaxPercentage = 32.99m, GradePoint = 0, Remarks = "Needs Improvement" }
        });

        foreach (var (code, name, board, isDefault) in new[]
                 {
                     ("BSEM_STD", "BSEM Standard Template", "BSEM", true),
                     ("COHSEM_STD", "COHSEM Standard Template", "COHSEM", false),
                     ("CBSE_STD", "CBSE 8-Point Template", "CBSE", false),
                     ("ICSE_STD", "ICSE Template", "ICSE", false)
                 })
        {
            if (!await db.GradingSchemes.AnyAsync(g => g.SchoolId == schoolId && g.Code == code, ct))
            {
                db.GradingSchemes.Add(new GradingScheme
                {
                    SchoolId = schoolId,
                    Code = code,
                    Name = name,
                    Board = board,
                    IsDefault = isDefault,
                    BandsJson = standardBands,
                    CreatedBy = actorUserId,
                    UpdatedBy = actorUserId
                });
            }
        }

        // 4. Default Fiscal Period covering the current Indian FY (Apr 1 - Mar 31)
        var today = DateOnly.FromDateTime(DateTime.UtcNow);
        var fyStartYear = today.Month >= 4 ? today.Year : today.Year - 1;
        var fyName = $"FY {fyStartYear}-{(fyStartYear + 1) % 100:D2}";
        if (!await db.FiscalPeriods.AnyAsync(p => p.SchoolId == schoolId && p.Name == fyName, ct))
        {
            db.FiscalPeriods.Add(new FiscalPeriod
            {
                SchoolId = schoolId,
                Name = fyName,
                StartDate = new DateOnly(fyStartYear, 4, 1),
                EndDate = new DateOnly(fyStartYear + 1, 3, 31),
                IsLocked = false,
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            });
        }

        // 5. Default versioned HTML Document Templates
        var templateSpecs = new[]
        {
            ("fee_receipt_a5", "Fee Receipt (A5)", "A5", "Portrait", "fee_receipt_a5.html"),
            ("report_card_a4", "Progress Report Card (A4)", "A4", "Portrait", "report_card_a4.html"),
            ("id_card_cr80", "Student ID Card (CR80)", "CR80", "Landscape", "id_card_cr80.html"),
            ("transfer_certificate_a4", "Transfer Certificate (A4)", "A4", "Portrait", "transfer_certificate_a4.html"),
            ("admission_form_a4", "Admission Form (A4)", "A4", "Portrait", "admission_form_a4.html"),
            ("payslip_a5", "Staff Payslip (A5)", "A5", "Landscape", "payslip_a5.html"),
            ("report_card_cbse_a4", "CBSE Progress Report Card (A4)", "A4", "Portrait", "report_card_cbse_a4.html"),
            ("report_card_nep2020_hpc_a4", "NEP-2020 Holistic Progress Card (A4)", "A4", "Portrait", "report_card_nep2020_hpc_a4.html")
        };

        foreach (var (key, name, size, orient, file) in templateSpecs)
        {
            if (await db.DocumentTemplates.AnyAsync(t => t.SchoolId == schoolId && t.TemplateKey == key, ct))
            {
                continue;
            }

            var html = LoadTemplateFile(templatesRootPath, file);
            var tmpl = new DocumentTemplate
            {
                SchoolId = schoolId,
                TemplateKey = key,
                Name = name,
                PageSize = size,
                Orientation = orient,
                ActiveVersionNumber = 1,
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            };
            tmpl.Versions.Add(new TemplateVersion
            {
                SchoolId = schoolId,
                TemplateId = tmpl.Id,
                VersionNumber = 1,
                HtmlContent = html,
                ContentSha256 = CryptoHelpers.Sha256Hex(html),
                IsPublished = true,
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            });
            db.DocumentTemplates.Add(tmpl);
        }

        await db.SaveChangesAsync(ct);
    }

    public static string LoadTemplateContent(string fileName, string? root = null) => LoadTemplateFile(root, fileName);

    private static string LoadTemplateFile(string? root, string fileName)
    {
        var candidates = new[]
        {
            root is not null ? Path.Combine(root, fileName) : null,
            Path.Combine(AppContext.BaseDirectory, "report_templates", fileName),
            Path.GetFullPath(Path.Combine(Directory.GetCurrentDirectory(), "..", "..", "packages", "report_templates", fileName)),
            Path.GetFullPath(Path.Combine(Directory.GetCurrentDirectory(), "packages", "report_templates", fileName))
        };

        foreach (var path in candidates.Where(p => !string.IsNullOrEmpty(p)))
        {
            if (File.Exists(path))
            {
                return File.ReadAllText(path);
            }
        }

        return $"<html><body><h1>{fileName}</h1><p>{{{{ school_name }}}}</p></body></html>";
    }

    public static async Task<int> LoadSyntheticManipurFixtureAsync(
        OmegaSchoolDbContext db,
        Guid schoolId,
        Guid academicYearId,
        Guid actorUserId,
        string fixtureJsonPath,
        CancellationToken ct = default)
    {
        if (!File.Exists(fixtureJsonPath)) return 0;
        using var doc = JsonDocument.Parse(await File.ReadAllTextAsync(fixtureJsonPath, ct));
        var root = doc.RootElement;

        var gradeMap = new Dictionary<string, Guid>();
        foreach (var g in root.GetProperty("grades").EnumerateArray())
        {
            var code = g.GetProperty("code").GetString()!;
            var existing = await db.GradeLevels.FirstOrDefaultAsync(x => x.SchoolId == schoolId && x.Code == code, ct);
            if (existing is null)
            {
                existing = new GradeLevel
                {
                    SchoolId = schoolId,
                    Code = code,
                    Name = g.GetProperty("name").GetString()!,
                    SortOrder = g.GetProperty("sortOrder").GetInt32(),
                    CreatedBy = actorUserId,
                    UpdatedBy = actorUserId
                };
                db.GradeLevels.Add(existing);
                await db.SaveChangesAsync(ct);
            }
            gradeMap[code] = existing.Id;
        }

        foreach (var s in root.GetProperty("subjects").EnumerateArray())
        {
            var code = s.GetProperty("code").GetString()!;
            if (!await db.Subjects.AnyAsync(x => x.SchoolId == schoolId && x.Code == code, ct))
            {
                db.Subjects.Add(new Subject
                {
                    SchoolId = schoolId,
                    Code = code,
                    Name = s.GetProperty("name").GetString()!,
                    CreatedBy = actorUserId,
                    UpdatedBy = actorUserId
                });
            }
        }
        await db.SaveChangesAsync(ct);

        var loaded = 0;
        foreach (var st in root.GetProperty("syntheticStudents").EnumerateArray())
        {
            var admNo = st.GetProperty("admissionNumber").GetString()!;
            if (await db.Students.AnyAsync(x => x.SchoolId == schoolId && x.AdmissionNumber == admNo, ct))
            {
                continue;
            }

            var gradeCode = st.GetProperty("gradeCode").GetString()!;
            var sectionName = st.GetProperty("sectionName").GetString()!;
            var gradeId = gradeMap[gradeCode];
            var section = await db.Sections.FirstOrDefaultAsync(
                x => x.AcademicYearId == academicYearId && x.GradeLevelId == gradeId && x.Name == sectionName, ct);
            if (section is null)
            {
                section = new Section
                {
                    SchoolId = schoolId,
                    AcademicYearId = academicYearId,
                    GradeLevelId = gradeId,
                    Name = sectionName,
                    Capacity = 40,
                    CreatedBy = actorUserId,
                    UpdatedBy = actorUserId
                };
                db.Sections.Add(section);
                await db.SaveChangesAsync(ct);
            }

            var student = new Student
            {
                SchoolId = schoolId,
                AdmissionNumber = admNo,
                FullName = st.GetProperty("fullName").GetString()!,
                LocalScriptName = st.TryGetProperty("localScriptName", out var lsn) ? lsn.GetString() : null,
                MeiteiMayekName = st.TryGetProperty("meiteiMayekName", out var mmn) ? mmn.GetString() : null,
                DateOfBirth = DateOnly.Parse(st.GetProperty("dateOfBirth").GetString()!),
                Gender = st.GetProperty("gender").GetString()!,
                AdmissionDate = new DateOnly(2026, 4, 1),
                Status = StudentStatus.Active,
                EmergencyPhone = st.GetProperty("guardianPhone").GetString(),
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            };
            db.Students.Add(student);

            var guardian = new Guardian
            {
                SchoolId = schoolId,
                FullName = st.GetProperty("guardianName").GetString()!,
                Phone = st.GetProperty("guardianPhone").GetString(),
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            };
            db.Guardians.Add(guardian);

            db.StudentGuardians.Add(new StudentGuardian
            {
                SchoolId = schoolId,
                StudentId = student.Id,
                GuardianId = guardian.Id,
                Relationship = "Parent",
                IsPrimary = true,
                IsEmergencyContact = true,
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            });

            db.Enrolments.Add(new Enrolment
            {
                SchoolId = schoolId,
                StudentId = student.Id,
                AcademicYearId = academicYearId,
                GradeLevelId = gradeId,
                SectionId = section.Id,
                StartDate = new DateOnly(2026, 4, 1),
                IsActive = true,
                EnrolmentStatus = "Active",
                CreatedBy = actorUserId,
                UpdatedBy = actorUserId
            });
            loaded++;
        }

        await db.SaveChangesAsync(ct);
        return loaded;
    }
}
