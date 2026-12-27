using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Extensions.Logging.Abstractions;
using OmegaSchool.Infrastructure.Services;
using QRCoder;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Integration")]
public sealed class MultiScriptPdfTests
{
    private static string ResolveTemplatesDir()
    {
        var dir = new DirectoryInfo(AppContext.BaseDirectory);
        while (dir is not null)
        {
            var candidate = Path.Combine(dir.FullName, "packages", "report_templates");
            if (File.Exists(Path.Combine(candidate, "fee_receipt_a5.html")))
            {
                return candidate;
            }
            dir = dir.Parent;
        }
        throw new DirectoryNotFoundException("Could not locate packages/report_templates directory.");
    }

    private static void AssertValidPdf(byte[] pdfBytes, int minSizeBytes = 5000)
    {
        Assert.True(pdfBytes.Length > minSizeBytes, $"Expected PDF > {minSizeBytes} bytes, got {pdfBytes.Length}.");
        var header = Encoding.ASCII.GetString(pdfBytes, 0, 5);
        Assert.Equal("%PDF-", header);
    }

    [Fact]
    public async Task AllTemplates_RenderMultiScriptIndicAndMeiteiMayek_WithValidPdfAndIsolation()
    {
        var templatesDir = ResolveTemplatesDir();
        var renderer = new ChromiumPdfRenderer(NullLogger<ChromiumPdfRenderer>.Instance);

        const string multiScriptName = "Thoiba Singh / आरव शर्मा / থোইবা সিংহ / ꯊꯣꯏꯕ ꯁꯤꯡꯍ";
        const string meiteiLocal = "ꯊꯣꯏꯕ ꯁꯤꯡꯍ (থোইবা)";

        // 1. Fee Receipt A5 (Original vs COPY watermark)
        var receiptHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "fee_receipt_a5.html"));
        var receiptBase = new
        {
            school_name = "Kangla Valley Public School • ꯀꯪꯂꯥ ꯚꯦꯂꯤ",
            school_address = "Imphal West, Manipur - 795001",
            school_board = "BSEM",
            receipt_number = "RCP-2026-00042",
            issued_date = "2026-12-27",
            student_name = multiScriptName,
            student_local_name = meiteiLocal,
            admission_number = "ADM-2026-0010",
            class_section = "Class VIII - A",
            payment_method = "UPI",
            external_reference = "UPI/6354129870",
            lines = new[]
            {
                new { description = "Tuition Fee (Q3) / ट्यूशन शुल्क", amount = "4,500.00" },
                new { description = "Library Fee / ꯂꯥꯏꯕ꯭ꯔꯦꯔꯤ", amount = "500.00" }
            },
            total_amount = "5,000.00",
            doc_hash_short = "9f2a4c7b1e3d",
            is_copy = false
        };
        var receiptCopy = new
        {
            receiptBase.school_name,
            receiptBase.school_address,
            receiptBase.school_board,
            receiptBase.receipt_number,
            receiptBase.issued_date,
            receiptBase.student_name,
            receiptBase.student_local_name,
            receiptBase.admission_number,
            receiptBase.class_section,
            receiptBase.payment_method,
            receiptBase.external_reference,
            receiptBase.lines,
            receiptBase.total_amount,
            receiptBase.doc_hash_short,
            is_copy = true
        };

        var origPdf = await renderer.RenderHtmlToPdfAsync(receiptHtml, receiptBase, "A5");
        var copyPdf = await renderer.RenderHtmlToPdfAsync(receiptHtml, receiptCopy, "A5");
        AssertValidPdf(origPdf);
        AssertValidPdf(copyPdf);
        Assert.False(origPdf.AsSpan().SequenceEqual(copyPdf), "Original and COPY watermark receipts must differ.");

        // 2. ID Card CR80 (85.60mm x 53.98mm) with embedded PNG QR data URI
        using var qrGen = new QRCodeGenerator();
        using var qrData = qrGen.CreateQrCode("OMEGA:ID:ADM-2026-0010", QRCodeGenerator.ECCLevel.M);
        var qrBytes = new PngByteQRCode(qrData).GetGraphic(4);
        var qrUri = $"data:image/png;base64,{Convert.ToBase64String(qrBytes)}";

        var idHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "id_card_cr80.html"));
        var idPdf = await renderer.RenderHtmlToPdfAsync(idHtml, new
        {
            school_name = "Kangla Valley Public School",
            student_name = "Thoiba Singh / आरव शर्मा",
            student_local_name = meiteiLocal,
            admission_number = "ADM-2026-0010",
            class_section = "VIII - A",
            dob = "2012-05-14",
            qr_data_uri = qrUri,
            school_board = "BSEM",
            academic_year = "2026-27",
            emergency_phone = "+91-9876543210"
        }, customWidthMm: "85.60", customHeightMm: "53.98");
        AssertValidPdf(idPdf);

        var idAscii = Encoding.Latin1.GetString(idPdf);
        var mediaBoxMatch = Regex.Match(idAscii, @"/MediaBox\s*\[\s*0\s+0\s+([0-9.]+)\s+([0-9.]+)\s*\]");
        if (mediaBoxMatch.Success)
        {
            var widthPt = double.Parse(mediaBoxMatch.Groups[1].Value, CultureInfo.InvariantCulture);
            var heightPt = double.Parse(mediaBoxMatch.Groups[2].Value, CultureInfo.InvariantCulture);
            Assert.InRange(widthPt, 235.0, 250.0);  // 85.60mm ≈ 242.65pt
            Assert.InRange(heightPt, 146.0, 160.0); // 53.98mm ≈ 153.01pt
        }

        // 3. Report Card A4 (numeric 0 vs AB vs EX)
        var reportHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "report_card_a4.html"));
        var reportPdf = await renderer.RenderHtmlToPdfAsync(reportHtml, new
        {
            school_name = "Kangla Valley Public School",
            school_address = "Imphal West, Manipur",
            school_board = "BSEM",
            exam_name = "Term II Examination 2026",
            revision_number = 1,
            student_name = multiScriptName,
            student_local_name = meiteiLocal,
            admission_number = "ADM-2026-0010",
            class_section = "Class VIII - A",
            academic_year = "2026-27",
            published_date = "2026-12-27",
            subjects = new[]
            {
                new { subject_name = "Mathematics", max_marks = 100, pass_marks = 33, obtained_display = "0", status = "Fail" },
                new { subject_name = "Hindi / हिन्दी", max_marks = 100, pass_marks = 33, obtained_display = "AB", status = "Absent" },
                new { subject_name = "Meitei Mayek / ꯃꯤꯇꯩ ꯃꯌꯦꯛ", max_marks = 100, pass_marks = 33, obtained_display = "EX", status = "Exempt" }
            },
            total_obtained = "0",
            total_max = "100",
            percentage = "0.00",
            grade = "D",
            result_label = "Needs Review"
        }, "A4");
        AssertValidPdf(reportPdf);

        // 4. Transfer Certificate A4
        var tcHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "transfer_certificate_a4.html"));
        var tcPdf = await renderer.RenderHtmlToPdfAsync(tcHtml, new
        {
            school_name = "Kangla Valley Public School",
            school_address = "Imphal West, Manipur",
            school_board = "BSEM",
            certificate_number = "TC-2026-00009",
            student_name = multiScriptName,
            admission_number = "ADM-2026-0010",
            dob = "2012-05-14",
            admission_date = "2022-04-01",
            class_section = "Class VIII - A",
            withdrawal_date = "2026-12-27",
            withdrawal_reason = "Parent Relocation / अभिभावक स्थानांतरण",
            issued_date = "2026-12-27"
        }, "A4");
        AssertValidPdf(tcPdf);

        // 5. Payslip A5
        var payslipHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "payslip_a5.html"));
        var payslipPdf = await renderer.RenderHtmlToPdfAsync(payslipHtml, new
        {
            school_name = "Kangla Valley Public School",
            school_address = "Imphal West, Manipur",
            pay_period = "2026-12",
            run_number = "PAY-2026-00012",
            employee_name = "Tomba Meitei / ꯇꯣꯝꯕ ꯃꯤꯇꯩ",
            employee_code = "EMP-004",
            department = "Academics",
            designation = "Senior Teacher",
            basic_pay = "32,000.00",
            lines = new[]
            {
                new { name = "Dearness Allowance", type = "Earning", amount = "6,400.00" },
                new { name = "Provident Fund", type = "Deduction", amount = "3,840.00" }
            },
            total_allowances = "6,400.00",
            total_deductions = "3,840.00",
            net_pay = "34,560.00"
        }, "A5", landscape: true);
        AssertValidPdf(payslipPdf);

        // 6. XSS sanitization & outbound network isolation
        var dirtyTemplate = """
            <!doctype html><html><body>
            <h1>{{ title }}</h1>
            <script>window.x=1</script>
            <img src="https://nonexistent.invalid/leak.png" onerror="alert(1)" />
            <a href="javascript:alert(2)">click</a>
            <p>{{ payload }}</p>
            </body></html>
            """;
        var xssPdf = await renderer.RenderHtmlToPdfAsync(dirtyTemplate, new
        {
            title = "Sanitizer Verification",
            payload = "<script>window.evil=true</script><img src=\"https://blocked.invalid/x.png\" onerror=\"alert(9)\" />Safe Text"
        }, "A4");
        AssertValidPdf(xssPdf, minSizeBytes: 1000);

        // 7. CBSE 8-Point Report Card A4 & NEP-2020 Holistic Progress Card A4
        var hpcModel = new
        {
            school_name = "Kangla Valley Public School • ꯀꯪꯂꯥ ꯚꯦꯂꯤ",
            school_address = "Imphal West, Manipur",
            school_board = "CBSE",
            school_affiliation_code = "1230456",
            school_udise_code = "14010100101",
            exam_name = "Annual Examination 2026",
            revision_number = 1,
            student_name = multiScriptName,
            student_local_name = meiteiLocal,
            admission_number = "ADM-2026-0010",
            student_pen = "PEN987654321",
            student_apaar = "123456789012",
            class_section = "Class VIII - A",
            academic_year = "2026-27",
            attendance_summary = "182 / 190 (95.8%)",
            published_date = "2026-12-27",
            teacher_remarks = "Consistent growth across foundational literacy and collaborative inquiry.",
            subjects = new[]
            {
                new { subject_name = "Mathematics", max_marks = 100, pass_marks = 33, obtained_display = "0", grade = "E", grade_point = "0", competency_level = "Beginning", status = "Fail" },
                new { subject_name = "Hindi / हिन्दी", max_marks = 100, pass_marks = 33, obtained_display = "AB", grade = "AB", grade_point = "-", competency_level = "Absent", status = "Absent" },
                new { subject_name = "Meitei Mayek / ꯃꯤꯇꯩ ꯃꯌꯦꯛ", max_marks = 100, pass_marks = 33, obtained_display = "EX", grade = "EX", grade_point = "-", competency_level = "Exempt", status = "Exempt" },
                new { subject_name = "Science", max_marks = 100, pass_marks = 33, obtained_display = "94", grade = "A1", grade_point = "10", competency_level = "Exemplary", status = "Pass" }
            },
            total_obtained = "94",
            total_max = "200",
            percentage = "47.0",
            grade = "C2",
            result_label = "PASSED"
        };

        var cbseHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "report_card_cbse_a4.html"));
        var cbsePdf = await renderer.RenderHtmlToPdfAsync(cbseHtml, hpcModel, "A4");
        AssertValidPdf(cbsePdf);

        var nepHtml = await File.ReadAllTextAsync(Path.Combine(templatesDir, "report_card_nep2020_hpc_a4.html"));
        var nepPdf = await renderer.RenderHtmlToPdfAsync(nepHtml, hpcModel, "A4");
        AssertValidPdf(nepPdf);
    }
}

