import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { ACUTE_TERMS, BANNED_TERMS, CRISIS_REPLY, DISTRESS_NOTE, DISTRESS_STEMS } from "../safety.js";

function quoted(source, name) {
  const match = source.match(new RegExp(`(?:export )?const ${name} = (?:Object\\.freeze\\()?\\[([\\s\\S]*?)\\]`));
  assert.ok(match, name);
  return [...match[1].matchAll(/"([^"]+)"/g)].map((item) => item[1]);
}

function literal(source, name) {
  const match = source.match(new RegExp(`(?:export )?const ${name} = "([^"]*)"`));
  assert.ok(match, name);
  return match[1];
}

const safety = readFileSync(new URL("../safety.js", import.meta.url), "utf8");
const edge = readFileSync(new URL("../supabase/functions/memoria-chat/index.ts", import.meta.url), "utf8");
const schema = readFileSync(new URL("../supabase/schema.sql", import.meta.url), "utf8");
const worker = readFileSync(new URL("../service-worker.js", import.meta.url), "utf8");
const html = readFileSync(new URL("../index.html", import.meta.url), "utf8");
const manifest = JSON.parse(readFileSync(new URL("../manifest.webmanifest", import.meta.url), "utf8"));

test("le serveur et le client partagent les mêmes garde-fous", () => {
  assert.deepEqual(quoted(edge, "ACUTE_TERMS"), ACUTE_TERMS);
  assert.deepEqual(quoted(edge, "DISTRESS_STEMS"), DISTRESS_STEMS);
  assert.equal(literal(edge, "CRISIS_REPLY"), CRISIS_REPLY);
  assert.equal(literal(edge, "DISTRESS_NOTE"), DISTRESS_NOTE);
  assert.match(edge, /3114/);
  assert.match(edge, /112/);
  assert.match(edge, /AI_API_KEY/);
  assert.doesNotMatch(edge, /sk-[A-Za-z0-9]{10,}/);
  const banned = schema.match(/banned_terms text\[\] := array\[([\s\S]*?)\];/);
  assert.ok(banned);
  const terms = [...banned[1].matchAll(/'([^']+)'/g)].map((item) => item[1]);
  assert.deepEqual(terms, [...BANNED_TERMS]);
  assert.match(schema, /enable row level security/);
  assert.match(schema, /terms_version = '2026-12-07'/);
  const migration = readFileSync(new URL("../supabase/migrations/20261207120000_permanent_moderation.sql", import.meta.url), "utf8");
  assert.match(migration, /create table if not exists public\.moderators/);
  assert.match(migration, /delete_my_account/);
  assert.match(migration, /Membre parti/);
  assert.match(migration, /guestbook_entries/);
  assert.doesNotMatch(migration, /pg_cron/);
  const next = readFileSync(new URL("../supabase/migrations/20261208010000_private_live_verified.sql", import.meta.url), "utf8");
  assert.match(next, /profiles add column if not exists is_verified/);
  assert.match(next, /create table if not exists public\.private_messages/);
  assert.match(next, /create table if not exists public\.live_sessions/);
  assert.match(next, /create table if not exists public\.live_reactions/);
  assert.match(next, /create table if not exists public\.live_comments/);
  assert.match(next, /live_reactions_one_like_idx/);
  assert.match(next, /069d1fb9-8a34-4237-a14f-ae1a44d1af45/);
  assert.match(next, /supabase_realtime/);
  assert.match(next, /'live_comment'/);
  assert.doesNotMatch(next, /pg_cron/);
  assert.match(schema, /private_messages/);
  assert.match(schema, /is_verified boolean not null default false/);
});

test("le cache du service worker couvre les fichiers servis", () => {
  assert.match(worker, /memoria-pwa-v9/);
  assert.doesNotMatch(worker, /memoria-pwa-v8/);
  assert.match(worker, /handel-hallelujah\.m4a/);
  assert.doesNotMatch(worker, /memoria-pwa-v1/);
  for (const file of ["index.html", "styles.css", "app.js", "config.js", "safety.js", "storage.js", "remote.js", "manifest.webmanifest"]) {
    assert.match(worker, new RegExp(file.replace(".", "\\.")));
  }
  assert.match(html, /lang="fr"/);
  assert.match(html, /app\.js/);
  assert.match(html, /manifest\.webmanifest/);
  assert.match(html, /aria-label="MBC – compte et partage"/);
  const app = readFileSync(new URL("../app.js", import.meta.url), "utf8");
  assert.match(app, /Partager l'application/);
  assert.match(app, /title: "MEMOR'IA"/);
  assert.match(app, /text: "Découvre MEMOR'IA"/);
  assert.match(app, /url: "https:\/\/manobofficiel\.github\.io\/MEMOR-IA\/"/);
  assert.match(app, /Lien copié/);
  assert.match(app, /Mode cinéma/);
  assert.match(app, /Quitter le mode cinéma/);
  assert.match(app, /handel-hallelujah\.m4a/);
  assert.match(app, /Malcolm Sargent/);
  assert.match(app, /Electrola EJ 39/);
  const cinema = readFileSync(new URL("../supabase/migrations/20261208030000_cinema.sql", import.meta.url), "utf8");
  assert.match(cinema, /create table if not exists public\.cinema_films/);
  assert.match(cinema, /youtube_id ~ '\^\[A-Za-z0-9_-\]\{11\}\$'/);
  assert.match(cinema, /'jesus', 'dieu', 'bible', 'temoignage'/);
  assert.match(cinema, /private\.is_admin\(\)/);
  assert.match(cinema, /on conflict \(youtube_id\) do nothing/);
  for (const id of ["FReVxyoucNU", "L0-8nUbfW5w", "wOJY7gRBkNU", "tPxYu0ZPsjs", "r4A91QVsUlI", "pYYIYRhlVoI"]) {
    assert.match(cinema, new RegExp(id));
    assert.match(app, new RegExp(id));
  }
  assert.match(schema, /cinema_films/);
  readFileSync(new URL("../assets/audio/handel-hallelujah.m4a", import.meta.url));
  for (const icon of manifest.icons) {
    assert.match(worker, new RegExp(icon.src.replace(".", "\\.")));
    readFileSync(new URL(`../${icon.src}`, import.meta.url));
  }
  assert.equal(quoted(safety, "BANNED_TERMS").length, BANNED_TERMS.length);
});
