using System.Globalization;
using System.Text;
using OmegaSchool.Domain.Attendance;

namespace OmegaSchool.Application.Attendance;

public sealed record BiometricPunchRow(
    string Identifier,
    DateOnly SessionDate,
    TimeOnly? PunchTime,
    string? ExplicitStatus,
    string? SessionSlot,
    int LineNumber);

public static class BiometricPunchParser
{
    public static List<BiometricPunchRow> ParseCsv(string csvContent, int maxRows = 5000)
    {
        var rows = new List<BiometricPunchRow>();
        if (string.IsNullOrWhiteSpace(csvContent)) return rows;

        var lines = csvContent.Replace("\r\n", "\n").Replace('\r', '\n').Split('\n', StringSplitOptions.RemoveEmptyEntries);
        if (lines.Length <= 1) return rows;

        var headers = SplitCsvLine(lines[0]).Select(h => h.Trim().ToLowerInvariant()).ToList();

        string Get(List<string> cols, params string[] keys)
        {
            foreach (var k in keys)
            {
                var idx = headers.IndexOf(k);
                if (idx >= 0 && idx < cols.Count) return cols[idx].Trim();
            }
            return string.Empty;
        }

        for (var i = 1; i < lines.Length && rows.Count < maxRows; i++)
        {
            var cols = SplitCsvLine(lines[i]);
            if (cols.All(string.IsNullOrWhiteSpace)) continue;

            var identifier = Get(cols, "admission_number", "admissionnumber", "student_code", "emp_code", "user_id", "badge_number", "roll_number");
            if (string.IsNullOrWhiteSpace(identifier)) continue;

            var dateRaw = Get(cols, "date", "punch_date", "attendance_date");
            var timeRaw = Get(cols, "in_time", "punch_time", "time");
            var tsRaw = Get(cols, "timestamp", "punch_timestamp");
            var statusRaw = Get(cols, "status");
            var slotRaw = Get(cols, "session_slot", "slot");

            DateOnly sessionDate;
            TimeOnly? punchTime = null;

            if (!string.IsNullOrWhiteSpace(dateRaw) && DateOnly.TryParse(dateRaw, CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedDate))
            {
                sessionDate = parsedDate;
                if (!string.IsNullOrWhiteSpace(timeRaw) && TimeOnly.TryParse(timeRaw, CultureInfo.InvariantCulture, DateTimeStyles.None, out var parsedTime))
                {
                    punchTime = parsedTime;
                }
            }
            else if (!string.IsNullOrWhiteSpace(tsRaw) && DateTimeOffset.TryParse(tsRaw, CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var dto))
            {
                sessionDate = DateOnly.FromDateTime(dto.DateTime);
                punchTime = TimeOnly.FromDateTime(dto.DateTime);
            }
            else if (!string.IsNullOrWhiteSpace(tsRaw) && DateTime.TryParse(tsRaw, CultureInfo.InvariantCulture, DateTimeStyles.None, out var dt))
            {
                sessionDate = DateOnly.FromDateTime(dt);
                punchTime = TimeOnly.FromDateTime(dt);
            }
            else
            {
                continue;
            }

            rows.Add(new BiometricPunchRow(
                Identifier: identifier,
                SessionDate: sessionDate,
                PunchTime: punchTime,
                ExplicitStatus: string.IsNullOrWhiteSpace(statusRaw) ? null : statusRaw,
                SessionSlot: string.IsNullOrWhiteSpace(slotRaw) ? null : slotRaw,
                LineNumber: i + 1));
        }

        return rows;
    }

    public static AttendanceStatus ClassifyStatus(string? explicitStatus, TimeOnly? punchTime, TimeOnly lateCutoff)
    {
        if (!string.IsNullOrWhiteSpace(explicitStatus))
        {
            switch (explicitStatus.Trim().ToUpperInvariant())
            {
                case "P":
                case "PRESENT":
                    return AttendanceStatus.Present;
                case "A":
                case "ABSENT":
                    return AttendanceStatus.Absent;
                case "L":
                case "LATE":
                    return AttendanceStatus.Late;
                case "E":
                case "EXCUSED":
                    return AttendanceStatus.Excused;
            }
        }

        return punchTime is not null && punchTime.Value > lateCutoff
            ? AttendanceStatus.Late
            : AttendanceStatus.Present;
    }

    public static List<string> SplitCsvLine(string line)
    {
        var result = new List<string>();
        var cur = new StringBuilder();
        var inQuotes = false;
        for (var i = 0; i < line.Length; i++)
        {
            var c = line[i];
            if (c == '"')
            {
                if (inQuotes && i + 1 < line.Length && line[i + 1] == '"')
                {
                    cur.Append('"');
                    i++;
                }
                else
                {
                    inQuotes = !inQuotes;
                }
            }
            else if (c == ',' && !inQuotes)
            {
                result.Add(cur.ToString());
                cur.Clear();
            }
            else
            {
                cur.Append(c);
            }
        }
        result.Add(cur.ToString());
        return result;
    }
}
