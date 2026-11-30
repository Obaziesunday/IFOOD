# Photos v2 — premium dish photos (handoff)

Owner's decision (2026-11-30): **Pexels + best Wikimedia**, every photo checked by eye; dishes with no
presentable photo of the exact dish get a premium photo of the **closest correct version** of that dish
(never a different dish). Country cards should show 4 different, beautiful, correct dishes of that
country (e.g. Nigeria: Jollof Rice, Egusi Soup, Suya, Pounded Yam; Ghana: Waakye, Jollof, Groundnut
Stew, Kelewele; Jamaica: Jerk Chicken, Ackee & Saltfish, Curry Goat, Patties; UK: Sunday Roast,
Fish & Chips, Full English, Shepherd's Pie). Barbados "Cou-Cou and Flying Fish" must get a real photo.
Do NOT change layout, text, colours, fonts, navigation, features, logic or dish names.

## Prerequisites (owner does these in the environment settings, then starts a new session)
- Network access: `api.pexels.com`, `images.pexels.com` (Wikimedia hosts are already allowed).
- Network secret / env var `PEXELS_API_KEY` (free key from https://www.pexels.com/api/).

## Pipeline
1. `python3 tool/photos_v2/gather_commons.py`  — several Commons candidates per dish (API only). Resumable.
2. `python3 tool/photos_v2/gather_pexels.py`   — Pexels candidates (200 req/h limit; resumable, run in background).
3. `python3 tool/photos_v2/prepare_review.py`  — downloads thumbnails, auto-drops dark/blurry/grey ones,
   writes one numbered contact sheet per dish (`review/sheets/<id>.jpg`) and batches of 80 (`review/batches/NNN.json`).
   Wikimedia's image CDN rate-limits hard (HTTP 429) — keep concurrency at 3 and let it back off.
4. Review: one agent per batch (sonnet is fine). Prompt below. Each writes `review/decisions/NNN.json`.
4b. `python3 tool/photos_v2/gather_closest.py` then repeat 3–4 for those dishes (closest-version round).
5. `python3 tool/photos_v2/apply_review.py` → `assets/data/photos.json`, then build + deploy as usual
   (flutter build web --release --no-web-resources-cdn --base-href /IFOOD/; push build/web to gh-pages).
6. Check before sending the link: scroll every country in Collections; no blurry/dark/wrong/non-food photos.
   Check that images.pexels.com loads cross-origin in the web build (Image.network on CanvasKit needs CORS).

## Review agent prompt (per batch)
"Read tool/photos_v2/review/batches/NNN.json. For each dish, open review/sheets/<dishId>.jpg (numbered
tiles; Pexels alt text is in the manifest). Pick the ONE tile that passes ALL of these, else null:
the actual dish named (correct for that country), correctly plated and clearly visible, centred; bright,
clean, appetising, sharp; no people/hands-in-focus/animals/text/collage/screenshots/packaging; no empty or
half-eaten plates, no pots from far away, no street stalls/markets; looks like premium food-app
photography (NYT Cooking / Deliveroo). Prefer top-down or 45°, clean background. If none passes, give
"closest": a short search term for the closest correct version of the same dish (e.g. "pepper soup",
"beef stew rice") — never a different dish. Write review/decisions/NNN.json as
{dishId: {"pick": n or null, "closest": "term" or null}}. Report only counts."
