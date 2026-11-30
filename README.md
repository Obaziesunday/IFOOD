# IFOOD

**Cook the world, with ingredients near you.** A Flutter app for picking a country, planning a week of meals and cooking step by step with a chef-like assistant. A Diaspora Pantry Engine swaps foreign ingredients for ones from your local supermarket.

## What's new in v3.0

- **All 195 countries, Signature-only.** Every recipe in the app is a Signature recipe; there are no Community labels and no unchecked recipes. The 10 launch countries have their verified Signature recipes. The other 185 can be searched and opened, with their flag, greeting and default measurement, and show "Coming Soon — We're verifying recipes with cooks from [country]" with a Request Dish button and a "Be the first to add a recipe" button (submissions are reviewed before anything goes live). Countries are listed through a paginated, searchable, region-filtered screen. New countries, and new Signature recipes (`type: "signature"`), added in Firestore appear without a code change. Unverified draft dishes are kept out of the app in `tool/unverified_catalog/` until cooks verify them.
- **Fridge To Feast:** photograph your fridge and the AI detects the ingredients, showing each one as a chip with a confidence % that you keep or delete. You can also tick or type ingredients by hand; this is the fallback when you're offline. It shows recipes with a 70%+ match, sorted by match, with missing items, Pantry Swaps and a "Cook Now — No Shopping Needed" badge.
- **Eat On A Budget:** choose family size, shop (Tesco / Walmart / Local market) and budget. It builds a 7-day Lunch + Dinner plan grouped as "Buy Once, Cook 3 Times", with the total and per-meal cost, a priced shopping list and a zero-waste check. One tap puts it in the Planner.
- **Rescue My Dish:** a button on Home and a big button in Cook Mode. Covers 8 problems, or you can photograph the pot to get a best-guess diagnosis with a confidence %, the evidence behind it and the 3-step fix, plus "Is this right? Yes / No". Answering No shows the next guess and its fix. Each answer says whether the dish can be saved and gives a 3-step fix with amounts, the time it takes and what the dish should look like. "Back to cooking" keeps your step and timer.
- **Welcome / Login (Screen 0):** Google, Apple, Email or Guest. Guests can browse but must log in to save, plan, or use Fridge To Feast and Eat On A Budget.
- **Profile (Screen 20):** an editable photo, name, location and language. Shows your taste profile and stats (dishes cooked, countries cooked, money saved, dishes rescued), Taste Passport stamps, and tabs for Saved, Cooked, My Pantry, My Budget, My Requests and Settings (language, measurement, notifications), plus Log out.

## Design system & Ifee

- **Look:** clean, soft, calm. Background is a light blue (#A8C8E8) to white gradient with white cards (20px corners), a 24px hero card and 28px pills. Headings use Poppins Bold and body text uses Inter. Primary is a blue gradient (#4A7DFF → #6BA8E8), buttons and text are navy (#1A2A4A), and small labels are grey (#8A94A6) in small caps. Tokens live in `lib/core/design.dart` and the theme in `lib/core/theme.dart`. Country colours appear only as accents on country cards and pages.
- **Ifee:** the supplied 3D renders are in `assets/ifee/` and are shown through one component, `IfeeIcon(pose:)` in `lib/widgets/ifee_icon.dart`. The poses are waving, fridge, allergies, bowl and rescue, plus a face-only crop for the nav button. App icons for web, Android and iOS are generated from the waving render.
- **Home figures are real:** cooking score (from your ratings), Signature recipe count, dishes and countries cooked with their 7-day / 7-week bars, and "recipes need review" (cooked dishes you haven't rated yet).
- **IFOOD AI** (`lib/screens/ai_chat_screen.dart`) uses the `assistant` Cloud Function (Claude) when Firebase is connected. Otherwise it answers on the device from IFOOD's Signature recipes, Rescue fixes, Fridge matching and pantry swaps.

## Check My Allergies (Allergy Guard)

- **Setup:** choose from the 14 major allergens (UK/EU list), add custom allergies, and pick a severity of Mild, Severe or Anaphylaxis (EpiPen). Signed-in users' choices are saved in Profile > My Allergies; guests get one check without saving.
- **Check:** take a photo and/or type a dish name. The app shows the dish and its confidence, then predicts the ingredients (High / Medium / Low), including hidden ones such as stock cubes, dressings, sauces and batter. It cross-checks them against your allergies and gives one of three verdicts: SAFE TO EAT (green), CHECK CAREFULLY (amber) or NOT SAFE (red). Below the banner it groups findings into Danger / Hidden risk / Safe, with a "Why?" line and a Safe Swap.
- **Sources, best first:**
  1. An IFOOD recipe, which gives its exact ingredient list.
  2. Claude through the `vision` function (`mode: "allergy"`) when Firebase is connected.
  3. The dish knowledge base in `assets/data/allergy_dishes.json` (80 common dishes).
  4. The dish name itself.
  Without the cloud, photos are recognised on the device (MobileNet), and an uncertain photo never comes back green.
- **Rules (`lib/services/allergen_rules.dart`):** these map ingredients to the allergens they contain or may hide, with exceptions for look-alikes (coconut milk, peanut butter, butternut squash, crayfish, rice flour, buckwheat and others).
- **Safety:** the app never claims anything is "100% safe"; green means "looks safe based on typical recipe". For anaphylaxis, CHECK CAREFULLY becomes NOT SAFE, and the disclaimer appears on every result.
- **Integrations:**
  - Fridge To Feast flags red cards and has "Hide unsafe for me".
  - Rescue My Dish warns when a fix adds your allergen and suggests a safe alternative.
  - Eat On A Budget skips dishes containing your allergens.
  - Every recipe page has an Allergy Check button.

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
- **Login without Firebase:** the web preview has no account service connected. There, Email creates an account stored on that device only, and Google/Apple explain that they switch on once Firebase is connected (`flutterfire configure`, then enable the Google and Apple providers).
- **Photo AI:** there are two tiers, and the app uses the first one that is available.
  1. *Claude vision (best):* deploy `functions/` (Firebase callable `vision`, model `claude-opus-5-5`) with `firebase functions:secrets:set ANTHROPIC_API_KEY`, then `cd functions && npm install && npm run deploy`. It recognises any ingredient and writes evidence for each pot diagnosis.
  2. *On-device (web, offline once cached):* TensorFlow.js COCO-SSD plus MobileNet, bundled in `web/vision/` and loaded only when a photo is taken. It recognises common fruit, vegetables and some other foods, so users add anything it missed. Pot diagnosis on the device uses colour, gloss and texture analysis.
  When neither is available, Fridge To Feast falls back to manual ticking. Android and iOS builds use tier 1 or manual ticking; the on-device models are web-only.
- **Coming Soon countries:** country details are in `tool/world_meta/`; run `python3 tool/build_world.py` after editing. The unverified draft dishes in `tool/unverified_catalog/` are not shipped. To launch a country, have cooks verify its dishes, write them as full Signature recipes (see `docs/DATA_SCHEMA.md` §1), add `assets/data/recipes/<id>.json` and `assets/data/drinks/<id>.json`, and mark the country `"signature": true`.
- **Prices:** dishes without exact costs are priced from per-kg / per-piece estimates by supermarket aisle.
- **Platforms:** only web builds were compiled and exercised in a browser in the build environment. Android and iOS have not been built (there was no SDK there). Camera, microphone and speech permissions are declared in `AndroidManifest.xml` and `Info.plist`, but do a device pass before release.
- **Timers:** they are anchored to the wall clock and persisted, so locking the screen or killing the app never resets them. There are no OS notifications while the app is backgrounded; alerts fire when you return.
