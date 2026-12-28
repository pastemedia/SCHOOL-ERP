"""Prepare a trusted, unpacked SCORM course for school hosting."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
from urllib.parse import unquote, urlsplit
import xml.etree.ElementTree as ET


def prepare(source, output):
    source = source.resolve(strict=True)
    output = output.resolve()
    if output.exists() or source in output.parents:
        raise ValueError("Choose an unused folder outside the course.")
    if any(p.is_symlink() for p in source.rglob("*")):
        raise ValueError("Symbolic links are not supported.")
    raw = (source / "imsmanifest.xml").read_bytes()
    if len(raw) > 524288 or b"\0" in raw or "<!DOCTYPE" in raw.decode("utf-8-sig"):
        raise ValueError("Use UTF-8 XML up to 512 KB without a DTD.")
    root = ET.fromstring(raw)
    if any("{http://www.w3.org/XML/1998/namespace}base" in node.attrib for node in root.iter()):
        raise ValueError("Only relative paths are supported.")
    orgs = root.find("{*}organizations")
    org = next(o for o in orgs.findall("{*}organization")
               if not orgs.get("default") or o.get("identifier") == orgs.get("default"))
    resources = {}
    for node in root.findall("{*}resources/{*}resource"):
        ref = node.attrib["identifier"]
        if ref in resources:
            raise ValueError("Duplicate resource")
        resources[ref] = node
    tree = None
    if org.find(".//{*}sequencing") is not None:
        from sequencing import activity_tree
        tree = activity_tree(org)
    activities = {}
    catalog = ET.Element("manifest")
    section = ET.SubElement(ET.SubElement(catalog, "organizations"), "organization")
    links = ET.SubElement(catalog, "resources")
    for item in org.iter():
        if item.tag.split("}")[-1] != "item" or "identifierref" not in item.attrib:
            continue
        path = resources[item.attrib["identifierref"]].attrib["href"]
        title = item.findtext("{*}title", "").strip()
        parsed = urlsplit(path)
        local = unquote(parsed.path)
        file = (source / local).resolve()
        if (parsed.scheme or parsed.netloc or local.startswith("/") or "\\" in local
                or source not in file.parents or not file.is_file()
                or not 1 <= len(title) <= 180 or len(activities) >= 100):
            raise ValueError("Check lesson title, package size and launch path.")
        params = item.get("parameters", "").lstrip("?&")
        if params:
            query = "&".join(filter(None, [parsed.query, params]))
            path = parsed._replace(query=query).geturl()
        key = hashlib.sha256(raw + str(len(activities)).encode()).hexdigest()[:24]
        activities[key] = {"title": title, "path": "content/" + path,
                           "identifier": item.get("identifier"), "sequenced": tree is not None,
                           "launch": item.findtext("{*}dataFromLMS", ""),
                           "mastery": item.findtext("{*}masteryscore", "")}
        ET.SubElement(ET.SubElement(section, "item", identifierref=key), "title").text = title
        ET.SubElement(links, "resource", identifier=key, href="player.html#" + key)
    if not activities:
        raise ValueError("No launchable lessons found.")
    output.mkdir(parents=True)
    shutil.copytree(source, output / "content")
    for name in ["player.html", "player.js", "runtime.js", "adapter.js", "scorm-again.min.js", "scorm-again.LICENSE"]:
        shutil.copyfile(Path(__file__).with_name(name), output / name)
    if tree:
        (output / "sequence.json").write_text(json.dumps(tree), encoding="utf-8")
    (output / "activities.json").write_text(json.dumps(activities), encoding="utf-8")
    ET.ElementTree(catalog).write(output / "imsmanifest.xml", encoding="utf-8")
    return len(activities)


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("source", type=Path)
    cli.add_argument("output", type=Path)
    args = cli.parse_args()
    print(prepare(args.source, args.output), "activities prepared")
