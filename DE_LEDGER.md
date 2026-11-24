# DE ledger

Everything Claude wrote into the repo (DE). Newest first. File → what it does.

## 2026-11-24 · Upload + login tests

| File | Feature |
|---|---|
| `server/cmd/api/photos_test.go` | Tests: idempotency-key charset (no `/`, no `:`, 8–64), upload refuses anonymous, receipt JSON field names |
| `server/cmd/api/password_test.go` | Tests: argon2id round trip, random salt, malformed PHC strings never pass, cost params read from the stored hash, 2 GiB memory guard |
| `server/cmd/api/auth_helpers_test.go` | Tests: `validateHandle`, `bearer`, `deviceOf`, `clientIP`, login limiter (10/window, per-IP, expiry), `accountErrors` status mapping |
| `server/cmd/api/users_test.go` | Tests: login rejects bad JSON, 11th attempt per IP is 429, `/me` + link + logout need a token |
| `server/internal/blob/thumb_test.go` | Tests: EXIF orientation 6 rotates 200×100 → 100×200, both widths keep aspect, portrait grows height, 1×1 survives |

No DB-backed tests: `byakuganServer.store` is a concrete `*store.Store`, so
handler paths that reach the DB need a live Postgres. The handlers' pre-store
decisions (auth, limiter, JSON decode, key validation, argon2) are covered
instead. A `DATABASE_URL`-gated harness is the next step if the SQL scans get
more fragile.

## 2026-11-11 · Mapillary runs + POI split tests

| File | Feature |
|---|---|
| `server/internal/osm/overpass_test.go` | Tests: cop scans (`Around`) skip POIs, street cells (`InBox`) fetch them |
| `server/internal/mapillary/sequences_test.go` | Tests: tiles a box touches, runs merged across tiles, box cut, walk flag, token kept out of errors |

## 2026-11-10 · Geohash + Overpass tests

| File | Feature |
|---|---|
| `server/internal/scan/geohash_test.go` | Tests for `CellBounds` + `CellsCovering` |
| `server/internal/osm/overpass_test.go` | Tests: query filters, POI/feature/area split, mirror failover, `poiKind` |

## 2026-11-10 · Enrich only on scans

| File | Feature |
|---|---|
| `server/cmd/api/main.go` | Removed the run-on-server-start; only scans start enrichment |

## 2026-11-10 · Scan: photos

| File | Feature |
|---|---|
| `server/cmd/api/preview.go` | `GET /scan/preview`: street photos (table, else Mapillary → R2) |
| `server/cmd/api/enrich.go` | Background: article real link + photo → R2 thumbnail |
| `server/internal/news/resolve.go` | Google link → publisher link; og:image |
| `server/internal/mapillary/` | Street photos near a point, best-photo pick |
| `server/internal/blob/` | R2 upload + news thumbnails |
| `server/internal/store/street_images.go` | Street photos table |
| `server/internal/store/migrations/0008–0010` | Photo columns + street photos table |
| `app/lib/api/scan_client.dart` | `preview()` call |

Env: `MAPILLARY_TOKEN`, `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`,
`R2_SECRET_ACCESS_KEY`, `R2_BUCKET`, `R2_PUBLIC_BASE_URL` (photos off without them).

## 2026-11-10 · Scan: stories

Tap → `/scan`. Table first: lanes only scrape a spot nobody scanned recently
(news 24 h, police stations 30 d, street photos 90 d per map square).

| File | Feature |
|---|---|
| `server/cmd/api/scan.go` | `GET /scan`: run stale lanes, read finds, group into incidents |
| `server/internal/scan/region.go` | Countries, news languages, crime words |
| `server/internal/scan/targets.go` | OSM features → names worth searching |
| `server/internal/scan/newslane.go` | Names → Google News → filtered stories |
| `server/internal/scan/cluster.go` | Many articles → one incident |
| `server/internal/scan/lexicon.go` | Malay–English word glue + anchors (RM, Op, ages) |
| `server/internal/scan/geohash.go` | Map squares for the sweep ledger |
| `server/internal/osm/overpass.go` | Police stations, streets, areas near a point |
| `server/internal/news/google.go` | `SearchIn`: news editions per country |
| `server/internal/store/finds.go` | Stories + police stations table |
| `server/internal/store/incidents.go` | Incidents table |
| `server/internal/store/migrations/0006–0007` | finds, sweeps, scans, incidents |
| `server/internal/tiktok/` | TikTok place videos (Apify), not called yet |

## 2026-11-09 · Radar panel

| File | Feature |
|---|---|
| `app/lib/screens/map_screen.dart` | Panel tabs (`_PanelTab`), tab fade, radar-settings key fix |
| `app/lib/widgets/radar_view.dart` | Radar colour params (`gridColor`, `sweepColor`, `dotColor`) |
