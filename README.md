# IFOOD

**Cook the world, with ingredients near you.** A Flutter app for picking a country, planning a week of meals and cooking step by step with a chef-like assistant. A Diaspora Pantry Engine swaps foreign ingredients for ones from your local supermarket.

## Run it

```bash
flutter pub get
flutter run                 # Android / iOS / Chrome
flutter test                # 20 unit + content + widget tests
python3 tool/validate_data.py   # checks all content JSON against docs/DATA_SCHEMA.md
```

The app runs **fully offline** from the bundled JSON in `assets/data/` until you connect Firebase.

## Connect Firebase (optional, recommended for launch)

1. Create a Firebase project and enable **Firestore**, **Authentication** (Anonymous and Google), **Storage** and **Analytics**.
2. Run `flutterfire configure` in the project root. It replaces `lib/firebase_options.dart`.
3. Deploy the rules and indexes: `firebase deploy --only firestore`.
4. Seed the content:
   ```bash
   cd tool && npm install firebase-admin
   GOOGLE_APPLICATION_CREDENTIALS=service-account.json node seed_firestore.js
   ```
   Add `--dry-run` to print the document counts without writing anything (currently 1,171 dishes, 199 drinks, 761 pantry items).

After seeding, the app reads Firestore first and falls back to the bundled JSON on any error.

**Adding content without an app update.** Add a document to `recipes` or `drinks` in the console and it appears in the app. Include these fields:
- `countryId`, `type` (`signature` or `community`), `title`
- `sortKey` (`0-<title>` for signature, `1-<title>` for community)
- `searchKeywords` (lowercase word prefixes)
- `hasVideo` and `youtubeVideoId`

Re-running the seeder computes these fields for you if you add the dish to the JSON files instead.

## Where things live

| Area | Files |
|---|---|
| Data contract | `docs/DATA_SCHEMA.md`, `tool/validate_data.py` |
| Content | `assets/data/{recipes,drinks,catalog,pantry}/<country>.json`, `videos.json`, `countries.json`, `trending.json` |
| UI strings (6 languages) | `localization/{en,fr,es,pt,pcm,hi}.json` |
| Repositories (paginated, no caps) | `lib/data/` — `local_`, `firestore_`, `hybrid_content_repository.dart` |
| State (Provider) | `lib/state/` — settings, planner, cook session (wall-clock timers), taste profile, library |
| Pluggable services | `lib/services/photo_check_service.dart` (vision placeholder), `nutrition_service.dart`, `analytics_service.dart` |
| Screens | `lib/screens/` — all 14 screens in the PRD |
| Firebase | `firestore.rules`, `firestore.indexes.json`, `firebase.json`, `tool/seed_firestore.js` |

## Content shipped

- **10 countries**, each with 5 Signature recipes and 2 Signature drinks. Every one has exact amounts, timed steps, "add X now" alerts, tips, per-ingredient nutrition and costs (UK/US/NG/GH), and translations into French, Spanish, Portuguese, Pidgin and Hindi.
- **1,000+ Community dishes and ~170 Community drinks** (100+ dishes per country), each with basic ingredients and steps. Timers are parsed from the step text.
- **761 Pantry Engine items**: 100+ each for Nigeria, Ghana, Jamaica, India and Morocco, and 20+ for each of the other five countries. Each has UK and US swaps, and most also have NG/GH swaps.
- **YouTube videos for 65 of the 70** Signature items, in `assets/data/videos.json`.

## Before launch — please review

- **Videos:** every ID came from a web search result. YouTube was unreachable from the build environment, so none of them has been played. Unavailable videos show the "Video unavailable. Follow steps below." fallback, but please spot-check them. No video was found for 5 items: `italy-espresso`, `italy-aperol-spritz-zero`, `japan-ramune`, `turkey-iskender-kebab`, `morocco-lamb-pastilla`.
- **Verified badge:** `verifiedBy` is `null` everywhere, so the app says *"Awaiting verification by a cook from …"*. No real cook has checked these recipes yet. Fill in `{name, from}` once one has.
- **Prices and nutrition** are static estimates, as the PRD asks for the MVP.
- **Photo Check** uses rule-based image statistics plus cooking progress. Implement `PhotoCheckService` to plug in a vision API.
- **"Yoruba / Pidgin"** ships as Nigerian Pidgin (`pcm`). To add Yoruba, add `localization/yo.json` and a line in `kLanguages`.
- **Signature images:** most signature items have no `imageUrl` yet. Cards use the YouTube thumbnail, or an illustrated card when there's no video. Add real photos via `imageUrl`.
- **Platforms:** only web builds were compiled and exercised in a browser in the build environment. Android and iOS have not been built (there was no SDK there). Camera, microphone and speech permissions are declared in `AndroidManifest.xml` and `Info.plist`, but do a device pass before release.
- **Timers:** they are anchored to the wall clock and persisted, so locking the screen or killing the app never resets them. There are no OS notifications while the app is backgrounded; alerts fire when you return.
