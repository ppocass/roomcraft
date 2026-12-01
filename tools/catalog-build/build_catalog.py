#!/usr/bin/env python3
"""Builds the Roomcraft furniture catalog from Sweet Home 3D libraries.

Input: the output of `scripts/sh3d-oracle.sh catalog-export` for each library, in French and English
(<export>/<Lib>-fr.sh3d, <Lib>-fr.json, <Lib>-en.json). The real Sweet Home 3D placed every catalog piece in a home,
so each Home.xml element is exactly what SH3D would write when the piece is dropped in a plan.

Output (<out>):
  index.json                 every piece: names, category, tags (fr + en), size, kind, author, license,
                             the Home.xml element template, and where its package lives
  icons/<lib>/<asset>.webp   catalog icons (shown before download)
  packages/<lib>/<asset>.zip model files (model/...), icon.png, planIcon.png
  catalog-base.zip           index + icons + bundled packages + licenses, unpacked into the app's Resources/Catalog
Template placeholders: {{ID}}, {{X}}, {{Y}}, {{MODEL}} (bundle dir of the model), {{ICON}}, {{PLANICON}}.
"""
import hashlib
import io
import json
import re
import sys
import zipfile
from pathlib import Path

LIBS = [
    # key, export name, display name, license note, bundled in the app
    ("default", "Default", "Sweet Home 3D (base)", "GNU GPL / CC-BY", True),
    ("contributions", "Contributions", "Contributeurs Sweet Home 3D", "Licence Art Libre 1.3", False),
    ("scopia", "Scopia", "Scopia", "CC-BY 3.0", False),
    ("katorlegaz", "KatorLegaz", "Andrew Kator & Jennifer Legaz", "Licence Art Libre", False),
    ("blendswap-cc0", "BlendSwap-CC-0", "Blend Swap (CC-0)", "CC-0", False),
    ("blendswap-ccby", "BlendSwap-CC-BY", "Blend Swap (CC-BY)", "CC-BY", False),
]

ELEMENT_RE = re.compile(r"<(pieceOfFurniture|doorOrWindow|light|shelfUnit)\b(?:[^>]*?/>|.*?</\1>)", re.S)
ATTR_RE = re.compile(r"\s([A-Za-z]+)='([^']*)'")


def attrs_of(element_xml):
    head = element_xml[: element_xml.index(">")]
    return dict(ATTR_RE.findall(head))


def safe_asset(cid, used):
    base = re.sub(r"[^A-Za-z0-9._-]+", "-", cid).strip("-") or "piece"
    name, n = base, 2
    while name.lower() in used:
        name, n = f"{base}-{n}", n + 1
    used.add(name.lower())
    return name


def files_of_entry(archive, entry):
    """Content entry -> (bundle-relative files, main file path inside the bundle).
    'n' is a single file; 'n/a/b.obj' means the whole directory 'n/' is the model."""
    names = archive.namelist()
    if "/" not in entry:
        return {"model.obj": archive.read(entry)}, "model.obj"
    top = entry.split("/", 1)[0] + "/"
    files = {}
    for n in names:
        if n.startswith(top) and not n.endswith("/"):
            files[n[len(top):]] = archive.read(n)
    return files, entry[len(top):]


def same_zip_content(path, data):
    if not path.exists():
        return False
    def entries(z):
        return {i.filename: z.read(i) for i in z.infolist()}
    with zipfile.ZipFile(path) as old, zipfile.ZipFile(io.BytesIO(data)) as new:
        return entries(old) == entries(new)


def to_webp(png):
    """Catalog icons shipped in the app: WebP keeps transparency at a quarter of the PNG size."""
    from PIL import Image
    out = io.BytesIO()
    Image.open(io.BytesIO(png)).convert("RGBA").save(out, "WEBP", quality=82, method=4)
    return out.getvalue()


def num(a, key, default=0.0):
    try:
        return float(a.get(key, default))
    except ValueError:
        return default


def main(export_dir, out_dir, base_url):
    export_dir, out_dir = Path(export_dir), Path(out_dir)
    # packages already built are kept when their content did not change (deterministic release assets)
    (out_dir / "icons").mkdir(parents=True, exist_ok=True)
    (out_dir / "packages").mkdir(parents=True, exist_ok=True)
    index = {"formatVersion": 1, "source": "Sweet Home 3D 7.5 + 3DModels 1.9.3", "libraries": [], "pieces": []}
    for key, export, display, lic, bundled in LIBS:
        fr = {p["id"]: p for p in json.loads((export_dir / f"{export}-fr.json").read_text("utf-8"))}
        en = {p["id"]: p for p in json.loads((export_dir / f"{export}-en.json").read_text("utf-8"))}
        archive = zipfile.ZipFile(export_dir / f"{export}-fr.sh3d")
        home = archive.read("Home.xml").decode("utf-8")
        used, count, total = set(), 0, 0
        (out_dir / "icons" / key).mkdir(exist_ok=True)
        (out_dir / "packages" / key).mkdir(exist_ok=True)
        for m in ELEMENT_RE.finditer(home):
            xml = m.group(0)
            a = attrs_of(xml)
            cid = a["catalogId"]
            meta_fr, meta_en = fr[cid], en.get(cid, fr[cid])
            asset = safe_asset(cid, used)
            model_files, model_main = files_of_entry(archive, a["model"])
            icon = archive.read(a["icon"]) if "icon" in a else None
            plan_icon = archive.read(a["planIcon"]) if "planIcon" in a else None

            buf = io.BytesIO()
            with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
                for rel in sorted(model_files):
                    z.writestr("model/" + rel, model_files[rel])
                if icon:
                    z.writestr("icon.png", icon)
                if plan_icon:
                    z.writestr("planIcon.png", plan_icon)
            data = buf.getvalue()
            pkg_path = out_dir / "packages" / key / f"{asset}.zip"
            if same_zip_content(pkg_path, data):
                data = pkg_path.read_bytes()   # keep the published bytes (sha256 of the release asset)
            else:
                pkg_path.write_bytes(data)
            if icon:
                (out_dir / "icons" / key / f"{asset}.webp").write_bytes(to_webp(icon))

            template = re.sub(r"\sid='[^']*'", " id='{{ID}}'", xml, count=1)
            template = re.sub(r"\sx='[^']*'", " x='{{X}}'", template, count=1)
            template = re.sub(r"\sy='[^']*'", " y='{{Y}}'", template, count=1)
            template = re.sub(r"\smodel='[^']*'", " model='{{MODEL}}/" + model_main.replace("'", "&apos;") + "'",
                              template, count=1)
            template = re.sub(r"\sicon='[^']*'", " icon='{{ICON}}'", template, count=1)
            template = re.sub(r"\splanIcon='[^']*'", " planIcon='{{PLANICON}}'", template, count=1)

            kind = {"doorOrWindow": "doorOrWindow", "light": "light", "shelfUnit": "shelfUnit"}.get(m.group(1), "piece")
            if "staircaseCutOutShape" in a:
                kind = "staircase"
            index["pieces"].append({
                "id": cid,
                "library": key,
                "asset": asset,
                "name": {"fr": meta_fr["name"], "en": meta_en["name"]},
                "category": {"fr": meta_fr["category"], "en": meta_en["category"]},
                "tags": {"fr": meta_fr["tags"], "en": meta_en["tags"]},
                "kind": kind,
                "width": num(a, "width"), "depth": num(a, "depth"), "height": num(a, "height"),
                "elevation": num(a, "elevation"),
                "creator": meta_fr["creator"], "license": meta_fr["license"],
                "creationDate": meta_fr["creationDate"],
                "information": meta_fr.get("information", ""),
                "template": template,
                "bundled": bundled,
                "url": None if bundled else f"{base_url}/catalog-{key}/{asset}.zip",
                "size": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
            })
            count, total = count + 1, total + len(data)
        index["libraries"].append({"key": key, "name": display, "license": lic, "count": count,
                                   "bytes": total, "bundled": bundled})
        print(f"{key}: {count} pieces, {total / 1e6:.1f} Mo", file=sys.stderr)
    (out_dir / "index.json").write_text(json.dumps(index, ensure_ascii=False, separators=(",", ":")), "utf-8")

    # catalog-base.zip: what the app bundles (index, every icon, the packages of the bundled libraries, licenses)
    with zipfile.ZipFile(out_dir / "catalog-base.zip", "w", zipfile.ZIP_DEFLATED) as z:
        z.write(out_dir / "index.json", "index.json")
        for icon in sorted((out_dir / "icons").rglob("*.webp")):
            z.write(icon, icon.relative_to(out_dir).as_posix(), compress_type=zipfile.ZIP_STORED)
        for key, _, _, _, bundled in LIBS:
            if bundled:
                for pkg in sorted((out_dir / "packages" / key).glob("*.zip")):
                    z.write(pkg, pkg.relative_to(out_dir).as_posix(), compress_type=zipfile.ZIP_STORED)
        for lic in sorted(export_dir.glob("LICENSE*.TXT")):
            z.write(lic, "licenses/" + lic.name)
    print(f"catalog-base.zip: {(out_dir / 'catalog-base.zip').stat().st_size / 1e6:.1f} Mo", file=sys.stderr)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit("usage: build_catalog.py <export-dir> <out-dir> <base-download-url>")
    main(*sys.argv[1:])
