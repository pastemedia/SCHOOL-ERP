#:property PublishAot=false
// Run with .NET 10 using dotnet run --file tests/performance/roster-lookup.cs -c Release
// Measures lookup cost only. No network, storage, EF tracking or domain validation.
using System.Diagnostics;

foreach (var count in new[] { 40, 100, 500, 1000 })
{
    var rows = Enumerable.Range(1, count).Select(n => new Row(Guid.NewGuid(), n)).ToList();
    var ids = rows.Select(row => row.Id).Reverse().ToArray();
    int Scan() => ids.Sum(id => rows.FirstOrDefault(row => row.Id == id)?.Number ?? 0);
    int Index()
    {
        var byId = rows.ToDictionary(row => row.Id);
        return ids.Sum(id => byId.GetValueOrDefault(id)?.Number ?? 0);
    }
    int expected = count * (count + 1) / 2;
    double Measure(Func<int> lookup)
    {
        int repetitions = 20000 / count;
        long start = Stopwatch.GetTimestamp();
        for (int i = 0; i < repetitions; i++)
            if (lookup() != expected) throw new InvalidOperationException("Lookup mismatch");
        return Stopwatch.GetElapsedTime(start).TotalMicroseconds / repetitions;
    }
    Measure(Scan);
    Measure(Index);
    var scans = new List<double>();
    var indexes = new List<double>();
    for (int i = 0; i < 11; i++)
    {
        scans.Add(Measure(Scan));
        indexes.Add(Measure(Index));
    }
    Console.WriteLine($"{count} rows, median microseconds per batch including index build, scan {scans.Order().ElementAt(5):F2}, indexed {indexes.Order().ElementAt(5):F2}");
}

record Row(Guid Id, int Number);
