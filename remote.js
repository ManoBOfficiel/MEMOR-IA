import { MEMORIA_CONFIG, SUPABASE_JS_URL, TERMS_VERSION, isConfigured } from "./config.js";
import { DISTRESS_NOTE, isAcuteCrisis, mentionsDistress } from "./safety.js";

let clientPromise;

export function redirectTo() {
  return `${location.origin}${location.pathname}`;
}

export function getSupabase() {
  if (!isConfigured()) return Promise.resolve(null);
  if (!clientPromise) {
    const url = MEMORIA_CONFIG.supabaseUrl.trim();
    const key = MEMORIA_CONFIG.supabaseAnonKey.trim();
    clientPromise = import(SUPABASE_JS_URL).then(({ createClient }) => createClient(url, key, {
      auth: {
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: true,
        flowType: "pkce"
      }
    }));
  }
  return clientPromise;
}

export function mapAuthError(error) {
  const code = error?.code || "";
  const msg = `${error?.message || ""}`;
  if (code === "invalid_credentials" || /invalid login/i.test(msg)) return "E-mail ou mot de passe incorrect.";
  if (code === "email_not_confirmed" || /not confirmed/i.test(msg)) return "Confirme d'abord l'e-mail reçu, puis reviens te connecter.";
  if (code === "user_already_exists" || /already registered/i.test(msg)) return "Un compte existe déjà avec cet e-mail. Connecte-toi ou demande un lien magique.";
  if (code === "over_email_send_rate_limit" || /rate limit/i.test(msg)) return "Trop de tentatives. Réessaie dans quelques minutes.";
  if (code === "weak_password" || /password/i.test(msg)) return "Choisis un mot de passe d'au moins 8 caractères.";
  if (/redirect/i.test(msg)) return "L'adresse de retour n'est pas autorisée dans Supabase. Ajoute l'URL du site dans Authentication, puis URL Configuration.";
  return "La connexion n'a pas abouti. Réessaie dans un instant.";
}

export function mapWriteError(error) {
  const msg = `${error?.message || ""} ${error?.details || ""}`;
  if (/contenu interdit|nom refusé/i.test(msg)) return "Ce message contient un mot qui n'est pas accepté ici.";
  if (/trop de messages/i.test(msg)) return "Tu as beaucoup écrit. Réessaie un peu plus tard.";
  if (/row-level security|42501/i.test(msg)) return "Cette action n'est pas autorisée. Vérifie que tu as accepté les règles du forum.";
  if (/duplicate|unique|23505/i.test(msg)) return "C'est déjà fait.";
  if (/nom invalide/i.test(msg)) return "Le nom affiché doit contenir entre 2 et 40 caractères.";
  if (/message invalide|message vide/i.test(msg)) return "Le message est vide ou trop long.";
  if (/action impossible/i.test(msg)) return "Cette action n'est pas possible.";
  if (/introuvable/i.test(msg)) return "Ce contenu n'est plus disponible.";
  return "L'envoi n'a pas abouti. Réessaie.";
}

function assertUuid(value) {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value || "")) {
    throw new Error("identifiant");
  }
}

export async function ensureProfile(client, user) {
  const existing = await loadProfile(client, user.id);
  if (existing) return existing;
  const wanted = String(user.user_metadata?.display_name || "").trim();
  const displayName = wanted.length >= 2 ? wanted.slice(0, 40) : "Membre";
  const { error } = await client.from("profiles").upsert(
    { id: user.id, display_name: displayName },
    { onConflict: "id", ignoreDuplicates: true }
  );
  if (error) throw error;
  return loadProfile(client, user.id);
}

export async function loadProfile(client, userId) {
  assertUuid(userId);
  const { data, error } = await client
    .from("profiles")
    .select("id, display_name, role, terms_accepted_at, terms_version")
    .eq("id", userId)
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function loadOwnSuspension(client, userId) {
  assertUuid(userId);
  const { data, error } = await client
    .from("suspensions")
    .select("user_id, reason, created_at")
    .eq("user_id", userId)
    .maybeSingle();
  if (error) throw error;
  return data;
}

export async function loadForum(client) {
  const { data, error } = await client
    .from("posts")
    .select(`
      id, body, created_at, author_id, moderation_status, removal_reason,
      author:profiles!posts_author_id_fkey ( display_name ),
      replies (
        id, body, created_at, author_id, moderation_status, removal_reason,
        author:profiles!replies_author_id_fkey ( display_name )
      )
    `)
    .eq("moderation_status", "visible")
    .order("created_at", { ascending: false })
    .limit(40);
  if (error) throw error;
  return (data || []).map((post) => ({
    ...post,
    replies: [...(post.replies || [])].sort((a, b) => String(a.created_at).localeCompare(String(b.created_at)))
  }));
}

export async function loadBlocks(client, userId) {
  assertUuid(userId);
  const { data, error } = await client
    .from("blocks")
    .select("blocked_id, created_at, blocked:profiles!blocks_blocked_id_fkey ( display_name )")
    .eq("blocker_id", userId);
  if (error) throw error;
  return data || [];
}

export async function loadReports(client) {
  const { data, error } = await client
    .from("reports")
    .select("id, target_type, target_id, reason, created_at, reporter_id")
    .order("created_at", { ascending: false })
    .limit(30);
  if (error) throw error;
  return data || [];
}

export async function loadSuspensions(client) {
  const { data, error } = await client
    .from("suspensions")
    .select("user_id, reason, created_at, person:profiles!suspensions_user_id_fkey ( display_name )")
    .order("created_at", { ascending: false });
  if (error) throw error;
  return data || [];
}

export async function acceptTerms(client, userId) {
  assertUuid(userId);
  const { error } = await client
    .from("profiles")
    .update({ terms_accepted_at: new Date().toISOString(), terms_version: TERMS_VERSION })
    .eq("id", userId);
  if (error) throw error;
}

export async function updateDisplayName(client, userId, displayName) {
  assertUuid(userId);
  const { error } = await client.from("profiles").update({ display_name: displayName }).eq("id", userId);
  if (error) throw error;
}

export async function publishPost(client, userId, body) {
  assertUuid(userId);
  const { error } = await client.from("posts").insert({ author_id: userId, body });
  if (error) throw error;
}

export async function publishReply(client, userId, postId, body) {
  assertUuid(userId);
  assertUuid(postId);
  const { error } = await client.from("replies").insert({ author_id: userId, post_id: postId, body });
  if (error) throw error;
}

const CONTENT_TABLES = { post: "posts", reply: "replies", testimony: "testimonies", guestbook: "guestbook_entries" };

export async function deleteContent(client, kind, id) {
  const table = CONTENT_TABLES[kind];
  if (!table) throw new Error("identifiant");
  assertUuid(id);
  const { error } = await client.from(table).delete().eq("id", id);
  if (error) throw error;
}

export async function reportContent(client, userId, targetType, targetId, reason) {
  assertUuid(userId);
  assertUuid(targetId);
  if (!["post", "reply", "user", "testimony", "guestbook"].includes(targetType)) throw new Error("identifiant");
  const { error } = await client.from("reports").insert({
    reporter_id: userId,
    target_type: targetType,
    target_id: targetId,
    reason
  });
  if (error) throw error;
}

export async function blockUser(client, userId, blockedId) {
  assertUuid(userId);
  assertUuid(blockedId);
  const { error } = await client.from("blocks").insert({ blocker_id: userId, blocked_id: blockedId });
  if (error) throw error;
}

export async function unblockUser(client, userId, blockedId) {
  assertUuid(userId);
  assertUuid(blockedId);
  const { error } = await client.from("blocks").delete().eq("blocker_id", userId).eq("blocked_id", blockedId);
  if (error) throw error;
}

export async function setModeration(client, kind, id, status, reason) {
  const table = CONTENT_TABLES[kind];
  if (!table || !["visible", "hidden", "removed"].includes(status)) throw new Error("identifiant");
  assertUuid(id);
  const patch = { moderation_status: status };
  if (status === "hidden" || status === "removed") patch.removal_reason = reason || null;
  const { error } = await client.from(table).update(patch).eq("id", id);
  if (error) throw error;
}

export async function suspendUser(client, moderatorId, userId, reason) {
  assertUuid(moderatorId);
  assertUuid(userId);
  const { error } = await client.from("suspensions").insert({
    user_id: userId,
    suspended_by: moderatorId,
    reason
  });
  if (error) throw error;
}

export async function unsuspendUser(client, userId) {
  assertUuid(userId);
  const { error } = await client.from("suspensions").delete().eq("user_id", userId);
  if (error) throw error;
}

async function readInvokeError(error) {
  const response = error?.context;
  if (response && typeof response.status === "number") {
    let body = null;
    try {
      body = await response.clone().json();
    } catch {
      body = null;
    }
    return { status: response.status, body };
  }
  return { status: 0, body: null };
}

export async function loadTestimonies(client) {
  const { data, error } = await client
    .from("testimonies")
    .select(`
      id, title, category, body, experience_date, loved_one_label, audio_path,
      moderation_status, removal_reason, created_at, author_id,
      author:profiles!testimonies_author_id_fkey ( display_name ),
      testimony_reactions ( user_id )
    `)
    .eq("moderation_status", "visible")
    .order("created_at", { ascending: false })
    .limit(40);
  if (error) throw error;
  return data || [];
}

export async function uploadTestimonyAudio(client, userId, storyId, blob, contentType) {
  assertUuid(userId);
  const type = String(contentType || blob.type || "audio/webm").split(";")[0];
  const ext = type.includes("mp4") || type.includes("m4a") || type.includes("aac")
    ? "m4a"
    : type.includes("mpeg") || type.includes("mp3")
      ? "mp3"
      : type.includes("wav")
        ? "wav"
        : type.includes("ogg")
          ? "ogg"
          : "webm";
  const path = `${userId}/${storyId}.${ext}`;
  const { error } = await client.storage.from("testimony-audio").upload(path, blob, {
    contentType: type,
    upsert: true
  });
  if (error) throw error;
  return path;
}

export async function testimonyAudioUrl(client, path) {
  const { data, error } = await client.storage.from("testimony-audio").createSignedUrl(path, 60 * 60);
  if (error) throw error;
  return data?.signedUrl || "";
}

export async function publishGuestbook(client, userId, payload) {
  assertUuid(userId);
  const { data, error } = await client
    .from("guestbook_entries")
    .insert({
      author_id: userId,
      loved_one_label: payload.lovedOneLabel || null,
      signer_name: payload.signerName || null,
      body: payload.body
    })
    .select("id")
    .single();
  if (error) throw error;
  return data;
}

export async function loadGuestbookEntries(client) {
  const { data, error } = await client
    .from("guestbook_entries")
    .select(`
      id, body, signer_name, loved_one_label, moderation_status, removal_reason, created_at, author_id,
      author:profiles!guestbook_entries_author_id_fkey ( display_name )
    `)
    .eq("moderation_status", "visible")
    .order("created_at", { ascending: false })
    .limit(40);
  if (error) throw error;
  return data || [];
}

export async function loadRemovedContent(client) {
  const tables = [
    ["post", "posts", "id, body, moderation_status, removal_reason, removed_at, created_at, author_id, author:profiles!posts_author_id_fkey(display_name)"],
    ["reply", "replies", "id, body, moderation_status, removal_reason, removed_at, created_at, author_id, author:profiles!replies_author_id_fkey(display_name)"],
    ["testimony", "testimonies", "id, title, body, moderation_status, removal_reason, removed_at, created_at, author_id, author:profiles!testimonies_author_id_fkey(display_name)"],
    ["guestbook", "guestbook_entries", "id, body, signer_name, moderation_status, removal_reason, removed_at, created_at, author_id, author:profiles!guestbook_entries_author_id_fkey(display_name)"]
  ];
  const rows = [];
  for (const [kind, table, columns] of tables) {
    const { data, error } = await client.from(table).select(columns).in("moderation_status", ["hidden", "removed"]).order("created_at", { ascending: false }).limit(30);
    if (error) throw error;
    for (const row of data || []) rows.push({ ...row, kind });
  }
  return rows.sort((a, b) => String(b.removed_at || b.created_at).localeCompare(String(a.removed_at || a.created_at)));
}

export async function deleteMyAccount(client, mode) {
  const { error } = await client.rpc("delete_my_account", { mode });
  if (error) throw error;
}

export async function publishTestimony(client, userId, payload) {
  assertUuid(userId);
  const { data, error } = await client
    .from("testimonies")
    .insert({
      author_id: userId,
      title: payload.title,
      category: payload.category,
      body: payload.body,
      experience_date: payload.experienceDate || null,
      loved_one_label: payload.lovedOneLabel || null,
      audio_path: payload.audioPath || null
    })
    .select("id, audio_path")
    .single();
  if (error) throw error;
  return data;
}

export async function setTestimonyThanksRemote(client, userId, testimonyId, thanks) {
  assertUuid(userId);
  assertUuid(testimonyId);
  if (thanks) {
    const { error } = await client.from("testimony_reactions").insert({
      testimony_id: testimonyId,
      user_id: userId,
      kind: "thanks"
    });
    if (error && !/duplicate|unique|23505/i.test(`${error.message} ${error.code || ""}`)) throw error;
    return;
  }
  const { error } = await client.from("testimony_reactions").delete().eq("testimony_id", testimonyId).eq("user_id", userId);
  if (error) throw error;
}

export async function sendToMemoria(client, messages) {
  const { data, error } = await client.functions.invoke("memoria-chat", {
    body: { messages }
  });
  if (error) {
    const parsed = await readInvokeError(error);
    const code = parsed.body?.error;
    if (code === "ai_unconfigured" || parsed.status === 503) return { ok: false, code: "unconfigured" };
    if (parsed.status === 404) return { ok: false, code: "missing" };
    if (code === "auth" || parsed.status === 401) return { ok: false, code: "auth" };
    return { ok: false, code: "unavailable" };
  }
  if (data?.reply) {
    let reply = String(data.reply);
    const lastUser = [...messages].reverse().find((message) => message.role === "user");
    if (lastUser && mentionsDistress(lastUser.content) && !reply.includes("3114")) {
      reply = `${reply}\n\n${DISTRESS_NOTE}`;
    }
    return { ok: true, reply, crisis: Boolean(data.crisis) || isAcuteCrisis(lastUser?.content || "") };
  }
  if (data?.error === "ai_unconfigured") return { ok: false, code: "unconfigured" };
  return { ok: false, code: "unavailable" };
}
