// IFOOD Check My Allergies — AI dish scanner (Supabase Edge Function).
//
// Stage 1 (photo only):  { stage: 1, imageBase64, mediaType }
//   → dishGuess, confidence 0-100, visualClues, alternatives, ingredients for the guess.
// Stage 2 (photo + name): { stage: 2, imageBase64?, mediaType?, name, stage1Guess? }
//   → the SAME photo is rescanned with the name as context; ingredients come from the
//     dish_ingredients table when the dish is known, otherwise from Claude's food knowledge
//     plus what is visible. Confidence = nameMatch + visualMatch + ingredientMatch.
//
// Allergies are never judged from the photo: the app checks the returned INGREDIENTS.
// Needs the secret ANTHROPIC_API_KEY (Supabase → Edge Functions → Secrets).
import Anthropic from "npm:@anthropic-ai/sdk@1.13.0";
import { createClient } from "npm:@supabase/supabase-js@2.80.0";

const MODEL = "claude-opus-5-5";
const ALLERGENS = ["peanuts", "treeNuts", "dairy", "eggs", "gluten", "soy", "fish", "shellfish", "sesame", "mustard", "celery", "lupin", "sulphites"];
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

type DishRow = { dish_name: string; aliases: string[]; ingredients: string[]; common_allergens: string[]; hidden_allergens: string[]; visual_traits: string | null };

// ---- Look-alike guide (dish → how it looks), loaded once per instance.
let guide: string | null = null;
async function lookGuide(): Promise<string> {
  if (guide) return guide;
  const { data } = await db.from("dish_ingredients").select("dish_name, visual_traits").not("visual_traits", "is", null);
  guide = (data ?? []).map((r) => `- ${r.dish_name}: ${r.visual_traits}`).join("\n");
  return guide;
}

const norm = (s: string) => s.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9 ]+/g, " ").replace(/\s+/g, " ").trim();

// ---- Find a dish in the database by name (exact name/alias, then closest contained name).
async function findDish(name: string): Promise<DishRow | null> {
  const n = norm(name);
  if (!n) return null;
  const cols = "dish_name, aliases, ingredients, common_allergens, hidden_allergens, visual_traits";
  const exact = await db.from("dish_ingredients").select(cols).contains("search_names", [name.toLowerCase().trim()]).limit(1);
  if (exact.data?.length) return exact.data[0] as DishRow;
  const words = n.split(" ").filter((w) => w.length > 2 && !["soup", "stew", "rice", "with", "and", "the"].includes(w));
  const key = words.sort((a, b) => b.length - a.length)[0] ?? n;
  const like = await db.from("dish_ingredients").select(cols).ilike("dish_name", `%${key}%`).limit(40);
  const rows = (like.data ?? []) as DishRow[];
  if (!rows.length) return null;
  // Prefer names that contain every typed word, then the shortest (most generic) name.
  const all = rows.filter((r) => words.every((w) => norm(r.dish_name).includes(w)));
  const pool = all.length ? all : rows;
  pool.sort((a, b) => a.dish_name.length - b.dish_name.length);
  return pool[0];
}

const SYSTEM = (g: string) => `You are IFOOD's food-recognition expert. You identify dishes from photos with special expertise in West African, East African, Caribbean and South Asian food, as well as international dishes.

Look-alike guide — how these dishes actually look. Use it to avoid confusing them:
${g}

Key distinctions:
- Egusi = thick, grainy/curdled, green-brown with leafy greens and palm oil on top. Ogbono = smooth, dark, SLIMY/stretchy ("draw"). Efo riro = mostly dark leafy greens in red sauce. Okra = visible green okra pieces and seeds.
- Pepper soup = thin, watery red-brown broth with meat/fish, no swallow. Light soup = thin tomato broth served with fufu.
- Jollof = orange-red rice coloured throughout. Nigerian fried rice = yellow-green with diced vegetables. Biryani = mixed white/yellow/orange basmati grains with fried onions. Waakye = dark maroon rice and beans.
- Butter chicken = smooth bright orange creamy sauce. Tikka masala = charred chunks, thicker sauce with onion/pepper. Curry goat = bone-in goat, yellow-brown gravy, potatoes.
- Suya = skewered/sliced beef with dry reddish peanut spice crust plus raw onion and tomato. Jerk chicken = blackened, charred chicken.

Calibrate confidence honestly as the probability (0-100) that your answer is exactly right. Give 90+ only when the distinctive features are clearly visible. When look-alikes cannot be told apart from the photo, stay below 90 and list them as alternatives.
For ingredients, list everything the dish normally contains, including hidden ones (stock cubes, seasoning, crayfish, fish sauce, butter, cream, flour, frying oil, garnishes), and mark which ones you can actually see in the photo.`;

const ING_ITEM = {
  type: "object",
  properties: {
    name: { type: "string" },
    visible: { type: "boolean", description: "true if you can see it in the photo" },
    confidence: { type: "string", enum: ["high", "medium", "low"], description: "high = core ingredient, medium = common, low = sometimes" },
    contains: { type: "array", items: { type: "string", enum: ALLERGENS } },
    mayContain: { type: "array", items: { type: "string", enum: ALLERGENS } },
    note: { type: "string" },
  },
  required: ["name", "visible", "confidence", "contains", "mayContain", "note"],
  additionalProperties: false,
};

const STAGE1_SCHEMA = {
  type: "object",
  properties: {
    isFood: { type: "boolean" },
    dishGuess: { type: "string", description: "Most likely dish, common English name" },
    confidence: { type: "integer", description: "0-100, calibrated" },
    visualClues: {
      type: "object",
      properties: { colour: { type: "string" }, texture: { type: "string" }, container: { type: "string" }, garnish: { type: "string" } },
      required: ["colour", "texture", "container", "garnish"],
      additionalProperties: false,
    },
    alternatives: {
      type: "array",
      description: "Up to 3 other dishes it could be (look-alikes), most likely first",
      items: { type: "object", properties: { name: { type: "string" }, confidence: { type: "integer" } }, required: ["name", "confidence"], additionalProperties: false },
    },
    visibleIngredients: { type: "array", items: { type: "string" } },
    ingredients: { type: "array", items: ING_ITEM, description: "Full ingredient list of dishGuess" },
  },
  required: ["isFood", "dishGuess", "confidence", "visualClues", "alternatives", "visibleIngredients", "ingredients"],
  additionalProperties: false,
};

const STAGE2_SCHEMA = {
  type: "object",
  properties: {
    dish: { type: "string", description: "The dish the user named, as its proper common name (e.g. 'Egusi' → 'Egusi Soup')" },
    nameMatch: { type: "integer", description: "0-100: how certainly the name the user gave identifies one known dish" },
    visualMatch: { type: "integer", description: "0-100: how well the photo matches that dish (100 when no photo is given and nothing contradicts it)" },
    ingredientMatch: { type: "integer", description: "0-100: how consistent the visible ingredients are with the dish's ingredient list" },
    visibleIngredients: { type: "array", items: { type: "string" } },
    matchNote: { type: "string", description: "One short sentence, e.g. 'I can see palm oil, leafy greens and meat — this matches Egusi Soup.'" },
    extraVisible: { type: "array", items: ING_ITEM, description: "Visible extras that are not in the known list (e.g. boiled egg, prawns)" },
    ingredients: { type: "array", items: ING_ITEM, description: "Full ingredient list of the dish (when no known list was given)" },
  },
  required: ["dish", "nameMatch", "visualMatch", "ingredientMatch", "visibleIngredients", "matchNote", "extraVisible", "ingredients"],
  additionalProperties: false,
};

let client: Anthropic | null = null;

async function ask(schema: object, content: Anthropic.ContentBlockParam[]) {
  client ??= new Anthropic({ apiKey: Deno.env.get("ANTHROPIC_API_KEY") });
  const res = await client.messages.create({
    model: MODEL,
    max_tokens: 8000,
    system: [{ type: "text", text: SYSTEM(await lookGuide()), cache_control: { type: "ephemeral" } }],
    output_config: { effort: "low", format: { type: "json_schema", schema } },
    messages: [{ role: "user", content }],
  } as Anthropic.MessageCreateParamsNonStreaming);
  if (res.stop_reason === "refusal") throw new Error("refused");
  const text = res.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("");
  return JSON.parse(text);
}

const fromDb = (r: DishRow) => r.ingredients.map((name) => ({ name, visible: false, confidence: "high", contains: [], mayContain: [], note: "" }));

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (!Deno.env.get("ANTHROPIC_API_KEY")) return json({ error: "ai_not_configured" }, 503);
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const stage = Number(body.stage);
  const img = typeof body.imageBase64 === "string" && body.imageBase64.length > 100 ? body.imageBase64 : null;
  const media = ["image/jpeg", "image/png", "image/webp", "image/gif"].includes(String(body.mediaType)) ? String(body.mediaType) : "image/jpeg";
  const lang = typeof body.language === "string" ? body.language : "en";
  const langNote = lang !== "en" ? ` Write ingredient names and notes in the language with code "${lang}", but keep dish names in their usual form.` : "";
  const image: Anthropic.ContentBlockParam[] = img
    ? [{ type: "image", source: { type: "base64", media_type: media as "image/jpeg", data: img } }]
    : [];

  try {
    if (stage === 1) {
      if (!img) return json({ error: "photo_required" }, 400);
      const r = await ask(STAGE1_SCHEMA, [
        ...image,
        { type: "text", text: "Identify this dish from the photo alone. Describe the visual clues (colour, texture, container, garnish), give your calibrated confidence, up to 3 look-alike alternatives, the ingredients you can see, and the full ingredient list of your top guess." + langNote },
      ]);
      const known = r.isFood ? await findDish(r.dishGuess) : null;
      return json({
        ...r,
        confidence: Math.max(0, Math.min(100, Math.round(r.confidence))),
        dbDish: known?.dish_name ?? null,
        ingredients: known ? fromDb(known) : r.ingredients,
        hiddenAllergens: known?.hidden_allergens ?? [],
        ingredientSource: known ? "database" : "ai",
      });
    }

    if (stage === 2) {
      const name = String(body.name ?? "").trim().slice(0, 120);
      if (!name) return json({ error: "name_required" }, 400);
      const known = await findDish(name);
      const prompt =
        `The user says this food is called "${name}".` +
        (body.stage1Guess ? ` (A first look without the name guessed "${body.stage1Guess}".)` : "") +
        (known
          ? ` In IFOOD's database it is "${known.dish_name}" with these ingredients: ${known.ingredients.join(", ")}.` +
            (known.visual_traits ? ` It normally looks like this: ${known.visual_traits}` : "") +
            " Use that as the ingredient list (leave `ingredients` empty) and add any visible extras to `extraVisible`."
          : " It is not in IFOOD's database: give the standard full ingredient list for this dish from your food knowledge in `ingredients`, marking what is visible.") +
        (img
          ? " Look at the SAME photo again with this name in mind: does it match? Which of its ingredients can you see? Score nameMatch, visualMatch and ingredientMatch."
          : " There is no photo: score visualMatch 100 and ingredientMatch from how standard the recipe is.") +
        " Never answer 'unknown': the user's name is the dish." + langNote;
      const r = await ask(STAGE2_SCHEMA, [...image, { type: "text", text: prompt }]);
      const nameMatch = known ? 100 : Math.max(0, Math.min(100, r.nameMatch));
      const visualMatch = Math.max(0, Math.min(100, r.visualMatch));
      const ingredientMatch = Math.max(0, Math.min(100, r.ingredientMatch));
      const confidence = Math.round(img ? 0.5 * nameMatch + 0.3 * visualMatch + 0.2 * ingredientMatch : 0.7 * nameMatch + 0.3 * ingredientMatch);
      const ingredients = known ? [...fromDb(known), ...(r.extraVisible ?? [])] : r.ingredients;
      const seen = new Set<string>((r.visibleIngredients ?? []).map((s: string) => norm(s)));
      for (const i of ingredients) if (!i.visible && [...seen].some((v) => v && (norm(i.name).includes(v) || v.includes(norm(i.name))))) i.visible = true;
      return json({
        dish: known?.dish_name ?? r.dish ?? name,
        nameMatch, visualMatch, ingredientMatch, confidence,
        matchNote: r.matchNote,
        visibleIngredients: r.visibleIngredients,
        ingredients,
        hiddenAllergens: known?.hidden_allergens ?? [],
        ingredientSource: known ? "database" : "ai",
      });
    }
    return json({ error: "bad_stage" }, 400);
  } catch (e) {
    console.error(e);
    return json({ error: "scan_failed" }, 502);
  }
});
