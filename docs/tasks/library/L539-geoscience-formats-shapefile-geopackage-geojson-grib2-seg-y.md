# L539 — Geoscience formats: Shapefile, GeoPackage, GeoJSON, GRIB2, SEG-Y and Zarr

| field | value |
|---|---|
| category | library / Formats |
| score | 0.00 of 1 |
| queue position | 403 of 452 (only position 1 is eligible for the next session; see README) |
| difficulty | medium — rated for a mid-size model; one or two checklist lines per session |

## Definition of done

See `docs/roadmap.md` and the evidence below.

## Already delivered

Verbatim from `docs/work-queue.json`; every `D<n>` is a row in `docs/decisions.md`. This is the ground truth of what exists — do not re-implement any of it.

> Opened 2026-11-19 from the STEM gap sweep (D7717). Acceptance, equal to GDAL (ogrinfo, gdalinfo), ecCodes and ObsPy: Shapefile shp and shx with e.fmt.dbf attributes and the prj text; GeoPackage features over x.sqlite with WKB geometry; a standalone GeoJSON reader and writer shared with e.gfx.chart.geojson; GRIB2 sections with simple and complex packing, other packings returning a named error; SEG-Y revision 1 headers with IBM and IEEE traces; Zarr v2 and v3 arrays with chunking under the gzip and zstd codecs. GeoTIFF stays under L285 and HDF5 under L352. Size L. Checked open: no shapefile, geopackage, grib, segy or zarr reader in lib; GeoJSON only in gfx/chart/geojson.e.

## Remaining work

- [ ] (no gap clause in the queue — see the notes below)

## Verification

- Every named fixture above must keep passing; add one fixture per checklist line (README §Fixture template).
- Both suites: `tests/selfhost/run.ps1` on Windows, `tests/selfhost/run.sh` on Linux through WSL (README §Build and verify).
- `python scripts/render_progress.py` must run clean after the queue edit.

## Session procedure

1. Read `docs/tasks/README.md` once: model limits, repository traps, the build and
   verification commands, the fixture template.
2. Pick **one** line of the remaining checklist above. Do not attempt the whole item.
3. Read the anchors listed here by line range (`git grep -n IDENT FILE`, then
   `sed -n 'A,Bp' FILE`), never a whole file over 120 KB.
4. Write the change, the fixture, and both runner entries (`tests/selfhost/run.ps1`
   and `run.sh`) in the same increment.
5. Build and run both suites (README). A green C-bootstrap build proves nothing on its
   own; the self-hosted stage must build and stage 2 must equal stage 3.
6. Append `## D<n> — <title>` to `docs/decisions.md` for any design choice.
7. Update this item's `score` and `evidence` in `docs/work-queue.json`: append the new sentence to the evidence and keep the `Not yet:` clause truthful. Run `python scripts/render_progress.py` and commit only the touched paths.
