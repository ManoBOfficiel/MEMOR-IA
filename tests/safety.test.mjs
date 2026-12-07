import assert from "node:assert/strict";
import test from "node:test";
import { configStatus } from "../config.js";
import {
  ACUTE_TERMS,
  BANNED_TERMS,
  CRISIS_REPLY,
  DISTRESS_NOTE,
  DISTRESS_STEMS,
  datesAreOrdered,
  isAcuteCrisis,
  isBlocked,
  mentionsDistress
} from "../safety.js";

test("le filtre du forum reprend les mots déjà refusés", () => {
  assert.equal(isBlocked("Un message haineux"), true);
  assert.equal(isBlocked("MALHONNÊTE"), true);
  assert.equal(isBlocked("Je t'aime maman"), false);
  assert.equal(isBlocked("hommage"), false);
  assert.equal(isBlocked("Une publicité pour une voyance"), true);
  assert.equal(isBlocked("un signe dans le jardin"), false);
  assert.ok(BANNED_TERMS.includes("raciste"));
  assert.ok(BANNED_TERMS.includes("malhonnête"));
});

test("la détresse aiguë vise la première personne, pas le récit d'un décès", () => {
  assert.equal(isAcuteCrisis("Je veux mourir"), true);
  assert.equal(isAcuteCrisis("j’ai envie de mourir"), true);
  assert.equal(isAcuteCrisis("je vais me suicider"), true);
  assert.equal(isAcuteCrisis("Depuis son suicide, la maison est vide"), false);
  assert.equal(mentionsDistress("Depuis son suicide, la maison est vide"), true);
  assert.equal(isAcuteCrisis("Depuis sa mort, je me sens perdu"), false);
  assert.equal(mentionsDistress("Depuis sa mort, je me sens perdu"), false);
  assert.ok(CRISIS_REPLY.includes("3114"));
  assert.ok(CRISIS_REPLY.includes("112"));
  assert.ok(DISTRESS_NOTE.includes("3114"));
  assert.equal(ACUTE_TERMS.length > 0, true);
  assert.equal(DISTRESS_STEMS.includes("suicide"), true);
});

test("les dates de vie restent dans l'ordre", () => {
  assert.equal(datesAreOrdered("1940-01-02", "2020-05-01"), true);
  assert.equal(datesAreOrdered("2020-05-01", "1940-01-02"), false);
  assert.equal(datesAreOrdered("", "2020-05-01"), true);
  assert.equal(datesAreOrdered("1940-01-02", ""), true);
});

test("la configuration vide, invalide ou secrète est reconnue", () => {
  assert.equal(configStatus({ supabaseUrl: "", supabaseAnonKey: "" }), "empty");
  assert.equal(configStatus({ supabaseUrl: "https://abc.supabase.co", supabaseAnonKey: "" }), "invalid");
  assert.equal(configStatus({ supabaseUrl: "http://exemple.test", supabaseAnonKey: "x".repeat(30) }), "invalid");
  const header = Buffer.from(JSON.stringify({ alg: "HS256", typ: "JWT" })).toString("base64url");
  const service = Buffer.from(JSON.stringify({ role: "service_role" })).toString("base64url");
  const anon = Buffer.from(JSON.stringify({ role: "anon" })).toString("base64url");
  assert.equal(configStatus({
    supabaseUrl: "https://abc.supabase.co",
    supabaseAnonKey: `${header}.${service}.sig`
  }), "service_role");
  assert.equal(configStatus({
    supabaseUrl: "https://abc.supabase.co",
    supabaseAnonKey: `${header}.${anon}.signature-long`
  }), "ok");
  assert.equal(configStatus({
    supabaseUrl: "http://127.0.0.1:54321",
    supabaseAnonKey: "sb_publishable_exemple_1234567890"
  }), "ok");
  assert.equal(configStatus({
    supabaseUrl: "https://abc.supabase.co",
    supabaseAnonKey: "sb_secret_ne_pas_mettre_ici"
  }), "service_role");
});
