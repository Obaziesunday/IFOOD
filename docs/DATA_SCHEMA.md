# IFOOD content data schema

All content ships as JSON under `assets/data/` (the offline fallback) and is uploaded
unchanged to Firestore by `tool/seed_firestore.js`. Lists are never capped: the app
paginates whatever is in the file / collection.

## Shared vocabularies

- **countryId**: `nigeria`, `ghana`, `jamaica`, `india`, `italy`, `japan`, `mexico`, `turkey`, `morocco`, `uk`
- **location** (where the user lives / shops): `uk`, `us`, `ng`, `gh`
- **language codes**: `en` (source text), `fr`, `es`, `pt`, `pcm` (Nigerian Pidgin), `hi` (Hindi, Devanagari script)
- **difficulty**: `beginner`, `intermediate`, `chef`
- **unit**: `g`, `kg`, `ml`, `l`, `tsp`, `tbsp`, `cup`, `piece`, `clove`, `bunch`, `pinch`, `can`, `slice`, `sprig`, `handful`, `to taste`
- **aisle**: `produce`, `meat`, `fish`, `spices`, `pantry`, `dairy`, `drinks`, `bakery`, `frozen`
- **category** (food): `main`, `soup`, `stew`, `rice`, `side`, `snack`, `street`, `breakfast`, `dessert`, `salad`, `bread`
- **tags** (lowercase, use only these): `spicy`, `vegetarian`, `vegan`, `quick`, `sweet`, `comfort`, `street-food`, `healthy`, `impressive`, `party`, `gluten-free`, `seafood`, `chicken`, `beef`, `goat`, `lamb`, `pork`, `fish`, `breakfast`, `dessert`, `soup`, `rice`, `grill`, `fried`, `baked`, `refreshing`, `hot-drink`, `cold-drink`, `caffeinated`, `dairy`, `festive`
  - `quick` = prep + cook ≤ 30 min. `vegetarian` = no meat/fish/seafood/stock from meat.

## 1. Signature recipes — `assets/data/recipes/<countryId>.json`

A JSON **array** of recipe objects:

```json
{
  "id": "nigeria-jollof-rice",
  "countryId": "nigeria",
  "title": "Jollof Rice",
  "slug": "jollof-rice",
  "emoji": "🍚",
  "imageUrl": "",
  "difficulty": "intermediate",
  "prepMin": 20,
  "cookMin": 55,
  "servings": 4,
  "story": "2–3 warm, human sentences on cultural origin.",
  "verifiedBy": null,
  "type": "signature",
  "category": "rice",
  "tags": ["spicy", "rice", "party", "gluten-free"],
  "spiceLevel": 3,
  "ingredients": [
    {
      "key": "scotch-bonnet",
      "name": "Scotch bonnet pepper",
      "amount": 2,
      "unit": "piece",
      "aisle": "produce",
      "pantryId": "nigeria-scotch-bonnet",
      "gPerCup": null,
      "optional": false,
      "nutrition": { "kcal": 8, "protein": 0.4, "carbs": 1.8, "fat": 0.1 },
      "cost": { "uk": 0.5, "us": 0.6, "ng": 200, "gh": 3 },
      "nameTranslations": { "fr": "Piment scotch bonnet", "es": "…", "pt": "…", "pcm": "Ata rodo", "hi": "…" }
    }
  ],
  "steps": [
    {
      "order": 1,
      "instruction": "Full beginner-friendly instruction.",
      "chefInstruction": "Short command, e.g. 'Blend peppers, tomatoes, onion. Reduce 15 min.'",
      "timerSec": 900,
      "tip": "One practical tip.",
      "alerts": [ { "atSec": 600, "message": "Add the thyme and curry powder now" } ],
      "videoTimestampSec": null,
      "translations": {
        "fr": { "instruction": "…", "chefInstruction": "…", "tip": "…", "alerts": ["…"] },
        "es": { … }, "pt": { … }, "pcm": { … }, "hi": { … }
      }
    }
  ],
  "nutrition": { "kcal": 520, "protein": 14, "carbs": 78, "fat": 16 },
  "translations": {
    "fr": { "title": "Riz Jollof", "storySummary": "One-sentence summary of the story." },
    "es": { … }, "pt": { … }, "pcm": { … }, "hi": { … }
  },
  "relatedRecipeIds": ["ghana-jollof-rice-ghana-style"]
}
```

Rules:
- `ingredients[].nutrition` and `ingredients[].cost` are for the **listed amount** (whole recipe), not per serving.
  `cost` currencies: uk = GBP, us = USD, ng = NGN, gh = GHS (static supermarket / market estimates).
- Top-level `nutrition` is **per serving** and should roughly equal the sum of ingredient nutrition ÷ servings.
- `gPerCup`: grams in one US cup, only for dry goods measured by weight that are commonly cup-measured (rice, beans, flour, sugar, garri, semolina…); otherwise `null`.
- `timerSec`: 0 when the step has no waiting/cooking time. `alerts[].atSec` is seconds **elapsed** into that step's timer and must be < timerSec.
- `alerts` translations: same order as `alerts`.
- 6–12 steps per signature recipe; exact amounts; no lorem ipsum; nothing invented about real people (`verifiedBy` stays `null`).
- Video fields are merged in from `assets/data/videos.json` (see §5) — do not add them here.

## 2. Signature drinks — `assets/data/drinks/<countryId>.json`

Array of drink objects: same shape as recipes except
- `id` like `nigeria-chapman`, `type: "signature"`, `category: "drink"`
- extra booleans `isHot`, `isAlcoholFree` (always `true` for launch content — give the non-alcoholic version)
- `difficulty`, `prepMin`, `cookMin`, `servings`, `story`, `ingredients`, `steps`, `nutrition`, `translations`, `tags` as above (tags use `hot-drink` / `cold-drink` etc.)

## 3. Extended catalog (Community recipes) — `assets/data/catalog/<countryId>.json`

```json
{
  "foods": [
    {
      "name": "Banga Soup",
      "aliases": ["Ofe Akwu", "palm nut soup"],
      "category": "soup",
      "tags": ["soup", "fish"],
      "spiceLevel": 2,
      "description": "One sentence.",
      "prepMin": 20, "cookMin": 45, "servings": 4,
      "ingredients": [ { "name": "Palm nut concentrate", "amount": 400, "unit": "g", "aisle": "pantry" } ],
      "steps": ["Short step text, mention times like 'simmer for 15 minutes' explicitly.", "…"],
      "kcalPerServing": 450
    }
  ],
  "drinks": [ { same fields, plus "isHot": false } ]
}
```
- At least **100 foods** and **15 drinks** per country, all real dishes from that country, no duplicates of the signature list.
- 4–10 ingredients and 3–6 steps each.

## 4. Diaspora Pantry Engine — `assets/data/pantry/<countryId>.json`

```json
[
  {
    "id": "nigeria-ugu-leaf",
    "name": "Ugu Leaf",
    "aliases": ["fluted pumpkin leaves", "ugwu"],
    "originCountry": "nigeria",
    "aisle": "produce",
    "nameTranslations": { "fr": "Feuille d'ugu", "es": "…", "pt": "…", "pcm": "Ugu", "hi": "…" },
    "whereToFindOriginal": { "uk": "African & Caribbean grocers (e.g. Peckham, Tottenham), frozen section", "us": "African grocery stores, frozen aisle" },
    "swaps": [
      { "location": "uk", "swapName": "Baby spinach", "shop": "Tesco", "aisle": "Fresh vegetables", "price": 1.20, "currency": "GBP", "authenticity": 90, "note": "Use spinach, cook 2 mins less" },
      { "location": "us", "swapName": "Collard greens", "shop": "Walmart", "aisle": "Produce", "price": 2.50, "currency": "USD", "authenticity": 85, "note": "…" },
      { "location": "ng", "swapName": "Ugu Leaf", "shop": "Local market", "aisle": "Vegetable stalls", "price": 500, "currency": "NGN", "authenticity": 100, "note": "Original, no swap needed", "isOriginal": true },
      { "location": "gh", "swapName": "…", "shop": "…", "aisle": "…", "price": 10, "currency": "GHS", "authenticity": 80, "note": "…" }
    ]
  }
]
```
- Every item has swaps for **uk** and **us** at minimum; add `ng`/`gh` where it makes sense. In the ingredient's own country use `isOriginal: true`, authenticity 100.
- Shops: UK = Tesco/Sainsbury's/Asda/Lidl; US = Walmart/Kroger/Target; NG = local market/Shoprite; GH = Makola market/Melcom/Shoprite. Prices are static estimates.
- Counts: **≥100** items for nigeria, ghana, jamaica, india, morocco; **≥20** for italy, japan, mexico, turkey, uk.

## 5. Videos — `assets/data/videos.json`

Object keyed by recipe/drink id:
```json
{
  "nigeria-jollof-rice": {
    "youtubeVideoId": "xxxxxxxxxxx",
    "youtubeUrl": "https://www.youtube.com/watch?v=xxxxxxxxxxx",
    "videoTitle": "…",
    "videoCreator": "…",
    "videoChannelUrl": "https://www.youtube.com/@…",
    "videoDurationSec": 600,
    "videoLanguage": "English",
    "chapters": [ { "label": "Prep", "sec": 0 } ]
  }
}
```
Missing key or empty `youtubeVideoId` ⇒ the app hides the video section entirely.

## Signature ids (fixed)

| Country | Recipes | Drinks |
|---|---|---|
| nigeria | jollof-rice, egusi-soup, suya, pepper-soup, ofada-rice-ayamase | chapman, zobo |
| ghana | jollof-rice-ghana-style, waakye, groundnut-stew, kelewele, banku-tilapia | sobolo, asana |
| jamaica | jerk-chicken, curry-goat, ackee-saltfish, rice-and-peas, oxtail | sorrel, ginger-beer |
| india | butter-chicken, biryani, chana-masala, palak-paneer, tandoori-chicken | mango-lassi, masala-chai |
| italy | spaghetti-carbonara, margherita-pizza, lasagna, risotto, tiramisu | espresso, aperol-spritz-zero |
| japan | tonkotsu-ramen, sushi-rolls, chicken-katsu-curry, gyoza, miso-soup | matcha-latte, ramune |
| mexico | birria-tacos, chicken-enchiladas, guacamole-chips, pozole, chiles-rellenos | horchata, agua-fresca |
| turkey | adana-kebab, lahmacun, menemen, baklava, iskender-kebab | turkish-coffee, ayran |
| morocco | chicken-tagine, couscous, harira-soup, lamb-pastilla, moroccan-salad | mint-tea, avocado-smoothie |
| uk | sunday-roast, full-english, fish-and-chips, shepherds-pie, chicken-tikka-masala | builders-tea, pimms-zero |

Full id = `<countryId>-<slug>`, e.g. `jamaica-ackee-saltfish`, `uk-pimms-zero`.

## 6. World countries (PRD v3.0)

All ~195 countries are in `assets/data/countries.json`. The original 10 have `"signature": true`
(fully curated Signature recipes); every country, curated or not, has its full dish list and one Signature dish.
Extra fields: `iso2`, `region`, `signature`, `searchKeywords` (added by the seeder).

Source for the non-signature countries lives in `tool/world_meta/<id>.json`:

```json
{
  "id": "france", "iso2": "FR", "name": "France", "adjective": "French",
  "greeting": "Bienvenue !", "greetingMeaning": "Welcome (French)",
  "measurementDefault": "grams", "primaryColor": "#0055A4", "secondaryColor": "#FFFFFF",
  "accentColor": "#EF4135", "heroEmoji": "🥖", "region": "Europe",
  "nameTranslations": { "fr": "France", "es": "Francia", "pt": "França", "pcm": "France", "hi": "फ़्रांस" }
}
```
Their dishes use the catalog format (§3) in `tool/dishes_src/world/<id>.json`: every real dish
of that country (no minimum, no cap), with exactly one food marked `"signature": true`. Validate
with `python3 tool/validate_world.py <batch.json>`, then run `python3 tool/build_dishes.py`, which
merges every country (the 10 launch countries come from `tool/dishes_src/<id>.json`) into
`assets/data/dishes.json` (fields as §3 plus `id`, `countryId`, `drink`, `difficulty`, `signature`)
and adds `language`, `dishCount`, `signatureDishId` and `signatureDishName` to `countries.json`.
