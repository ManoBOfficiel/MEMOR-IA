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
});

test("le cache du service worker couvre les fichiers servis", () => {
  assert.match(worker, /memoria-pwa-v4/);
  assert.doesNotMatch(worker, /memoria-pwa-v1/);
  for (const file of ["index.html", "styles.css", "app.js", "config.js", "safety.js", "storage.js", "remote.js", "manifest.webmanifest"]) {
    assert.match(worker, new RegExp(file.replace(".", "\\.")));
  }
  assert.match(html, /lang="fr"/);
  assert.match(html, /app\.js/);
  assert.match(html, /manifest\.webmanifest/);
  for (const icon of manifest.icons) {
    assert.match(worker, new RegExp(icon.src.replace(".", "\\.")));
    readFileSync(new URL(`../${icon.src}`, import.meta.url));
  }
  assert.equal(quoted(safety, "BANNED_TERMS").length, BANNED_TERMS.length);
});
