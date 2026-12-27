using OmegaSchool.Application;
using OmegaSchool.Domain.Common;
using Xunit;

namespace OmegaSchool.Tests;

[Trait("Category", "Unit")]
public class HostedScormTests
{
    private const string Folder = "https://example.org/course/";
    private const string Manifest = """
        <manifest xmlns="urn:ims"><organizations default="b"><organization identifier="a"/>
        <organization identifier="b"><item><item identifierref="x"><title>First</title></item></item></organization>
        </organizations><resources><resource identifier="x" href="page.html"/></resources></manifest>
        """;

    [Fact]
    public void FollowsDefaultOrganization() =>
        Assert.Equal(("First", Folder + "page.html"), Assert.Single(HostedScorm.Read(Manifest, Folder)));

    [Theory]
    [InlineData("../other.html")]
    [InlineData("https://elsewhere.example")]
    [InlineData("//elsewhere.example")]
    [InlineData("javascript:alert(1)")]
    public void RejectsExternalPaths(string path) =>
        Assert.Throws<DomainException>(() => HostedScorm.Read(Manifest.Replace("page.html", path), Folder));

    [Fact]
    public void RejectsDtd() =>
        Assert.Throws<DomainException>(() => HostedScorm.Read("<!DOCTYPE manifest>" + Manifest, Folder));
}
