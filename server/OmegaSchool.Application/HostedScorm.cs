using System.Xml;
using System.Xml.Linq;
using OmegaSchool.Domain.Common;

namespace OmegaSchool.Application;

public static class HostedScorm
{
    public static IReadOnlyList<(string Title, string Url)> Read(string manifest, string folder)
    {
        if (string.IsNullOrWhiteSpace(manifest) || manifest.Length > 524288 ||
            !Uri.TryCreate(folder, UriKind.Absolute, out var root) || root.Scheme != "https" ||
            root.UserInfo != "" || root.Query != "" || root.Fragment != "" || !folder.EndsWith('/'))
            throw DomainException.Validation("Choose a manifest up to 512 KB and an HTTPS folder ending in /.");
        try
        {
            using var reader = XmlReader.Create(new StringReader(manifest),
                new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            var doc = XElement.Load(reader);
            var ns = doc.Name.Namespace;
            var orgs = doc.Element(ns + "organizations");
            var selected = (string?)orgs?.Attribute("default");
            var org = orgs?.Elements(ns + "organization").FirstOrDefault(x =>
                selected == null || (string?)x.Attribute("identifier") == selected);
            if (doc.Name.LocalName != "manifest" || org == null || doc.DescendantsAndSelf().Any(e => e.Attribute(XNamespace.Xml + "base") != null))
                throw DomainException.Validation("Use a SCORM manifest with a default organization and relative resource paths.");
            var links = new Dictionary<string, string>();
            foreach (var res in doc.Element(ns + "resources")?.Elements(ns + "resource") ?? [])
                if (res.Attribute("href") is {} href && !links.TryAdd((string?)res.Attribute("identifier") ?? "", href.Value))
                    throw DomainException.Validation("Duplicate resource identifier.");
            var lessons = new List<(string, string)>();
            foreach (var item in org.Descendants(ns + "item"))
            {
                if (item.Attribute("identifierref") is not {} key) continue;
                var title = item.Element(ns + "title")?.Value.Trim();
                if (lessons.Count >= 100 || string.IsNullOrEmpty(title) || title.Length > 180 ||
                    !links.TryGetValue(key.Value, out var path) || string.IsNullOrWhiteSpace(path) ||
                    path.StartsWith('/') || path.Contains('\\') || Uri.TryCreate(path, UriKind.Absolute, out _) ||
                    !Uri.TryCreate(root, path, out var uri) || !root.IsBaseOf(uri) || uri.UserInfo != "" ||
                    uri.AbsoluteUri.Length > 2000)
                    throw DomainException.Validation("Use up to 100 titled items with launch files inside the hosted folder.");
                lessons.Add((title, uri.AbsoluteUri));
            }
            if (lessons.Count == 0) throw DomainException.Validation("No launchable lessons found.");
            return lessons;
        }
        catch (XmlException) { throw DomainException.Validation("Invalid or unsafe manifest XML."); }
    }
}
