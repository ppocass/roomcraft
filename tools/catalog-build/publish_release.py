#!/usr/bin/env python3
"""Uploads the catalog built by build_catalog.py to GitHub releases of ppocass/roomcraft.

  catalog-base            catalog-base.zip (downloaded by scripts/package-macos-app.sh)
  catalog-<library>       one <asset>.zip per piece (downloaded by the app when Pierre clicks a piece)

Idempotent: assets already present with the same size are skipped. The token is read from the gh CLI config
(~/.config/gh/hosts.yml) and never printed.
usage: publish_release.py <out-dir> [library...]
"""
import json
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

REPO = "ppocass/roomcraft"
API = f"https://api.github.com/repos/{REPO}"


def token():
    text = (Path.home() / ".config/gh/hosts.yml").read_text()
    m = re.search(r"oauth_token:\s*(\S+)", text)
    if not m:
        sys.exit("no GitHub token in ~/.config/gh/hosts.yml")
    return m.group(1)


TOKEN = token()


def call(method, url, data=None, content_type="application/json", tries=4):
    for attempt in range(tries):
        req = urllib.request.Request(url, data=data, method=method)
        req.add_header("Authorization", f"Bearer {TOKEN}")
        req.add_header("Accept", "application/vnd.github+json")
        req.add_header("User-Agent", "roomcraft-catalog-publisher")
        if data is not None:
            req.add_header("Content-Type", content_type)
        try:
            with urllib.request.urlopen(req, timeout=300) as r:
                body = r.read()
                return json.loads(body) if body else None
        except urllib.error.HTTPError as e:
            if e.code == 404 and method == "GET":
                return None
            if e.code in (502, 503, 504) or e.code == 403 and "rate" in e.read().decode(errors="ignore").lower():
                time.sleep(10 * (attempt + 1))
                continue
            raise
        except (urllib.error.URLError, TimeoutError):
            time.sleep(5 * (attempt + 1))
    raise RuntimeError(f"{method} {url} failed")


def release(tag, name, body):
    rel = call("GET", f"{API}/releases/tags/{tag}")
    if rel:
        return rel
    return call("POST", f"{API}/releases", json.dumps({
        "tag_name": tag, "target_commitish": "main", "name": name, "body": body,
        "draft": False, "prerelease": True, "make_latest": "false",
    }).encode())


def assets(rel):
    out, page = {}, 1
    while True:
        batch = call("GET", f"{API}/releases/{rel['id']}/assets?per_page=100&page={page}")
        if not batch:
            return out
        out.update({a["name"]: a for a in batch})
        page += 1


def upload(rel, path):
    url = rel["upload_url"].split("{")[0] + "?name=" + urllib.request.quote(path.name)
    call("POST", url, path.read_bytes(), "application/zip")


def publish(tag, name, body, files, always=False):
    rel = release(tag, name, body)
    have = assets(rel)
    todo = [f for f in files if always or f.name not in have or have[f.name]["size"] != f.stat().st_size]
    for f in todo:
        if f.name in have:
            call("DELETE", f"{API}/releases/assets/{have[f.name]['id']}")
    print(f"{tag}: {len(files)} fichiers, {len(todo)} a envoyer", flush=True)
    for i, f in enumerate(todo, 1):
        upload(rel, f)
        if i % 50 == 0:
            print(f"  {tag}: {i}/{len(todo)}", flush=True)


def main():
    out = Path(sys.argv[1])
    only = set(sys.argv[2:])
    index = json.loads((out / "index.json").read_text("utf-8"))
    credits = ("Modèles 3D issus des bibliothèques gratuites de Sweet Home 3D (sweethome3d.com/free-3d-models), "
               "redistribués sans modification sous leur licence d'origine. Auteur et licence de chaque meuble : "
               "index.json (champs creator et license).")
    if not only or "base" in only:
        publish("catalog-base", "Catalogue de meubles : base", credits, [out / "catalog-base.zip"], always=True)
    for lib in index["libraries"]:
        if lib["bundled"] or (only and lib["key"] not in only):
            continue
        files = sorted((out / "packages" / lib["key"]).glob("*.zip"))
        publish(f"catalog-{lib['key']}", f"Catalogue de meubles : {lib['name']}",
                f"{credits}\n\nBibliothèque : {lib['name']} ({lib['count']} meubles), licence : {lib['license']}.",
                files)


if __name__ == "__main__":
    main()
