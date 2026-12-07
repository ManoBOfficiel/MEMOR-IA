/**
 * Configuration publique de Memor'ia.
 * Renseigne l'URL du projet et la clé anon (publique) quand Supabase est prêt.
 * Ne mets jamais ici la clé service_role, ni la clé du modèle d'IA :
 * la clé d'IA vit uniquement dans les secrets de la Edge Function.
 */
export const MEMORIA_CONFIG = {
  supabaseUrl: "https://ynglxaofxqogyrcumevk.supabase.co",
  supabaseAnonKey: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InluZ2x4YW9meHFvZ3lyY3VtZXZrIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY2MzIzNjcsImV4cCI6MjExMjIwODM2N30.hI7WsFjiL_O1kqDnB7-96ssyYE8WBfkOzqsrc6ZNR3M"
};

export const SUPABASE_JS_URL = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.49.8/+esm";

export const TERMS_VERSION = "2026-12-07";

export function jwtPayload(key) {
  try {
    const part = String(key || "").split(".")[1];
    if (!part) return null;
    const padded = part.replace(/-/g, "+").replace(/_/g, "/");
    const json = atob(padded);
    return JSON.parse(json);
  } catch {
    return null;
  }
}

/**
 * empty : rien n'est renseigné, les écrans « bientôt » s'affichent.
 * ok : URL et clé anon utilisables.
 * service_role : une clé secrète a été collée par erreur.
 * invalid : valeur incomplète ou mal formée.
 */
export function configStatus(config = MEMORIA_CONFIG) {
  const url = String(config.supabaseUrl || "").trim();
  const key = String(config.supabaseAnonKey || "").trim();
  if (!url && !key) return "empty";
  if (!url || !key) return "invalid";
  let parsed;
  try {
    parsed = new URL(url);
  } catch {
    return "invalid";
  }
  const local = parsed.hostname === "localhost" || parsed.hostname === "127.0.0.1";
  if (parsed.protocol !== "https:" && !(local && parsed.protocol === "http:")) return "invalid";
  if (/^sb_secret_/i.test(key)) return "service_role";
  const role = jwtPayload(key)?.role;
  if (role === "service_role") return "service_role";
  if (key.length < 20) return "invalid";
  return "ok";
}

export function isConfigured(config = MEMORIA_CONFIG) {
  return configStatus(config) === "ok";
}
