# Furniture catalog

The furniture panel (left of the Plan window, Cmd L) shows the 1511 free models of Sweet Home 3D:
the base catalog (100, shipped in the app) and the 3DModels 1.9.3 libraries (Contributions, Scopia,
Kator Legaz, Blend Swap CC-0 / CC-BY), downloaded piece by piece when clicked.

## How it is built (tools/catalog-build, on zcomputer)

1. `scripts/sh3d-oracle.sh catalog-export <lib.sh3f|-> out.sh3d out.json`, in French and in English:
   the real Sweet Home 3D drops every catalog piece in a home (`FurnitureController.createHomePieceOfFurniture`,
   same factory as the GUI: door/window, light, shelf unit or piece) and saves it.
2. `build_catalog.py <export> <out> <base-url>`: one package per piece (`model/...`, `icon.png`, `planIcon.png`),
   WebP icons, `index.json` (names, categories, tags in fr + en, size, author, license, sha256 and the Home.xml
   element written by Sweet Home 3D as a template), `catalog-base.zip` (index + icons + base pieces + licenses).
   Packages already built are kept byte for byte when their content did not change.
3. `publish_release.py <out>`: GitHub releases `catalog-base` and `catalog-<library>` (one asset per piece).
   `scripts/package-macos-app.sh` unpacks `catalog-base.zip` into `Roomcraft.app/Contents/Resources/Catalog`.

Placement (`Sh3dDocument.placeCatalogPiece`) only fills the template (id, x, y, angle, depth, level, content
paths); a piece already in the home shares its model. Checked on 01/12/2026 for the 1511 pieces: Roomcraft's
Home.xml elements equal Sweet Home 3D's (ids and content entry names aside), model and icon files are identical,
and the oracle summary of both homes is the same.

Sources: sweethome3d.com/free-3d-models, SourceForge `SweetHome3D-models/3DModels-1.9.3`; licenses: GPL / CC-BY
(base), Free Art License (contributions, Kator Legaz), CC-BY (Scopia, Blend Swap CC-BY), CC-0.
