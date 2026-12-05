/**
 * IFOOD vision — Firebase callable function used by Fridge To Feast and Rescue My Dish.
 *
 *   firebase functions:secrets:set ANTHROPIC_API_KEY
 *   cd functions && npm install && npm run deploy
 *
 * Request:  { mode: "fridge" | "rescue", imageBase64, mediaType, dish?, language? }
 * Response: fridge → { ingredients: [{ name, confidence }] }
 *           rescue → { diagnoses: [{ problem, confidence, evidence: string[] }] }
 * The app falls back to on-device detection (web) or manual ticking when this is not deployed.
 */
import Anthropic from "@anthropic-ai/sdk";
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { initializeApp, getApps } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";

if (!getApps().length) initializeApp();

const ANTHROPIC_API_KEY = defineSecret("ANTHROPIC_API_KEY");
const MODEL = "claude-opus-5-5";
const PROBLEMS = ["salty", "spicy", "watery", "thick", "burnt", "bland", "rice_hard", "dry"] as const;

const FRIDGE_SCHEMA = {
  type: "object",
  properties: {
    ingredients: {
      type: "array",
      items: {
        type: "object",
        properties: {
          name: { type: "string", description: "Common English ingredient name, singular, e.g. 'Tomato', 'Chicken', 'Scotch bonnet'" },
          confidence: { type: "number", description: "0 to 1: how sure you are this ingredient is visible" },
        },
        required: ["name", "confidence"],
        additionalProperties: false,
      },
    },
  },
  required: ["ingredients"],
  additionalProperties: false,
};

const RESCUE_SCHEMA = {
  type: "object",
  properties: {
    diagnoses: {
      type: "array",
      items: {
        type: "object",
        properties: {
          problem: { type: "string", enum: [...PROBLEMS] },
          confidence: { type: "number", description: "0 to 1" },
          evidence: { type: "array", items: { type: "string" }, description: "1-3 short visual observations from the photo" },
        },
        required: ["problem", "confidence", "evidence"],
        additionalProperties: false,
      },
    },
  },
  required: ["diagnoses"],
  additionalProperties: false,
};

const FRIDGE_PROMPT =
  "This is a photo of someone's fridge, pantry or kitchen counter. List every food ingredient you can actually see " +
  "(produce, meat, fish, dairy, eggs, jars, tins, spices, grains). Use common ingredient names a recipe would use. " +
  "Only include items that are visible; give a lower confidence when an item is partly hidden or the label is unreadable. " +
  "Do not list containers, appliances or drinks unless they are a cooking ingredient.";

const ALLERGENS = ["peanuts", "treeNuts", "dairy", "eggs", "gluten", "soy", "fish", "shellfish", "sesame", "mustard", "celery", "lupin", "sulphites"] as const;

const ALLERGY_SCHEMA = {
  type: "object",
  properties: {
    dish: { type: "string", description: "Most likely dish name" },
    dishConfidence: { type: "number", description: "0 to 1: how sure you are what the dish is" },
    ingredients: {
      type: "array",
      items: {
        type: "object",
        properties: {
          name: { type: "string" },
          confidence: { type: "string", enum: ["high", "medium", "low"] },
          contains: { type: "array", items: { type: "string", enum: [...ALLERGENS] } },
          mayContain: { type: "array", items: { type: "string", enum: [...ALLERGENS] } },
          note: { type: "string", description: "Where it is / why it may be hidden, e.g. 'in the sauce'" },
        },
        required: ["name", "confidence", "contains", "mayContain", "note"],
        additionalProperties: false,
      },
    },
  },
  required: ["dish", "dishConfidence", "ingredients"],
  additionalProperties: false,
};

const allergyPrompt = (dishName?: string, language?: string) =>
  (dishName ? `The user says the dish is: "${dishName}". ` : "") +
  "Identify the dish (from the photo if one is attached) and list ALL ingredients it typically or possibly contains, " +
  "including hidden ones (stock cubes, sauces, dressings, marinades, batters, garnishes, frying oil). Rate each: high = core " +
  "ingredient, medium = common, low = sometimes. For each, list the major allergens it contains and those it may contain. " +
  "Be cautious: when unsure, add it with low confidence rather than leave it out. If the photo is unclear, lower dishConfidence." +
  (language && language !== "en" ? ` Write ingredient names and notes in the language with code "${language}".` : "");

const rescuePrompt = (dish?: string, language?: string) =>
  `This is a photo of a pot or pan of food being cooked${dish ? ` (the dish is ${dish})` : ""}. ` +
  `Diagnose what has gone wrong. Allowed problems: ${PROBLEMS.join(", ")}. Rank your best guesses, most likely first ` +
  "(up to 4). Base each guess only on what is visible — colour, glossiness, liquid level, scorching, texture, " +
  "grain softness — and give 1-3 short evidence notes per guess. Saltiness, heat and blandness can't be seen directly: " +
  "only include them with low confidence if the photo gives a clue." +
  (language && language !== "en" ? ` Write the evidence notes in the language with code "${language}".` : "");

export const vision = onCall({ secrets: [ANTHROPIC_API_KEY], memory: "512MiB", timeoutSeconds: 120 }, async (req) => {
  if (!req.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  const { mode, imageBase64, mediaType, dish, dishName, language } = (req.data ?? {}) as Record<string, string | undefined>;
  const allergy = mode === "allergy";
  if (!["fridge", "rescue", "allergy"].includes(mode ?? "") || (!imageBase64 && !(allergy && dishName))) {
    throw new HttpsError("invalid-argument", "mode and an image (or, for allergy, a dish name) are required");
  }
  const media = (["image/jpeg", "image/png", "image/webp", "image/gif"] as const).find((m) => m === mediaType) ?? "image/jpeg";
  const client = new Anthropic({ apiKey: ANTHROPIC_API_KEY.value() });

  const response = await client.beta.messages.create({
    model: MODEL,
    max_tokens: 16000,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: {
      effort: "low",
      format: { type: "json_schema", schema: allergy ? ALLERGY_SCHEMA : mode === "fridge" ? FRIDGE_SCHEMA : RESCUE_SCHEMA },
    },
    messages: [
      {
        role: "user",
        content: [
          ...(imageBase64 ? [{ type: "image" as const, source: { type: "base64" as const, media_type: media, data: imageBase64 } }] : []),
          { type: "text", text: allergy ? allergyPrompt(dishName, language) : mode === "fridge" ? FRIDGE_PROMPT : rescuePrompt(dish, language) },
        ],
      },
    ],
  });

  if (response.stop_reason === "refusal") throw new HttpsError("failed-precondition", "The image could not be analysed.");
  const text = response.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("");
  try {
    return JSON.parse(text);
  } catch {
    throw new HttpsError("internal", "Unexpected response from the vision model.");
  }
});

/**
 * IFOOD AI chat. Request: { messages: [{role, content}], language?, location? } → { text }
 */
export const assistant = onCall({ secrets: [ANTHROPIC_API_KEY], timeoutSeconds: 60 }, async (req) => {
  if (!req.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  const { messages, language, location } = (req.data ?? {}) as {
    messages?: { role: string; content: string }[];
    language?: string;
    location?: string;
  };
  const history = (messages ?? [])
    .filter((m) => (m.role === "user" || m.role === "assistant") && typeof m.content === "string" && m.content.trim())
    .slice(-20)
    .map((m) => ({ role: m.role as "user" | "assistant", content: m.content.slice(0, 4000) }));
  if (!history.length || history[history.length - 1].role !== "user") {
    throw new HttpsError("invalid-argument", "messages must end with a user message");
  }
  const client = new Anthropic({ apiKey: ANTHROPIC_API_KEY.value() });
  const response = await client.beta.messages.create({
    model: MODEL,
    max_tokens: 2000,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: { effort: "low" },
    system:
      "You are Ifee, IFOOD's friendly baby-chef assistant. IFOOD helps people cook dishes from around the world with " +
      "ingredients they can buy locally. Answer cooking questions warmly and practically in under 120 words: " +
      "suggest dishes, give exact fixes for cooking problems (amounts and times), and suggest supermarket swaps. " +
      "Never give food-safety guarantees; remind people meat must be fully cooked when relevant." +
      (location ? ` The user shops in: ${location}.` : "") +
      (language && language !== "en" ? ` Reply in the language with code "${language}".` : ""),
    messages: history,
  });
  if (response.stop_reason === "refusal") return { text: "" };
  return { text: response.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("").trim() };
});

// ============================================================================ PRD v2.3

/**
 * F12 Grandma Mode — voice → structured recipe.
 * Request: { transcript?, audioPath?, language?, titleHint? }
 *   audioPath: a Firebase Storage path (voice_captures/<uid>/<id>.m4a|mp3|ogg|wav) — transcribed
 *   with Google Cloud Speech-to-Text v2 first (enable the Speech-to-Text API in the project).
 * Response: { title, countryId, ingredients[{name, amount, unit, isEstimated, originalPhrase}],
 *             steps[{order, instruction, timerSec, tip}], story, transcript }
 */
const GRANDMA_SCHEMA = {
  type: "object",
  properties: {
    title: { type: "string" },
    countryId: { type: "string", description: "Lowercase English country name with hyphens, e.g. 'nigeria', 'south-africa'; empty if unknown" },
    ingredients: {
      type: "array",
      items: {
        type: "object",
        properties: {
          name: { type: "string" },
          amount: { type: "number", description: "Never 0: estimate when the speaker is vague" },
          unit: { type: "string", description: "e.g. g, kg, cup, tbsp, tsp, cooking spoon, piece, clove, cube, tin, handful, pinch" },
          isEstimated: { type: "boolean", description: "true when the speaker did not give an exact amount" },
          originalPhrase: { type: "string", description: "The exact words used, e.g. 'small-small palm oil'" },
        },
        required: ["name", "amount", "unit", "isEstimated", "originalPhrase"],
        additionalProperties: false,
      },
    },
    steps: {
      type: "array",
      items: {
        type: "object",
        properties: {
          order: { type: "integer" },
          instruction: { type: "string" },
          timerSec: { type: "integer", description: "0 when the step has no time" },
          tip: { type: "string", description: "The speaker's advice for this step, or empty" },
        },
        required: ["order", "instruction", "timerSec", "tip"],
        additionalProperties: false,
      },
    },
    story: { type: "string", description: "Family memories / where the recipe comes from, in the speaker's words; empty if none" },
  },
  required: ["title", "countryId", "ingredients", "steps", "story"],
  additionalProperties: false,
};

const GRANDMA_PROMPT =
  "Below is a transcript of a family member (often a mother or grandmother) explaining how she cooks a dish, " +
  "recorded by voice. Turn it into a recipe a beginner can follow. Rules:\n" +
  "- Keep her dish name, her steps and her tips; don't add steps or ingredients she didn't mention.\n" +
  "- Every ingredient must have an amount. When she is vague, estimate a realistic home-cooking amount and set " +
  "isEstimated=true, keeping her exact words in originalPhrase. Example: \"small-small palm oil\" → amount 1, " +
  "unit \"cooking spoon\", isEstimated true, originalPhrase \"small-small palm oil\".\n" +
  "- Steps in order, one action each; timerSec when she gives a time (\"20 minutes\" → 1200).\n" +
  "- Put memories and where the dish comes from in story, not in steps.\n" +
  "- If the transcript is empty or not about cooking, return an empty title, empty ingredients and empty steps.";

async function transcribe(audioPath: string, language: string): Promise<string> {
  // Speech-to-Text v2 batch recognition handles long recordings (up to 30 min voice notes).
  // TODO(deploy): enable "Cloud Speech-to-Text API" and give the functions service account the
  // "Cloud Speech Client" role. Formats: m4a, mp3, ogg (opus), wav via auto decoding.
  const { v2 } = await import("@google-cloud/speech");
  const speech = new v2.SpeechClient();
  const project = process.env.GCLOUD_PROJECT ?? process.env.GOOGLE_CLOUD_PROJECT ?? "";
  const bucket = `${project}.appspot.com`;
  const uri = `gs://${process.env.STORAGE_BUCKET ?? bucket}/${audioPath}`;
  const lang = ({ en: "en-GB", fr: "fr-FR", es: "es-ES", pt: "pt-PT", hi: "hi-IN", pcm: "en-NG" } as Record<string, string>)[language] ?? "en-GB";
  const [op] = await speech.batchRecognize({
    recognizer: `projects/${project}/locations/global/recognizers/_`,
    config: { autoDecodingConfig: {}, languageCodes: [lang], model: "long" },
    files: [{ uri }],
    recognitionOutputConfig: { inlineResponseConfig: {} },
  });
  const [res] = await op.promise();
  const file = res.results?.[uri];
  return (file?.transcript?.results ?? [])
    .map((r) => r.alternatives?.[0]?.transcript ?? "")
    .join(" ")
    .trim();
}

export const grandma = onCall({ secrets: [ANTHROPIC_API_KEY], memory: "512MiB", timeoutSeconds: 540 }, async (req) => {
  if (!req.auth) throw new HttpsError("unauthenticated", "Sign in first.");
  const { transcript, audioPath, language, titleHint } = (req.data ?? {}) as Record<string, string | undefined>;
  if (audioPath && !audioPath.startsWith(`voice_captures/${req.auth.uid}/`)) {
    throw new HttpsError("permission-denied", "Not your recording.");
  }
  let text = (transcript ?? "").trim();
  if (!text && audioPath) text = await transcribe(audioPath, language ?? "en");
  // Silent audio: an empty recipe (the app explains), never an error.
  if (!text) return { title: titleHint ?? "", countryId: "", ingredients: [], steps: [], story: "", transcript: "" };

  const client = new Anthropic({ apiKey: ANTHROPIC_API_KEY.value() });
  const response = await client.beta.messages.create({
    model: MODEL,
    max_tokens: 16000,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: { effort: "low", format: { type: "json_schema", schema: GRANDMA_SCHEMA } },
    messages: [
      {
        role: "user",
        content:
          GRANDMA_PROMPT +
          (titleHint ? `\nThe family says the dish is: ${titleHint}.` : "") +
          (language && language !== "en" ? `\nWrite the recipe in the language with code "${language}".` : "") +
          `\n\n<transcript>\n${text.slice(0, 60000)}\n</transcript>`,
      },
    ],
  });
  if (response.stop_reason === "refusal") return { title: "", countryId: "", ingredients: [], steps: [], story: "", transcript: text };
  const out = response.content.flatMap((b) => (b.type === "text" ? [b.text] : [])).join("");
  try {
    return { ...JSON.parse(out), transcript: text };
  } catch {
    throw new HttpsError("internal", "Unexpected response from the model.");
  }
});

/**
 * F14 — fold each stock confirmation into store_inventory/{storeId}_{ingredientId}.
 * Status and "confirmed by N people" come only from real confirmations.
 */
export const onConfirmation = onDocumentCreated("confirmations/{id}", async (event) => {
  const c = event.data?.data();
  if (!c || !c.storeId || !c.ingredientId) return;
  const db = getFirestore();
  const ref = db.collection("store_inventory").doc(`${c.storeId}_${c.ingredientId}`);
  await db.runTransaction(async (tx) => {
    const prev = (await tx.get(ref)).data() ?? {};
    const now = new Date();
    const last = prev.lastConfirmedAt?.toDate?.() as Date | undefined;
    const fresh = last && now.getTime() - last.getTime() < 24 * 3600 * 1000;
    const inStock = c.kind === "price" ? (prev.inStock ?? true) : c.kind === "inStock";
    const same = c.kind === "price" || prev.inStock === inStock;
    tx.set(ref, {
      storeId: c.storeId,
      ingredientId: c.ingredientId,
      inStock,
      lastConfirmedAt: now,
      confirmCount: same && fresh ? (prev.confirmCount ?? 0) + 1 : 1,
      price: typeof c.price === "number" ? c.price : prev.price ?? null,
      currency: c.currency || prev.currency || "",
      priceHistory: typeof c.price === "number" ? [...(prev.priceHistory ?? []), { price: c.price, at: now.toISOString() }].slice(-30) : prev.priceHistory ?? [],
    });
  });
});

/**
 * F15 — recipe_truth_scores/{recipeId}: averages of the feedback sheet + telemetry from every cook.
 * The app shows "Cooks say:" once 10+ people have cooked a recipe.
 */
export const onCookSession = onDocumentCreated("cook_sessions/{id}", async (event) => {
  const s = event.data?.data();
  if (!s?.recipeId) return;
  const db = getFirestore();
  const ref = db.collection("recipe_truth_scores").doc(String(s.recipeId));
  await db.runTransaction(async (tx) => {
    const p = (await tx.get(ref)).data() ?? {};
    const n = (p.cooks ?? 0) + 1;
    const fb = s.feedback ?? {};
    const avg = (old: number | undefined, v: unknown) => (typeof v === "number" ? ((old ?? 0) * (n - 1) + v) / n : old ?? 0);
    const confusing: Record<string, number> = { ...(p.confusingSteps ?? {}) };
    const extended: Record<string, number> = { ...(p.timerExtensions ?? {}) };
    for (const e of (s.events ?? []) as { type: string; step: number; value?: number }[]) {
      if (e.type === "step_paused" && (e.value ?? 0) >= 120) confusing[e.step] = (confusing[e.step] ?? 0) + 1;
      if (e.type === "timer_extended") extended[e.step] = (extended[e.step] ?? 0) + 1;
    }
    const swaps: Record<string, number> = { ...(p.swaps ?? {}) };
    for (const w of (fb.swaps ?? []) as string[]) swaps[w] = (swaps[w] ?? 0) + 1;
    tx.set(ref, {
      cooks: n,
      spiceFeelAvg: avg(p.spiceFeelAvg, fb.spiceFeel),
      saltFeelAvg: avg(p.saltFeelAvg, fb.saltFeel),
      thickFeelAvg: avg(p.thickFeelAvg, fb.thickFeel),
      confusingSteps: confusing,
      timerExtensions: extended,
      swaps,
      topSwaps: Object.entries(swaps).sort((a, b) => b[1] - a[1]).slice(0, 3).map(([k]) => k),
      updatedAt: new Date(),
    });
  });
});
