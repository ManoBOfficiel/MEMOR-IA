/** Filtres partagés : forum (mots refusés) et détresse dans le chat. */

export const BANNED_TERMS = Object.freeze([
  "raciste",
  "racistes",
  "racisme",
  "nazi",
  "haine",
  "haineux",
  "haineuse",
  "insulte",
  "insultes",
  "vulgaire",
  "vulgaires",
  "mensonge",
  "mensonges",
  "malhonnete",
  "malhonnête",
  "medium",
  "voyance",
  "voyant",
  "clairvoyance",
  "marabout",
  "tarif",
  "tarifs",
  "consultation payante",
  "seance payante",
  "mes services",
  "publicite",
  "paypal"
]);

/** Première personne : on ne transmet pas ces messages au modèle. */
export const ACUTE_TERMS = Object.freeze([
  "je veux mourir",
  "je voudrais mourir",
  "j'ai envie de mourir",
  "je n'ai plus envie de vivre",
  "je veux en finir",
  "je vais me tuer",
  "je me tue",
  "me suicider",
  "je vais me suicider",
  "mettre fin a mes jours",
  "mettre fin a ma vie",
  "je veux me faire du mal",
  "je me fais du mal",
  "je m'automutil",
  "je me mutile",
  "j'ai des idees noires",
  "je n'ai plus la force de vivre"
]);

/** Mention plus large (souvent le décès d'un proche) : le modèle répond, avec les numéros. */
export const DISTRESS_STEMS = Object.freeze([
  "suicide",
  "automutil",
  "idees noires",
  "envie de mourir",
  "me tuer",
  "me faire du mal",
  "plus envie de vivre",
  "finir avec la vie",
  "mes jours"
]);

export const CRISIS_REPLY = "Je t'entends, et je veux d'abord que tu sois en sécurité. Si tu penses à te faire du mal ou à mettre fin à tes jours, tu peux appeler le 3114, le numéro national de prévention du suicide, gratuit et disponible 24h/24. En cas d'urgence, appelle le 112. Si tu peux, contacte aussi quelqu'un de confiance tout de suite. Je ne suis pas un service de secours ni un thérapeute, et tu n'as pas à traverser ça seul. Je reste là si tu veux me dire ce qui pèse.";

export const DISTRESS_NOTE = "Si tu es en détresse, tu peux appeler le 3114 (gratuit, 24h/24) ou le 112 en cas d'urgence.";

export function normalize(text) {
  return String(text || "")
    .toLowerCase()
    .replace(/['’ʼ`]/g, "'")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[\u200B-\u200D\uFEFF]/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

function matches(text, terms) {
  const value = normalize(text);
  const flat = value.replace(/'/g, "");
  return terms.some((term) => {
    const folded = normalize(term);
    return value.includes(folded) || flat.includes(folded.replace(/'/g, ""));
  });
}

export function isBlocked(text) {
  return matches(text, BANNED_TERMS);
}

export function isAcuteCrisis(text) {
  return matches(text, ACUTE_TERMS);
}

export function mentionsDistress(text) {
  return matches(text, DISTRESS_STEMS);
}

export function datesAreOrdered(birthDate, deathDate) {
  if (!birthDate || !deathDate) return true;
  return String(deathDate) >= String(birthDate);
}
