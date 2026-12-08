// IFOOD Check My Allergies — fast dish scanner (Supabase Edge Function).
//
// mode "identify"    { imageBase64, mediaType }        → { isFood, dish, confidence, alternatives, clues,
//                                                          + ingredients when confidence ≥ 90 }
// mode "ingredients" { name, imageBase64?, mediaType? } → { dish, ingredients, source, visualMatch? }
// mode "photo_quality" { imageBase64, mediaType, dish? } → { professional, failed: [rule numbers], note }
//                      (the IFOOD photo rules for dish photos people upload)
//
// Speed: identification uses Claude's fastest model with a tiny answer (name + confidence only).
// Ingredients come from the dish_ingredients table; only dishes that are not there are written
// by the AI — once — and saved so the next person gets them instantly.
// Allergies are never judged from the photo: the app checks the ingredient list.
// Needs the secret ANTHROPIC_API_KEY (Supabase → Edge Functions → Secrets).
import Anthropic from "npm:@anthropic-ai/sdk@1.13.0";
import { createClient } from "npm:@supabase/supabase-js@2.80.0";

const FAST_MODEL = "claude-haiku-5-5";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

type DishRow = { dish_name: string; ingredients: string[]; visual_traits: string | null };
const COLS = "dish_name, ingredients, visual_traits";

const norm = (s: string) => s.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^a-z0-9 ]+/g, " ").replace(/\s+/g, " ").trim();

async function findDish(name: string): Promise<DishRow | null> {
  const n = norm(name);
  if (!n) return null;
  const exact = await db.from("dish_ingredients").select(COLS).contains("search_names", [name.toLowerCase().trim()]).limit(1);
  if (exact.error) throw new Error("lookup: " + exact.error.message);
  if (exact.data?.length) return exact.data[0] as DishRow;
  const words = n.split(" ").filter((w) => w.length > 2 && !["soup", "stew", "rice", "with", "and", "the"].includes(w));
  const key = [...words].sort((a, b) => b.length - a.length)[0] ?? n;
  const like = await db.from("dish_ingredients").select(COLS).ilike("dish_name", `%${key}%`).limit(40);
  const rows = (like.data ?? []) as DishRow[];
  if (!rows.length) return null;
  const all = rows.filter((r) => words.every((w) => norm(r.dish_name).includes(w)));
  if (!all.length) return null; // a partial word match is not the same dish
  all.sort((a, b) => a.dish_name.length - b.dish_name.length);
  return all[0];
}

// Short look-alike guide (kept small so the fast model answers quickly).
const GUIDE = `Look-alikes — do not confuse:
- Egusi soup: thick, grainy/curdled, green-brown, leafy greens, palm oil on top. Ogbono: smooth, dark, slimy/stretchy. Efo riro: mostly dark leafy greens in red sauce. Okra soup: visible green okra pieces.
- Pepper soup: thin watery red-brown broth with meat/fish. Light soup: thin tomato broth with fufu.
- Jollof rice: orange-red rice coloured throughout. Nigerian fried rice: yellow-green with diced veg. Biryani: mixed white/yellow/orange basmati, fried onions. Waakye: dark maroon rice and beans.
- Butter chicken: smooth bright orange creamy sauce. Tikka masala: charred chunks, thicker sauce. Curry goat: bone-in goat, yellow-brown gravy, potatoes.
- Suya: beef strips/skewers with dry reddish peanut spice crust, raw onion. Jerk chicken: blackened charred chicken.
- Spaghetti carbonara: pale creamy-yellow coating, no tomato, bacon/guanciale bits, black pepper. Bolognese: brown-red meat sauce. Stir fry: vegetables/meat tossed in a wok, glossy brown sauce, usually with rice or Asian noodles — NOT Italian pasta.`;

const ID_SCHEMA = {
  type: "object",
  properties: {
    isFood: { type: "boolean" },
    dish: { type: "string", description: "Most likely dish, common English name" },
    confidence: { type: "integer", description: "0-100, calibrated probability the dish name is exactly right" },
    alternatives: { type: "array", items: { type: "string" }, description: "Up to 3 look-alike dishes" },
    clues: { type: "string", description: "Colour, texture, container, garnish in under 15 words" },
  },
  required: ["isFood", "dish", "confidence", "alternatives", "clues"],
  additionalProperties: false,
};

const ING_SCHEMA = {
  type: "object",
  properties: {
    dish: { type: "string", description: "Proper common name of the dish" },
    isRealDish: { type: "boolean", description: "false if this is not a known dish or food" },
    ingredients: { type: "array", items: { type: "string" }, description: "Standard ingredients, including hidden ones (stock cubes, sauces, butter, flour, garnish)" },
  },
  required: ["dish", "isRealDish", "ingredients"],
  additionalProperties: false,
};

const MATCH_SCHEMA = {
  type: "object",
  properties: { visualMatch: { type: "integer", description: "0-100 how well the photo matches the dish" }, note: { type: "string" } },
  required: ["visualMatch", "note"],
  additionalProperties: false,
};

const QUALITY_SCHEMA = {
  type: "object",
  properties: {
    professional: { type: "boolean" },
    failed: { type: "array", items: { type: "integer" } },
    note: { type: "string" },
  },
  required: ["professional", "failed", "note"],
  additionalProperties: false,
};
const QUALITY_RULES = `IFOOD photo rules for dish photos. A photo FAILS a rule when:
2 it is blurry or out of focus;
3 any person, face, hand or arm is visible;
4 it shows a kitchen, stove, floor, street, market, a pot on the ground or food being cooked instead of a plated dish;
5 lighting is dark, yellow/orange indoor light or harsh camera flash;
6 there is a watermark, caption, logo, menu or other text;
7 it is not the named dish (only when a dish name is given), or not food at all.
Professional = passes every rule and looks like an editorial food-magazine photo of a plated dish.`;

let client: Anthropic | null = null;
async function ask(schema: object, content: Anthropic.ContentBlockParam[], maxTokens: number) {
  client ??= new Anthropic({ apiKey: Deno.env.get("ANTHROPIC_API_KEY"), timeout: 9000, maxRetries: 0 });
  const res = await client.messages.create({
    model: FAST_MODEL,
    max_tokens: maxTokens,
    output_config: { effort: "low", format: { type: "json_schema", schema } },
    messages: [{ role: "user", content }],
  } as Anthropic.MessageCreateParamsNonStreaming);
  if (res.stop_reason === "refusal") throw new Error("refused");
  return JSON.parse(res.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join(""));
}

// Ingredients for a dish NAME: database first; otherwise the AI writes them once and they are saved.
async function ingredientsFor(name: string): Promise<{ dish: string; ingredients: string[]; source: string } | null> {
  const known = await findDish(name);
  if (known) return { dish: known.dish_name, ingredients: known.ingredients, source: "database" };
  if (!Deno.env.get("ANTHROPIC_API_KEY")) return null;
  const r = await ask(ING_SCHEMA, [{ type: "text", text: `Give the standard ingredient list of the dish "${name}" as it is usually cooked. Use common English ingredient names. Include hidden ingredients (stock cubes, seasoning, sauces, fats, flour, garnishes).` }], 1500);
  if (!r.isRealDish || (r.ingredients ?? []).length < 2) return { dish: name, ingredients: r.ingredients ?? [], source: "ai" };
  const dish = String(r.dish || name).trim();
  // Save for next time (ignore a race with another user saving the same dish).
  await db.from("dish_ingredients").upsert({ dish_name: dish, aliases: norm(name) !== norm(dish) ? [name] : [], ingredients: r.ingredients, source: "ai" }, { onConflict: "dish_name", ignoreDuplicates: true });
  return { dish, ingredients: r.ingredients, source: "ai" };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const mode = String(body.mode ?? "");
  const img = typeof body.imageBase64 === "string" && body.imageBase64.length > 100 ? body.imageBase64 : null;
  const media = ["image/jpeg", "image/png", "image/webp", "image/gif"].includes(String(body.mediaType)) ? String(body.mediaType) : "image/jpeg";
  const image: Anthropic.ContentBlockParam[] = img ? [{ type: "image", source: { type: "base64", media_type: media as "image/jpeg", data: img } }] : [];
  const hasAi = !!Deno.env.get("ANTHROPIC_API_KEY");

  try {
    if (mode === "ingredients") {
      const name = String(body.name ?? "").trim().slice(0, 120);
      if (!name) return json({ error: "name_required" }, 400);
      // Name lookup and (optional) photo check run at the same time.
      const [ing, match] = await Promise.all([
        ingredientsFor(name),
        img && hasAi
          ? ask(MATCH_SCHEMA, [...image, { type: "text", text: `Does this photo show "${name}"? Score visualMatch 0-100 and give a one-sentence note on what you see.` }], 400).catch(() => null)
          : Promise.resolve(null),
      ]);
      if (!ing) return json({ error: "ai_not_configured", dish: name, ingredients: [] }, 503);
      return json({ ...ing, visualMatch: match?.visualMatch ?? null, matchNote: match?.note ?? "" });
    }

    if (mode === "identify") {
      if (!hasAi) return json({ error: "ai_not_configured" }, 503);
      if (!img) return json({ error: "photo_required" }, 400);
      const r = await ask(ID_SCHEMA, [...image, { type: "text", text: `${GUIDE}\n\nWhat dish is in this photo? Answer with one dish name, a calibrated confidence (90+ only when the distinctive features are clearly visible), up to 3 look-alike alternatives and a few visual clues.` }], 600);
      const confidence = Math.max(0, Math.min(100, Math.round(r.confidence)));
      const out: Record<string, unknown> = { ...r, confidence };
      if (r.isFood && confidence >= 90) {
        const ing = await ingredientsFor(r.dish);
        if (ing) Object.assign(out, { dish: ing.dish, ingredients: ing.ingredients, source: ing.source });
      }
      return json(out);
    }
    if (mode === "photo_quality") {
      if (!hasAi) return json({ error: "ai_not_configured" }, 503);
      if (!img) return json({ error: "photo_required" }, 400);
      const dish = String(body.dish ?? "").trim().slice(0, 120);
      const r = await ask(QUALITY_SCHEMA, [...image, { type: "text", text: `${QUALITY_RULES}\n\n${dish ? `Named dish: "${dish}".` : "No dish name given."}\nCheck this photo. List the numbers of the rules it fails.` }], 300);
      return json(r);
    }
    return json({ error: "bad_mode" }, 400);
  } catch (e) {
    console.error(e);
    return json({ error: "scan_failed", detail: String((e as Error)?.message ?? e).slice(0, 200) }, 502);
  }
});
