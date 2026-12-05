#!/usr/bin/env node
/**
 * Uploads the bundled content (assets/data) to Firestore.
 *
 *   cd tool && npm install firebase-admin
 *   GOOGLE_APPLICATION_CREDENTIALS=service-account.json node seed_firestore.js [--dry-run]
 *
 * Re-running is safe (documents are overwritten by id). After seeding, add or edit
 * recipes, drinks, pantry items or YouTube ids directly in the Firestore console —
 * the app picks them up with no code change or app update.
 *
 * Derived fields written on every recipe/drink doc (needed by the app's queries):
 *   hasVideo, totalMin, sortKey, searchKeywords, kind, and the `quick` tag.
 */
const fs = require('fs');
const path = require('path');

const DATA = path.join(__dirname, '..', 'assets', 'data');
const DRY = process.argv.includes('--dry-run');
const read = (p, fb) => (fs.existsSync(path.join(DATA, p)) ? JSON.parse(fs.readFileSync(path.join(DATA, p), 'utf8')) : fb);

const DIACRITICS = { à: 'a', á: 'a', â: 'a', ä: 'a', ã: 'a', ç: 'c', è: 'e', é: 'e', ê: 'e', ë: 'e', ì: 'i', í: 'i', î: 'i', ï: 'i', ı: 'i', ñ: 'n', ò: 'o', ó: 'o', ô: 'o', ö: 'o', õ: 'o', ù: 'u', ú: 'u', û: 'u', ü: 'u', ş: 's', ğ: 'g', ẹ: 'e', ọ: 'o', ṣ: 's' };
// Mirrors lib/core/text_utils.dart normalize().
const normalize = (s) =>
  [...String(s).toLowerCase()].map((c) => DIACRITICS[c] || c).join('')
    .replace(/&/g, ' and ').replace(/[^a-z0-9ऀ-ॿ ]+/g, ' ').replace(/\s+/g, ' ').trim();
const slugify = (s) => normalize(s).replace(/ /g, '-');

/** Tokens + prefixes (3..15 chars) of title, aliases, translated titles and ingredient names. */
function keywords(r) {
  const words = new Set();
  const add = (text) => normalize(text).split(' ').filter(Boolean).forEach((w) => {
    for (let i = Math.min(3, w.length); i <= Math.min(15, w.length); i++) words.add(w.slice(0, i));
  });
  add(r.title);
  (r.aliases || []).forEach(add);
  Object.values(r.translations || {}).forEach((t) => add(t.title || ''));
  (r.ingredients || []).forEach((i) => add(i.name));
  (r.tags || []).forEach(add);
  add(r.category || '');
  return [...words];
}

const TIME_RE = /(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*(\d+(?:\.\d+)?))?\s*(hours?|hrs?|minutes?|mins?|seconds?|secs?)\b/i;
// Mirrors lib/data/catalog_mapper.dart parseTimerSec().
function parseTimerSec(text) {
  const m = TIME_RE.exec(text);
  if (!m) return 0;
  const u = m[3].toLowerCase();
  const sec = Math.round(parseFloat(m[1]) * (u.startsWith('h') ? 3600 : u.startsWith('s') ? 1 : 60));
  return sec > 0 && sec <= 48 * 3600 ? sec : 0;
}
const EMOJI = { soup: '🍲', stew: '🥘', rice: '🍚', side: '🥗', snack: '🥟', street: '🌮', breakfast: '🍳', dessert: '🍰', salad: '🥗', bread: '🫓', drink: '🥤' };

// Mirrors lib/data/catalog_mapper.dart communityFromCatalog().
function communityFromCatalog(countryId, e, drink) {
  const slug = slugify(e.name);
  const tags = new Set(e.tags || []);
  const total = (e.prepMin || 0) + (e.cookMin || 0);
  if (total > 0 && total <= 30) tags.add('quick');
  const category = drink ? 'drink' : e.category || 'main';
  return {
    id: e.id || `${countryId}-${drink ? 'cd' : 'c'}-${slug}`,
    countryId, title: e.name, slug,
    emoji: drink ? (e.isHot ? '☕' : '🥤') : EMOJI[category] || '🍛',
    difficulty: e.difficulty || 'beginner', prepMin: e.prepMin || 0, cookMin: e.cookMin || 0, servings: e.servings || 2,
    story: e.description || '', description: e.description || '', type: e.signature ? 'signature' : 'community', kind: drink ? 'drink' : 'food',
    category, tags: [...tags], aliases: e.aliases || [], spiceLevel: e.spiceLevel ?? (tags.has('spicy') ? 3 : 0),
    ingredients: (e.ingredients || []).map((i) => ({ ...i, key: slugify(i.name) })),
    steps: (e.steps || []).map((s, i) => ({ order: i + 1, instruction: s, chefInstruction: s, timerSec: parseTimerSec(s), tip: '' })),
    nutrition: { kcal: e.kcalPerServing || 0 }, isHot: !!e.isHot, isAlcoholFree: true, verifiedBy: null,
  };
}

function finalize(r, kind, videos) {
  const v = videos[r.id] || {};
  const doc = { ...r, kind, verifiedBy: r.verifiedBy ?? null };
  for (const k of ['youtubeVideoId', 'youtubeUrl', 'videoTitle', 'videoCreator', 'videoChannelUrl', 'videoDurationSec', 'videoLanguage', 'chapters']) {
    if (doc[k] === undefined) doc[k] = v[k] ?? (k === 'chapters' ? [] : k === 'videoDurationSec' ? null : '');
  }
  doc.hasVideo = !!(doc.youtubeVideoId && String(doc.youtubeVideoId).trim());
  doc.totalMin = (doc.prepMin || 0) + (doc.cookMin || 0);
  doc.tags = [...new Set([...(doc.tags || []), ...(doc.totalMin > 0 && doc.totalMin <= 30 ? ['quick'] : [])])];
  doc.sortKey = `${doc.type === 'signature' ? '0' : '1'}-${normalize(doc.title)}`;
  doc.searchKeywords = keywords(doc);
  doc.createdAt = new Date();
  return doc;
}

async function main() {
  const countries = read('countries.json', []);
  const videos = read('videos.json', {});
  const trending = read('trending.json', {});
  // Every dish of every country (assets/data/dishes.json, built by tool/build_dishes.py).
  const dishes = read('dishes.json', []);
  const writes = []; // [collection, id, data]
  for (const c of countries) {
    const ckw = new Set();
    [c.name, c.adjective, c.iso2 || '', ...Object.values(c.nameTranslations || {})].forEach((t) => normalize(t).split(' ').filter(Boolean).forEach((w) => { for (let i = Math.min(2, w.length); i <= w.length; i++) ckw.add(w.slice(0, i)); }));
    writes.push(['countries', c.id, { ...c, signature: !!c.signature, searchKeywords: [...ckw] }]);
    const sigTitles = new Set();
    for (const r of read(`recipes/${c.id}.json`, [])) { sigTitles.add(normalize(r.title)); writes.push(['recipes', r.id, finalize(r, 'food', videos)]); }
    for (const r of read(`drinks/${c.id}.json`, [])) { sigTitles.add(normalize(r.title)); writes.push(['drinks', r.id, finalize({ ...r, category: 'drink' }, 'drink', videos)]); }
    for (const p of read(`pantry/${c.id}.json`, [])) {
      const kw = new Set();
      [p.name, ...(p.aliases || []), ...Object.values(p.nameTranslations || {})].forEach((t) => normalize(t).split(' ').filter(Boolean).forEach((w) => { for (let i = Math.min(3, w.length); i <= w.length; i++) kw.add(w.slice(0, i)); }));
      writes.push(['pantry', p.id, { ...p, searchKeywords: [...kw] }]);
    }
  }
  for (const e of dishes) {
    const d = communityFromCatalog(e.countryId, e, e.drink);
    writes.push([e.drink ? 'drinks' : 'recipes', d.id, finalize(d, e.drink ? 'drink' : 'food', videos)]);
  }
  for (const [loc, t] of Object.entries(trending)) writes.push(['trending', loc, t]);
  // F14: 50 real shops (seedData: true). No stock or prices are seeded — those only come
  // from people's confirmations, so nothing is invented.
  for (const st of read('stores.json', [])) writes.push(['stores', st.id, { ...st, seedData: true, cityKey: String(st.city || '').toLowerCase() }]);
  // F14: ingredients collection (ids match store_inventory: <storeId>_<ingredientId>).
  const ingNames = new Set();
  for (const st of read('stores.json', [])) for (const c of st.carries || []) ingNames.add(c);
  for (const n of ingNames) writes.push(['ingredients', normalize(n).replace(/ /g, '-'), { name: n, seedData: true }]);

  const counts = writes.reduce((a, [col]) => ((a[col] = (a[col] || 0) + 1), a), {});
  console.log('Documents to write:', counts);
  if (DRY) return;

  const admin = require('firebase-admin');
  admin.initializeApp({ credential: admin.credential.applicationDefault() });
  const db = admin.firestore();
  for (let i = 0; i < writes.length; i += 400) {
    const batch = db.batch();
    for (const [col, id, data] of writes.slice(i, i + 400)) batch.set(db.collection(col).doc(id), data);
    await batch.commit();
    process.stdout.write(`\r${Math.min(i + 400, writes.length)}/${writes.length}`);
  }
  console.log('\nDone.');
}

main().catch((e) => { console.error(e); process.exit(1); });
