using System.Text;
using OmegaSchool.Application.Common;
using OmegaSchool.Domain.Admissions;
using OmegaSchool.Domain.Common;
using OmegaSchool.Domain.Exams;
using OmegaSchool.Domain.Fees;
using OmegaSchool.Domain.Finance;
using OmegaSchool.Domain.SystemEntities;
using OmegaSchool.Infrastructure.Services;
using OmegaSchool.InstallerHelper;
using OmegaSchool.Updater;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Unit")]
public sealed class DomainAndSecurityUnitTests
{
    [Fact]
    public void Money_RoundsHalfAwayFromZeroAndValidatesPositive()
    {
        var m = new Money(1234.565m);
        Assert.Equal(1234.57m, m.Amount);
        Assert.Equal("INR", m.Currency);
        Assert.Throws<DomainException>(() => Money.Positive(0m));
        Assert.Throws<DomainException>(() => Money.NonNegative(-0.01m));
        Assert.Throws<DomainException>(() => new Money(10m, "INR") + new Money(5m, "USD"));
    }

    [Fact]
    public void IndianRupeeFormatting_UsesLakhCroreGrouping()
    {
        Assert.Equal("500.00", CryptoHelpers.FormatIndianRupees(500m));
        Assert.Equal("1,234.50", CryptoHelpers.FormatIndianRupees(1234.5m));
        Assert.Equal("1,23,456.78", CryptoHelpers.FormatIndianRupees(123456.78m));
        Assert.Equal("12,34,56,789.00", CryptoHelpers.FormatIndianRupees(123456789m));
    }

    [Fact]
    public void Journal_RejectsUnbalancedNegativeZeroAndLockedPeriod()
    {
        var schoolId = Guid.NewGuid();
        var actor = Guid.NewGuid();
        var openPeriod = new FiscalPeriod { SchoolId = schoolId, Name = "FY 2026-27", StartDate = new(2026, 4, 1), EndDate = new(2027, 3, 31), IsLocked = false };
        var lockedPeriod = new FiscalPeriod { SchoolId = schoolId, Name = "FY 2025-26", StartDate = new(2025, 4, 1), EndDate = new(2026, 3, 31), IsLocked = true };
        var a1 = Guid.NewGuid();
        var a2 = Guid.NewGuid();

        // Balanced succeeds
        var jrn = Journal.CreatePosted(schoolId, openPeriod, "JRN-1", "Payment", null, "Test", actor, [(a1, 1500.50m, 0m, "Dr"), (a2, 0m, 1500.50m, "Cr")]);
        Assert.Equal(1500.50m, jrn.Lines.Sum(l => l.Debit));
        Assert.Equal(1500.50m, jrn.Lines.Sum(l => l.Credit));

        // Unbalanced fails
        Assert.Throws<DomainException>(() =>
            Journal.CreatePosted(schoolId, openPeriod, "JRN-2", "Payment", null, "Bad", actor, [(a1, 100m, 0m, "Dr"), (a2, 0m, 99.99m, "Cr")]));

        // Locked period fails
        Assert.Throws<DomainException>(() =>
            Journal.CreatePosted(schoolId, lockedPeriod, "JRN-3", "Payment", null, "Locked", actor, [(a1, 100m, 0m, "Dr"), (a2, 0m, 100m, "Cr")]));

        // Mirror reversal swaps Dr/Cr and marks original reversed
        var rev = jrn.CreateMirrorReversal(openPeriod, "JRN-1-REV", "Data correction", actor);
        Assert.True(jrn.IsReversed);
        Assert.Equal(jrn.Id, rev.ReversalOfJournalId);
        Assert.Equal(1500.50m, rev.Lines.First(l => l.AccountId == a1).Credit);
        Assert.Equal(1500.50m, rev.Lines.First(l => l.AccountId == a2).Debit);
        Assert.Throws<DomainException>(() => jrn.CreateMirrorReversal(openPeriod, "JRN-1-REV2", "Twice", actor));
    }

    [Fact]
    public void Invoice_AppliesPartialPaymentsAndRejectsOverAllocation()
    {
        var inv = new Invoice { TotalAmount = 1000m, ConcessionAmount = 100m };
        Assert.Equal(900m, inv.BalanceAmount);
        inv.ApplyPayment(400m);
        Assert.Equal(InvoiceStatus.PartiallyPaid, inv.Status);
        Assert.Equal(500m, inv.BalanceAmount);
        Assert.Throws<DomainException>(() => inv.ApplyPayment(500.01m));
        inv.ApplyPayment(500m);
        Assert.Equal(InvoiceStatus.Paid, inv.Status);
        inv.ReversePayment(200m);
        Assert.Equal(InvoiceStatus.PartiallyPaid, inv.Status);
    }

    [Fact]
    public void MarkEntry_DistinguishesAbsentAndExemptFromZero()
    {
        var validZero = new MarkEntry { MarksObtained = 0m };
        validZero.ValidateAgainst(100m);

        var absent = new MarkEntry { IsAbsent = true, MarksObtained = null };
        absent.ValidateAgainst(100m);

        var absentWithMarks = new MarkEntry { IsAbsent = true, MarksObtained = 0m };
        Assert.Throws<DomainException>(() => absentWithMarks.ValidateAgainst(100m));

        var bothFlags = new MarkEntry { IsAbsent = true, IsExempt = true };
        Assert.Throws<DomainException>(() => bothFlags.ValidateAgainst(100m));

        var overflow = new MarkEntry { MarksObtained = 101m };
        Assert.Throws<DomainException>(() => overflow.ValidateAgainst(100m));
    }

    [Fact]
    public void AdmissionWorkflow_EnforcesValidTransitions()
    {
        var app = new AdmissionApplication { Status = ApplicationStatus.Enquiry };
        Assert.Throws<DomainException>(() => app.TransitionTo(ApplicationStatus.Enrolled, Guid.NewGuid()));
        app.TransitionTo(ApplicationStatus.Applied, Guid.NewGuid());
        app.TransitionTo(ApplicationStatus.Approved, Guid.NewGuid());
        app.TransitionTo(ApplicationStatus.Admitted, Guid.NewGuid());
        app.TransitionTo(ApplicationStatus.Enrolled, Guid.NewGuid());
        Assert.Equal(ApplicationStatus.Enrolled, app.Status);
    }

    [Theory]
    [InlineData("=SUM(A1:A2)", "'=SUM(A1:A2)")]
    [InlineData("+cmd|'/C calc'!A0", "'+cmd|'/C calc'!A0")]
    [InlineData("-1+2", "'-1+2")]
    [InlineData("@HYPERLINK", "'@HYPERLINK")]
    [InlineData("Thoiba Singh", "Thoiba Singh")]
    public void CsvSanitizer_NeutralizesFormulaInjection(string input, string expected)
    {
        Assert.Equal(expected, CsvSanitizer.SanitizeCell(input));
    }

    [Fact]
    public void HtmlTemplateSanitizer_StripsScriptsHandlersAndJavascriptUrls()
    {
        var dirty = """
            <div onclick="alert(1)">Hello
            <script>evil()</script>
            <a href="javascript:steal()">Link</a>
            <a href="vbscript:msgbox(1)">Vbs</a>
            <iframe src="http://x"></iframe>
            <svg onload="alert(2)"><circle/></svg>
            <meta http-equiv="refresh" content="0;url=https://evil.test">
            <base href="https://evil.test/">
            <link rel="stylesheet" href="https://evil.test/x.css">
            <img src="https://evil.test/tracker.png">
            <img src="data:text/html,<script>alert(3)</script>">
            <img src="data:image/png;base64,iVBORw0KGgo=">
            <div style="background:url(https://evil.test/bg.png)"><table><tr><td>Safe</td></tr></table></div>
            <script>unclosed()
            """;
        var clean = HtmlTemplateSanitizer.Sanitize(dirty);
        Assert.DoesNotContain("<script", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("onclick=", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("javascript:", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("vbscript:", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<iframe", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<svg", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<meta", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<base", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("<link", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("data:text/html", clean, StringComparison.OrdinalIgnoreCase);
        Assert.DoesNotContain("https://evil.test", clean, StringComparison.OrdinalIgnoreCase);
        Assert.Contains("data:image/png;base64,iVBORw0KGgo=", clean);
        Assert.Contains("<table><tr><td>Safe</td></tr></table>", clean);
        Assert.Contains("Hello", clean);
    }

    [Fact]
    public void AuditEvent_BuildsTamperEvidentHashChain()
    {
        var e1 = new AuditEvent { SchoolId = Guid.NewGuid(), Action = "A", ResourceType = "R", ResourceId = "1" };
        e1.ComputeHash("GENESIS");
        var e2 = new AuditEvent { SchoolId = e1.SchoolId, Action = "B", ResourceType = "R", ResourceId = "2" };
        e2.ComputeHash(e1.EntryHash);
        Assert.Equal(e1.EntryHash, e2.PrevHash);
        Assert.NotEqual(e1.EntryHash, e2.EntryHash);
    }

    [Fact]
    public async Task LocalAttachmentStore_BlocksExecutablesAndPathTraversal()
    {
        var dir = Path.Combine(Path.GetTempPath(), $"omega-att-test-{Guid.NewGuid():N}");
        var store = new LocalAttachmentStore(dir);
        try
        {
            await using var exeStream = new MemoryStream(Encoding.ASCII.GetBytes("MZfake"));
            await Assert.ThrowsAsync<DomainException>(() => store.SaveAsync(exeStream, "payload.exe", "application/octet-stream"));
            await Assert.ThrowsAsync<DomainException>(() => store.SaveAsync(exeStream, "../escape.pdf", "application/pdf"));
            await Assert.ThrowsAsync<DomainException>(() => store.OpenReadAsync("../../etc/passwd"));

            // Valid PNG magic header passes
            var png = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00 };
            await using var pngStream = new MemoryStream(png);
            var saved = await store.SaveAsync(pngStream, "photo.png", "image/png");
            Assert.EndsWith(".png", saved.OpaqueKey);
            Assert.Equal(64, saved.Sha256.Length);
        }
        finally
        {
            if (Directory.Exists(dir)) Directory.Delete(dir, recursive: true);
        }
    }

    [Fact]
    public void InstallerJournal_ResumesAndPreservesExistingDatabaseOnRollback()
    {
        var tmp = Path.Combine(Path.GetTempPath(), $"omega-journal-{Guid.NewGuid():N}.json");
        try
        {
            var j1 = InstallJournal.LoadOrCreate(tmp, "Server", @"C:\Program Files\Omega", @"C:\ProgramData\Omega");
            j1.ExistingOmegaDataDetected = true;
            j1.CreatedDirectories.Add(@"C:\ProgramData\Omega\db");
            j1.CreatedServices.Add("OmegaSchoolAPI");
            j1.CreatedFirewallRules.Add("OmegaSchoolAPI-LAN");
            j1.Record(InstallStep.Preflight, "Completed");
            j1.Save(tmp);

            var resumed = InstallJournal.LoadOrCreate(tmp, "Server", @"C:\Program Files\Omega", @"C:\ProgramData\Omega");
            Assert.True(resumed.IsStepCompleted(InstallStep.Preflight));
            Assert.False(resumed.IsStepCompleted(InstallStep.Commit));

            var rollback = resumed.PlanSafeRollback();
            Assert.Contains("RemoveFirewallRule:OmegaSchoolAPI-LAN", rollback);
            Assert.Contains("StopAndDeleteService:OmegaSchoolAPI", rollback);
            Assert.DoesNotContain(rollback, r => r.Contains(@"\db"));

            var pgConf = DedicatedPostgresConfigBuilder.BuildPostgresqlConf(54832);
            Assert.Contains("listen_addresses = '127.0.0.1'", pgConf);
            Assert.Contains("scram-sha-256", pgConf);
        }
        finally
        {
            if (File.Exists(tmp)) File.Delete(tmp);
        }
    }

    [Fact]
    public void UpdateManifestValidator_BlocksDowngradesAndBadChecksums()
    {
        var validSha = new string('a', 64);
        var downgrade = new UpdateManifest("0.9.0", "0.9.0", "stable", "p.zip", validSha, false, DateTimeOffset.UtcNow);
        var res = UpdateManifestValidator.Validate(downgrade, "1.0.0");
        Assert.False(res.Valid);
        Assert.Contains("Anti-rollback", res.Reason);

        var upgrade = new UpdateManifest("1.1.0", "1.0.0", "stable", "p.zip", validSha, true, DateTimeOffset.UtcNow);
        Assert.True(UpdateManifestValidator.Validate(upgrade, "1.0.0").Valid);
    }

    [Fact]
    public void AssessmentScorer_AutoScoresMcq_And_ValidatesGradeBounds()
    {
        var questions = new[]
        {
            new OmegaSchool.Domain.Exams.AssessmentQuestionItem(1, "2+2?", ["3", "4"], 1, 5m),
            new OmegaSchool.Domain.Exams.AssessmentQuestionItem(2, "3+3?", ["5", "6"], 1, 5m)
        };
        var answers = new[]
        {
            new OmegaSchool.Domain.Exams.AssessmentAnswerItem(1, 1, null),
            new OmegaSchool.Domain.Exams.AssessmentAnswerItem(2, 0, null)
        };

        var (autoScore, allAuto) = OmegaSchool.Domain.Exams.AssessmentScorer.ScoreMcq(questions, answers, 10m);
        Assert.True(allAuto);
        Assert.Equal(5m, autoScore);

        var mixed = new[]
        {
            new OmegaSchool.Domain.Exams.AssessmentQuestionItem(1, "2+2?", ["3", "4"], 1, 5m),
            new OmegaSchool.Domain.Exams.AssessmentQuestionItem(2, "Explain gravity.", null, null, 5m)
        };
        var (mixedScore, mixedAll) = OmegaSchool.Domain.Exams.AssessmentScorer.ScoreMcq(mixed, answers, 10m);
        Assert.False(mixedAll);
        Assert.Equal(5m, mixedScore);

        var attempt = new OmegaSchool.Domain.Exams.AssessmentAttempt();
        Assert.Throws<DomainException>(() => attempt.ApplyGrade(12m, 10m, "Too high", Guid.NewGuid()));
        attempt.ApplyGrade(8.5m, 10m, "Good effort", Guid.NewGuid());
        Assert.Equal(8.5m, attempt.FinalScore);
        Assert.Equal("Graded", attempt.Status);
    }

    [Fact]
    public void TallyXmlExporter_GeneratesBalancedSignedVouchers_AndEscapesSpecialChars()
    {
        var cashId = Guid.NewGuid();
        var arId = Guid.NewGuid();
        var incomeId = Guid.NewGuid();
        var accounts = new[]
        {
            new OmegaSchool.Application.Finance.TallyAccountRecord(cashId, "1000", "Cash on Hand", AccountType.Asset),
            new OmegaSchool.Application.Finance.TallyAccountRecord(arId, "1100", "Fee Receivables", AccountType.Asset),
            new OmegaSchool.Application.Finance.TallyAccountRecord(incomeId, "4000", "Tuition & Fee Income", AccountType.Income)
        };
        var journals = new[]
        {
            new OmegaSchool.Application.Finance.TallyJournalRecord(
                Guid.NewGuid(),
                "JRN-2026-000001",
                "Payment",
                "Receipt for Thoiba & Linthoi <Class VIII>",
                new DateTimeOffset(2026, 4, 15, 10, 0, 0, TimeSpan.Zero),
                [
                    new OmegaSchool.Application.Finance.TallyJournalLineRecord(cashId, 2500.50m, 0m, "Cash"),
                    new OmegaSchool.Application.Finance.TallyJournalLineRecord(arId, 0m, 2500.50m, "AR")
                ])
        };

        var xml = OmegaSchool.Application.Finance.TallyXmlExporter.BuildXml("Kangla & Valley School", accounts, journals);
        var doc = System.Xml.Linq.XDocument.Parse(xml);
        Assert.Equal("ENVELOPE", doc.Root!.Name.LocalName);
        Assert.Contains("Cash-in-Hand", xml);
        Assert.Contains("Sundry Debtors", xml);
        Assert.Contains("VCHTYPE=\"Receipt\"", xml);
        Assert.Contains("-2500.50", xml);
        Assert.Contains("2500.50", xml);
        Assert.Contains("&amp;", xml);
        Assert.Contains("&lt;Class VIII&gt;", xml);
    }

    [Fact]
    public void PaymentGatewayHelpers_VerifiesHmacSha256_AndBuildsUpiIntentUri_AndValidatesApaar()
    {
        const string payload = "{\"event\":\"payment.captured\",\"amount\":150000}";
        const string secret = "whsec_test_secret_123";
        var sig = Convert.ToHexStringLower(System.Security.Cryptography.HMACSHA256.HashData(
            System.Text.Encoding.UTF8.GetBytes(secret),
            System.Text.Encoding.UTF8.GetBytes(payload)));

        Assert.True(OmegaSchool.Application.Finance.PaymentGatewayHelpers.VerifyHmacSha256Hex(payload, secret, sig));
        Assert.True(OmegaSchool.Application.Finance.PaymentGatewayHelpers.VerifyHmacSha256Hex(payload, secret, $"sha256={sig.ToUpperInvariant()}"));
        Assert.False(OmegaSchool.Application.Finance.PaymentGatewayHelpers.VerifyHmacSha256Hex(payload + " ", secret, sig));
        Assert.False(OmegaSchool.Application.Finance.PaymentGatewayHelpers.VerifyHmacSha256Hex(payload, secret, null));

        var upi = OmegaSchool.Application.Finance.PaymentGatewayHelpers.BuildUpiIntentUri("school@okaxis", "Kangla School", "PGO-2026-000001", 1500.5m, "Tuition INV-1");
        Assert.StartsWith("upi://pay?pa=school%40okaxis", upi);
        Assert.Contains("am=1500.50", upi);
        Assert.Contains("cu=INR", upi);

        Assert.True(OmegaSchool.Application.Finance.PaymentGatewayHelpers.IsValidApaarId("123456789012"));
        Assert.False(OmegaSchool.Application.Finance.PaymentGatewayHelpers.IsValidApaarId("12345"));
        Assert.False(OmegaSchool.Application.Finance.PaymentGatewayHelpers.IsValidApaarId("12345678901A"));
        Assert.False(OmegaSchool.Application.Finance.PaymentGatewayHelpers.IsValidApaarId(null));
    }

    [Fact]
    public void BiometricPunchParser_ParsesEsslZktecoCsv_AndClassifiesLateCutoff()
    {
        const string csv = """
            admission_number,date,in_time,session_slot
            ADM-2026-00001,2026-04-20,08:12,Morning
            ADM-2026-00002,2026-04-20,08:47,Morning
            """;
        var rows = OmegaSchool.Application.Attendance.BiometricPunchParser.ParseCsv(csv);
        Assert.Equal(2, rows.Count);
        var cutoff = new TimeOnly(8, 30);
        Assert.Equal(
            OmegaSchool.Domain.Attendance.AttendanceStatus.Present,
            OmegaSchool.Application.Attendance.BiometricPunchParser.ClassifyStatus(rows[0].ExplicitStatus, rows[0].PunchTime, cutoff));
        Assert.Equal(
            OmegaSchool.Domain.Attendance.AttendanceStatus.Late,
            OmegaSchool.Application.Attendance.BiometricPunchParser.ClassifyStatus(rows[1].ExplicitStatus, rows[1].PunchTime, cutoff));

        const string tsCsv = """
            badge_number,timestamp,status
            "ADM-2026-00003",2026-04-20T09:00:00Z,Excused
            """;
        var tsRows = OmegaSchool.Application.Attendance.BiometricPunchParser.ParseCsv(tsCsv);
        Assert.Single(tsRows);
        Assert.Equal(
            OmegaSchool.Domain.Attendance.AttendanceStatus.Excused,
            OmegaSchool.Application.Attendance.BiometricPunchParser.ClassifyStatus(tsRows[0].ExplicitStatus, tsRows[0].PunchTime, cutoff));
    }
}

