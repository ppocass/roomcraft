# Sweet Home 3D (.sh3d) Format Notes

- **Sweet Home 3D version tested**: 7.5 (`SweetHome3D-7.5-linux-x64.tgz` / `SweetHome3D-7.5-src.zip`), archive `home` attribute `version='7400'`.
- **GUI `HomeFileRecorder` configuration**:
  - Default recorder (`src/com/eteks/sweethome3d/SweetHome3D.java:199`):
    `new HomeFileRecorder(0, false, getUserPreferences(), false, true, true)`
  - Compressed recorder (`src/com/eteks/sweethome3d/SweetHome3D.java:209`):
    `new HomeFileRecorder(9, false, getUserPreferences(), false, true, true)`
  - Constructor parameters (`src/com/eteks/sweethome3d/io/HomeFileRecorder.java:158-170`):
    - `compressionLevel`: `0` (default) or `9` (compressed)
    - `includeOnlyTemporaryContent`: `false`
    - `preferences`: `getUserPreferences()` (oracle uses `new DefaultUserPreferences()`)
    - `preferPreferencesContent`: `false`
    - `preferXmlEntry`: `true`
    - `acceptUrl`: `true`

## Q1 Archive entries and their roles

A `.sh3d` archive saved by Sweet Home 3D with the GUI configuration is a ZIP archive containing `Home` (Java serialized `Home` object), `Home.xml` (XML serialization of the `Home` object), `ContentDigests` (SHA-1 manifest for embedded assets), and numbered files or directories (`0/...`, `1/...`) storing embedded 3D models and textures.

Evidence from inspecting `Tests/RoomcraftCoreTests/Fixtures/sh3d/f2-furniture.sh3d`:

```text
$ python3 -c "
import zipfile
with zipfile.ZipFile('Tests/RoomcraftCoreTests/Fixtures/sh3d/f2-furniture.sh3d') as z:
    for info in z.infolist():
        print(f'{info.filename}\t{info.file_size}\t{info.compress_size}')
"
Home	10201	10206
Home.xml	2872	2877
ContentDigests	90	95
0/cube.mtl	51	56
0/cube.obj	226	231
```

## Q2 Opening an archive without the serialized `Home` entry

Yes, a `.sh3d` archive containing only `Home.xml` and its referenced content entries (with the `Home` entry removed) opens cleanly under the GUI configuration (`preferXmlEntry=true`), whereas reading it with `--prefer-xml false` fails with `RecorderException`.

Evidence (removing `Home` from `f2-furniture.sh3d` into `~/.cache/roomcraft/sh3d/exp/q2-no-home-entry.sh3d`):

```text
Q2 entries: ['Home.xml', 'ContentDigests', '0/cube.mtl', '0/cube.obj']
$ scripts/sh3d-oracle.sh summary ~/.cache/roomcraft/sh3d/exp/q2-no-home-entry.sh3d
{"ok":true,"damaged":false,"name":"f2","version":7400,"levels":0,"walls":4,"rooms":1,"furniture":3,"doorsOrWindows":1,"labels":0,"dimensionLines":0,"polylines":0,...}
(exit code 0)

$ scripts/sh3d-oracle.sh summary --prefer-xml false ~/.cache/roomcraft/sh3d/exp/q2-no-home-entry.sh3d
{"ok":false,"error":"RecorderException: Can't read home from /home/ppocass/.cache/roomcraft/sh3d/exp/q2-no-home-entry.sh3d"}
(exit code 2)
```

## Q3 Precedence when `Home` and `Home.xml` diverge

`Home.xml` wins under the GUI configuration and `--prefer-xml true`, whereas the serialized `Home` entry wins under `--prefer-xml false`.

Evidence (copying `f1-walls.sh3d` and editing only `Home.xml` to change the first wall's `xEnd='400.0'` to `xEnd='555.0'` in `q3-divergent.sh3d`):

```text
$ scripts/sh3d-oracle.sh summary ~/.cache/roomcraft/sh3d/exp/q3-divergent.sh3d
{"ok":true,"damaged":false,"name":"f1",...,"wallsDetail":[{"xStart":0.0,"yStart":0.0,"xEnd":555.0,"yEnd":0.0,"thickness":10.0,"height":250.0,"level":null},...]}

$ scripts/sh3d-oracle.sh summary --prefer-xml true ~/.cache/roomcraft/sh3d/exp/q3-divergent.sh3d
{"ok":true,"damaged":false,"name":"f1",...,"wallsDetail":[{"xStart":0.0,"yStart":0.0,"xEnd":555.0,"yEnd":0.0,"thickness":10.0,"height":250.0,"level":null},...]}

$ scripts/sh3d-oracle.sh summary --prefer-xml false ~/.cache/roomcraft/sh3d/exp/q3-divergent.sh3d
{"ok":true,"damaged":false,"name":"f1",...,"wallsDetail":[{"xStart":0.0,"yStart":0.0,"xEnd":400.0,"yEnd":0.0,"thickness":10.0,"height":250.0,"level":null},...]}
```

## Q4 `ContentDigests` format, validation behavior, and digest algorithm

`ContentDigests` is a UTF-8 text manifest starting with `ContentDigests-Version: 1.0` followed by `Name:` / Base64 `SHA-1-Digest:` pairs (computed over the single entry's bytes or, for a directory-based multipart asset, the concatenation of all significant entries under its top-level directory in sorted path order); if `ContentDigests` is omitted the archive opens with `damaged:false`, whereas modifying either the `.obj` or a sibling `.mtl` without updating the digest causes `DamagedHomeRecorderException` (`ok:true`, `damaged:true`).

Evidence from `f2-furniture.sh3d` and Python SHA-1 verification (`ContentDigestManager.java:207-229,251-329`):

```text
Actual ContentDigests in f2-furniture.sh3d:
ContentDigests-Version: 1.0

Name: 0/cube.obj
SHA-1-Digest: PK/6xghi5/VShN2BKqTmtFV+Rdk=


Python hashlib.sha1 comparison:
SHA1(cube.obj):            U+jR9AfTmkgoN3AMXRH+nPQH4L4=
SHA1(cube.mtl):            z2PgO+fVCNzHCoSbEIbWd4YBMrs=
SHA1(cube.mtl + cube.obj): PK/6xghi5/VShN2BKqTmtFV+Rdk=   <-- matches ContentDigests (sorted entry order: 0/cube.mtl before 0/cube.obj)
```

Oracle `summary` results on modified variants of `f2-furniture.sh3d`:

```text
q4-no-digests.sh3d (ContentDigests removed, --prefer-xml true and false):
{"ok":true,"damaged":false,"name":"f2",...}

q4-bad-obj.sh3d (0/cube.obj modified, digest unchanged, --prefer-xml true and false):
{"ok":true,"damaged":true,"name":"f2",...}

q4-bad-mtl.sh3d (0/cube.mtl modified, digest unchanged, --prefer-xml true and false):
{"ok":true,"damaged":true,"name":"f2",...}

q4-single-ok.sh3d (root entry '0' with SHA1(cube.obj) in ContentDigests):
{"ok":true,"damaged":false,"name":"f2",...}

q4-single-bad.sh3d (root entry '0' modified without updating ContentDigests):
{"ok":true,"damaged":true,"name":"f2",...}
```

## Q5 3D model references in `Home.xml` and subdirectory storage

`Home.xml` references a piece's assets with relative zip-entry paths in attributes such as `model`, `icon`, and `planIcon` (`HomeXMLExporter.java:389-391`), and an OBJ+MTL pair can be placed in a nested subdirectory (e.g. `models/sofa/cube.obj` and `models/sofa/cube.mtl`), which SH3D opens with `damaged:false` and re-numbers at its top-level directory (`0/sofa/cube.obj`, `0/sofa/cube.mtl`) when re-saved.

Note from `ContentDigestManager.java:208-213` and `DefaultHomeOutputStream.java:288-300`: Sweet Home 3D groups multipart siblings using the first `/` (`entryName.indexOf('/')`), so placing two distinct models in `models/a/` and `models/b/` would treat `models/` as a single multipart directory; each model bundle should use its own top-level folder (e.g. `0/`, `1/`, or `sofa/`, `table/`).

Evidence from `f2-furniture.sh3d` `Home.xml`:

```xml
  <pieceOfFurniture id='pieceOfFurniture-eeecb734-f1c5-4fe1-8401-98c82be72495' name='Table' model='0/cube.obj' x='200.0' y='150.0' width='120.0' depth='80.0' height='75.0'/>
  <pieceOfFurniture id='pieceOfFurniture-d4db892c-8ddd-4410-a127-d3845260e83d' name='Armoire' model='0/cube.obj' x='60.0' y='40.0' angle='1.5707964' width='100.0' depth='60.0' height='200.0'/>
  <doorOrWindow id='doorOrWindow-be96d0da-5bed-497a-a146-2ddc132dcc0e' name='Porte' model='0/cube.obj' x='200.0' y='300.0' width='90.0' depth='10.0' height='210.0' wallCutOutOnBothSides='true'/>
```

Evidence from moving `0/cube.*` to `models/sofa/cube.*` (`q5-subdir.sh3d`) and running `summary`, digest perturbation (`q5-subdir-bad-mtl.sh3d`), and `HomeFileRecorder` round-trip (`ExpJava roundtrip`):

```text
$ scripts/sh3d-oracle.sh summary ~/.cache/roomcraft/sh3d/exp/q5-subdir.sh3d
{"ok":true,"damaged":false,"name":"f2","version":7400,"levels":0,"walls":4,"rooms":1,"furniture":3,"doorsOrWindows":1,...}

$ scripts/sh3d-oracle.sh summary ~/.cache/roomcraft/sh3d/exp/q5-subdir-bad-mtl.sh3d
{"ok":true,"damaged":true,"name":"f2",...}

$ java -Djava.awt.headless=true -cp "$HOME/.cache/roomcraft/sh3d/exp:$HOME/.cache/roomcraft/sh3d/SweetHome3D-7.5/lib/*" ExpJava roundtrip ~/.cache/roomcraft/sh3d/exp/q5-subdir.sh3d ~/.cache/roomcraft/sh3d/exp/q5-resaved.sh3d
ROUNDTRIP_OK name=f2 walls=4
Q5 resaved entries: ['Home', 'Home.xml', 'ContentDigests', '0/sofa/cube.mtl', '0/sofa/cube.obj']
  <pieceOfFurniture ... model='0/sofa/cube.obj' ... modelSize='277'/>
```

## Q6 Handling of unknown zip entries, XML attributes, and XML elements

Sweet Home 3D ignores unknown zip entries (`app-meta.json`), unknown attributes on `<wall>` (`roomcraftId='x'`), and unknown elements inside `<home>` (`<roomcraftExtra/>` and `<roomcraft:extra/>` with or without `xmlns:roomcraft`) when reading (`ok:true`, `damaged:false`), and strips all of them when saving through `HomeFileRecorder`.

Evidence from `scripts/sh3d-oracle.sh summary` on modified variants of `f1-walls.sh3d` and round-trip re-save with `HomeFileRecorder`:

```text
q6-unknown-entry.sh3d (added zip entry app-meta.json):
{"ok":true,"damaged":false,"name":"f1","version":7400,"levels":0,"walls":4,"rooms":1,...}

q6-unknown-attr.sh3d (added roomcraftId='x' on <wall>):
{"ok":true,"damaged":false,"name":"f1","version":7400,"levels":0,"walls":4,"rooms":1,...}

q6-unknown-elem.sh3d (added <roomcraftExtra foo='bar'/> in <home>):
{"ok":true,"damaged":false,"name":"f1","version":7400,"levels":0,"walls":4,"rooms":1,...}

q6-unknown-ns-undecl.sh3d (added <roomcraft:extra/> in <home> without xmlns):
{"ok":true,"damaged":false,"name":"f1","version":7400,"levels":0,"walls":4,"rooms":1,...}

q6-unknown-ns-decl.sh3d (added xmlns:roomcraft and <roomcraft:extra/> in <home>):
{"ok":true,"damaged":false,"name":"f1","version":7400,"levels":0,"walls":4,"rooms":1,...}

$ java -Djava.awt.headless=true -cp "$HOME/.cache/roomcraft/sh3d/exp:$HOME/.cache/roomcraft/sh3d/SweetHome3D-7.5/lib/*" ExpJava roundtrip ~/.cache/roomcraft/sh3d/exp/q6-all-valid.sh3d ~/.cache/roomcraft/sh3d/exp/q6-resaved.sh3d
ROUNDTRIP_OK name=f1 walls=4
Q6 resaved entries: ['Home', 'Home.xml']
roomcraftId in resaved Home.xml: False
roomcraftExtra in resaved Home.xml: False
```
