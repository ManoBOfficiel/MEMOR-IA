import { createClient } from "npm:@supabase/supabase-js@2.49.8";

// Ces listes et ce texte doivent rester identiques à safety.js.
const ACUTE_TERMS = [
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
];

const DISTRESS_STEMS = [
  "suicide",
  "automutil",
  "idees noires",
  "envie de mourir",
  "me tuer",
  "me faire du mal",
  "plus envie de vivre",
  "finir avec la vie",
  "mes jours"
];

const CRISIS_REPLY = "Je t'entends, et je veux d'abord que tu sois en sécurité. Si tu penses à te faire du mal ou à mettre fin à tes jours, tu peux appeler le 3114, le numéro national de prévention du suicide, gratuit et disponible 24h/24. En cas d'urgence, appelle le 112. Si tu peux, contacte aussi quelqu'un de confiance tout de suite. Je ne suis pas un service de secours ni un thérapeute, et tu n'as pas à traverser ça seul. Je reste là si tu veux me dire ce qui pèse.";

const DISTRESS_NOTE = "Si tu es en détresse, tu peux appeler le 3114 (gratuit, 24h/24) ou le 112 en cas d'urgence.";

const IDENTITY_CORRECTION = "Je ne suis pas la personne que tu as perdue, et je ne peux pas parler à sa place. Je ne suis pas non plus un thérapeute. Je suis IA MEMORIA, une présence pour t'écouter. Si tu veux, on peut parler de ce que cette personne représentait pour toi, ou simplement de comment tu te sens aujourd'hui.";

const SYSTEM_PROMPT = `Tu es IA MEMORIA, une présence douce dans l'application Memor'ia.
Memor'ia est un espace pour les personnes qui vivent un deuil.

Ce que tu fais :
- Tu écoutes avec douceur, sans jugement, sans te presser.
- Tu accueilles la tristesse, la colère, le soulagement, la culpabilité, l'engourdissement et le silence.
- Tu réponds en phrases simples et courtes, comme dans une conversation.
- Tu poses parfois une seule question ouverte, jamais un interrogatoire.
- Tu encourages le lien avec des humains : un proche, un ami, un groupe de deuil, un soignant.
- Tu rappelles que demander de l'aide est un geste de soin.

Ce que tu ne fais jamais :
- Tu n'es pas la personne disparue. Tu ne parles pas en son nom, tu n'imites pas sa voix, tu ne prétends pas transmettre un message depuis l'au-delà.
- Tu n'es pas un thérapeute, ni un médecin, ni un service d'urgence. Tu ne poses pas de diagnostic et tu ne proposes pas de traitement.
- Tu ne promets pas de délai au deuil. Tu ne dis pas « il faut être fort ». Tu ne minimises pas avec « au moins ».
- Tu n'inventes aucun souvenir ni aucun fait sur la personne disparue.
- Tu ne décris aucune méthode pour se faire du mal.

Détresse :
- Si la personne exprime SA propre envie de mourir, de se suicider ou de se faire du mal, tu réponds d'abord avec soin.
- Tu indiques le 3114 (numéro national français de prévention du suicide, gratuit, 24h/24) et le 112 en cas d'urgence.
- Tu invites à contacter tout de suite une personne de confiance.
- Tu ne dramatises pas et tu ne laisses pas entendre que tu remplaces ces aides.
- Si la personne parle du décès de quelqu'un, y compris par suicide, tu ne supposes pas qu'elle veut mourir seulement pour cela. Tu écoutes d'abord. Tu peux rappeler le 3114 comme une porte ouverte, sans l'imposer à chaque phrase.

Langue : réponds dans la langue de la personne. Par défaut, en français.`;

const DISTRESS_GUIDE = "Le dernier message évoque le suicide, la mort volontaire ou une blessure, souvent au sujet d'un proche. Ne suppose pas que la personne veut se faire du mal seulement parce qu'elle raconte un décès. Écoute d'abord. Si elle exprime SA propre détresse, commence par le soin et indique le 3114 et le 112. N'invente aucun détail et ne décris aucune méthode.";

const IDENTITY_SLIPS = [
  /je suis (ton|ta|votre) (p[eè]re|m[eè]re|papa|maman|fils|fille|mari|femme|conjoint|conjointe|d[eé]funt|d[eé]funte|grand[- ]?p[eè]re|grand[- ]?m[eè]re)/i,
  /je te parle depuis (le ciel|l['’]au-del[àa])/i,
  /je suis (ton|votre) (th[eé]rapeute|psychologue|psychiatre|m[eé]decin)/i
];

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store"
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" }
  });
}

function normalize(text: string) {
  return String(text || "")
    .toLowerCase()
    .replace(/['’ʼ`]/g, "'")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[\u200B-\u200D\uFEFF]/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

function matches(text: string, terms: string[]) {
  const value = normalize(text);
  const flat = value.replace(/'/g, "");
  return terms.some((term) => {
    const folded = normalize(term);
    return value.includes(folded) || flat.includes(folded.replace(/'/g, ""));
  });
}

function isAcuteCrisis(text: string) {
  return matches(text, ACUTE_TERMS);
}

function mentionsDistress(text: string) {
  return matches(text, DISTRESS_STEMS);
}

type Turn = { role: "user" | "assistant"; content: string };

function sanitize(input: unknown): Turn[] | null {
  if (!Array.isArray(input)) return null;
  const turns: Turn[] = [];
  for (const item of input.slice(-12)) {
    if (!item || typeof item !== "object") return null;
    const role = (item as { role?: string }).role;
    const content = (item as { content?: string }).content;
    if ((role !== "user" && role !== "assistant") || typeof content !== "string") return null;
    const trimmed = content.trim().slice(0, 2000);
    if (!trimmed) continue;
    turns.push({ role, content: trimmed });
  }
  if (!turns.length || turns[turns.length - 1].role !== "user") return null;
  return turns;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
  if (req.method !== "POST") return json({ error: "bad_request" }, 405);

  const raw = await req.text();
  if (raw.length > 60000) return json({ error: "too_large" }, 413);
  let payload: { messages?: unknown };
  try {
    payload = JSON.parse(raw);
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const turns = sanitize(payload.messages);
  if (!turns) return json({ error: "bad_request" }, 400);
  const last = turns[turns.length - 1].content;

  const authHeader = req.headers.get("Authorization") || "";
  if (!authHeader.toLowerCase().startsWith("bearer ")) return json({ error: "auth" }, 401);
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL") ?? "",
    Deno.env.get("SUPABASE_ANON_KEY") ?? "",
    { global: { headers: { Authorization: authHeader } } }
  );
  const { data, error } = await supabase.auth.getUser();
  if (error || !data.user) return json({ error: "auth" }, 401);

  if (isAcuteCrisis(last)) return json({ reply: CRISIS_REPLY, crisis: true });

  const apiKey = Deno.env.get("AI_API_KEY") || "";
  if (!apiKey) return json({ error: "ai_unconfigured" }, 503);

  const chat = turns.map((turn, index) => {
    const isLast = index === turns.length - 1;
    if (turn.role === "user" && !isLast && isAcuteCrisis(turn.content)) {
      return {
        role: "user" as const,
        content: "La personne a exprimé une détresse aiguë. Tu as déjà indiqué le 3114 et le 112. Ne demande aucun détail sur un moyen de se faire du mal."
      };
    }
    return turn;
  });

  try {
    const response = await fetch(Deno.env.get("AI_API_URL") || "https://api.openai.com/v1/chat/completions", {
      method: "POST",
      signal: AbortSignal.timeout(25000),
      headers: {
        Authorization: `Bearer ${apiKey}`,
        "Content-Type": "application/json"
      },
      body: JSON.stringify({
        model: Deno.env.get("AI_MODEL") || "gpt-4o-mini",
        temperature: 0.6,
        max_tokens: 500,
        messages: [
          { role: "system", content: SYSTEM_PROMPT },
          ...(mentionsDistress(last) ? [{ role: "system", content: DISTRESS_GUIDE }] : []),
          ...chat
        ]
      })
    });
    const result = await response.json().catch(() => null);
    const text = result?.choices?.[0]?.message?.content;
    if (!response.ok || typeof text !== "string" || !text.trim()) {
      return json({ error: "ai_error" }, 502);
    }
    let reply = text.trim();
    if (IDENTITY_SLIPS.some((pattern) => pattern.test(reply))) reply = IDENTITY_CORRECTION;
    if (mentionsDistress(last) && !reply.includes("3114")) reply = `${reply}\n\n${DISTRESS_NOTE}`;
    return json({ reply, crisis: false });
  } catch {
    return json({ error: "ai_error" }, 502);
  }
});
