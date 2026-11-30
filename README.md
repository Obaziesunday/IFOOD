# IFOOD

**Cook the world, with ingredients near you.** A Flutter app for picking a country, planning a week of meals and cooking step by step with a chef-like assistant. A Diaspora Pantry Engine swaps foreign ingredients for ones from your local supermarket.

## What's new in v4.2 (editorial cream design)

This release is a UI/UX change only; features, flows and content are the same.

- **Design system** (tokens in `lib/core/design.dart`, theme in `lib/core/theme.dart`):
  - Cream background (#FFF9F0) with black text.
  - Bold serif headings in Playfair Display, bundled under the SIL OFL in `assets/fonts/`; Inter for body text.
  - Black pill tabs and buttons, a red "SAVED" pill and small red uppercase labels.
  - Pastel cards (peach, mint, butter, blush) and pale-green chips.
  - No gradients or shadows.
  - Dishes without a photo show a flat pastel tile.
- **Home** keeps its order and adds a cream search pill ("What would you like to cook?") with a grocery basket, plus For You / Discover / Saved pill tabs. For You Today is a "recipe of the day" hero with a SAVE pill, followed by large photo cards. Explore Countries and the feature cards are pastel collection cards.
- **Countries** appears as "Collections": one pastel card per country, with a row of its dishes.
- **Saved** is now "Your Recipe Box": a Saved Recipes count, cream rows showing servings, and "Browse by shelf".
- **Recipe page:**
  - A full-width image with the SAVE / SAVED pill.
  - A serif title, the country and Signature status in caps, then YIELD / TIME, the description and a tag pill.
  - An ingredients preview with "+ N more in cook mode".
  - A white "START COOKING" pill at the bottom.
  - All the earlier sections follow.
- **Grocery List** is "Your Grocery List": back, share, Edit (quantity and "I have this" controls), grouped by planned dish and expandable.
- **Bottom bar:** white, with black icons and the active tab in black. The same 7 tabs stay in the same order, with Ask AI 4th and inside the bar.

## What's new in v4.1 (dark Home, superseded by v4.2's cream design)

- **Home, dark navy, in this order:**
  1. Header: date, bell and Saved, "Good morning, [name] ✨", "What are we cooking today?" and the Ifee avatar.
  2. "Search dishes or countries...".
  3. Stats: Dishes Cooked, Countries Cooked (N of 195) and Streak.
  4. Continue Cooking: the live dish with its step, % progress and Resume. With no live dish it shows your last dish or a first pick.
  5. For You Today: horizontal cards with **Match %**.
  6. Explore Countries: three cuisine cards.
  7. Three blue cards: Fridge To Feast, Rescue My Dish and Eat On A Budget.
  8. Discover: "Discover a taste of the world" with Explore 195 Countries.
- **Match %** (`lib/services/match.dart`) is a fit score from your tastes and your fridge/pantry, bounded 50–99. Dishes with your saved allergens get no Match % and are never picked. It is not a rating.
- **One flat bottom bar on every screen:** Home, Countries, Chef, Ask AI, Allergies, Saved and Profile. The active tab is orange. Ask AI is a blue circle inside the bar. Nothing floats and there is no other Ask AI button.
- **Ask AI** is chat only. Its header reads "Ask IFOOD AI" / "Ask anything, get a recipe". Suggested dishes show a Match % and an Open button. "Cook this" or "start cooking" returns an **Open in Chef** button, which sends the dish to Chef. There are no steps, timers or Resume in chat, and the history is kept.
- **Chef** ("Your Personal Chef", "I cook with you, step by step") has four sections:
  - Cook Now: the live dish with Resume, or a dish sent from Ask AI.
  - Chef Mode: hands-free voice guidance plus auto timers.
  - My Recipes.
  - Chef Picks for Tonight: 3 picks.

  Chef is not a chat and never shows a NOT SAFE dish. Inside a recipe it shows one step at a time with a timer, Back and Next, and **Ask Chef while cooking**, which gives quick fixes such as "too salty" without leaving the step.
- **Allergies tab:** "Is this safe for you?", your saved allergies, and a check for any dish by name or photo (SAFE / CAUTION / NOT SAFE).
- **Saved tab:** every saved dish. The Planner opens from the bell and from Budget.

## What's new in v4.0

- **All 195 countries are live.** Nothing says "Coming Soon". Every country opens to a page with its flag, greeting, "X dishes", its **Signature dish** (with "Cook This Signature") and every dish in five tabs: Soups & Stews, Rice & Grains, Meat & Fish, Street Food, Desserts & Drinks. Empty tabs are hidden, and there are Veggie, Budget, Allergy-safe and Quick filters.
- **Every dish, no cap.** There are 5,648 dishes and drinks. Dishes live in `tool/dishes_src/` (the 10 launch countries in `<id>.json`, the other 185 in `world/<id>.json`, each with exactly one `"signature": true`). `python3 tool/build_dishes.py` writes them all into one file, `assets/data/dishes.json`. It also adds `language`, `dishCount`, `signatureDishId` and `signatureDishName` to `assets/data/countries.json`. Validate with `python3 tool/validate_world.py <batch.json>`. The curated Signature recipes of the 10 launch countries are unchanged.
- **Each dish** has a name, country, category tab, illustrated image (no grey boxes), ingredients and steps (each step's timer is read from its text), time, difficulty (Easy / Medium / Hard), cost (Budget / Medium, from per-kg / per-piece estimates), **Taste Trust Score**, allergy tags, a one-line description and whether it is the Signature dish. The Taste Trust Score is an honest completeness score (exact amounts, timed steps, tips, nutrition, prices, translations, video). It is not a rating from cooks.
- **Recipe page:** Cook This, Allergy Check and Save (plus Add to plan).
- **Search** looks through every dish and drink in all 195 countries, plus the countries themselves. Filter by country, category, allergy-safe, budget, veggie and quick.
- **Home, top to bottom:**
  - The date, with Saved and the bell.
  - "Good morning, [name]", "What do you want to cook today?" and Ifee waving.
  - One search bar with an "Ask IFOOD AI" button inside it.
  - One stats row: Dishes Cooked, Countries Cooked (N of 195) and Streak.
  - Sticky feature tabs that filter Home. The active tab is a blue pill; the others are dark grey.
  - A 2×2 grid of features, each with "Open →".
  - Continue Cooking, or Popular This Week if you haven't cooked yet.
  - Signature This Week.
  - Explore Countries, with "View All 195 →".
- **Bottom bar on every screen:** Home, Countries, a big blue **Ifee AI** button in the centre, Planner and Profile, all with labels. Pages open above it on a nested navigator; only Cook Mode and login cover it.
- **Ifee AI** keeps your chat history, which survives a reload. "New chat" clears it.
- **Fridge To Feast** shows Ifee's top 3 recipes first, each with "Uses X/Y of your ingredients".
- **Eat On A Budget:** enter a budget, currency and servings to get 3 meals under that budget, each with an ingredient-by-ingredient cost and "Total: £X / Budget: £Y". Dishes with your allergens are skipped. The full-week plan is still there.
- **Rescue My Dish** answers "What went wrong", gives the 3-step fix, and asks "Save it or Start again?".
- **Brand colours:** a deep blue gradient (#1E3A8A → #2563EB), white cards and a soft shadow.
- **Login:** Google and Apple sign-in are hidden until Firebase is connected, so there are no dead buttons. Email and Guest always work.

**Content honesty:** the 185 non-launch countries' dishes were written as recipes from general knowledge and have not been verified by cooks from those countries. Small cuisines have short lists because dishes we weren't sure of were left out rather than invented. Many recipes are short (3–4 steps). Please have cooks review them before launch.

## What's new in v3.0

- **All 195 countries** listed through a paginated, searchable, region-filtered screen (superseded by v4.0: every country is now live with its dishes).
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
flutter test                # 47 unit + content + widget tests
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
- **World countries:** country details are in `tool/world_meta/` and dishes in `tool/dishes_src/`. Run `python3 tool/build_world.py`, then `python3 tool/build_dishes.py`, after editing. To promote a country to fully curated, write its best dishes as full Signature recipes (see `docs/DATA_SCHEMA.md` §1) in `assets/data/recipes/<id>.json` and `assets/data/drinks/<id>.json`, and mark the country `"signature": true`.
- **Prices:** dishes without exact costs are priced from per-kg / per-piece estimates by supermarket aisle.
- **Platforms:** only web builds were compiled and exercised in a browser in the build environment. Android and iOS have not been built (there was no SDK there). Camera, microphone and speech permissions are declared in `AndroidManifest.xml` and `Info.plist`, but do a device pass before release.
- **Timers:** they are anchored to the wall clock and persisted, so locking the screen or killing the app never resets them. There are no OS notifications while the app is backgrounded; alerts fire when you return.
