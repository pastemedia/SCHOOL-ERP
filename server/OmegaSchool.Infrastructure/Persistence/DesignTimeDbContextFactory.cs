using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace OmegaSchool.Infrastructure.Persistence;

public class DesignTimeDbContextFactory : IDesignTimeDbContextFactory<OmegaSchoolDbContext>
{
    public OmegaSchoolDbContext CreateDbContext(string[] args)
    {
        var cs = Environment.GetEnvironmentVariable("OMEGA_DB_CONNECTION")
            ?? "Host=127.0.0.1;Port=5432;Database=omega_school_design;Username=postgres;Password=postgres";

        var builder = new DbContextOptionsBuilder<OmegaSchoolDbContext>();
        builder.UseNpgsql(cs, n => n.MigrationsHistoryTable("__ef_migrations_history", "system"));
        return new OmegaSchoolDbContext(builder.Options);
    }
}
