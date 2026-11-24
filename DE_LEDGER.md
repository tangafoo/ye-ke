# DE ledger

Everything Claude wrote into the repo (DE). Newest first. File → what it does.

## 2026-11-24 · Shared upload idempotency key

| File | Feature |
|---|---|
| `app/lib/api/idempotency.dart` | New `newUploadKey()` — 16 secure-random bytes as 32 lowercase hex chars, matching the server's `^[A-Za-z0-9_-]{8,64}$`. Doc states the rule that matters: generate once per logical upload, persist it with the queued job, reuse it on retries (a fresh key per retry would make `POST /photos` create duplicate pins) |
| `app/lib/api/avatar_client.dart` | Deleted private `_newKey()` / `_alphabet`; now calls the shared helper |
| `app/test/idempotency_test.dart` | Tests: server regex, 32-hex shape, 100 generated keys never collide |

Map photo upload was **not** touched — this only extracts the generator so it
is ready when that client lands. `flutter analyze` and `flutter test` (16 tests)
clean.

## 2026-11-24 · Avatar upload + profile screen

| File | Feature |
|---|---|
| `server/internal/store/migrations/0014_avatar.sql` | Adds `users.avatar_url TEXT NOT NULL DEFAULT ''`; existing and first-launch users read as "no avatar" |
| `server/internal/store/users.go` | `Profile.AvatarURL` returned by `GET /me`; `SetAvatar` updates only live (`deleted_at IS NULL`) users |
| `server/cmd/api/avatar.go` | New `POST /me/avatar`: bearer auth, same 12 MB / JPEG-PNG-WebP / idempotency-key rules as photos, `blob.Resize` to 256 px, stores at `avatar/<uid>/<key>_256.jpg`, returns `{"avatar_url": "..."}`. **No lat/lng, no `street_images` row** — a face never becomes a map pin |
| `server/cmd/api/main.go` | Registers `POST /me/avatar`; existing CORS allowlist already covers bearer + idempotency headers |
| `app/pubspec.yaml`, `pubspec.lock` | Adds `image_picker ^1.2.4` |
| `app/lib/api/avatar_client.dart` | `GET /me` load + multipart `POST /me/avatar` upload. Fail-soft (`null` on offline / rejected / expired session); random safe idempotency key per upload; uploads bytes, not a path |
| `app/lib/screens/profile_screen.dart` | 96 px circle avatar: `Icons.image_outlined` placeholder (asset later), tap → gallery picker (`imageQuality: 85`, `requestFullMetadata: false`), spinner during upload, failure snackbar, new URL replaces old. Keeps the existing red profile card |
| `app/ios/Runner/Info.plist` | `NSPhotoLibraryUsageDescription` for the picker |
| `server/cmd/api/avatar_test.go` | Avatar upload requires a session; object key stays out of `photo/`; receipt and profile JSON both carry `avatar_url`; unset avatar serialises as `""` |
| `app/test/avatar_client_test.dart` | First-launch empty avatar, stored URL round trip, expired session fail-soft, multipart field + auth + safe idempotency key, rejected upload returns `null` |

Verified: `go build ./...`, `go vet ./...`, `go test ./...`, `flutter analyze`,
`flutter test` all clean. iOS HEIC note: upstream `ImagePickerMetaDataUtil.convert`
sniffs only JPEG/PNG/GIF; every other type falls through to `jpegData`, so an
iPhone HEIC is transcoded to JPEG before the server sees it. Migration applies
on the next server start; R2 must be configured for uploads, otherwise the
endpoint returns 503 and the app keeps its current picture.

## 2026-11-24 · Notifications direction + AGENTS.md

| File | Feature |
|---|---|
| `AGENTS.md` | Renamed from `CLAUDE.md` (OpenCode reads `AGENTS.md`; falls back to `CLAUDE.md` only when absent). New **Notifications** section: `ping.photo` / `ping.like` first, `live.nearby` later; dotted `kind`, `source_id` = subject (never actor), actor in `data`; row-before-push; coalescing |
| `AGENTS.md` | "Capabilities" gains a Notifications bullet |
| `corpus/CORPUS_RULES.md`, `corpus/LEDGER.md`, `.claude/agents/*.md` | Cross-references `CLAUDE.md` → `AGENTS.md` |

Old `CLAUDE.md` content was kept verbatim; only the sections above were added.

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
