using System.Globalization;
using System.Xml.Linq;
using OmegaSchool.Domain.Finance;

namespace OmegaSchool.Application.Finance;

public sealed record TallyAccountRecord(Guid Id, string Code, string Name, AccountType Type);

public sealed record TallyJournalLineRecord(Guid AccountId, decimal Debit, decimal Credit, string? Memo);

public sealed record TallyJournalRecord(
    Guid Id,
    string JournalNumber,
    string SourceType,
    string Description,
    DateTimeOffset PostedAtUtc,
    IReadOnlyList<TallyJournalLineRecord> Lines);

public static class TallyXmlExporter
{
    public static string MapParentGroup(string accountCode, AccountType type) => accountCode switch
    {
        DefaultAccountCodes.CashOnHand => "Cash-in-Hand",
        DefaultAccountCodes.BankUpiClearing => "Bank Accounts",
        DefaultAccountCodes.FeeReceivables => "Sundry Debtors",
        _ => type switch
        {
            AccountType.Asset => "Current Assets",
            AccountType.Liability => "Current Liabilities",
            AccountType.Equity => "Capital Account",
            AccountType.Income => "Direct Incomes",
            AccountType.Expense => "Indirect Expenses",
            _ => "Current Assets"
        }
    };

    public static string BuildXml(
        string companyName,
        IReadOnlyList<TallyAccountRecord> accounts,
        IReadOnlyList<TallyJournalRecord> journals)
    {
        var accountById = accounts.ToDictionary(a => a.Id);
        var requestData = new XElement("REQUESTDATA");

        // 1. Ledger masters
        foreach (var acc in accounts.OrderBy(a => a.Code, StringComparer.Ordinal))
        {
            var ledgerName = FormatLedgerName(acc);
            var parentGroup = MapParentGroup(acc.Code, acc.Type);
            requestData.Add(new XElement("TALLYMESSAGE",
                new XElement("LEDGER",
                    new XAttribute("NAME", ledgerName),
                    new XAttribute("ACTION", "Create"),
                    new XElement("NAME", ledgerName),
                    new XElement("PARENT", parentGroup),
                    new XElement("GUID", $"omega-ledger-{acc.Id:D}"),
                    new XElement("ISBILLWISEON", acc.Code == DefaultAccountCodes.FeeReceivables ? "Yes" : "No"))));
        }

        // 2. Balanced double-entry vouchers (Debit = negative & ISDEEMEDPOSITIVE=Yes, Credit = positive & ISDEEMEDPOSITIVE=No)
        foreach (var jrn in journals.OrderBy(j => j.PostedAtUtc).ThenBy(j => j.JournalNumber, StringComparer.Ordinal))
        {
            var voucherType = string.Equals(jrn.SourceType, "Payment", StringComparison.OrdinalIgnoreCase)
                ? "Receipt"
                : "Journal";
            var dateStr = jrn.PostedAtUtc.UtcDateTime.ToString("yyyyMMdd", CultureInfo.InvariantCulture);

            var voucher = new XElement("VOUCHER",
                new XAttribute("VCHTYPE", voucherType),
                new XAttribute("ACTION", "Create"),
                new XElement("DATE", dateStr),
                new XElement("GUID", $"omega-voucher-{jrn.Id:D}"),
                new XElement("NARRATION", jrn.Description),
                new XElement("VOUCHERTYPENAME", voucherType),
                new XElement("VOUCHERNUMBER", jrn.JournalNumber));

            foreach (var line in jrn.Lines)
            {
                var ledgerName = accountById.TryGetValue(line.AccountId, out var acc)
                    ? FormatLedgerName(acc)
                    : line.AccountId.ToString("D");

                if (line.Debit > 0m)
                {
                    voucher.Add(new XElement("ALLLEDGERENTRIES.LIST",
                        new XElement("LEDGERNAME", ledgerName),
                        new XElement("ISDEEMEDPOSITIVE", "Yes"),
                        new XElement("AMOUNT", (-decimal.Round(line.Debit, 2, MidpointRounding.AwayFromZero)).ToString("0.00", CultureInfo.InvariantCulture))));
                }
                else if (line.Credit > 0m)
                {
                    voucher.Add(new XElement("ALLLEDGERENTRIES.LIST",
                        new XElement("LEDGERNAME", ledgerName),
                        new XElement("ISDEEMEDPOSITIVE", "No"),
                        new XElement("AMOUNT", decimal.Round(line.Credit, 2, MidpointRounding.AwayFromZero).ToString("0.00", CultureInfo.InvariantCulture))));
                }
            }

            requestData.Add(new XElement("TALLYMESSAGE", voucher));
        }

        var envelope = new XElement("ENVELOPE",
            new XElement("HEADER",
                new XElement("TALLYREQUEST", "Import Data")),
            new XElement("BODY",
                new XElement("IMPORTDATA",
                    new XElement("REQUESTDESC",
                        new XElement("REPORTNAME", "All Masters"),
                        new XElement("STATICVARIABLES",
                            new XElement("SVCURRENTCOMPANY", companyName))),
                    requestData)));

        var doc = new XDocument(new XDeclaration("1.0", "utf-8", "yes"), envelope);
        return doc.Declaration + Environment.NewLine + doc.ToString();
    }

    private static string FormatLedgerName(TallyAccountRecord acc) => $"{acc.Code} - {acc.Name}";
}
