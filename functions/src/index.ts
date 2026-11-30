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
