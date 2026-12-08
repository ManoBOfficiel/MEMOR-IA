import { configStatus, TERMS_VERSION } from "./config.js";
import {
  acceptTerms,
  blockUser,
  deleteContent,
  ensureProfile,
  getSupabase,
  isMissingSchema,
  loadBlocks,
  loadAdminFlag,
  loadAllPrivateMessages,
  loadCinemaFilms,
  loadForum,
  loadGuestbookEntries,
  loadLiveComments,
  loadLiveReactionSummary,
  loadLiveSessions,
  loadMyPrivateMessages,
  loadPrivateThread,
  loadRemovedContent,
  loadTestimonies,
  deleteMyAccount,
  publishGuestbook,
  createLiveSession,
  deleteCinemaFilm,
  saveCinemaFilm,
  saveCinemaOrder,
  setCinemaPublished,
  replyPrivateMessage,
  sendHeart,
  sendLiveComment,
  sendPrivateProposal,
  toggleLike,
  updateLiveStatus,
  markPrivateRead,
  publishTestimony,
  setTestimonyThanksRemote,
  testimonyAudioUrl,
  uploadTestimonyAudio,
  loadOwnSuspension,
  loadReports,
  loadSuspensions,
  mapAuthError,
  mapWriteError,
  publishPost,
  publishReply,
  redirectTo,
  reportContent,
  sendToMemoria,
  setModeration,
  suspendUser,
  unblockUser,
  unsuspendUser,
  updateDisplayName
} from "./remote.js";
import { CRISIS_REPLY, DISTRESS_NOTE, isAcuteCrisis, isBlocked, mentionsDistress } from "./safety.js";
import {
  addChatMessage,
  clearChat,
  deleteGuestbook,
  attachGuestbookShare,
  attachTestimonyShare,
  deleteLovedOne,
  deleteMemory,
  deleteTestimony,
  getAudio,
  getPhoto,
  loadLibrary,
  saveGuestbook,
  saveLovedOne,
  saveMemory,
  saveTestimony,
  setTestimonyThanks,
  TESTIMONY_CATEGORIES
} from "./storage.js";

const RELATIONS = ["Maman", "Papa", "Grand-mère", "Grand-père", "Conjoint", "Conjointe", "Enfant", "Frère", "Sœur", "Ami", "Amie"];
const REPORT_REASONS = ["Message blessant", "Haine ou insulte", "Spam", "Usurpation ou contenu trompeur", "Autre"];
const ICONS = {
  home: '<path d="M4 11.5 12 4l8 7.5"/><path d="M7 10.5V20h10v-9.5"/>',
  heart: '<path d="M12 19s-6.5-4.1-6.5-7.6C5.5 8.6 7.1 7.2 8.8 7.2c1.1 0 2 .5 3.2 1.8 1.2-1.3 2.1-1.8 3.2-1.8 1.7 0 3.3 1.4 3.3 4.2C18.5 14.9 12 19 12 19z"/>',
  chat: '<path d="M6 16.5 4 20l4.2-1.6A8 8 0 1 0 6 16.5z"/>',
  forum: '<path d="M5 7h14v8H8l-3 3z"/><path d="M8 11h8M8 14h5"/>',
  live: '<circle cx="12" cy="12" r="2.2"/><path d="M8.2 8.2a5.4 5.4 0 0 0 0 7.6M15.8 8.2a5.4 5.4 0 0 1 0 7.6"/>',
  film: '<rect x="3.5" y="6" width="17" height="12" rx="2"/><path d="M8 6v12M16 6v12M3.5 10h17M3.5 14h17"/>',
  moon: '<path d="M16 15.2A6.4 6.4 0 0 1 8.8 8 6.2 6.2 0 1 0 16 15.2z"/>',
  user: '<circle cx="12" cy="8" r="3"/><path d="M5.5 19c1.2-2.6 3.4-4 6.5-4s5.3 1.4 6.5 4"/>',
  quote: '<path d="M7 4.5h10v15l-5-3-5 3z"/>',
  back: '<path d="M14.5 5 7.5 12l7 7"/>'
};

const state = {
  screen: "home",
  personId: null,
  editId: null,
  guestEditId: null,
  authMode: "login",
  configStatus: "empty",
  remoteError: "",
  suspended: false,
  chatPending: false,
  testimonyFilter: "all",
  testimonyRemote: "",
  liveRemote: "",
  cinemaRemote: "",
  cinemaFilter: "all",
  cinemaId: null,
  cinemaEditId: null,
  cinemaMode: false,
  privateRemote: "",
  isAdmin: false,
  liveId: null,
  privateFocus: null,
  liveTimer: 0,
  lightboxId: "",
  lightboxAlt: "",
  focusId: "",
  scrollTo: ""
};

let library = { lovedOnes: [], memories: [], guestbook: [], chat: [], testimonies: [] };
let communityTestimonies = [];
let sharedGuestbook = [];
let removedItems = [];
let liveSessions = [];
let liveComments = [];
let liveSummary = { hearts: 0, likes: 0, liked: false };
let privateMessages = [];
let teamInbox = [];
let liveChannel = null;
let cinemaFilms = [];
let cinemaUsingFallback = true;

const CINEMA_CATEGORIES = [
  ["jesus", "Jésus-Christ"],
  ["dieu", "Dieu"],
  ["bible", "Bible"],
  ["temoignage", "Témoignages"]
];

const CINEMA_FALLBACK = [
  { id: "local-FReVxyoucNU", title: "Le film sur Jésus", description: "Film officiel complet JÉSUS, publié par Jesus Film Project. L'histoire de Jésus selon l'Évangile de Luc.", youtube_id: "FReVxyoucNU", category: "jesus", language: "fr", position: 0, is_published: true },
  { id: "local-L0-8nUbfW5w", title: "Les Évangiles", description: "Animation officielle de BibleProject en français : les quatre récits de la vie de Jésus.", youtube_id: "L0-8nUbfW5w", category: "jesus", language: "fr", position: 1, is_published: true },
  { id: "local-wOJY7gRBkNU", title: "Matthieu 1-13", description: "Panorama officiel de BibleProject en français sur la première moitié de l'Évangile selon Matthieu.", youtube_id: "wOJY7gRBkNU", category: "jesus", language: "fr", position: 2, is_published: true },
  { id: "local-tPxYu0ZPsjs", title: "Dieu", description: "Animation officielle de BibleProject en français sur l'identité de Dieu dans le récit biblique.", youtube_id: "tPxYu0ZPsjs", category: "dieu", language: "fr", position: 3, is_published: true },
  { id: "local-r4A91QVsUlI", title: "Le caractère de Dieu", description: "Animation officielle de BibleProject en français, à partir du portrait de Dieu en Exode 34.", youtube_id: "r4A91QVsUlI", category: "dieu", language: "fr", position: 4, is_published: true },
  { id: "local-pYYIYRhlVoI", title: "La Bible, qu'est-ce que c'est ?", description: "Animation officielle de BibleProject en français : la Bible comme une seule histoire qui mène à Jésus.", youtube_id: "pYYIYRhlVoI", category: "bible", language: "fr", position: 5, is_published: true }
];
cinemaFilms = CINEMA_FALLBACK;
let sessionUser = null;
let profile = null;
let supabase = null;
let forumPosts = [];
let blocks = [];
let reports = [];
let suspensions = [];
let ready = false;
let busy = false;
let dialogOpen = false;
let renderToken = 0;
const photoUrls = new Map();
const localAudioUrls = new Map();
const remoteAudioUrls = new Map();
let personDraft = { newPhotoBlob: null, previewUrl: "", removePhoto: false };
let memoryDraft = { newBlobs: [], keepPhotoIds: [] };
let testimonyDraft = {
  category: "",
  photoBlob: null,
  photoPreviewUrl: "",
  removePhoto: false,
  audioBlob: null,
  audioPreviewUrl: "",
  audioType: "",
  removeAudio: false,
  recording: false
};
let mediaRecorder = null;
let recordStream = null;
let recordChunks = [];
let recordLimitTimer = 0;
let recordTick = 0;
let pendingRevokes = [];
let recognition = null;
let dictateBase = "";
let dictateTarget = null;
let toastTimer = 0;

const BOOL_PROPS = new Set(["checked", "disabled", "hidden", "multiple", "readOnly", "selected", "controls"]);

function h(tag, props = {}, children = []) {
  const node = document.createElement(tag);
  for (const [key, value] of Object.entries(props)) {
    if (value == null || value === false) continue;
    if (key === "class") node.className = value;
    else if (key === "text") node.textContent = String(value);
    else if (key === "dataset") {
      for (const [name, dataValue] of Object.entries(value)) {
        if (dataValue != null) node.dataset[name] = String(dataValue);
      }
    } else if (BOOL_PROPS.has(key)) node[key] = true;
    else if (key === "value") node.value = value;
    else node.setAttribute(key, value === true ? "" : String(value));
  }
  const list = Array.isArray(children) ? children.flat(2) : [children];
  for (const child of list) {
    if (child == null || child === false) continue;
    node.append(child instanceof Node ? child : document.createTextNode(String(child)));
  }
  return node;
}

function icon(name) {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 24 24");
  svg.setAttribute("aria-hidden", "true");
  svg.classList.add("icon");
  const filled = name === "heart";
  svg.setAttribute("fill", filled ? "currentColor" : "none");
  svg.setAttribute("stroke", "currentColor");
  svg.setAttribute("stroke-width", filled ? "0" : "1.7");
  svg.setAttribute("stroke-linecap", "round");
  svg.setAttribute("stroke-linejoin", "round");
  svg.innerHTML = ICONS[name] || "";
  return svg;
}

function stack(children, className = "screen-stack") {
  return h("div", { class: className }, children);
}

function mark() {
  return h("div", { class: "mark", "aria-hidden": "true" }, [icon("heart")]);
}

function field(label, control, hint) {
  if (!control.id) control.id = `field-${Math.random().toString(16).slice(2, 8)}`;
  return h("label", { class: "field", for: control.id }, [
    h("span", { text: label }),
    control,
    hint ? h("small", { class: "hint", text: hint }) : null
  ]);
}

function toast(message) {
  const node = document.getElementById("toast");
  node.textContent = message;
  node.classList.add("visible");
  window.clearTimeout(toastTimer);
  toastTimer = window.setTimeout(() => node.classList.remove("visible"), 4200);
}

function setFormError(form, message) {
  const node = form?.querySelector(".form-error");
  if (node) node.textContent = message || "";
  else if (message) toast(message);
}

function localErrorMessage(error) {
  if (error?.name === "QuotaExceededError") return "L'espace de stockage de cet appareil est plein.";
  switch (error?.message) {
    case "name": return "Indique un prénom ou un nom.";
    case "relation": return "Indique ton lien avec cette personne.";
    case "dates": return "La date de décès est antérieure à la date de naissance.";
    case "memory": return "Ajoute quelques mots ou une photo.";
    case "photos": return "Quatre photos au maximum par souvenir.";
    case "message": return "Écris quelques mots pour le livre d'or.";
    case "title": return "Donne un titre d'au moins 2 caractères.";
    case "category": return "Choisis une catégorie.";
    case "audio-size": return "Le son est trop lourd (8 Mo maximum, environ 3 minutes).";
    case "audio-type": return "Ce fichier audio n'est pas reconnu. Essaie un MP3, M4A, WAV ou WebM.";
    case "format": return "Cette photo n'a pas pu être lue. Essaie un JPEG ou un PNG.";
    case "size": return "Cette photo est trop lourde (20 Mo maximum).";
    case "idb-missing": return "Le stockage local est bloqué. Memor'ia a besoin d'enregistrer les souvenirs sur cet appareil.";
    default: return "L'enregistrement n'a pas abouti.";
  }
}

function formatDay(value) {
  if (!value) return "";
  const [year, month, day] = String(value).slice(0, 10).split("-").map(Number);
  if (!year || !month || !day) return "";
  return new Intl.DateTimeFormat("fr-FR", { day: "numeric", month: "long", year: "numeric" }).format(new Date(year, month - 1, day));
}

function formatStamp(value) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return "";
  return new Intl.DateTimeFormat("fr-FR", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }).format(date);
}

function todayISO() {
  const date = new Date();
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
}

function initial(name) {
  return String(name || "?").trim().charAt(0).toUpperCase() || "?";
}

function currentPerson() {
  return library.lovedOnes.find((person) => person.id === state.personId) || null;
}

function memoriesOf(id) {
  return library.memories.filter((memory) => memory.lovedOneId === id);
}

function guestbookOf(id) {
  return library.guestbook.filter((note) => note.lovedOneId === id);
}

function lifeDates(person) {
  const parts = [];
  if (person.birthDate) parts.push(`Naissance : ${formatDay(person.birthDate)}`);
  if (person.deathDate) parts.push(`Décès : ${formatDay(person.deathDate)}`);
  return parts.join(" · ");
}

function counts(person) {
  const memories = memoriesOf(person.id).length;
  const notes = guestbookOf(person.id).length;
  const memoryLabel = memories === 1 ? "1 souvenir" : `${memories} souvenirs`;
  const noteLabel = notes === 1 ? "1 hommage" : `${notes} hommages`;
  return `${person.relation} · ${memoryLabel} · ${noteLabel}`;
}

function termsOk() {
  return Boolean(profile?.terms_accepted_at) && profile?.terms_version === TERMS_VERSION;
}

function isMod() {
  return profile?.role === "moderator";
}

function authorRecord(row) {
  return Array.isArray(row?.author) ? row.author[0] : row?.author;
}

function authorOf(row) {
  return authorRecord(row)?.display_name || "Membre";
}

function verifiedMark() {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("viewBox", "0 0 16 16");
  svg.setAttribute("aria-label", "Profil vérifié");
  svg.setAttribute("role", "img");
  svg.classList.add("verified");
  svg.innerHTML = '<circle cx="8" cy="8" r="8" fill="#2f6fdb"/><path d="M4.4 8.2 6.7 10.5 11.6 5.6" fill="none" stroke="#fff" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/>';
  return svg;
}

function authorNode(row) {
  const author = authorRecord(row);
  return h("span", { class: "name-line" }, [
    h("strong", { text: author?.display_name || "Membre" }),
    author?.is_verified ? verifiedMark() : null
  ]);
}

function isAdmin() {
  return Boolean(state.isAdmin);
}

function currentLive() {
  return liveSessions.find((item) => item.id === state.liveId) || null;
}

function currentFilm() {
  return cinemaFilms.find((item) => item.id === state.cinemaId) || null;
}

function cinemaCategoryLabel(category) {
  return CINEMA_CATEGORIES.find(([id]) => id === category)?.[1] || "Film";
}

function orderedCinemaFilms() {
  return [...cinemaFilms].sort((a, b) => (a.position - b.position) || String(a.created_at || "").localeCompare(String(b.created_at || "")));
}

function youtubeIdFrom(input) {
  const value = String(input || "").trim();
  if (/^[A-Za-z0-9_-]{11}$/.test(value)) return value;
  try {
    const url = new URL(value);
    if (url.hostname.includes("youtu.be")) return url.pathname.replace(/\//g, "").slice(0, 11);
    const watch = url.searchParams.get("v");
    if (watch && /^[A-Za-z0-9_-]{11}$/.test(watch)) return watch;
    const match = url.pathname.match(/\/(?:live|embed|shorts)\/([A-Za-z0-9_-]{11})/);
    if (match) return match[1];
  } catch {
    return "";
  }
  return "";
}

function hiddenAuthors() {
  return new Set(blocks.map((row) => row.blocked_id));
}

function screenMeta() {
  const person = currentPerson();
  switch (state.screen) {
    case "people": return { title: "Proches", eyebrow: "Souvenirs", back: null, tab: "people" };
    case "person": return { title: person?.name || "Proche", eyebrow: "Espace mémoire", back: "people", tab: "people" };
    case "person-form": return { title: state.editId ? "Modifier le proche" : "Nouveau proche", eyebrow: "Proches", back: state.editId ? "person" : "people", tab: "people" };
    case "memory-form": return { title: state.editId ? "Modifier le souvenir" : "Nouveau souvenir", eyebrow: person?.name || "Souvenir", back: "person", tab: "people" };
    case "testimonies": return { title: "Témoignages", eyebrow: "Expériences", back: null, tab: "testimonies" };
    case "testimony-form": return { title: state.editId ? "Modifier le témoignage" : "Nouveau témoignage", eyebrow: "Témoignages", back: "testimonies", tab: "testimonies" };
    case "chat": return { title: "IA MEMORIA", eyebrow: "Présence douce", back: null, tab: "chat" };
    case "forum": return { title: "Forum", eyebrow: "Communauté", back: null, tab: "forum" };
    case "private-mail": return { title: "Mes messages privés", eyebrow: "Confidentiel", back: "forum", tab: "forum" };
    case "live": return { title: "En direct", eyebrow: "Manuel Balverde", back: null, tab: "live" };
    case "live-room": return { title: currentLive()?.title || "En direct", eyebrow: "Manuel Balverde", back: "live", tab: "live" };
    case "cinema": return { title: "Cinéma", eyebrow: "Films", back: null, tab: "cinema" };
    case "cinema-room": return { title: state.cinemaMode ? "Mode cinéma" : (currentFilm()?.title || "Film"), eyebrow: "Cinéma", back: state.cinemaMode ? null : "cinema", tab: "cinema" };
    case "moderation": return { title: "Modération", eyebrow: "Réservé", back: "account", tab: "account" };
    case "account": return { title: "Compte", eyebrow: "Memor'ia", back: null, tab: "account" };
    default: return { title: "Accueil", eyebrow: "Memor'ia", back: null, tab: "home" };
  }
}

function updateChrome() {
  const meta = screenMeta();
  document.getElementById("screen-title").textContent = meta.title;
  document.getElementById("eyebrow").textContent = meta.eyebrow;
  document.title = state.screen === "home" ? "Memor'ia" : `${meta.title} · Memor'ia`;
  document.getElementById("back-button").hidden = !meta.back;
  document.body.classList.toggle("cinema-mode", state.screen === "cinema-room" && state.cinemaMode);
  syncMusic();
  syncMbcMenu();
  document.querySelectorAll(".tab").forEach((button) => {
    const on = button.dataset.screen === meta.tab;
    button.classList.toggle("active", on);
    if (on) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  });
  const current = document.querySelector(".tab.active");
  const bar = document.getElementById("tabbar");
  if (current && bar && bar.scrollWidth > bar.clientWidth) {
    const left = current.offsetLeft - (bar.clientWidth - current.offsetWidth) / 2;
    bar.scrollTo({ left: Math.max(0, left) });
  }
}

function renderTabs() {
  const nav = document.getElementById("tabbar");
  const tabs = [
    ["home", "home", "Accueil"],
    ["people", "heart", "Proches"],
    ["testimonies", "quote", "Témoignages"],
    ["chat", "chat", "IA"],
    ["forum", "forum", "Forum"],
    ["live", "live", "Direct"],
    ["cinema", "film", "Cinéma"],
    ["account", "user", "Compte"]
  ];
  nav.replaceChildren(...tabs.map(([id, glyph, label]) => h("button", { type: "button", class: "tab", dataset: { screen: id } }, [
    icon(glyph),
    h("span", { text: label })
  ])));
}

async function warm(ids) {
  await Promise.all([...new Set(ids.filter(Boolean))].map(async (id) => {
    if (photoUrls.has(id)) return;
    const photo = await getPhoto(id);
    if (photo?.blob) photoUrls.set(id, URL.createObjectURL(photo.blob));
  }));
}

function photoIdsForScreen() {
  if (state.screen === "home" || state.screen === "people") return library.lovedOnes.map((person) => person.photoId);
  if (state.screen === "testimonies" || state.screen === "testimony-form") {
    return library.testimonies.map((story) => story.photoId);
  }
  if (["person", "person-form", "memory-form"].includes(state.screen)) {
    const person = currentPerson();
    const ids = person?.photoId ? [person.photoId] : [];
    for (const memory of memoriesOf(state.personId)) ids.push(...(memory.photoIds || []));
    return ids;
  }
  return [];
}

function audioIdsForScreen() {
  if (state.screen === "testimonies" || state.screen === "testimony-form") {
    return library.testimonies.map((story) => story.audioId);
  }
  return [];
}

async function warmLocalAudio(ids) {
  await Promise.all([...new Set(ids.filter(Boolean))].map(async (id) => {
    if (localAudioUrls.has(id)) return;
    const audio = await getAudio(id);
    if (audio?.blob) localAudioUrls.set(id, URL.createObjectURL(audio.blob));
  }));
}

async function warmCommunityAudio() {
  if (!supabase || state.screen !== "testimonies") return;
  await Promise.all(communityTestimonies.map(async (item) => {
    if (!item.audio_path || remoteAudioUrls.has(item.audio_path)) return;
    try {
      const url = await testimonyAudioUrl(supabase, item.audio_path);
      if (url) remoteAudioUrls.set(item.audio_path, url);
    } catch {
      /* Le lecteur restera absent si le fichier n'est pas lisible. */
    }
  }));
}

function forgetPhotos(ids) {
  for (const id of ids || []) {
    const url = photoUrls.get(id);
    if (url) URL.revokeObjectURL(url);
    photoUrls.delete(id);
  }
}

function forgetAudio(ids) {
  for (const id of ids || []) {
    const url = localAudioUrls.get(id);
    if (url) URL.revokeObjectURL(url);
    localAudioUrls.delete(id);
  }
}

async function reload() {
  library = await loadLibrary();
}

async function render(options = {}) {
  const token = ++renderToken;
  try {
    await warm(photoIdsForScreen());
    await warmLocalAudio(audioIdsForScreen());
    await warmCommunityAudio();
  } catch {
    /* Un média illisible n'empêche pas le reste. */
  }
  if (token !== renderToken) return;
  const node = renderScreen();
  if (options.scroll) node.classList.add("rise");
  document.getElementById("contenu").replaceChildren(node);
  const stale = pendingRevokes;
  pendingRevokes = [];
  for (const url of stale) URL.revokeObjectURL(url);
  updateChrome();
  syncLightbox();
  const anchor = state.scrollTo ? document.getElementById(state.scrollTo) : null;
  state.scrollTo = "";
  if (anchor) anchor.scrollIntoView({ block: "center" });
  else if (state.screen === "chat") window.scrollTo(0, document.body.scrollHeight);
  else if (options.scroll) window.scrollTo(0, 0);
  if (state.focusId) {
    document.getElementById(state.focusId)?.focus();
    state.focusId = "";
  } else if (anchor) {
    anchor.setAttribute("tabindex", "-1");
    anchor.focus();
  } else if (options.scroll) {
    document.getElementById("screen-title")?.focus();
  }
}

function renderScreen() {
  switch (state.screen) {
    case "people": return renderPeople();
    case "person": return renderPerson();
    case "person-form": return renderPersonForm();
    case "memory-form": return renderMemoryForm();
    case "testimonies": return renderTestimonies();
    case "testimony-form": return renderTestimonyForm();
    case "chat": return renderChat();
    case "forum": return renderForum();
    case "private-mail": return renderPrivateMail();
    case "live": return renderLive();
    case "live-room": return renderLiveRoom();
    case "cinema": return renderCinema();
    case "cinema-room": return renderCinemaRoom();
    case "moderation": return renderModeration();
    case "account": return renderAccount();
    default: return renderHome();
  }
}

function personCard(person) {
  const url = person.photoId ? photoUrls.get(person.photoId) : "";
  return h("button", { type: "button", class: "person-card", dataset: { action: "open-person", id: person.id } }, [
    url
      ? h("img", { class: "avatar", src: url, alt: "" })
      : h("span", { class: "avatar avatar-fallback", "aria-hidden": "true", text: initial(person.name) }),
    h("span", { class: "person-card-text" }, [
      h("strong", { text: person.name }),
      h("span", { class: "meta", text: counts(person) })
    ])
  ]);
}

function renderHome() {
  const people = library.lovedOnes;
  const notes = library.guestbook.slice(0, 5);
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { class: "eyebrow", text: "Bienvenue" }),
      h("p", { class: "lead", text: "Un espace pour garder ce qui ne doit pas être oublié." }),
      h("button", { type: "button", class: "btn btn-primary btn-block", dataset: { action: "go", screen: "chat" } }, [
        "Parler à IA MEMORIA",
        h("span", { class: "chev", "aria-hidden": "true", text: "›" })
      ])
    ]),
    h("section", { class: "stack" }, [
      h("div", { class: "section-head" }, [
        h("h2", { text: "Proches" }),
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "add-person" }, text: "Ajouter" })
      ]),
      people.length
        ? people.slice(0, 4).map(personCard)
        : h("article", { class: "card empty stack" }, [
          mark(),
          h("h3", { text: "Aucun proche ajouté" }),
          h("p", { text: "Ajoute une personne pour commencer à construire son espace mémoire." })
        ]),
      people.length > 4
        ? h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "go", screen: "people" }, text: "Voir tous les proches" })
        : null
    ]),
    h("section", { class: "stack" }, [
      h("div", { class: "section-head" }, [h("h2", { text: "Livre d'or" })]),
      h("p", { class: "meta", text: "Les hommages laissés sur cet appareil." }),
      notes.length
        ? notes.map((note) => {
          const person = library.lovedOnes.find((item) => item.id === note.lovedOneId);
          return h("button", { type: "button", class: "note-button", dataset: { action: "open-person", id: note.lovedOneId } }, [
            h("span", { class: "note-copy" }, [
              h("strong", { text: person?.name || "Proche" }),
              h("span", { class: "meta", text: `${note.authorName} · ${formatStamp(note.createdAt)}` }),
              h("p", { class: "clamp", text: note.message })
            ])
          ]);
        })
        : h("article", { class: "card" }, [
          h("p", { text: "Les hommages et les souvenirs partagés apparaîtront ici." })
        ])
    ])
  ]);
}

function renderPeople() {
  return stack([
    h("div", { class: "section-head" }, [
      h("p", { class: "meta", text: "Chaque personne a son espace : souvenirs et livre d'or." }),
      h("button", { type: "button", class: "btn btn-primary", dataset: { action: "add-person" }, text: "Ajouter" })
    ]),
    library.lovedOnes.length
      ? library.lovedOnes.map(personCard)
      : h("article", { class: "card empty stack" }, [
        mark(),
        h("h2", { text: "Aucun proche ajouté" }),
        h("p", { text: "Ajoute une personne pour commencer à construire son espace mémoire." })
      ])
  ]);
}

function renderPerson() {
  const person = currentPerson();
  if (!person) {
    return stack([
      h("article", { class: "card stack" }, [
        h("h2", { text: "Ce proche n'est plus sur cet appareil." }),
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "go", screen: "people" }, text: "Retour aux proches" })
      ])
    ]);
  }
  const url = person.photoId ? photoUrls.get(person.photoId) : "";
  const life = lifeDates(person);
  const memories = memoriesOf(person.id);
  const notes = guestbookOf(person.id);
  const editing = notes.find((note) => note.id === state.guestEditId);
  return stack([
    h("article", { class: "card stack" }, [
      url
        ? h("button", { type: "button", class: "hero-photo", "aria-label": `Agrandir la photo de ${person.name}`, dataset: { action: "open-lightbox", id: person.photoId, alt: `Photo de ${person.name}` } }, [
          h("img", { src: url, alt: "" })
        ])
        : h("span", { class: "hero-fallback", "aria-hidden": "true", text: initial(person.name) }),
      h("p", { class: "meta", text: person.relation }),
      life ? h("p", { text: life }) : null,
      h("div", { class: "row-actions" }, [
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "edit-person", id: person.id }, text: "Modifier" }),
        h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-person", id: person.id }, text: "Supprimer" })
      ])
    ]),
    h("section", { class: "stack" }, [
      h("div", { class: "section-head" }, [
        h("h2", { text: "Souvenirs" }),
        h("button", { type: "button", class: "btn btn-primary", dataset: { action: "add-memory" }, text: "Ajouter" })
      ]),
      memories.length
        ? memories.map((memory) => memoryCard(person, memory))
        : h("article", { class: "card" }, [h("p", { text: "Aucun souvenir pour le moment. Une phrase, une photo, une date : tout peut rester ici." })])
    ]),
    h("section", { class: "stack" }, [
      h("h2", { text: "Livre d'or" }),
      h("p", { class: "meta", text: "Le livre d'or de cet appareil reste ici. Un hommage partagé, lui, est conservé sans date de fin." }),
      sharedGuestbookFor(person).length ? h("div", { class: "stack" }, sharedGuestbookFor(person).map(sharedGuestCard)) : null,
      guestForm(editing),
      notes.length
        ? notes.map((note) => h("article", { class: "card stack", id: `guest-${note.id}` }, [
          h("div", { class: "note-head" }, [
            h("strong", { text: note.authorName }),
            h("span", { class: "meta", text: formatStamp(note.createdAt) })
          ]),
          h("p", { text: note.message }),
          h("div", { class: "row-actions" }, [
            h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "edit-guest", id: note.id }, text: "Modifier" }),
            h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-guest", id: note.id }, text: "Supprimer" }),
            canShare() && !note.sharedId
              ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "share-guestbook", id: note.id }, text: "Partager" })
              : null,
            note.sharedId ? h("span", { class: "badge", text: "Partagé" }) : null
          ])
        ]))
        : h("article", { class: "card" }, [h("p", { text: "Les hommages et les souvenirs partagés apparaîtront ici." })])
    ])
  ]);
}

function memoryCard(person, memory) {
  const photos = (memory.photoIds || []).filter((id) => photoUrls.get(id));
  return h("article", { class: "card stack memory", id: `memory-${memory.id}` }, [
    h("div", { class: "memory-head" }, [
      h("strong", { text: memory.memoryDate ? formatDay(memory.memoryDate) : "Date non précisée" })
    ]),
    memory.text ? h("p", { text: memory.text }) : null,
    photos.length
      ? h("div", { class: "photo-grid" }, photos.map((id) => h("button", {
        type: "button",
        class: "shot",
        "aria-label": "Agrandir la photo",
        dataset: { action: "open-lightbox", id, alt: `Photo du souvenir de ${person.name}` }
      }, [h("img", { src: photoUrls.get(id), alt: "" })])))
      : null,
    h("div", { class: "row-actions" }, [
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "edit-memory", id: memory.id }, text: "Modifier" }),
      h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-memory", id: memory.id }, text: "Supprimer" })
    ])
  ]);
}

function guestForm(editing) {
  return h("form", { id: "guest-form", class: "card stack", dataset: { action: "save-guest" } }, [
    field("Ton prénom (facultatif)", h("input", {
      id: "guest-author",
      name: "author",
      type: "text",
      maxlength: "40",
      autocomplete: "given-name",
      autocapitalize: "words",
      value: editing && editing.authorName !== "Anonyme" ? editing.authorName : ""
    })),
    field("Ton message", h("textarea", {
      id: "guest-message",
      name: "message",
      rows: "4",
      maxlength: "1000",
      required: "required",
      value: editing ? editing.message : ""
    })),
    h("button", { type: "button", class: "btn btn-secondary mic-button", dataset: { action: "dictate", target: "guest-message" }, text: "Dicter" }),
    h("p", { class: "form-error", role: "alert" }),
    h("div", { class: "row-actions" }, [
      h("button", { id: "guest-submit", type: "submit", class: "btn btn-primary", text: editing ? "Enregistrer" : "Laisser un hommage" }),
      h("button", { id: "guest-cancel", type: "button", class: "btn btn-ghost", hidden: !editing, dataset: { action: "cancel-guest" }, text: "Annuler" })
    ])
  ]);
}

function renderPersonForm() {
  const person = state.editId ? library.lovedOnes.find((item) => item.id === state.editId) : null;
  if (state.editId && !person) return stack([h("article", { class: "card" }, [h("p", { text: "Ce proche n'est plus disponible." })])]);
  const relation = h("input", {
    id: "person-relation",
    name: "relation",
    type: "text",
    required: "required",
    maxlength: "40",
    autocomplete: "off",
    autocapitalize: "words",
    value: person?.relation || ""
  });
  return stack([
    h("form", { id: "person-form", class: "card stack", autocomplete: "off", dataset: { action: "save-person" } }, [
      field("Prénom ou nom", h("input", {
        name: "name",
        type: "text",
        required: "required",
        maxlength: "80",
        autocomplete: "off",
        autocapitalize: "words",
        value: person?.name || ""
      })),
      h("div", { class: "chips" }, RELATIONS.map((item) => h("button", {
        type: "button",
        class: "chip",
        "aria-pressed": item === (person?.relation || "") ? "true" : "false",
        dataset: { action: "relation", value: item },
        text: item
      }))),
      field("Lien", relation, "Maman, ami, conjoint… Tu peux écrire autre chose."),
      field("Date de naissance (facultatif)", h("input", {
        name: "birth",
        type: "date",
        min: "1800-01-01",
        max: todayISO(),
        value: person?.birthDate || ""
      })),
      field("Date de décès (facultatif)", h("input", {
        name: "death",
        type: "date",
        min: "1800-01-01",
        max: todayISO(),
        value: person?.deathDate || ""
      })),
      h("div", { class: "stack" }, [
        h("span", { text: "Photo (facultatif)" }),
        h("p", { class: "hint", text: "Elle reste sur cet appareil." }),
        personPreviewNode(person),
        h("label", { class: "btn btn-secondary", for: "person-photo", text: "Choisir une photo" }),
        h("input", { id: "person-photo", class: "visually-hidden", type: "file", accept: "image/*" })
      ]),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { type: "submit", class: "btn btn-primary btn-block", text: state.editId ? "Enregistrer les modifications" : "Enregistrer" })
    ])
  ]);
}

function personPreviewNode(person) {
  const url = personDraft.previewUrl || (!personDraft.removePhoto && person?.photoId ? photoUrls.get(person.photoId) : "");
  return h("div", { id: "person-preview-wrap", class: "stack", hidden: !url }, url ? [
    h("img", { class: "portrait", src: url, alt: "Aperçu de la photo" }),
    h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "remove-person-photo" }, text: "Retirer la photo" })
  ] : []);
}

function paintPersonPreview() {
  const wrap = document.getElementById("person-preview-wrap");
  if (!wrap) return;
  const person = state.editId ? library.lovedOnes.find((item) => item.id === state.editId) : null;
  const url = personDraft.previewUrl || (!personDraft.removePhoto && person?.photoId ? photoUrls.get(person.photoId) : "");
  wrap.hidden = !url;
  wrap.replaceChildren(...(url ? [
    h("img", { class: "portrait", src: url, alt: "Aperçu de la photo" }),
    h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "remove-person-photo" }, text: "Retirer la photo" })
  ] : []));
}

function renderMemoryForm() {
  const person = currentPerson();
  const memory = state.editId ? library.memories.find((item) => item.id === state.editId) : null;
  if (!person || (state.editId && !memory)) {
    return stack([h("article", { class: "card" }, [h("p", { text: "Ce souvenir n'est plus disponible." })])]);
  }
  return stack([
    h("form", { id: "memory-form", class: "card stack", dataset: { action: "save-memory" } }, [
      field("Quelques mots", h("textarea", {
        id: "memory-text",
        name: "text",
        rows: "6",
        maxlength: "4000",
        value: memory?.text || ""
      }), "Une photo seule suffit aussi."),
      h("button", { type: "button", class: "btn btn-secondary mic-button", dataset: { action: "dictate", target: "memory-text" }, text: "Dicter" }),
      field("Date du souvenir (facultatif)", h("input", {
        name: "date",
        type: "date",
        min: "1800-01-01",
        value: memory?.memoryDate || ""
      })),
      h("div", { class: "stack" }, [
        h("span", { text: "Photos (facultatif)" }),
        h("p", { class: "hint", text: "Jusqu'à 4 photos, conservées sur cet appareil." }),
        h("div", { id: "memory-previews", class: "preview-grid" }, memoryPreviewNodes()),
        h("label", { class: "btn btn-secondary", for: "memory-photos", text: "Ajouter des photos" }),
        h("input", { id: "memory-photos", class: "visually-hidden", type: "file", accept: "image/*", multiple: true })
      ]),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { type: "submit", class: "btn btn-primary btn-block", text: state.editId ? "Enregistrer les modifications" : "Enregistrer le souvenir" })
    ])
  ]);
}

function memoryPreviewNodes() {
  const nodes = [];
  for (const id of memoryDraft.keepPhotoIds) {
    const url = photoUrls.get(id);
    if (url) nodes.push(previewTile(url, "drop-kept-photo", id));
  }
  for (const item of memoryDraft.newBlobs) nodes.push(previewTile(item.url, "drop-new-photo", item.localId));
  return nodes;
}

function previewTile(url, action, id) {
  return h("div", { class: "tile" }, [
    h("img", { src: url, alt: "Photo sélectionnée" }),
    h("button", { type: "button", class: "btn btn-danger", dataset: { action, id }, text: "Retirer" })
  ]);
}

function paintMemoryPreviews() {
  document.getElementById("memory-previews")?.replaceChildren(...memoryPreviewNodes());
}

function closedCard(kind) {
  if (state.configStatus === "service_role") {
    return h("article", { class: "card stack empty" }, [
      mark(),
      h("h2", { text: "Clé incorrecte" }),
      h("p", { text: "La clé dans config.js est une clé secrète. Il faut la clé anon publique, jamais la clé service_role ni la clé de l'IA." })
    ]);
  }
  if (state.configStatus === "invalid") {
    return h("article", { class: "card stack empty" }, [
      mark(),
      h("h2", { text: "Configuration incomplète" }),
      h("p", { text: "L'adresse ou la clé dans config.js n'est pas utilisable. Cette partie reste fermée en attendant." })
    ]);
  }
  const copy = {
    forum: ["Le forum partagé arrive bientôt", "Les comptes et les messages entre membres seront ouverts quand le serveur sera connecté. En attendant, le livre d'or de chaque proche reste sur cet appareil."],
    live: ["Le direct arrive bientôt", "Les directs de Manuel Balverde s'ouvriront ici quand le serveur sera connecté."],
    account: ["Les comptes arrivent bientôt", "La création de compte sera ajoutée avec le serveur en ligne. Tes proches, tes souvenirs et le livre d'or restent enregistrés sur cet appareil."],
    chat: ["IA MEMORIA arrive bientôt", "Cette présence douce sera là quand le serveur sera connecté. Tes souvenirs, eux, sont déjà sur cet appareil."]
  }[kind];
  return h("article", { class: "card stack empty" }, [
    mark(),
    h("h2", { text: copy[0] }),
    h("p", { text: copy[1] })
  ]);
}

function serverProblemCard() {
  return h("article", { class: "card stack" }, [
    h("h2", { text: "Le serveur ne répond pas" }),
    h("p", { text: "Vérifie ta connexion et la configuration. Tes proches et tes souvenirs restent sur cet appareil." }),
    h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "retry-remote" }, text: "Réessayer" })
  ]);
}

function loginPrompt(from) {
  return h("article", { class: "card stack" }, [
    h("h2", { text: from === "chat" ? "Connecte-toi pour parler" : "Un forum entre membres" }),
    h("p", { text: from === "chat"
      ? "IA MEMORIA est réservée aux comptes connectés, pour que le service reste protégé."
      : "Le forum est partagé entre les membres, avec des règles, le signalement et le blocage." }),
    h("button", { type: "button", class: "btn btn-primary", dataset: { action: "go", screen: "account" }, text: "Aller au compte" })
  ]);
}

function resourcesCard() {
  return h("section", { class: "card resources" }, [
    h("h2", { text: "Si tu as besoin d'une personne" }),
    h("p", { class: "meta", text: "IA MEMORIA n'est pas un thérapeute et ne remplace pas une aide humaine." }),
    h("a", { class: "resource", href: "tel:3114" }, [
      h("span", { class: "resource-text" }, [
        h("strong", { text: "3114" }),
        h("small", { text: "Prévention du suicide · 24h/24 · gratuit" })
      ]),
      h("span", { text: "Appeler" })
    ]),
    h("a", { class: "resource", href: "tel:112" }, [
      h("span", { class: "resource-text" }, [
        h("strong", { text: "112" }),
        h("small", { text: "Urgence" })
      ]),
      h("span", { text: "Appeler" })
    ])
  ]);
}

function categoryLabel(id) {
  return TESTIMONY_CATEGORIES.find((item) => item.id === id)?.label || "Témoignage";
}

function filteredStories(rows, categoryOf) {
  if (state.testimonyFilter === "all") return rows;
  return rows.filter((row) => categoryOf(row) === state.testimonyFilter);
}

function renderTestimonies() {
  const mine = filteredStories(library.testimonies, (story) => story.category);
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { text: "Ces récits sont des expériences et des croyances personnelles. Ils sont accueillis sans jugement." }),
      h("p", { text: "Memor'ia ne promet pas un contact avec la personne disparue, et ne le confirme pas." }),
      h("p", { class: "meta", text: "Pas de publicité pour un médium, un voyant ou un service payant. Pas de moquerie d'une croyance." })
    ]),
    sharingBanner(),
    h("div", { class: "chips", role: "group", "aria-label": "Filtrer par catégorie" }, [
      filterChip("all", "Tous"),
      ...TESTIMONY_CATEGORIES.map((item) => filterChip(item.id, item.label))
    ]),
    h("div", { class: "section-head" }, [
      h("h2", { text: "Les miens" }),
      h("button", { type: "button", class: "btn btn-primary", dataset: { action: "add-testimony" }, text: "Raconter" })
    ]),
    mine.length
      ? mine.map(localTestimonyCard)
      : h("article", { class: "card" }, [
        h("p", { text: state.testimonyFilter === "all"
          ? "Aucun témoignage pour le moment. Une voix, un signe, une foi : tu peux le déposer ici, pour toi."
          : "Aucun témoignage dans cette catégorie." })
      ]),
    communitySection(),
    resourcesCard()
  ]);
}

function filterChip(id, label) {
  return h("button", {
    type: "button",
    class: "chip",
    "aria-pressed": state.testimonyFilter === id ? "true" : "false",
    dataset: { action: "filter-testimony", value: id },
    text: label
  });
}

function sharingBanner() {
  if (state.configStatus !== "ok") {
    return h("article", { class: "card" }, [
      h("p", { text: "Le partage avec la communauté viendra plus tard. Tes témoignages restent sur cet appareil." })
    ]);
  }
  if (!sessionUser) {
    return h("article", { class: "card stack" }, [
      h("p", { text: "Tes témoignages restent sur cet appareil. Pour les lire ou les partager avec la communauté, connecte-toi." }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "go", screen: "account" }, text: "Aller au compte" })
    ]);
  }
  if (!termsOk()) {
    return h("article", { class: "card stack" }, [
      h("p", { text: "Pour partager un témoignage, accepte d'abord les règles du forum." }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "go", screen: "forum" }, text: "Lire les règles" })
    ]);
  }
  if (state.testimonyRemote === "schema") {
    return h("article", { class: "card" }, [
      h("p", { text: "Le partage des témoignages demande la mise à jour du schéma Supabase. Tes récits locaux, eux, sont là." })
    ]);
  }
  return h("article", { class: "card" }, [
    h("p", { class: "meta", text: "Partager envoie le récit aux membres connectés. Memor'ia ne promet pas un contact." })
  ]);
}

function localTestimonyCard(story) {
  const person = story.lovedOneId ? library.lovedOnes.find((item) => item.id === story.lovedOneId) : null;
  const photo = story.photoId ? photoUrls.get(story.photoId) : "";
  const audio = story.audioId ? localAudioUrls.get(story.audioId) : "";
  return h("article", { class: "card stack", id: `testimony-${story.id}` }, [
    h("div", { class: "post-head" }, [
      h("strong", { text: story.title }),
      h("span", { class: "badge", text: categoryLabel(story.category) })
    ]),
    h("p", { class: "meta", text: [story.experienceDate ? formatDay(story.experienceDate) : "", person ? `En lien avec ${person.name}` : ""].filter(Boolean).join(" · ") }),
    h("p", { class: "post-body", text: story.text }),
    photo ? h("button", {
      type: "button",
      class: "hero-photo",
      "aria-label": "Agrandir la photo",
      dataset: { action: "open-lightbox", id: story.photoId, alt: `Photo du témoignage ${story.title}` }
    }, [h("img", { src: photo, alt: "" })]) : null,
    audio ? h("audio", { controls: true, src: audio, preload: "none" }) : null,
    h("div", { class: "row-actions" }, [
      h("button", {
        type: "button",
        class: story.thanks ? "btn btn-primary" : "btn btn-secondary",
        "aria-pressed": story.thanks ? "true" : "false",
        dataset: { action: "thanks-local", id: story.id },
        text: "Merci pour ce partage"
      }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "edit-testimony", id: story.id }, text: "Modifier" }),
      h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-testimony", id: story.id }, text: "Supprimer" }),
      canShare() && !story.sharedId
        ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "share-testimony", id: story.id }, text: "Partager" })
        : null,
      story.sharedId ? h("span", { class: "badge", text: "Partagé" }) : null
    ])
  ]);
}

function canShare() {
  return state.configStatus === "ok" && sessionUser && termsOk() && state.testimonyRemote !== "schema" && !state.suspended;
}

function communitySection() {
  if (state.configStatus !== "ok" || !supabase || state.testimonyRemote === "schema") return null;
  const rows = filteredStories(communityTestimonies, (item) => item.category)
    .filter((item) => !hiddenAuthors().has(item.author_id) || item.author_id === sessionUser.id || isMod());
  return h("section", { class: "stack" }, [
    h("h2", { text: "Communauté" }),
    rows.length
      ? rows.map(communityTestimonyCard)
      : h("article", { class: "card" }, [h("p", { text: "Aucun témoignage partagé dans cette catégorie." })])
  ]);
}

function communityTestimonyCard(item) {
  const mine = Boolean(sessionUser && item.author_id === sessionUser.id);
  const reactions = item.testimony_reactions || [];
  const thanked = Boolean(sessionUser && reactions.some((row) => row.user_id === sessionUser.id));
  const audio = item.audio_path ? remoteAudioUrls.get(item.audio_path) : "";
  const actions = [
    sessionUser && !state.suspended ? h("button", {
      type: "button",
      class: thanked ? "btn btn-primary" : "btn btn-secondary",
      "aria-pressed": thanked ? "true" : "false",
      dataset: { action: "thanks-remote", id: item.id, thanks: thanked ? "0" : "1" },
      text: `Merci pour ce partage${reactions.length ? ` · ${reactions.length}` : ""}`
    }) : null
  ];
  if (mine) {
    actions.push(h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-content", kind: "testimony", id: item.id }, text: "Supprimer" }));
  } else if (!sessionUser) {
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "go", screen: "account" }, text: "Signaler" }));
  } else if (!state.suspended) {
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "report", kind: "testimony", id: item.id }, text: "Signaler" }));
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "block", id: item.author_id }, text: "Bloquer" }));
    if (isMod()) {
      actions.push(h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: "testimony", id: item.id, status: "hidden" }, text: "Masquer" }));
      actions.push(h("button", { type: "button", class: "btn btn-danger", dataset: { action: "moderate", kind: "testimony", id: item.id, status: "removed" }, text: "Retirer" }));
      actions.push(h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: "testimony", id: item.id, status: "visible" }, text: "Rétablir" }));
    }
  }
  return h("article", { class: "card stack" }, [
    h("div", { class: "post-head" }, [
      h("strong", { text: item.title }),
      h("span", { class: "badge", text: categoryLabel(item.category) }),
      badge(item.moderation_status)
    ]),
    h("div", { class: "post-head" }, [
      authorNode(item),
      item.experience_date ? h("span", { class: "meta", text: formatDay(item.experience_date) }) : null,
      item.loved_one_label ? h("span", { class: "meta", text: `En lien avec ${item.loved_one_label}` }) : null
    ]),
    h("p", { class: "post-body", text: item.body }),
    audio ? h("audio", { controls: true, src: audio, preload: "none" }) : null,
    h("div", { class: "row-actions" }, actions)
  ]);
}

function renderTestimonyForm() {
  const story = state.editId ? library.testimonies.find((item) => item.id === state.editId) : null;
  if (state.editId && !story) return stack([h("article", { class: "card" }, [h("p", { text: "Ce témoignage n'est plus disponible." })])]);
  const category = testimonyDraft.category || story?.category || "";
  return stack([
    h("form", { id: "testimony-form", class: "card stack", dataset: { action: "save-testimony" } }, [
      field("Titre", h("input", {
        name: "title",
        type: "text",
        required: "required",
        minlength: "2",
        maxlength: "120",
        value: story?.title || ""
      })),
      h("div", { class: "stack" }, [
        h("span", { text: "Catégorie" }),
        h("div", { class: "chips" }, TESTIMONY_CATEGORIES.map((item) => h("button", {
          type: "button",
          class: "chip",
          "aria-pressed": item.id === category ? "true" : "false",
          dataset: { action: "testimony-category", value: item.id },
          text: item.label
        }))),
        h("input", { type: "hidden", id: "testimony-category", name: "category", value: category })
      ]),
      field("Ton récit", h("textarea", {
        id: "testimony-text",
        name: "text",
        rows: "7",
        maxlength: "4000",
        required: "required",
        value: story?.text || ""
      }), "Une expérience, avec tes mots. Sans promesse de contact, sans publicité."),
      h("button", { type: "button", class: "btn btn-secondary mic-button", dataset: { action: "dictate", target: "testimony-text" }, text: "Dicter" }),
      field("Date (facultatif)", h("input", {
        name: "date",
        type: "date",
        min: "1800-01-01",
        max: todayISO(),
        value: story?.experienceDate || ""
      })),
      field("En lien avec un proche (facultatif)", h("select", { name: "lovedOne" }, [
        h("option", { value: "", text: "Aucun", selected: !(story?.lovedOneId) }),
        library.lovedOnes.map((person) => h("option", {
          value: person.id,
          text: person.name,
          selected: person.id === story?.lovedOneId
        }))
      ])),
      h("div", { class: "stack" }, [
        h("span", { text: "Photo (facultatif)" }),
        testimonyPhotoNode(story),
        h("label", { class: "btn btn-secondary", for: "testimony-photo", text: "Choisir une photo" }),
        h("input", { id: "testimony-photo", class: "visually-hidden", type: "file", accept: "image/*" })
      ]),
      h("div", { class: "stack", id: "audio-panel" }, audioPanelNodes(story)),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { type: "submit", class: "btn btn-primary btn-block", text: state.editId ? "Enregistrer les modifications" : "Enregistrer le témoignage" })
    ])
  ]);
}

function testimonyPhotoNode(story) {
  const url = testimonyDraft.photoPreviewUrl || (!testimonyDraft.removePhoto && story?.photoId ? photoUrls.get(story.photoId) : "");
  return h("div", { id: "testimony-preview-wrap", class: "stack", hidden: !url }, url ? [
    h("img", { class: "portrait", src: url, alt: "Aperçu de la photo" }),
    h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "remove-testimony-photo" }, text: "Retirer la photo" })
  ] : []);
}

function audioPanelNodes(story) {
  const url = testimonyDraft.audioPreviewUrl || (!testimonyDraft.removeAudio && story?.audioId ? localAudioUrls.get(story.audioId) : "");
  return [
    h("span", { text: "Son (facultatif)" }),
    h("p", { class: "hint", text: "Utile pour une EVP ou une TCI. 3 minutes et 8 Mo maximum. Le son reste sur cet appareil tant qu'il n'est pas partagé." }),
    h("p", { id: "audio-status", class: "meta", text: testimonyDraft.recording ? "Enregistrement…" : "" }),
    url ? h("audio", { id: "audio-preview", controls: true, src: url, preload: "none" }) : null,
    h("div", { class: "row-actions" }, [
      h("button", {
        type: "button",
        class: "btn btn-secondary",
        dataset: { action: testimonyDraft.recording ? "stop-audio" : "record-audio" },
        text: testimonyDraft.recording ? "Arrêter" : "Enregistrer un son"
      }),
      h("label", { class: "btn btn-secondary", for: "testimony-audio", text: "Choisir un fichier" }),
      url ? h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "remove-testimony-audio" }, text: "Retirer le son" }) : null
    ]),
    h("input", { id: "testimony-audio", class: "visually-hidden", type: "file", accept: "audio/*" })
  ];
}

function paintTestimonyPhoto() {
  const wrap = document.getElementById("testimony-preview-wrap");
  if (!wrap) return;
  const story = state.editId ? library.testimonies.find((item) => item.id === state.editId) : null;
  const url = testimonyDraft.photoPreviewUrl || (!testimonyDraft.removePhoto && story?.photoId ? photoUrls.get(story.photoId) : "");
  wrap.hidden = !url;
  wrap.replaceChildren(...(url ? [
    h("img", { class: "portrait", src: url, alt: "Aperçu de la photo" }),
    h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "remove-testimony-photo" }, text: "Retirer la photo" })
  ] : []));
}

function paintAudioPanel() {
  const panel = document.getElementById("audio-panel");
  if (!panel) return;
  const story = state.editId ? library.testimonies.find((item) => item.id === state.editId) : null;
  panel.replaceChildren(...audioPanelNodes(story));
  syncMusic();
}

function setTestimonyAudio(blob, type) {
  if (testimonyDraft.audioPreviewUrl) URL.revokeObjectURL(testimonyDraft.audioPreviewUrl);
  testimonyDraft.audioBlob = blob;
  testimonyDraft.audioType = type;
  testimonyDraft.audioPreviewUrl = URL.createObjectURL(blob);
  testimonyDraft.removeAudio = false;
  testimonyDraft.recording = false;
  paintAudioPanel();
}

let discardRecording = false;

function finishRecording(discard) {
  window.clearTimeout(recordLimitTimer);
  window.clearInterval(recordTick);
  testimonyDraft.recording = false;
  syncMusic();
  const recorder = mediaRecorder;
  mediaRecorder = null;
  if (recorder && recorder.state !== "inactive") {
    discardRecording = discard;
    try { recorder.stop(); } catch { recordStream?.getTracks().forEach((track) => track.stop()); }
  } else {
    discardRecording = false;
    recordStream?.getTracks().forEach((track) => track.stop());
    recordStream = null;
  }
  if (discard) paintAudioPanel();
}

async function startRecording() {
  if (!navigator.mediaDevices?.getUserMedia || !window.MediaRecorder) {
    toast("L'enregistrement n'est pas disponible ici. Tu peux choisir un fichier audio.");
    return;
  }
  try {
    recordStream = await navigator.mediaDevices.getUserMedia({ audio: true });
    const preferred = ["audio/webm;codecs=opus", "audio/webm", "audio/mp4"];
    const mime = preferred.find((item) => MediaRecorder.isTypeSupported(item)) || "";
    mediaRecorder = new MediaRecorder(recordStream, mime ? { mimeType: mime } : undefined);
    recordChunks = [];
    mediaRecorder.ondataavailable = (event) => {
      if (event.data?.size) recordChunks.push(event.data);
    };
    const recorder = mediaRecorder;
    recorder.onstop = () => {
      recordStream?.getTracks().forEach((track) => track.stop());
      recordStream = null;
      const type = (recorder.mimeType || "audio/webm").split(";")[0];
      const blob = new Blob(recordChunks, { type });
      recordChunks = [];
      if (discardRecording) {
        discardRecording = false;
        return;
      }
      if (!blob.size) return;
      if (blob.size > 8 * 1024 * 1024) {
        toast("Cet enregistrement est trop lourd (8 Mo maximum).");
        testimonyDraft.recording = false;
        paintAudioPanel();
        return;
      }
      setTestimonyAudio(blob, type);
    };
    mediaRecorder.start();
    testimonyDraft.recording = true;
    paintAudioPanel();
    syncMusic();
    recordLimitTimer = window.setTimeout(() => finishRecording(false), 180000);
    recordTick = window.setInterval(() => {
      const node = document.getElementById("audio-status");
      if (!node || !testimonyDraft.recording) return;
      const seconds = Math.min(180, Math.floor((Date.now() - (mediaRecorder?.__started || Date.now())) / 1000));
      node.textContent = `Enregistrement… ${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
    }, 500);
    mediaRecorder.__started = Date.now();
  } catch {
    finishRecording(true);
    toast("Microphone indisponible ou autorisation refusée.");
  }
}

function prepareTestimonyDraft() {
  finishRecording(true);
  if (testimonyDraft.photoPreviewUrl) pendingRevokes.push(testimonyDraft.photoPreviewUrl);
  if (testimonyDraft.audioPreviewUrl) pendingRevokes.push(testimonyDraft.audioPreviewUrl);
  const story = state.editId ? library.testimonies.find((item) => item.id === state.editId) : null;
  testimonyDraft = {
    category: story?.category || "",
    photoBlob: null,
    photoPreviewUrl: "",
    removePhoto: false,
    audioBlob: null,
    audioPreviewUrl: "",
    audioType: "",
    removeAudio: false,
    recording: false
  };
}

function storyBlocked(title, text) {
  return isBlocked(title) || isBlocked(text);
}

async function submitTestimony(form) {
  const title = form.title.value;
  const text = form.text.value;
  if (storyBlocked(title, text)) {
    setFormError(form, "Ce témoignage contient un mot qui n'est pas accepté ici : insulte, ou publicité pour une voyance ou un service payant.");
    return;
  }
  try {
    const editing = Boolean(state.editId);
    const result = await saveTestimony({
      id: state.editId,
      title,
      category: form.category.value,
      text,
      experienceDate: form.date.value || null,
      lovedOneId: form.lovedOne.value || null,
      photoBlob: testimonyDraft.photoBlob,
      removePhoto: testimonyDraft.removePhoto && !testimonyDraft.photoBlob,
      audioBlob: testimonyDraft.audioBlob,
      audioType: testimonyDraft.audioType,
      removeAudio: testimonyDraft.removeAudio && !testimonyDraft.audioBlob
    });
    forgetPhotos(result.removedPhotoIds);
    forgetAudio(result.removedAudioIds);
    await reload();
    state.scrollTo = `testimony-${result.record.id}`;
    toast(editing ? "Témoignage modifié." : "Témoignage enregistré sur cet appareil.");
    await show("testimonies", { editId: null });
  } catch (error) {
    setFormError(form, localErrorMessage(error));
  }
}

async function removeTestimony(id) {
  const story = library.testimonies.find((item) => item.id === id);
  if (!story) return;
  const ok = await confirmDialog({
    title: "Supprimer ce témoignage ?",
    message: story.sharedId
      ? "Il sera retiré de cet appareil et de la communauté."
      : "Il sera retiré de cet appareil.",
    confirmLabel: "Supprimer",
    danger: true
  });
  if (!ok) return;
  if (story.sharedId && supabase) {
    try { await deleteContent(supabase, "testimony", story.sharedId); } catch { /* le récit local part quand même */ }
  }
  const result = await deleteTestimony(id);
  await reload();
  toast("Témoignage supprimé.");
  await render();
  forgetPhotos(result.removedPhotoIds);
  forgetAudio(result.removedAudioIds);
}

function reasonDialog({ title, message }) {
  if (dialogOpen) return Promise.resolve("");
  dialogOpen = true;
  return new Promise((resolve) => {
    const root = document.getElementById("dialog-root");
    const previously = document.activeElement;
    const overlay = h("div", { class: "modal-back" }, [
      h("form", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "modal-title" }, [
        h("h2", { id: "modal-title", text: title }),
        h("p", { text: message }),
        field("Raison", h("input", { name: "reason", type: "text", required: "required", minlength: "3", maxlength: "240" })),
        h("div", { class: "row-actions" }, [
          h("button", { type: "button", class: "btn btn-secondary", id: "modal-cancel", text: "Annuler" }),
          h("button", { type: "submit", class: "btn btn-primary", text: "Confirmer" })
        ])
      ])
    ]);
    const finish = (value) => {
      dialogOpen = false;
      root.replaceChildren();
      previously?.focus?.();
      resolve(value);
    };
    root.replaceChildren(overlay);
    const form = overlay.querySelector("form");
    overlay.addEventListener("click", (event) => { if (event.target === overlay) finish(""); });
    form.addEventListener("keydown", (event) => {
      if (event.key === "Escape") { event.preventDefault(); event.stopPropagation(); finish(""); }
      trapFocus(form, event);
    });
    form.querySelector("#modal-cancel").addEventListener("click", () => finish(""));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      event.stopPropagation();
      if (!form.reportValidity()) return;
      finish(form.reason.value.trim().slice(0, 240));
    });
    form.reason.focus();
  });
}

async function shareGuestbook(id) {
  const note = library.guestbook.find((item) => item.id === id);
  const person = currentPerson();
  if (!note || !person || !canShare()) return;
  if (isBlocked(note.message) || isBlocked(note.authorName)) {
    toast("Ce message contient un mot qui n'est pas accepté ici.");
    return;
  }
  const ok = await confirmDialog({
    title: "Partager cet hommage ?",
    message: "Il sera conservé sans date de fin, visible par les membres, avec le prénom du proche.",
    confirmLabel: "Partager",
    danger: false
  });
  if (!ok) return;
  try {
    const published = await publishGuestbook(supabase, sessionUser.id, {
      lovedOneLabel: person.name,
      signerName: note.authorName,
      body: note.message
    });
    await attachGuestbookShare(note.id, published.id);
    await reload();
    await refreshPublic();
    toast("Hommage partagé. Il reste sans limite de durée.");
    await render();
  } catch (error) {
    toast(mapWriteError(error));
  }
}

async function shareTestimony(id) {
  const story = library.testimonies.find((item) => item.id === id);
  if (!story || !canShare()) return;
  if (storyBlocked(story.title, story.text)) {
    toast("Ce témoignage contient un mot qui n'est pas accepté ici.");
    return;
  }
  const ok = await confirmDialog({
    title: "Partager ce témoignage ?",
    message: "Les membres connectés pourront le lire. Memor'ia ne promet pas un contact avec la personne disparue. Le prénom du proche, s'il est indiqué, sera visible.",
    confirmLabel: "Partager",
    danger: false
  });
  if (!ok) return;
  try {
    let audioPath = null;
    if (story.audioId) {
      const audio = await getAudio(story.audioId);
      if (audio?.blob) audioPath = await uploadTestimonyAudio(supabase, sessionUser.id, story.id, audio.blob, audio.contentType);
    }
    const person = story.lovedOneId ? library.lovedOnes.find((item) => item.id === story.lovedOneId) : null;
    const published = await publishTestimony(supabase, sessionUser.id, {
      title: story.title,
      category: story.category,
      body: story.text,
      experienceDate: story.experienceDate,
      lovedOneLabel: person?.name || null,
      audioPath
    });
    await attachTestimonyShare(story.id, published.id, published.audio_path || audioPath);
    await reload();
    await refreshRemote();
    toast("Témoignage partagé avec la communauté.");
    await render();
  } catch (error) {
    toast(mapWriteError(error));
  }
}

function renderChat() {
  const nodes = [
    h("article", { class: "card" }, [
      h("p", { text: "Je suis IA MEMORIA. Je ne suis pas la personne que tu as perdue, ni un thérapeute. Je peux t'écouter, doucement." })
    ])
  ];
  if (library.chat.length) nodes.push(chatLog());
  if (state.configStatus !== "ok") nodes.push(closedCard("chat"));
  else if (!supabase || (state.remoteError && !sessionUser)) nodes.push(serverProblemCard());
  else if (!sessionUser) nodes.push(loginPrompt("chat"));
  else nodes.push(chatComposer());
  nodes.push(resourcesCard());
  if (library.chat.length) {
    nodes.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "clear-chat" }, text: "Effacer la conversation" }));
  }
  return stack(nodes);
}

function chatLog() {
  return h("div", { class: "chat-log", role: "log", "aria-label": "Conversation avec IA MEMORIA" }, [
    library.chat.map((message) => h("p", {
      id: `msg-${message.id}`,
      tabindex: "-1",
      class: `bubble ${message.role === "user" ? "bubble-user" : "bubble-ai"}${message.crisis ? " bubble-crisis" : ""}`,
      text: message.content
    })),
    state.chatPending ? h("p", { class: "pending", text: "IA MEMORIA écrit…" }) : null
  ]);
}

function chatComposer() {
  return h("form", { id: "chat-form", class: "card stack", dataset: { action: "send-chat" } }, [
    field("Ton message", h("textarea", { id: "chat-body", name: "message", rows: "3", maxlength: "2000", required: "required" })),
    h("p", { class: "hint", text: "Tes mots sont envoyés au serveur pour que IA MEMORIA puisse répondre. L'historique affiché reste sur cet appareil." }),
    h("div", { class: "row-actions" }, [
      h("button", { type: "button", class: "btn btn-secondary mic-button", dataset: { action: "dictate", target: "chat-body" }, text: "Dicter" }),
      h("button", { type: "submit", class: "btn btn-primary", disabled: state.chatPending, text: "Envoyer" })
    ])
  ]);
}

function sharedGuestbookFor(person) {
  return sharedGuestbook.filter((entry) => entry.loved_one_label === person.name && entry.moderation_status === "visible");
}

function sharedGuestCard(entry) {
  const mine = sessionUser && entry.author_id === sessionUser.id;
  return h("article", { class: "card stack" }, [
    h("div", { class: "note-head" }, [
      entry.signer_name ? h("strong", { text: entry.signer_name }) : authorNode(entry),
      h("span", { class: "meta", text: formatStamp(entry.created_at) }),
      h("span", { class: "badge", text: "Partagé" })
    ]),
    h("p", { text: entry.body }),
    h("div", { class: "row-actions" }, [
      mine
        ? h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-content", kind: "guestbook", id: entry.id }, text: "Retirer le partage" })
        : h("button", { type: "button", class: "btn btn-ghost", dataset: { action: sessionUser ? "report" : "go", kind: "guestbook", id: entry.id, screen: "account" }, text: "Signaler" }),
      !mine && sessionUser ? h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "block", id: entry.author_id }, text: "Bloquer" }) : null
    ])
  ]);
}

function renderModeration() {
  if (!isMod()) {
    return stack([h("article", { class: "card" }, [h("p", { text: "Cet espace est réservé à la modération." })])]);
  }
  const reportsView = state.modView !== "removed";
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { text: "Les signalements attendent ici. Rien n'est effacé automatiquement : tu masques, tu retires ou tu rétablis." }),
      h("div", { class: "chips" }, [
        h("button", { type: "button", class: "chip", "aria-pressed": reportsView ? "true" : "false", dataset: { action: "mod-view", value: "reports" }, text: "Signalements" }),
        h("button", { type: "button", class: "chip", "aria-pressed": reportsView ? "false" : "true", dataset: { action: "mod-view", value: "removed" }, text: "Masqués et retirés" })
      ])
    ]),
    reportsView ? moderationReports() : moderationRemoved(),
    isAdmin() ? h("section", { class: "stack" }, [
      h("h2", { text: "Propositions confidentielles" }),
      h("p", { class: "meta", text: "Ces messages ne sont pas dans le forum. Seule l'équipe les lit." }),
      adminInbox()
    ]) : null,
    h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "retry-remote" }, text: "Actualiser" })
  ]);
}

function moderationReports() {
  if (!reports.length) return h("article", { class: "card" }, [h("p", { text: "Aucun signalement en attente." })]);
  return h("div", { class: "stack" }, reports.map((report) => h("article", { class: "card stack" }, [
    h("p", { class: "meta", text: `${labelKind(report.target_type)} · ${formatStamp(report.created_at)}` }),
    h("p", { text: report.reason }),
    report.target_type !== "user" ? h("div", { class: "row-actions" }, [
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: report.target_type, id: report.target_id, status: "hidden" }, text: "Masquer" }),
      h("button", { type: "button", class: "btn btn-danger", dataset: { action: "moderate", kind: report.target_type, id: report.target_id, status: "removed" }, text: "Retirer" }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: report.target_type, id: report.target_id, status: "visible" }, text: "Laisser visible" })
    ]) : null
  ])));
}

function moderationRemoved() {
  if (!removedItems.length) return h("article", { class: "card" }, [h("p", { text: "Aucun contenu masqué ou retiré." })]);
  return h("div", { class: "stack" }, removedItems.map((item) => h("article", { class: "card stack" }, [
    h("div", { class: "post-head" }, [
      h("strong", { text: item.title || item.signer_name || authorOf(item) }),
      badge(item.moderation_status),
      h("span", { class: "meta", text: labelKind(item.kind) })
    ]),
    h("p", { text: item.body }),
    item.removal_reason ? h("p", { class: "meta", text: item.removal_reason }) : null,
    h("div", { class: "row-actions" }, [
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: item.kind, id: item.id, status: "visible" }, text: "Rétablir" }),
      item.moderation_status !== "removed"
        ? h("button", { type: "button", class: "btn btn-danger", dataset: { action: "moderate", kind: item.kind, id: item.id, status: "removed" }, text: "Retirer" })
        : null,
      h("button", { type: "button", class: "btn btn-danger", dataset: { action: "suspend", id: item.author_id }, text: "Bannir" })
    ])
  ])));
}

function labelKind(kind) {
  return { post: "Message", reply: "Réponse", testimony: "Témoignage", guestbook: "Livre d'or", user: "Membre", live_comment: "Commentaire du direct", private_message: "Message privé" }[kind] || "Contenu";
}

function accountDeletionCard() {
  return h("form", { id: "delete-account-form", class: "card stack", dataset: { action: "delete-account" } }, [
    h("h2", { text: "Supprimer mon compte" }),
    h("p", { text: "Les messages déjà publiés sont conservés sans limite de durée, sauf si tu choisis de les effacer, ou si un modérateur retire un contenu signalé." }),
    h("label", { class: "check" }, [
      h("input", { type: "radio", name: "mode", value: "anonymize", checked: true }),
      h("span", { text: "Garder mes messages sous le nom « Membre parti ». C'est le choix proposé." })
    ]),
    h("label", { class: "check" }, [
      h("input", { type: "radio", name: "mode", value: "delete_messages" }),
      h("span", { text: "Effacer aussi mes messages, témoignages et hommages partagés." })
    ]),
    h("p", { class: "form-error", role: "alert" }),
    h("button", { type: "submit", class: "btn btn-danger", text: "Supprimer mon compte" })
  ]);
}

const PROPOSAL_CATEGORIES = ["Idée", "Question", "Soutien", "Autre"];

function renderPrivateMail() {
  if (state.configStatus !== "ok") return stack([closedCard("forum")]);
  if (state.privateRemote === "schema") {
    return stack([h("article", { class: "card stack empty" }, [
      mark(),
      h("h2", { text: "Les messages privés arrivent bientôt" }),
      h("p", { text: "Tu pourras écrire à l'équipe dès que la mise à jour du serveur sera appliquée." })
    ])]);
  }
  if (!sessionUser) return stack([loginPrompt("forum")]);
  const visible = privateMessages.filter((item) => {
    if (isAdmin() || item.sender_id === sessionUser.id) return true;
    return item.recipient_id === sessionUser.id && item.moderation_status === "visible";
  });
  const roots = visible.filter((item) => !item.parent_id);
  return stack([
    h("article", { class: "card" }, [
      h("p", { text: "Ces messages ne sont pas dans le forum. Seule l'équipe MEMOR'IA et toi pouvez les lire. Ils sont conservés sans date de fin." })
    ]),
    proposalForm(),
    roots.length ? roots.map((item) => privateThread(item, visible)) : h("article", { class: "card" }, [h("p", { text: "Tu n'as pas encore écrit à l'équipe." })])
  ]);
}

function proposalForm() {
  if (!termsOk() || state.suspended) return null;
  return h("form", { id: "proposal-form", class: "card stack", dataset: { action: "send-proposal" } }, [
    h("h2", { text: "Proposition confidentielle" }),
    h("p", { class: "meta", text: "Une idée, une question, un mot pour Mano. Les autres membres ne le voient pas." }),
    field("Sujet", h("input", { name: "subject", type: "text", required: "required", maxlength: "140" })),
    h("div", { class: "chips" }, PROPOSAL_CATEGORIES.map((item) => h("button", {
      type: "button",
      class: "chip",
      dataset: { action: "proposal-category", value: item },
      text: item
    }))),
    h("input", { type: "hidden", id: "proposal-category", name: "category", value: "" }),
    field("Message", h("textarea", { id: "proposal-body", name: "body", rows: "5", required: "required", maxlength: "4000" })),
    h("button", { type: "button", class: "btn btn-secondary mic-button", dataset: { action: "dictate", target: "proposal-body" }, text: "Dicter" }),
    h("p", { class: "form-error", role: "alert" }),
    h("button", { type: "submit", class: "btn btn-primary", text: "Envoyer à l'équipe" })
  ]);
}

function privateThread(root, all) {
  const replies = all.filter((item) => item.parent_id === root.id);
  return h("article", { class: "card stack", id: `pm-${root.id}` }, [
    h("div", { class: "post-head" }, [
      authorNode({ author: root.sender }),
      h("span", { class: "meta", text: formatStamp(root.created_at) }),
      root.category ? h("span", { class: "badge", text: root.category }) : null,
      !root.read_at && root.sender_id !== sessionUser.id ? h("span", { class: "badge", text: "Non lu" }) : null
    ]),
    root.subject ? h("h3", { text: root.subject }) : null,
    h("p", { class: "post-body", text: root.body }),
    replies.map((reply) => h("div", { class: "reply stack" }, [
      h("div", { class: "post-head" }, [
        authorNode({ author: reply.sender }),
        h("span", { class: "meta", text: formatStamp(reply.created_at) }),
        badge(reply.moderation_status)
      ]),
      h("p", { class: "post-body", text: reply.body }),
      privateActions(reply)
    ])),
    privateActions(root),
    isAdmin() ? h("form", { class: "stack", dataset: { action: "reply-private", id: root.id, recipient: root.sender_id } }, [
      field("Réponse privée", h("textarea", { name: "body", rows: "3", required: "required", maxlength: "4000" })),
      h("button", { type: "submit", class: "btn btn-primary", text: "Répondre en privé" })
    ]) : null
  ]);
}

function privateActions(item) {
  const mine = sessionUser && item.sender_id === sessionUser.id;
  return h("div", { class: "row-actions" }, [
    mine && item.moderation_status !== "removed" ? h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-content", kind: "private_message", id: item.id }, text: "Supprimer" }) : null,
    isAdmin() && item.moderation_status !== "hidden" ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: "private_message", id: item.id, status: "hidden" }, text: "Masquer" }) : null,
    isAdmin() && item.moderation_status !== "removed" ? h("button", { type: "button", class: "btn btn-danger", dataset: { action: "moderate", kind: "private_message", id: item.id, status: "removed" }, text: "Retirer" }) : null,
    isAdmin() && item.moderation_status !== "visible" ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: "private_message", id: item.id, status: "visible" }, text: "Rétablir" }) : null
  ]);
}

function adminInbox() {
  const open = teamInbox.filter((item) => item.moderation_status !== "removed");
  if (!open.length) return h("article", { class: "card" }, [h("p", { text: "Aucune proposition confidentielle." })]);
  return h("div", { class: "stack" }, open.map((item) => h("article", { class: "card stack" }, [
    h("div", { class: "post-head" }, [
      authorNode({ author: item.sender }),
      h("span", { class: "meta", text: formatStamp(item.created_at) }),
      !item.read_at ? h("span", { class: "badge", text: "Non lu" }) : null
    ]),
    item.subject ? h("h3", { text: item.subject }) : null,
    item.category ? h("p", { class: "meta", text: item.category }) : null,
    h("p", { class: "post-body", text: item.body }),
    h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "open-private", id: item.id }, text: "Lire et répondre" })
  ])));
}

function renderLive() {
  if (state.configStatus !== "ok") return stack([closedCard("live")]);
  if (state.liveRemote === "offline") return stack([serverProblemCard()]);
  if (state.liveRemote === "schema") {
    return stack([h("article", { class: "card stack empty" }, [
      mark(),
      h("h2", { text: "Le direct arrive bientôt" }),
      h("p", { text: "L'espace En direct s'ouvrira quand la mise à jour du serveur sera appliquée." })
    ])]);
  }
  const ordered = [...liveSessions].sort((a, b) => statusRank(a.status) - statusRank(b.status) || String(b.created_at).localeCompare(String(a.created_at)));
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { text: "Les directs de Manuel Balverde. Un cœur, un like, un mot : ils restent avec le replay." })
    ]),
    isAdmin() ? liveCreateForm() : null,
    ordered.length ? ordered.map(liveCard) : h("article", { class: "card" }, [h("p", { text: "Aucun direct pour le moment." })])
  ]);
}

function statusRank(status) {
  return status === "live" ? 0 : status === "scheduled" ? 1 : 2;
}

function statusLabel(status) {
  return status === "live" ? "En direct" : status === "scheduled" ? "Annoncé" : "Terminé";
}

function liveCard(item) {
  return h("article", { class: "card stack" }, [
    h("div", { class: "post-head" }, [
      h("h2", { text: item.title }),
      h("span", { class: "badge", text: statusLabel(item.status) })
    ]),
    h("button", { type: "button", class: "btn btn-primary", dataset: { action: "open-live", id: item.id }, text: item.status === "ended" ? "Voir le replay" : "Regarder" })
  ]);
}

function liveCreateForm() {
  return h("form", { class: "card stack", dataset: { action: "create-live" } }, [
    h("h2", { text: "Ouvrir un direct" }),
    h("p", { class: "meta", text: "Colle le lien ou l'identifiant YouTube du direct de la chaîne Manuel Balverde." }),
    field("Titre", h("input", { name: "title", type: "text", required: "required", maxlength: "140" })),
    field("Lien YouTube", h("input", { name: "youtube", type: "text", required: "required", placeholder: "https://youtube.com/live/… ou identifiant" })),
    field("Statut", h("select", { name: "status" }, [
      h("option", { value: "scheduled", text: "Annoncé", selected: true }),
      h("option", { value: "live", text: "En direct" }),
      h("option", { value: "ended", text: "Terminé" })
    ])),
    h("p", { class: "form-error", role: "alert" }),
    h("button", { type: "submit", class: "btn btn-primary", text: "Publier le direct" })
  ]);
}

function renderLiveRoom() {
  const item = currentLive();
  if (!item) return stack([h("article", { class: "card" }, [h("p", { text: "Ce direct n'est plus affiché." })])]);
  const comments = liveComments.filter((comment) => comment.moderation_status === "visible" || comment.author_id === sessionUser?.id || isMod());
  return stack([
    h("article", { class: "card stack" }, [
      h("div", { class: "post-head" }, [
        h("h2", { text: item.title }),
        h("span", { class: "badge", text: statusLabel(item.status) })
      ]),
      h("div", { class: "player" }, [
        h("iframe", {
          src: `https://www.youtube-nocookie.com/embed/${item.youtube_id}?rel=0`,
          title: item.title,
          allow: "accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture",
          allowfullscreen: "true",
          loading: "lazy"
        })
      ]),
      isAdmin() ? h("div", { class: "row-actions" }, ["scheduled", "live", "ended"].map((status) => h("button", {
        type: "button",
        class: item.status === status ? "btn btn-primary" : "btn btn-secondary",
        dataset: { action: "live-status", id: item.id, status },
        text: statusLabel(status)
      }))) : null
    ]),
    h("article", { class: "card stack" }, [
      h("div", { class: "row-actions" }, [
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "send-heart", id: item.id }, text: `Cœur · ${liveSummary.hearts}` }),
        sessionUser ? h("button", {
          type: "button",
          class: liveSummary.liked ? "btn btn-primary" : "btn btn-secondary",
          "aria-pressed": liveSummary.liked ? "true" : "false",
          dataset: { action: "toggle-like", id: item.id },
          text: `J'aime · ${liveSummary.likes}`
        }) : h("span", { class: "meta", text: `${liveSummary.likes} j'aime` }),
        !sessionUser ? h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "go", screen: "account" }, text: "Se connecter pour participer" }) : null
      ]),
      h("div", { id: "heart-layer", "aria-hidden": "true" })
    ]),
    sessionUser && termsOk() && !state.suspended ? h("form", { class: "card stack", dataset: { action: "send-live-comment", id: item.id } }, [
      field("Un mot", h("textarea", { name: "body", rows: "3", required: "required", maxlength: "1000" })),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { type: "submit", class: "btn btn-primary", text: "Commenter" })
    ]) : null,
    h("div", { class: "stack" }, comments.map((comment) => h("article", { class: "card stack", id: `live-comment-${comment.id}` }, [
      h("div", { class: "post-head" }, [
        authorNode(comment),
        h("span", { class: "meta", text: formatStamp(comment.created_at) }),
        badge(comment.moderation_status)
      ]),
      h("p", { class: "post-body", text: comment.body }),
      h("div", { class: "row-actions" }, [
        sessionUser && comment.author_id !== sessionUser.id ? h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "report", kind: "live_comment", id: comment.id }, text: "Signaler" }) : null,
        sessionUser && comment.author_id !== sessionUser.id ? h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "block", id: comment.author_id }, text: "Bloquer" }) : null,
        sessionUser && comment.author_id === sessionUser.id ? h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-content", kind: "live_comment", id: comment.id }, text: "Supprimer" }) : null,
        isMod() ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: "live_comment", id: comment.id, status: "hidden" }, text: "Masquer" }) : null,
        isMod() ? h("button", { type: "button", class: "btn btn-danger", dataset: { action: "moderate", kind: "live_comment", id: comment.id, status: "removed" }, text: "Retirer" }) : null,
        isMod() && comment.moderation_status !== "visible" ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind: "live_comment", id: comment.id, status: "visible" }, text: "Rétablir" }) : null
      ])
    ])))
  ]);
}

function floatHeart() {
  const layer = document.getElementById("heart-layer");
  if (!layer) return;
  const heart = h("span", { class: "float-heart", text: "♥" });
  heart.style.left = `${20 + Math.random() * 60}%`;
  layer.append(heart);
  window.setTimeout(() => heart.remove(), 1200);
}

function renderCinema() {
  const films = orderedCinemaFilms().filter((film) => state.cinemaFilter === "all" || film.category === state.cinemaFilter);
  const editing = cinemaFilms.find((film) => film.id === state.cinemaEditId) || null;
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { text: "Des films et des vidéos sur Dieu et Jésus-Christ, publiés par leurs ayants droit. Tu peux les regarder au calme, dans le noir." }),
      state.cinemaRemote === "schema" ? h("p", { class: "meta", text: "La liste officielle est déjà là. L'ajout depuis le serveur s'ouvrira après la mise à jour." }) : null,
      state.cinemaRemote === "offline" ? h("p", { class: "meta", text: "Le serveur n'a pas répondu. Ces films officiels restent disponibles." }) : null
    ]),
    h("div", { class: "chips" }, [
      h("button", { type: "button", class: "chip", "aria-pressed": state.cinemaFilter === "all" ? "true" : "false", dataset: { action: "cinema-filter", value: "all" }, text: "Tout" }),
      ...CINEMA_CATEGORIES.map(([id, label]) => h("button", {
        type: "button",
        class: "chip",
        "aria-pressed": state.cinemaFilter === id ? "true" : "false",
        dataset: { action: "cinema-filter", value: id },
        text: label
      }))
    ]),
    isAdmin() && !cinemaUsingFallback ? cinemaFilmForm(editing) : null,
    films.length ? films.map((film) => filmCard(film)) : h("article", { class: "card" }, [h("p", { text: "Aucun film dans cette catégorie pour le moment." })])
  ]);
}

function filmCard(film) {
  const ordered = orderedCinemaFilms();
  const index = ordered.findIndex((item) => item.id === film.id);
  return h("article", { class: "card film-card stack" }, [
    h("button", { type: "button", class: "film-open", dataset: { action: "open-film", id: film.id } }, [
      h("img", { src: `https://i.ytimg.com/vi/${film.youtube_id}/hqdefault.jpg`, alt: "", loading: "lazy" }),
      h("span", { class: "film-title", text: film.title })
    ]),
    h("div", { class: "post-head" }, [
      h("span", { class: "badge", text: cinemaCategoryLabel(film.category) }),
      film.is_published ? null : h("span", { class: "badge", text: "Masqué" })
    ]),
    film.description ? h("p", { text: film.description }) : null,
    isAdmin() && !cinemaUsingFallback ? h("div", { class: "row-actions" }, [
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "edit-film", id: film.id }, text: "Modifier" }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "publish-film", id: film.id }, text: film.is_published ? "Masquer" : "Publier" }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "move-film", id: film.id, direction: "-1" }, disabled: index <= 0, text: "Monter" }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "move-film", id: film.id, direction: "1" }, disabled: index === ordered.length - 1, text: "Descendre" }),
      h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-film", id: film.id }, text: "Supprimer" })
    ]) : null
  ]);
}

function cinemaFilmForm(editing) {
  return h("form", { class: "card stack", dataset: { action: "save-film", id: editing?.id || "" } }, [
    h("h2", { text: editing ? "Modifier le film" : "Ajouter un film" }),
    h("p", { class: "meta", text: "Colle le lien YouTube d'une vidéo officielle, publiée par son ayant droit." }),
    field("Titre", h("input", { name: "title", type: "text", required: "required", maxlength: "140", value: editing?.title || "" })),
    field("Description", h("textarea", { name: "description", rows: "3", maxlength: "1000", value: editing?.description || "" })),
    field("Catégorie", h("select", { name: "category" }, CINEMA_CATEGORIES.map(([id, label]) => h("option", {
      value: id,
      text: label,
      selected: (editing?.category || "jesus") === id
    })))),
    field("Lien YouTube", h("input", { name: "youtube", type: "text", required: editing ? null : "required", placeholder: "https://www.youtube.com/watch?v=…", value: editing?.youtube_id || "" })),
    h("p", { class: "form-error", role: "alert" }),
    h("div", { class: "row-actions" }, [
      h("button", { type: "submit", class: "btn btn-primary", text: editing ? "Enregistrer" : "Ajouter le film" }),
      editing ? h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "cancel-film-edit" }, text: "Annuler" }) : null
    ])
  ]);
}

function renderCinemaRoom() {
  const film = currentFilm();
  if (!film) return stack([h("article", { class: "card" }, [h("p", { text: "Ce film n'est plus affiché." })])]);
  return stack([
    h("article", { class: state.cinemaMode ? "cinema-stage stack" : "card stack" }, [
      state.cinemaMode ? null : h("div", { class: "post-head" }, [
        h("h2", { text: film.title }),
        h("span", { class: "badge", text: cinemaCategoryLabel(film.category) })
      ]),
      h("div", { class: "player" }, [
        h("iframe", {
          src: `https://www.youtube-nocookie.com/embed/${film.youtube_id}?rel=0`,
          title: film.title,
          allow: "accelerometer; autoplay; clipboard-write; encrypted-media; gyroscope; picture-in-picture; fullscreen",
          allowfullscreen: "true",
          loading: "lazy"
        })
      ]),
      h("div", { class: "row-actions" }, [
        h("button", { type: "button", class: "btn btn-primary", dataset: { action: "cinema-mode" } }, [
          icon("moon"),
          h("span", { text: state.cinemaMode ? "Quitter le mode cinéma" : "Mode cinéma" })
        ]),
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "cinema-fullscreen" }, text: "Plein écran" })
      ]),
      !state.cinemaMode && film.description ? h("p", { text: film.description }) : null
    ])
  ]);
}

function renderForum() {
  if (state.configStatus !== "ok") return stack([closedCard("forum")]);
  if (!supabase) return stack([serverProblemCard()]);
  const visible = forumPosts.filter((post) => !sessionUser || !hiddenAuthors().has(post.author_id) || post.author_id === sessionUser.id || isMod());
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { text: "Échange avec des personnes du monde entier autour de la mémoire." }),
      h("p", { class: "meta", text: "Les messages restent sans limite de durée. Seule la personne qui écrit, ou un modérateur, peut les retirer. Les mots interdits sont refusés avant publication." })
    ]),
    h("article", { class: "card stack" }, [
      h("h2", { text: "Proposition confidentielle" }),
      h("p", { text: "Écris à l'équipe MEMOR'IA sans que le forum le voie. Tes messages et les réponses restent dans Mes messages privés." }),
      h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "go", screen: "private-mail" }, text: sessionUser ? "Mes messages privés" : "Écrire à l'équipe" })
    ]),
    !sessionUser ? loginPrompt("forum") : null,
    sessionUser && state.remoteError ? serverProblemCard() : null,
    sessionUser && !state.remoteError && !termsOk() ? termsCard() : null,
    sessionUser && termsOk() && state.suspended ? h("article", { class: "card" }, [
      h("h2", { text: "Écriture suspendue" }),
      h("p", { text: "La modération a suspendu ta participation. Tu peux encore lire les messages." })
    ]) : null,
    sessionUser && termsOk() && !state.suspended && !state.remoteError ? postComposer() : null,
    visible.length ? visible.map(postCard) : h("article", { class: "card stack empty" }, [
      mark(),
      h("h2", { text: "Aucun message pour le moment" }),
      h("p", { text: state.suspended ? "Les prochains messages des membres apparaîtront ici." : "Tu peux écrire le premier, avec douceur." })
    ]),
    h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "retry-remote" }, text: "Actualiser" })
  ]);
}

function postComposer() {
  return h("form", { id: "post-form", class: "card stack", dataset: { action: "save-post" } }, [
    h("h2", { text: "Partager un message" }),
    field("Ton message", h("textarea", { id: "post-body", name: "body", rows: "4", maxlength: "2000", required: "required", placeholder: "Écris ton message…" })),
    h("button", { type: "button", class: "btn btn-secondary mic-button", dataset: { action: "dictate", target: "post-body" }, text: "Dicter" }),
    h("p", { class: "form-error", role: "alert" }),
    h("button", { type: "submit", class: "btn btn-primary", text: "Publier" })
  ]);
}

function badge(status) {
  if (status === "hidden") return h("span", { class: "badge", text: "Masqué" });
  if (status === "removed") return h("span", { class: "badge", text: "Retiré" });
  return null;
}

function postCard(post) {
  const replies = (post.replies || []).filter(visibleReply);
  return h("article", { class: "card stack post", id: `post-${post.id}` }, [
    h("div", { class: "post-head" }, [
      authorNode(post),
      h("span", { class: "meta", text: formatStamp(post.created_at) }),
      badge(post.moderation_status)
    ]),
    h("p", { class: "post-body", text: post.body }),
    postActions(post, "post"),
    replies.length ? h("div", { class: "replies" }, replies.map((reply) => h("div", { class: "reply stack" }, [
      h("div", { class: "post-head" }, [
        authorNode(reply),
        h("span", { class: "meta", text: formatStamp(reply.created_at) }),
        badge(reply.moderation_status)
      ]),
      h("p", { class: "post-body", text: reply.body }),
      postActions(reply, "reply")
    ]))) : null,
    state.suspended ? null : h("form", { class: "stack", hidden: true, id: `composer-${post.id}`, dataset: { action: "save-reply", id: post.id } }, [
      field("Ta réponse", h("textarea", { name: "message", rows: "3", maxlength: "2000", required: "required" })),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { type: "submit", class: "btn btn-primary", text: "Publier la réponse" })
    ])
  ]);
}

function visibleReply(reply) {
  if (reply.moderation_status !== "visible" && reply.author_id !== sessionUser?.id && !isMod()) return false;
  if (sessionUser && hiddenAuthors().has(reply.author_id) && reply.author_id !== sessionUser.id && !isMod()) return false;
  return true;
}

function postActions(row, kind) {
  const mine = sessionUser && row.author_id === sessionUser.id;
  const actions = [];
  if (!sessionUser) {
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "go", screen: "account" }, text: "Signaler" }));
    return h("div", { class: "row-actions" }, actions);
  }
  if (kind === "post" && !state.suspended) {
    actions.push(h("button", {
      type: "button",
      class: "btn btn-secondary",
      "aria-expanded": "false",
      dataset: { action: "toggle-replies", id: row.id },
      text: "Répondre"
    }));
  }
  if (mine) {
    actions.push(h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-content", kind, id: row.id }, text: "Supprimer" }));
  } else if (!state.suspended) {
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "report", kind, id: row.id }, text: "Signaler" }));
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "report", kind: "user", id: row.author_id }, text: "Signaler le membre" }));
    actions.push(h("button", { type: "button", class: "btn btn-ghost", dataset: { action: "block", id: row.author_id }, text: "Bloquer" }));
    if (isMod()) {
      actions.push(h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind, id: row.id, status: "hidden" }, text: "Masquer" }));
      actions.push(h("button", { type: "button", class: "btn btn-danger", dataset: { action: "moderate", kind, id: row.id, status: "removed" }, text: "Retirer" }));
      if (row.moderation_status && row.moderation_status !== "visible") {
        actions.push(h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "moderate", kind, id: row.id, status: "visible" }, text: "Rétablir" }));
      }
      if (!suspensions.some((item) => item.user_id === row.author_id)) {
        actions.push(h("button", { type: "button", class: "btn btn-danger", dataset: { action: "suspend", id: row.author_id }, text: "Suspendre" }));
      }
    }
  }
  return actions.length ? h("div", { class: "row-actions" }, actions) : null;
}

function termsCard() {
  const rules = [
    "Tu publies en ton nom de membre. Pas d'insultes, de haine, de harcèlement ni de contenu trompeur.",
    "Tu peux signaler un message et bloquer un membre. Un signalement reste en file : le message n'est pas effacé tout seul.",
    "Un modérateur peut masquer, retirer ou rétablir un contenu, et suspendre un compte. Le retrait est noté et peut être annulé.",
    "Les messages du forum, les témoignages partagés et les hommages publiés sont conservés sans limite de durée, sauf si tu les supprimes ou si un modérateur retire un contenu signalé.",
    "Memor'ia n'est pas un service médical ni un espace d'urgence. En cas de détresse : 3114. En cas d'urgence : 112.",
    "Les proches et les souvenirs restent sur ton appareil. Si tu supprimes ton compte, tes messages peuvent rester sous le nom « Membre parti », ou être effacés si tu le demandes."
  ];
  return h("form", { id: "terms-form", class: "card stack", dataset: { action: "accept-terms" } }, [
    h("h2", { text: "Avant de publier" }),
    h("ol", {}, rules.map((rule) => h("li", { text: rule }))),
    h("label", { class: "check" }, [
      h("input", { id: "terms-check", type: "checkbox" }),
      h("span", { text: `J'accepte ces règles (version ${TERMS_VERSION}).` })
    ]),
    h("p", { class: "form-error", role: "alert" }),
    h("button", { id: "terms-accept", type: "submit", class: "btn btn-primary", disabled: true, text: "J'accepte et je continue" })
  ]);
}

function renderAccount() {
  const nodes = [];
  if (state.configStatus !== "ok") nodes.push(closedCard("account"));
  else if (!supabase || (state.remoteError && !sessionUser)) nodes.push(serverProblemCard());
  else if (!sessionUser) nodes.push(authCard());
  else {
    nodes.push(profileCard());
    if (state.remoteError) nodes.push(serverProblemCard());
    else {
      if (state.suspended) {
        nodes.push(h("article", { class: "card" }, [
          h("h2", { text: "Écriture suspendue" }),
          h("p", { text: "La modération a suspendu ta participation au forum." })
        ]));
      }
      nodes.push(blockedCard());
      if (isMod()) {
        nodes.push(h("button", { type: "button", class: "btn btn-primary", dataset: { action: "go", screen: "moderation" }, text: "Espace modération" }));
      }
      nodes.push(accountDeletionCard());
    }
  }
  nodes.push(h("p", { class: "hint", text: "Les proches et les souvenirs restent sur cet appareil, sans effacement automatique. Les messages publiés, eux, restent sur le serveur sans date de fin, sauf si tu les supprimes ou si un modérateur retire un contenu signalé." }));
  nodes.push(creditsCard());
  return stack(nodes);
}

function creditsCard() {
  return h("article", { class: "card stack" }, [
    h("h2", { text: "Crédits" }),
    h("p", { text: "Musique de fond : Hallelujah, chœur du Messie (HWV 56) de Georg Friedrich Haendel. Enregistrement du 2 avril 1926 au Royal Albert Hall, Londres, par le Royal Choral Society et le Royal Albert Hall Orchestra, sous la direction de Malcolm Sargent (Electrola EJ 39)." }),
    h("p", { class: "meta", text: "Source : Wikimedia Commons, fichier du Public Domain Project. Licence : domaine public, droits voisins expirés, aucune restriction connue." }),
    h("a", {
      href: "https://commons.wikimedia.org/wiki/File:PDP-CH_-_Royal_Choral_Society_-_Malcolm_Sargent_-_Messiah_-_Hallelujah_Chorus_-_Electrola-ej39-04871.flac",
      target: "_blank",
      rel: "noopener noreferrer",
      text: "Source : Wikimedia Commons"
    })
  ]);
}

function authCard() {
  const signup = state.authMode === "signup";
  return h("article", { class: "card stack" }, [
    h("h2", { text: signup ? "Créer un compte" : "Se connecter" }),
    h("p", { text: "Avec un e-mail et un mot de passe, ou un lien magique envoyé dans ta boîte." }),
    h("form", { id: "auth-form", class: "stack", dataset: { action: signup ? "sign-up" : "sign-in" } }, [
      signup ? field("Nom affiché", h("input", {
        name: "displayName", type: "text", required: "required", minlength: "2", maxlength: "40", autocomplete: "nickname", autocapitalize: "words"
      })) : null,
      field("E-mail", h("input", { name: "email", type: "email", required: "required", autocomplete: "email", inputmode: "email" })),
      field(signup ? "Mot de passe (8 caractères minimum)" : "Mot de passe", h("input", {
        name: "password",
        type: "password",
        required: "required",
        minlength: signup ? "8" : "1",
        autocomplete: signup ? "new-password" : "current-password"
      })),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { class: "btn btn-primary", type: "submit", text: signup ? "Créer le compte" : "Se connecter" }),
      h("button", { class: "btn btn-secondary", type: "button", dataset: { action: "magic-link" }, text: "Recevoir un lien magique" })
    ]),
    h("button", {
      type: "button",
      class: "btn btn-ghost",
      dataset: { action: "auth-mode", mode: signup ? "login" : "signup" },
      text: signup ? "J'ai déjà un compte" : "Créer un compte"
    }),
    h("p", { class: "hint", text: "Sur iPhone, si Memor'ia est installée, le lien magique peut s'ouvrir dans Safari. Le mot de passe, lui, se saisit dans l'app." })
  ]);
}

function profileCard() {
  return h("article", { class: "card stack" }, [
    h("h2", { text: "Ton compte" }),
    h("p", { class: "name-line" }, [
      h("strong", { text: profile?.display_name || "Membre" }),
      profile?.is_verified ? verifiedMark() : null
    ]),
    h("p", { text: sessionUser.email || "" }),
    h("form", { id: "profile-form", class: "stack", dataset: { action: "save-profile" } }, [
      field("Nom affiché", h("input", {
        name: "displayName",
        type: "text",
        required: "required",
        minlength: "2",
        maxlength: "40",
        autocomplete: "nickname",
        value: profile?.display_name || ""
      })),
      h("p", { class: "form-error", role: "alert" }),
      h("button", { class: "btn btn-primary", type: "submit", text: "Enregistrer le nom" })
    ]),
    h("p", { class: "meta", text: termsOk() ? "Règles du forum acceptées." : "Les règles du forum ne sont pas encore acceptées." }),
    signOutButton()
  ]);
}

function signOutButton() {
  return h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "sign-out" }, text: "Se déconnecter" });
}

function blockedName(row) {
  const person = Array.isArray(row.blocked) ? row.blocked[0] : row.blocked;
  return person?.display_name || "Membre";
}

function blockedCard() {
  return h("section", { class: "card stack" }, [
    h("h2", { text: "Personnes bloquées" }),
    blocks.length
      ? blocks.map((row) => h("div", { class: "row-actions" }, [
        authorNode({ author: Array.isArray(row.blocked) ? row.blocked[0] : row.blocked }),
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "unblock", id: row.blocked_id }, text: "Débloquer" })
      ]))
      : h("p", { class: "meta", text: "Tu n'as bloqué personne." })
  ]);
}

function moderationCard() {
  const reportNodes = reports.length
    ? reports.map((report) => h("p", { text: `${report.target_type === "reply" ? "Réponse" : report.target_type === "user" ? "Membre" : "Message"} · ${formatStamp(report.created_at)} · ${report.reason}` }))
    : [h("p", { class: "meta", text: "Aucun signalement." })];
  const suspensionNodes = suspensions.length
    ? suspensions.map((row) => {
      const person = Array.isArray(row.person) ? row.person[0] : row.person;
      return h("div", { class: "row-actions" }, [
        authorNode({ author: person }),
        h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "unsuspend", id: row.user_id }, text: "Lever la suspension" })
      ]);
    })
    : [h("p", { class: "meta", text: "Aucune suspension." })];
  return h("section", { class: "card stack" }, [
    h("h2", { text: "Modération" }),
    h("h3", { text: "Signalements" }),
    reportNodes,
    h("h3", { text: "Suspensions" }),
    suspensionNodes,
    h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "retry-remote" }, text: "Actualiser" })
  ]);
}

function preparePersonDraft() {
  if (personDraft.previewUrl) URL.revokeObjectURL(personDraft.previewUrl);
  personDraft = { newPhotoBlob: null, previewUrl: "", removePhoto: false };
}

function prepareMemoryDraft() {
  for (const item of memoryDraft.newBlobs) URL.revokeObjectURL(item.url);
  const memory = state.editId ? library.memories.find((item) => item.id === state.editId) : null;
  memoryDraft = { newBlobs: [], keepPhotoIds: [...(memory?.photoIds || [])] };
}

function clearDraftsIfLeaving(next) {
  if (state.screen === "person-form" && next !== "person-form") preparePersonDraft();
  if (state.screen === "memory-form" && next !== "memory-form") {
    for (const item of memoryDraft.newBlobs) URL.revokeObjectURL(item.url);
    memoryDraft = { newBlobs: [], keepPhotoIds: [] };
  }
  if (state.screen === "testimony-form" && next !== "testimony-form") prepareTestimonyDraft();
}

const SHARE_APP = {
  title: "MEMOR'IA",
  text: "Découvre MEMOR'IA",
  url: "https://manobofficiel.github.io/MEMOR-IA/"
};

function mbcOpen() {
  return document.getElementById("mbc-button")?.getAttribute("aria-expanded") === "true";
}

function syncMbcMenu() {
  const menu = document.getElementById("mbc-menu");
  if (!menu) return;
  const loggedIn = Boolean(sessionUser);
  const focused = document.activeElement?.dataset?.action || "";
  menu.replaceChildren(
    h("button", { type: "button", class: "mbc-item", role: "menuitem", dataset: { action: "mbc-account" } }, [
      h("span", { text: loggedIn ? "Mon compte" : "Se connecter" }),
      loggedIn && profile?.is_verified ? verifiedMark() : null
    ]),
    h("button", { type: "button", class: "mbc-item", role: "menuitem", dataset: { action: "mbc-share" }, text: "Partager l'application" })
  );
  if (mbcOpen() && focused) menu.querySelector(`[data-action="${focused}"]`)?.focus();
}

function setMbcOpen(open, restoreFocus) {
  const button = document.getElementById("mbc-button");
  const menu = document.getElementById("mbc-menu");
  if (!button || !menu) return;
  if (open) syncMbcMenu();
  button.setAttribute("aria-expanded", open ? "true" : "false");
  menu.hidden = !open;
  if (open) menu.querySelector("[role='menuitem']")?.focus();
  else if (restoreFocus) button.focus();
}

function closeMbcMenu(restoreFocus) {
  if (!mbcOpen()) return;
  setMbcOpen(false, restoreFocus);
}

async function copyAppLink(url) {
  try {
    if (navigator.clipboard?.writeText) await navigator.clipboard.writeText(url);
    else throw new Error("clipboard");
  } catch {
    const field = document.createElement("textarea");
    field.value = url;
    field.setAttribute("readonly", "");
    field.style.position = "fixed";
    field.style.left = "-9999px";
    document.body.append(field);
    field.select();
    document.execCommand("copy");
    field.remove();
  }
  toast("Lien copié");
}

async function shareApp() {
  closeMbcMenu(false);
  if (typeof navigator.share === "function") {
    try {
      await navigator.share(SHARE_APP);
      return;
    } catch (error) {
      if (error?.name === "AbortError") return;
    }
  }
  await copyAppLink(SHARE_APP.url);
}

async function show(screen, extra = {}) {
  closeMbcMenu(false);
  clearDraftsIfLeaving(screen);
  if (Object.prototype.hasOwnProperty.call(extra, "personId") && extra.personId !== state.personId) {
    state.guestEditId = null;
  }
  state.screen = screen;
  if (extra.liveId) state.liveId = extra.liveId;
  if (extra.cinemaId) state.cinemaId = extra.cinemaId;
  if (screen !== "cinema-room") state.cinemaMode = false;
  if (screen !== "live-room") stopLiveChannel();
  if (Object.prototype.hasOwnProperty.call(extra, "personId")) state.personId = extra.personId;
  if (Object.prototype.hasOwnProperty.call(extra, "editId")) state.editId = extra.editId;
  else if (!["person-form", "memory-form", "testimony-form"].includes(screen)) state.editId = null;
  if (screen !== "person") state.guestEditId = null;
  if (screen === "person-form") preparePersonDraft();
  if (screen === "memory-form") prepareMemoryDraft();
  if (screen === "testimony-form") prepareTestimonyDraft();
  if (screen === "live-room" && state.liveId) await refreshLiveRoom(false);
  if (screen === "private-mail") await refreshPrivate(false);
  await render({ scroll: true });
  if (screen === "live-room" && state.liveId) watchLive(state.liveId);
}

async function guardLeave() {
  if (state.screen === "person-form") {
    const form = document.getElementById("person-form");
    if (!form) return true;
    const data = new FormData(form);
    const person = state.editId ? library.lovedOnes.find((item) => item.id === state.editId) : null;
    const same = person
      && data.get("name") === person.name
      && data.get("relation") === person.relation
      && (data.get("birth") || "") === (person.birthDate || "")
      && (data.get("death") || "") === (person.deathDate || "")
      && !personDraft.newPhotoBlob
      && !personDraft.removePhoto;
    const dirty = ["name", "relation", "birth", "death"].some((key) => String(data.get(key) || "").trim()) || personDraft.newPhotoBlob || personDraft.removePhoto;
    if (same || !dirty) return true;
    return confirmDialog({ title: "Abandonner les modifications ?", message: "Ce qui n'est pas enregistré sera perdu.", confirmLabel: "Abandonner", danger: true });
  }
  if (state.screen === "memory-form") {
    const form = document.getElementById("memory-form");
    if (!form) return true;
    const memory = state.editId ? library.memories.find((item) => item.id === state.editId) : null;
    const photosChanged = memoryDraft.newBlobs.length > 0 || (memory && memoryDraft.keepPhotoIds.join() !== (memory.photoIds || []).join());
    const dirty = memory
      ? form.text.value.trim() !== memory.text || (form.date.value || "") !== (memory.memoryDate || "") || photosChanged
      : Boolean(form.text.value.trim() || form.date.value || memoryDraft.newBlobs.length);
    if (!dirty) return true;
    return confirmDialog({ title: "Abandonner les modifications ?", message: "Ce souvenir n'est pas encore enregistré.", confirmLabel: "Abandonner", danger: true });
  }
  if (state.screen === "testimony-form") {
    const form = document.getElementById("testimony-form");
    if (!form) return true;
    const story = state.editId ? library.testimonies.find((item) => item.id === state.editId) : null;
    const dirty = story
      ? form.title.value.trim() !== story.title
        || form.text.value.trim() !== story.text
        || form.category.value !== story.category
        || (form.date.value || "") !== (story.experienceDate || "")
        || (form.lovedOne.value || "") !== (story.lovedOneId || "")
        || testimonyDraft.photoBlob || testimonyDraft.removePhoto
        || testimonyDraft.audioBlob || testimonyDraft.removeAudio || testimonyDraft.recording
      : Boolean(form.title.value.trim() || form.text.value.trim() || form.category.value || form.date.value || form.lovedOne.value || testimonyDraft.photoBlob || testimonyDraft.audioBlob || testimonyDraft.recording);
    if (!dirty) return true;
    return confirmDialog({ title: "Abandonner les modifications ?", message: "Ce témoignage n'est pas encore enregistré.", confirmLabel: "Abandonner", danger: true });
  }
  return true;
}

async function navigate(screen, extra = {}) {
  if (!(await guardLeave())) return;
  await show(screen, extra);
}

function syncRelationChips(value) {
  document.querySelectorAll("[data-action='relation']").forEach((chip) => {
    chip.setAttribute("aria-pressed", chip.dataset.value === value ? "true" : "false");
  });
}

async function savePerson(form) {
  try {
    const data = new FormData(form);
    const editing = Boolean(state.editId);
    const result = await saveLovedOne({
      id: state.editId,
      name: data.get("name"),
      relation: data.get("relation"),
      birthDate: data.get("birth") || null,
      deathDate: data.get("death") || null,
      photoBlob: personDraft.newPhotoBlob,
      removePhoto: personDraft.removePhoto && !personDraft.newPhotoBlob
    });
    forgetPhotos(result.removedPhotoIds);
    await reload();
    state.personId = result.record.id;
    toast(editing ? "Modifications enregistrées." : "Proche ajouté.");
    await show("person", { personId: result.record.id, editId: null });
  } catch (error) {
    setFormError(form, localErrorMessage(error));
  }
}

async function submitMemory(form) {
  try {
    const editing = Boolean(state.editId);
    const result = await saveMemory({
      id: state.editId,
      lovedOneId: state.personId,
      text: form.text.value,
      memoryDate: form.date.value || null,
      keepPhotoIds: memoryDraft.keepPhotoIds,
      photoBlobs: memoryDraft.newBlobs.map((item) => item.blob)
    });
    forgetPhotos(result.removedPhotoIds);
    await reload();
    state.scrollTo = `memory-${result.record.id}`;
    toast(editing ? "Souvenir modifié." : "Souvenir enregistré.");
    await show("person", { personId: state.personId, editId: null });
  } catch (error) {
    setFormError(form, localErrorMessage(error));
  }
}

async function saveGuest(form) {
  try {
    const editing = Boolean(state.guestEditId);
    const record = await saveGuestbook({
      id: state.guestEditId,
      lovedOneId: state.personId,
      authorName: form.author.value,
      message: form.message.value
    });
    state.guestEditId = null;
    await reload();
    state.scrollTo = `guest-${record.id}`;
    toast(editing ? "Hommage modifié." : "Hommage ajouté au livre d'or.");
    await show("person", { personId: state.personId, editId: null });
  } catch (error) {
    setFormError(form, localErrorMessage(error));
  }
}

async function removePerson(id) {
  const person = library.lovedOnes.find((item) => item.id === id);
  if (!person) return;
  const ok = await confirmDialog({
    title: "Supprimer ce proche ?",
    message: `${person.name} sera retiré de cet appareil, avec ses souvenirs et son livre d'or.`,
    confirmLabel: "Supprimer",
    danger: true
  });
  if (!ok) return;
  const result = await deleteLovedOne(id);
  forgetPhotos(result.removedPhotoIds);
  await reload();
  toast("Proche retiré de cet appareil.");
  await show("people", { personId: null, editId: null });
}

async function removeMemory(id) {
  const memory = library.memories.find((item) => item.id === id);
  if (!memory) return;
  const ok = await confirmDialog({
    title: "Supprimer ce souvenir ?",
    message: "Il sera retiré de cet appareil.",
    confirmLabel: "Supprimer",
    danger: true
  });
  if (!ok) return;
  const result = await deleteMemory(id);
  forgetPhotos(result.removedPhotoIds);
  await reload();
  toast("Souvenir supprimé.");
  await render();
}

async function removeGuest(id) {
  const ok = await confirmDialog({
    title: "Supprimer cet hommage ?",
    message: "Il sera retiré du livre d'or sur cet appareil.",
    confirmLabel: "Supprimer",
    danger: true
  });
  if (!ok) return;
  await deleteGuestbook(id);
  if (state.guestEditId === id) state.guestEditId = null;
  await reload();
  toast("Hommage supprimé.");
  await render();
}

async function refreshRemote() {
  if (!supabase || !sessionUser) return;
  try {
    profile = await ensureProfile(supabase, sessionUser);
    state.isAdmin = await loadAdminFlag(supabase, sessionUser.id);
    state.suspended = Boolean(await loadOwnSuspension(supabase, sessionUser.id));
    blocks = await loadBlocks(supabase, sessionUser.id);
    if (profile?.role === "moderator") {
      reports = await loadReports(supabase);
      suspensions = await loadSuspensions(supabase);
    } else {
      reports = [];
      suspensions = [];
    }
    if (isMod()) {
      try {
        removedItems = await loadRemovedContent(supabase);
      } catch {
        removedItems = [];
      }
    } else {
      removedItems = [];
    }
    state.remoteError = "";
  } catch {
    state.remoteError = "offline";
  }
  await refreshPrivate(false);
  await refreshPublic();
}

async function refreshPublic() {
  if (!supabase) return;
  try {
    forumPosts = await loadForum(supabase);
    if (sessionUser) state.remoteError = "";
  } catch {
    if (!sessionUser) state.remoteError = "offline";
  }
  try {
    communityTestimonies = await loadTestimonies(supabase);
    state.testimonyRemote = "";
  } catch {
    communityTestimonies = [];
    state.testimonyRemote = "schema";
  }
  try {
    sharedGuestbook = await loadGuestbookEntries(supabase);
  } catch {
    sharedGuestbook = [];
  }
  try {
    liveSessions = await loadLiveSessions(supabase);
    state.liveRemote = "";
  } catch (error) {
    liveSessions = [];
    state.liveRemote = isMissingSchema(error) ? "schema" : "offline";
  }
  if (state.screen === "live-room" && state.liveId) await refreshLiveRoom(false);
  await refreshCinema();
}

async function refreshCinema() {
  if (!supabase || state.configStatus !== "ok") {
    cinemaFilms = CINEMA_FALLBACK;
    cinemaUsingFallback = true;
    state.cinemaRemote = "";
    return;
  }
  try {
    const remote = await loadCinemaFilms(supabase);
    cinemaFilms = remote;
    cinemaUsingFallback = false;
    state.cinemaRemote = "";
  } catch (error) {
    cinemaFilms = CINEMA_FALLBACK;
    cinemaUsingFallback = true;
    state.cinemaRemote = isMissingSchema(error) ? "schema" : "offline";
  }
}

async function refreshPrivate(paint) {
  if (!supabase || !sessionUser) {
    privateMessages = [];
    teamInbox = [];
    return;
  }
  try {
    privateMessages = state.isAdmin
      ? await loadAllPrivateMessages(supabase)
      : await loadMyPrivateMessages(supabase, sessionUser.id);
    teamInbox = state.isAdmin
      ? privateMessages.filter((item) => item.kind === "proposal" && !item.parent_id).sort((a, b) => String(b.created_at).localeCompare(String(a.created_at)))
      : [];
    state.privateRemote = "";
    if (state.screen === "private-mail") {
      const unread = privateMessages.filter((item) => item.recipient_id === sessionUser.id && !item.read_at);
      for (const item of unread) {
        try { await markPrivateRead(supabase, item.id); } catch { /* la lecture reste possible */ }
      }
    }
  } catch (error) {
    privateMessages = [];
    teamInbox = [];
    state.privateRemote = isMissingSchema(error) ? "schema" : "offline";
  }
  if (paint && (state.screen === "private-mail" || state.screen === "moderation")) await render({ scroll: false });
}

function stopLiveChannel() {
  if (liveChannel && supabase) supabase.removeChannel(liveChannel);
  liveChannel = null;
}

function watchLive(liveId) {
  stopLiveChannel();
  if (!supabase || !liveId) return;
  liveChannel = supabase.channel(`live-${liveId}`)
    .on("postgres_changes", { event: "*", schema: "public", table: "live_reactions", filter: `live_id=eq.${liveId}` }, () => scheduleLiveRefresh())
    .on("postgres_changes", { event: "*", schema: "public", table: "live_comments", filter: `live_id=eq.${liveId}` }, () => scheduleLiveRefresh())
    .subscribe();
}

function scheduleLiveRefresh() {
  window.clearTimeout(state.liveTimer);
  state.liveTimer = window.setTimeout(() => { void refreshLiveRoom(true); }, 280);
}

async function refreshLiveRoom(paint) {
  const id = state.liveId;
  if (!supabase || !id) return;
  const draft = document.querySelector("[data-action='send-live-comment'] textarea")?.value || "";
  const focused = Boolean(document.activeElement?.closest?.("[data-action='send-live-comment']"));
  const previousHearts = liveSummary.hearts;
  try {
    const [comments, summary] = await Promise.all([
      loadLiveComments(supabase, id),
      loadLiveReactionSummary(supabase, id, sessionUser?.id || null)
    ]);
    if (state.liveId !== id) return;
    liveComments = comments;
    liveSummary = summary;
  } catch (error) {
    if (isMissingSchema(error)) state.liveRemote = "schema";
    return;
  }
  if (paint && state.screen === "live-room") {
    await render({ scroll: false });
    const area = document.querySelector("[data-action='send-live-comment'] textarea");
    if (area && draft) {
      area.value = draft;
      if (focused) area.focus();
    }
    if (liveSummary.hearts > previousHearts) floatHeart();
  }
}

async function bootRemote() {
  state.configStatus = configStatus();
  if (state.configStatus !== "ok") return;
  try {
    supabase = await getSupabase();
    if (!supabase) return;
    const { data } = await supabase.auth.getSession();
    sessionUser = data.session?.user ?? null;
    supabase.auth.onAuthStateChange(async (_event, session) => {
      const next = session?.user ?? null;
      const changed = (next?.id || null) !== (sessionUser?.id || null);
      sessionUser = next;
      if (!ready || !changed) return;
      profile = null;
      forumPosts = [];
      communityTestimonies = [];
      await refreshRemote();
      if (["account", "forum", "chat", "testimonies", "moderation", "live", "live-room", "private-mail", "cinema", "cinema-room"].includes(state.screen)) await render();
    });
    await refreshPublic();
    if (sessionUser) await refreshRemote();
    if (location.search.includes("code=") || location.hash.includes("access_token")) {
      state.screen = "account";
      history.replaceState({}, "", location.pathname);
    }
  } catch {
    state.remoteError = "offline";
  }
}

function rejectBlocked(form, fieldName) {
  const value = form.elements[fieldName]?.value || "";
  if (!isBlocked(value)) return false;
  if (form.elements[fieldName]) form.elements[fieldName].value = "";
  toast("Message supprimé automatiquement : contenu interdit.");
  return true;
}

async function savePost(form) {
  if (rejectBlocked(form, "body")) return;
  try {
    await publishPost(supabase, sessionUser.id, form.body.value.trim());
    await refreshRemote();
    toast("Message publié.");
    await render();
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function sendProposal(form) {
  if (rejectBlocked(form, "subject") || rejectBlocked(form, "body")) return;
  try {
    await sendPrivateProposal(supabase, sessionUser.id, {
      subject: form.subject.value.trim(),
      category: form.category.value.trim(),
      body: form.body.value.trim()
    });
    await refreshPrivate(false);
    toast("Message envoyé à l'équipe. Il reste privé.");
    await render();
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function sendPrivateReply(form) {
  if (rejectBlocked(form, "body")) return;
  try {
    await replyPrivateMessage(supabase, sessionUser.id, form.dataset.id, form.dataset.recipient, form.body.value.trim());
    await refreshPrivate(false);
    toast("Réponse privée envoyée.");
    state.scrollTo = `pm-${form.dataset.id}`;
    await render({ scroll: false });
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function submitFilm(form) {
  const youtubeId = youtubeIdFrom(form.youtube.value);
  if (!youtubeId) {
    setFormError(form, "Le lien YouTube n'est pas reconnu. Colle l'adresse de la vidéo ou son identifiant.");
    return;
  }
  if (rejectBlocked(form, "title") || (form.description.value.trim() && rejectBlocked(form, "description"))) return;
  try {
    const nextPosition = orderedCinemaFilms().reduce((max, film) => Math.max(max, Number(film.position) || 0), -1) + 1;
    await saveCinemaFilm(supabase, {
      id: form.dataset.id || null,
      title: form.title.value.trim(),
      description: form.description.value.trim(),
      youtubeId,
      category: form.category.value,
      position: nextPosition
    });
    state.cinemaEditId = null;
    await refreshCinema();
    toast(form.dataset.id ? "Film enregistré." : "Film ajouté.");
    await render();
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function submitLive(form) {
  const youtubeId = youtubeIdFrom(form.youtube.value);
  if (!youtubeId) {
    setFormError(form, "Le lien YouTube n'est pas reconnu. Colle l'adresse du direct ou son identifiant.");
    return;
  }
  if (rejectBlocked(form, "title")) return;
  try {
    const created = await createLiveSession(supabase, sessionUser.id, {
      title: form.title.value.trim(),
      youtubeId,
      status: form.status.value
    });
    await refreshPublic();
    toast("Direct publié.");
    await show("live-room", { liveId: created.id });
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function submitLiveComment(form) {
  if (rejectBlocked(form, "body")) return;
  try {
    await sendLiveComment(supabase, sessionUser.id, form.dataset.id, form.body.value.trim());
    await refreshLiveRoom(true);
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function saveReply(form) {
  if (rejectBlocked(form, "message")) return;
  try {
    await publishReply(supabase, sessionUser.id, form.dataset.id, form.message.value.trim());
    await refreshRemote();
    toast("Réponse publiée.");
    await render();
  } catch (error) {
    setFormError(form, mapWriteError(error));
  }
}

async function sendChat(form) {
  const text = form.message.value.trim();
  if (!text || state.chatPending || !supabase || !sessionUser) return;
  form.message.value = "";
  state.chatPending = true;
  const userRow = await addChatMessage({ role: "user", content: text, crisis: isAcuteCrisis(text) });
  await reload();
  state.focusId = `msg-${userRow.id}`;
  await render();
  try {
    const history = library.chat.slice(-12).map((message) => ({ role: message.role, content: message.content }));
    const result = await sendToMemoria(supabase, history);
    if (result.ok) {
      const row = await addChatMessage({ role: "assistant", content: result.reply, crisis: result.crisis });
      state.focusId = `msg-${row.id}`;
    } else if (isAcuteCrisis(text)) {
      const row = await addChatMessage({ role: "assistant", content: CRISIS_REPLY, crisis: true });
      state.focusId = `msg-${row.id}`;
    } else if (result.code === "unconfigured") {
      toast("IA MEMORIA arrive bientôt : la clé du serveur n'est pas encore en place.");
    } else if (result.code === "missing") {
      toast("IA MEMORIA arrive bientôt : la fonction du serveur n'est pas encore publiée.");
    } else if (mentionsDistress(text)) {
      toast(`IA MEMORIA n'a pas pu répondre. ${DISTRESS_NOTE}`);
    } else {
      toast("IA MEMORIA n'a pas pu répondre. Réessaie dans un instant.");
    }
  } catch {
    if (isAcuteCrisis(text)) {
      const row = await addChatMessage({ role: "assistant", content: CRISIS_REPLY, crisis: true });
      state.focusId = `msg-${row.id}`;
    } else {
      toast(mentionsDistress(text) ? DISTRESS_NOTE : "La connexion a été interrompue. Réessaie dans un instant.");
    }
  } finally {
    state.chatPending = false;
    await reload();
    await render();
  }
}

async function onSignIn(form) {
  const { error } = await supabase.auth.signInWithPassword({
    email: form.email.value.trim(),
    password: form.password.value
  });
  if (error) {
    setFormError(form, mapAuthError(error));
    return;
  }
  sessionUser = (await supabase.auth.getSession()).data.session?.user ?? sessionUser;
  await refreshRemote();
  toast("Te voilà connecté.");
  await render();
}

async function onSignUp(form) {
  const displayName = form.displayName.value.trim();
  if (isBlocked(displayName)) {
    setFormError(form, "Ce nom n'est pas accepté.");
    return;
  }
  const { data, error } = await supabase.auth.signUp({
    email: form.email.value.trim(),
    password: form.password.value,
    options: { data: { display_name: displayName }, emailRedirectTo: redirectTo() }
  });
  if (error) {
    setFormError(form, mapAuthError(error));
    return;
  }
  if (!data.session) {
    form.reset();
    toast("Compte créé. Ouvre l'e-mail de confirmation, puis reviens te connecter.");
    return;
  }
  sessionUser = data.session.user;
  await refreshRemote();
  toast("Compte créé.");
  await render();
}

async function onMagicLink(button) {
  const form = button.closest("form");
  const email = form.querySelector('input[type="email"]');
  if (!email.checkValidity()) {
    email.reportValidity();
    return;
  }
  const displayName = form.displayName?.value?.trim() || "";
  const { error } = await supabase.auth.signInWithOtp({
    email: email.value.trim(),
    options: {
      emailRedirectTo: redirectTo(),
      data: displayName ? { display_name: displayName } : undefined
    }
  });
  if (error) setFormError(form, mapAuthError(error));
  else toast("Lien envoyé. Ouvre-le sur cet appareil, puis reviens dans Memor'ia.");
}

async function onReport(kind, id) {
  const reason = await reportDialog(kind === "user");
  if (!reason) return;
  if (isBlocked(reason)) {
    toast("Message supprimé automatiquement : contenu interdit.");
    return;
  }
  try {
    await reportContent(supabase, sessionUser.id, kind, id, reason);
    await refreshRemote();
    toast("Signalement envoyé. Il reste en file pour le modérateur. Le message n'est pas retiré tout seul.");
    await render();
  } catch (error) {
    toast(mapWriteError(error));
  }
}

function confirmDialog({ title, message, confirmLabel, danger }) {
  if (dialogOpen) return Promise.resolve(false);
  dialogOpen = true;
  return new Promise((resolve) => {
    const root = document.getElementById("dialog-root");
    const previously = document.activeElement;
    const overlay = h("div", { class: "modal-back" }, [
      h("div", { class: "modal", role: "alertdialog", "aria-modal": "true", "aria-labelledby": "modal-title", "aria-describedby": "modal-text" }, [
        h("h2", { id: "modal-title", text: title }),
        h("p", { id: "modal-text", text: message }),
        h("div", { class: "row-actions" }, [
          h("button", { type: "button", class: "btn btn-secondary", id: "modal-cancel", text: "Annuler" }),
          h("button", { type: "button", class: danger ? "btn btn-danger" : "btn btn-primary", id: "modal-ok", text: confirmLabel })
        ])
      ])
    ]);
    const finish = (value) => {
      dialogOpen = false;
      root.replaceChildren();
      previously?.focus?.();
      resolve(value);
    };
    root.replaceChildren(overlay);
    const dialog = overlay.querySelector(".modal");
    overlay.addEventListener("click", (event) => { if (event.target === overlay) finish(false); });
    dialog.addEventListener("keydown", (event) => {
      if (event.key === "Escape") {
        event.preventDefault();
        event.stopPropagation();
        finish(false);
      }
      trapFocus(dialog, event);
    });
    dialog.querySelector("#modal-cancel").addEventListener("click", () => finish(false));
    dialog.querySelector("#modal-ok").addEventListener("click", () => finish(true));
    dialog.querySelector("#modal-cancel").focus();
  });
}

function reportDialog(aboutUser) {
  if (dialogOpen) return Promise.resolve(null);
  dialogOpen = true;
  return new Promise((resolve) => {
    const root = document.getElementById("dialog-root");
    const previously = document.activeElement;
    const overlay = h("div", { class: "modal-back" }, [
      h("form", { class: "modal", role: "dialog", "aria-modal": "true", "aria-labelledby": "modal-title" }, [
        h("h2", { id: "modal-title", text: aboutUser ? "Signaler ce membre" : "Signaler" }),
        h("p", { text: aboutUser
          ? "Dis-nous ce qui ne va pas. L'équipe pourra relire ce signalement."
          : "Dis-nous ce qui ne va pas. Le message sera retiré de la vue publique en attendant une relecture." }),
        h("div", { class: "choices" }, REPORT_REASONS.map((reason, index) => h("label", {}, [
          h("input", { type: "radio", name: "reason", value: reason, required: index === 0 ? "required" : null }),
          h("span", { text: reason })
        ]))),
        field("Précision, si tu veux", h("input", { name: "detail", type: "text", maxlength: "240" })),
        h("div", { class: "row-actions" }, [
          h("button", { type: "button", class: "btn btn-secondary", id: "modal-cancel", text: "Annuler" }),
          h("button", { type: "submit", class: "btn btn-primary", text: "Envoyer" })
        ])
      ])
    ]);
    const finish = (value) => {
      dialogOpen = false;
      root.replaceChildren();
      previously?.focus?.();
      resolve(value);
    };
    root.replaceChildren(overlay);
    const form = overlay.querySelector("form");
    overlay.addEventListener("click", (event) => { if (event.target === overlay) finish(null); });
    form.addEventListener("keydown", (event) => {
      if (event.key === "Escape") {
        event.preventDefault();
        event.stopPropagation();
        finish(null);
      }
      trapFocus(form, event);
    });
    form.querySelector("#modal-cancel").addEventListener("click", () => finish(null));
    form.addEventListener("submit", (event) => {
      event.preventDefault();
      event.stopPropagation();
      if (!form.reportValidity()) return;
      const chosen = form.querySelector('input[name="reason"]:checked');
      const detail = form.detail.value.trim();
      const reason = detail ? `${chosen.value} — ${detail}` : chosen.value;
      finish(reason.slice(0, 500));
    });
    form.querySelector("input")?.focus();
  });
}

function trapFocus(container, event) {
  if (event.key !== "Tab") return;
  const items = [...container.querySelectorAll("button, input, textarea, a")].filter((el) => !el.disabled && !el.hidden);
  if (!items.length) return;
  const first = items[0];
  const last = items[items.length - 1];
  if (event.shiftKey && document.activeElement === first) {
    event.preventDefault();
    last.focus();
  } else if (!event.shiftKey && document.activeElement === last) {
    event.preventDefault();
    first.focus();
  }
}

function syncLightbox() {
  const root = document.getElementById("lightbox-root");
  if (!state.lightboxId) {
    root.replaceChildren();
    return;
  }
  const url = photoUrls.get(state.lightboxId);
  if (!url) {
    root.replaceChildren();
    return;
  }
  root.replaceChildren(h("div", { class: "lightbox", role: "dialog", "aria-modal": "true", "aria-label": "Photo" }, [
    h("button", { type: "button", class: "btn btn-secondary", dataset: { action: "close-lightbox" }, text: "Fermer" }),
    h("img", { src: url, alt: state.lightboxAlt || "Photo" })
  ]));
  root.querySelector("button")?.focus();
}

async function loadBitmap(file) {
  if (file.size > 20 * 1024 * 1024) throw new Error("size");
  if ("createImageBitmap" in window) {
    try {
      return await createImageBitmap(file, { imageOrientation: "from-image" });
    } catch {
      /* Repli ci-dessous pour les formats que le navigateur ouvre autrement. */
    }
  }
  const url = URL.createObjectURL(file);
  try {
    const img = new Image();
    await new Promise((resolve, reject) => {
      img.onload = resolve;
      img.onerror = () => reject(new Error("format"));
      img.src = url;
    });
    return img;
  } finally {
    URL.revokeObjectURL(url);
  }
}

async function compressImage(file) {
  const source = await loadBitmap(file);
  const width0 = source.width || source.naturalWidth;
  const height0 = source.height || source.naturalHeight;
  if (!width0 || !height0) throw new Error("format");
  const scale = Math.min(1, 1600 / Math.max(width0, height0));
  const width = Math.max(1, Math.round(width0 * scale));
  const height = Math.max(1, Math.round(height0 * scale));
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d", { alpha: false });
  ctx.fillStyle = "#ffffff";
  ctx.fillRect(0, 0, width, height);
  ctx.drawImage(source, 0, 0, width, height);
  if (typeof source.close === "function") source.close();
  const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/jpeg", 0.82));
  if (!blob) throw new Error("format");
  return blob;
}

function audioContentType(file) {
  const raw = String(file.type || "").split(";")[0].trim().toLowerCase();
  if (raw === "audio/mp3") return "audio/mpeg";
  if (raw.startsWith("audio/")) return raw;
  const name = file.name || "";
  if (/\.mp3$/i.test(name)) return "audio/mpeg";
  if (/\.(m4a|mp4)$/i.test(name)) return "audio/mp4";
  if (/\.wav$/i.test(name)) return "audio/wav";
  if (/\.ogg$/i.test(name)) return "audio/ogg";
  return "";
}

async function onTestimonyPhoto(input) {
  const file = input.files?.[0];
  input.value = "";
  if (!file) return;
  try {
    const blob = await compressImage(file);
    if (testimonyDraft.photoPreviewUrl) URL.revokeObjectURL(testimonyDraft.photoPreviewUrl);
    testimonyDraft.photoBlob = blob;
    testimonyDraft.photoPreviewUrl = URL.createObjectURL(blob);
    testimonyDraft.removePhoto = false;
    paintTestimonyPhoto();
  } catch (error) {
    toast(localErrorMessage(error));
  }
}

function onTestimonyAudio(input) {
  const file = input.files?.[0];
  input.value = "";
  if (!file) return;
  const type = audioContentType(file);
  if (!type) {
    toast("Ce fichier audio n'est pas reconnu. Essaie un MP3, M4A, WAV ou WebM.");
    return;
  }
  if (file.size > 8 * 1024 * 1024) {
    toast("Le son est trop lourd (8 Mo maximum, environ 3 minutes).");
    return;
  }
  setTestimonyAudio(file, type);
}

async function onPersonPhoto(input) {
  const file = input.files?.[0];
  input.value = "";
  if (!file) return;
  try {
    const blob = await compressImage(file);
    if (personDraft.previewUrl) URL.revokeObjectURL(personDraft.previewUrl);
    personDraft.newPhotoBlob = blob;
    personDraft.previewUrl = URL.createObjectURL(blob);
    personDraft.removePhoto = false;
    paintPersonPreview();
  } catch (error) {
    toast(localErrorMessage(error));
  }
}

async function onMemoryPhotos(input) {
  const files = [...input.files];
  input.value = "";
  const room = 4 - memoryDraft.keepPhotoIds.length - memoryDraft.newBlobs.length;
  if (room <= 0) {
    toast("Quatre photos au maximum par souvenir.");
    return;
  }
  if (files.length > room) toast("Quatre photos au maximum par souvenir.");
  for (const file of files.slice(0, room)) {
    try {
      const blob = await compressImage(file);
      memoryDraft.newBlobs.push({ localId: `local-${Date.now()}-${memoryDraft.newBlobs.length}`, blob, url: URL.createObjectURL(blob) });
    } catch (error) {
      toast(localErrorMessage(error));
    }
  }
  paintMemoryPreviews();
}

function ensureRecognition() {
  const SpeechRecognition = window.SpeechRecognition || window.webkitSpeechRecognition;
  if (!SpeechRecognition) return null;
  if (recognition) return recognition;
  recognition = new SpeechRecognition();
  recognition.lang = "fr-FR";
  recognition.interimResults = true;
  recognition.continuous = false;
  recognition.onresult = (event) => {
    const text = Array.from(event.results).map((result) => result[0].transcript).join("");
    if (!dictateTarget) return;
    dictateTarget.value = dictateBase ? `${dictateBase} ${text}` : text;
  };
  recognition.onerror = () => toast("Microphone indisponible ou autorisation refusée.");
  recognition.onend = () => {
    document.querySelectorAll(".mic-button").forEach((button) => {
      button.classList.remove("recording");
      button.setAttribute("aria-pressed", "false");
    });
  };
  return recognition;
}

function startDictation(button) {
  const engine = ensureRecognition();
  const target = document.getElementById(button.dataset.target);
  if (!engine || !target) {
    toast("La dictée vocale n'est pas disponible dans ce navigateur.");
    return;
  }
  dictateTarget = target;
  dictateBase = target.value.trim();
  try {
    engine.start();
    button.classList.add("recording");
    button.setAttribute("aria-pressed", "true");
  } catch {
    /* Une écoute est déjà en cours. */
  }
}

const MUSIC_SRC = "./assets/audio/handel-hallelujah.m4a";
const MUSIC_KEY = "memoria-music";
const MUSIC_VOLUME = 0.25;
let musicAudio = null;
let musicUnlocked = false;
let musicFadeToken = 0;

function musicEnabled() {
  return localStorage.getItem(MUSIC_KEY) !== "off";
}

function musicShouldPlay() {
  if (!musicEnabled() || !musicUnlocked || document.hidden) return false;
  if (state.screen === "cinema-room" || state.screen === "live-room") return false;
  if (testimonyDraft.recording) return false;
  return true;
}

function ensureMusic() {
  if (musicAudio) return musicAudio;
  const audio = new Audio(MUSIC_SRC);
  audio.loop = true;
  audio.preload = "auto";
  audio.volume = 0;
  musicAudio = audio;
  return audio;
}

function fadeMusic(target) {
  const audio = ensureMusic();
  const token = ++musicFadeToken;
  const reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  const from = audio.volume;
  const finish = () => {
    if (token !== musicFadeToken) return;
    audio.volume = Math.min(1, Math.max(0, target));
    if (target === 0) audio.pause();
  };
  if (reduce) {
    if (target > 0 && audio.paused) {
      audio.volume = target;
      audio.play().catch(() => {});
      return;
    }
    finish();
    return;
  }
  if (target > 0 && audio.paused) {
    audio.volume = 0;
    audio.play().then(() => {
      if (token === musicFadeToken) runMusicFade(audio, token, 0, target);
    }).catch(() => {});
    return;
  }
  runMusicFade(audio, token, from, target);
}

function runMusicFade(audio, token, from, target) {
  const start = performance.now();
  function step(now) {
    if (token !== musicFadeToken) return;
    const t = Math.min(1, Math.max(0, (now - start) / 700));
    audio.volume = Math.min(1, Math.max(0, from + (target - from) * t));
    if (t < 1) requestAnimationFrame(step);
    else if (target === 0) audio.pause();
  }
  requestAnimationFrame(step);
}

function syncMusic() {
  if (musicShouldPlay()) {
    if (musicAudio && !musicAudio.paused && Math.abs(musicAudio.volume - MUSIC_VOLUME) < 0.02) return;
    fadeMusic(MUSIC_VOLUME);
    return;
  }
  if (musicAudio && !musicAudio.paused) fadeMusic(0);
}

function syncMusicButton() {
  const button = document.getElementById("music-toggle");
  if (!button) return;
  const on = musicEnabled();
  button.setAttribute("aria-pressed", on ? "true" : "false");
  button.setAttribute("aria-label", on ? "Couper la musique" : "Mettre la musique");
}

function armMusic() {
  const unlock = (event) => {
    if (event.target?.closest?.("#music-toggle")) return;
    musicUnlocked = true;
    document.removeEventListener("pointerdown", unlock, true);
    document.removeEventListener("keydown", unlock, true);
    syncMusic();
  };
  document.addEventListener("pointerdown", unlock, true);
  document.addEventListener("keydown", unlock, true);
  document.addEventListener("visibilitychange", () => syncMusic());
  syncMusicButton();
}

function bind() {
  armMusic();
  document.getElementById("music-toggle")?.addEventListener("click", () => {
    musicUnlocked = true;
    localStorage.setItem(MUSIC_KEY, musicEnabled() ? "off" : "on");
    syncMusicButton();
    syncMusic();
  });
  document.getElementById("mbc-button")?.addEventListener("click", () => {
    setMbcOpen(!mbcOpen(), false);
  });

  document.getElementById("back-button").addEventListener("click", async () => {
    const meta = screenMeta();
    if (!meta.back || !(await guardLeave())) return;
    if (meta.back === "person") await show("person", { personId: state.personId, editId: null });
    else await show(meta.back, {});
  });

  document.addEventListener("click", (event) => {
    if (dialogOpen) return;
    const button = event.target.closest("button");
    if (!button || busy) return;
    if (button.classList.contains("tab")) {
      void navigate(button.dataset.screen);
      return;
    }
    const action = button.dataset.action;
    if (!action) return;
    handleAction(action, button).catch(() => toast("Une erreur est survenue. Réessaie."));
  });

  document.addEventListener("submit", (event) => {
    const form = event.target;
    if (!(form instanceof HTMLFormElement) || form.closest("#dialog-root")) return;
    event.preventDefault();
    if (busy || dialogOpen) return;
    if (!form.checkValidity()) {
      form.reportValidity();
      return;
    }
    handleSubmit(form).catch(() => toast("Une erreur est survenue. Réessaie."));
  });

  document.addEventListener("change", (event) => {
    if (event.target.id === "terms-check") {
      const accept = document.getElementById("terms-accept");
      if (accept) accept.disabled = !event.target.checked;
    }
    if (event.target.id === "person-photo") void onPersonPhoto(event.target);
    if (event.target.id === "memory-photos") void onMemoryPhotos(event.target);
    if (event.target.id === "testimony-photo") void onTestimonyPhoto(event.target);
    if (event.target.id === "testimony-audio") onTestimonyAudio(event.target);
  });

  document.addEventListener("input", (event) => {
    if (event.target.id === "person-relation") syncRelationChips(event.target.value);
  });

  document.addEventListener("click", (event) => {
    const slot = document.getElementById("mbc-slot");
    if (mbcOpen() && slot && !slot.contains(event.target)) closeMbcMenu(false);
  });

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && state.cinemaMode && !dialogOpen) {
      event.preventDefault();
      state.cinemaMode = false;
      if (document.fullscreenElement) document.exitFullscreen?.().catch(() => {});
      void render({ scroll: false });
      return;
    }
    if (mbcOpen() && !dialogOpen) {
      const menu = document.getElementById("mbc-menu");
      if (event.key === "Escape") {
        event.preventDefault();
        closeMbcMenu(true);
        return;
      }
      if (event.key === "ArrowDown" || event.key === "ArrowUp") {
        const items = [...(menu?.querySelectorAll("[role='menuitem']") || [])];
        if (!items.length) return;
        event.preventDefault();
        const index = items.indexOf(document.activeElement);
        const next = event.key === "ArrowDown" ? index + 1 : index - 1;
        items[(next + items.length) % items.length].focus();
        return;
      }
      if (menu) trapFocus(menu, event);
    }
    if (event.key === "Escape" && !dialogOpen && state.lightboxId) {
      state.lightboxId = "";
      syncLightbox();
    }
  });
}

async function handleAction(action, button) {
  busy = true;
  try {
  if (action === "cinema-filter") {
    state.cinemaFilter = button.dataset.value || "all";
    await render({ scroll: false });
    return;
  }
  if (action === "open-film") return navigate("cinema-room", { cinemaId: button.dataset.id });
  if (action === "cinema-mode") {
    state.cinemaMode = !state.cinemaMode;
    if (!state.cinemaMode && document.fullscreenElement) {
      try { await document.exitFullscreen(); } catch { /* le plein écran est déjà fermé */ }
    }
    await render({ scroll: false });
    return;
  }
  if (action === "cinema-fullscreen") {
    const stage = document.querySelector(".cinema-stage, .player");
    try {
      if (document.fullscreenElement) await document.exitFullscreen();
      else await stage?.requestFullscreen?.();
    } catch {
      toast("Le plein écran n'est pas disponible ici.");
    }
    return;
  }
  if (action === "edit-film") {
    state.cinemaEditId = button.dataset.id;
    return navigate("cinema");
  }
  if (action === "cancel-film-edit") {
    state.cinemaEditId = null;
    await render({ scroll: false });
    return;
  }
  if (action === "publish-film") {
    const film = cinemaFilms.find((item) => item.id === button.dataset.id);
    if (!film) return;
    try {
      await setCinemaPublished(supabase, film.id, !film.is_published);
      await refreshCinema();
      toast(film.is_published ? "Film masqué." : "Film publié.");
      await render({ scroll: false });
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "move-film") {
    const ordered = orderedCinemaFilms();
    const index = ordered.findIndex((item) => item.id === button.dataset.id);
    const next = index + Number(button.dataset.direction || 0);
    if (index < 0 || next < 0 || next >= ordered.length) return;
    const ids = ordered.map((item) => item.id);
    [ids[index], ids[next]] = [ids[next], ids[index]];
    try {
      await saveCinemaOrder(supabase, ids);
      await refreshCinema();
      await render({ scroll: false });
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "delete-film") {
    const ok = await confirmDialog({
      title: "Supprimer ce film ?",
      message: "Il disparaît de Cinéma. Tu pourras le remettre plus tard avec son lien YouTube.",
      confirmLabel: "Supprimer",
      danger: true
    });
    if (!ok) return;
    try {
      await deleteCinemaFilm(supabase, button.dataset.id);
      if (state.cinemaEditId === button.dataset.id) state.cinemaEditId = null;
      await refreshCinema();
      toast("Film supprimé.");
      await render({ scroll: false });
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "mbc-account") {
    closeMbcMenu(false);
    return navigate("account");
  }
  if (action === "mbc-share") return shareApp();
  if (action === "go") return navigate(button.dataset.screen);
  if (action === "open-live") return navigate("live-room", { liveId: button.dataset.id });
  if (action === "proposal-category") {
    const input = document.getElementById("proposal-category");
    if (input) input.value = button.dataset.value || "";
    document.querySelectorAll("[data-action='proposal-category']").forEach((chip) => {
      chip.setAttribute("aria-pressed", chip.dataset.value === button.dataset.value ? "true" : "false");
    });
    return;
  }
  if (action === "open-private") {
    try {
      await markPrivateRead(supabase, button.dataset.id);
    } catch { /* le fil s'ouvre quand même */ }
    state.scrollTo = `pm-${button.dataset.id}`;
    return navigate("private-mail");
  }
  if (action === "send-heart") {
    if (!sessionUser) return navigate("account");
    if (!termsOk() || state.suspended) {
      toast("Accepte les règles du forum pour participer.");
      return;
    }
    floatHeart();
    try {
      await sendHeart(supabase, sessionUser.id, button.dataset.id);
      await refreshLiveRoom(true);
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "toggle-like") {
    if (!sessionUser) return navigate("account");
    if (!termsOk() || state.suspended) {
      toast("Accepte les règles du forum pour participer.");
      return;
    }
    try {
      await toggleLike(supabase, sessionUser.id, button.dataset.id, liveSummary.liked);
      await refreshLiveRoom(true);
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "live-status") {
    try {
      await updateLiveStatus(supabase, button.dataset.id, button.dataset.status);
      await refreshPublic();
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "add-person") return navigate("person-form", { editId: null });
  if (action === "open-person") return navigate("person", { personId: button.dataset.id, editId: null });
  if (action === "edit-person") return navigate("person-form", { personId: button.dataset.id, editId: button.dataset.id });
  if (action === "add-memory") return navigate("memory-form", { personId: state.personId, editId: null });
  if (action === "edit-memory") return navigate("memory-form", { personId: state.personId, editId: button.dataset.id });
  if (action === "add-testimony") return navigate("testimony-form", { editId: null });
  if (action === "edit-testimony") return navigate("testimony-form", { editId: button.dataset.id });
  if (action === "filter-testimony") {
    state.testimonyFilter = button.dataset.value || "all";
    await render();
    return;
  }
  if (action === "testimony-category") {
    testimonyDraft.category = button.dataset.value || "";
    const input = document.getElementById("testimony-category");
    if (input) input.value = testimonyDraft.category;
    document.querySelectorAll("[data-action='testimony-category']").forEach((chip) => {
      chip.setAttribute("aria-pressed", chip.dataset.value === testimonyDraft.category ? "true" : "false");
    });
    return;
  }
  if (action === "record-audio") return startRecording();
  if (action === "stop-audio") {
    finishRecording(false);
    return;
  }
  if (action === "remove-testimony-photo") {
    if (testimonyDraft.photoPreviewUrl) URL.revokeObjectURL(testimonyDraft.photoPreviewUrl);
    testimonyDraft.photoPreviewUrl = "";
    testimonyDraft.photoBlob = null;
    testimonyDraft.removePhoto = true;
    paintTestimonyPhoto();
    return;
  }
  if (action === "remove-testimony-audio") {
    if (testimonyDraft.audioPreviewUrl) URL.revokeObjectURL(testimonyDraft.audioPreviewUrl);
    testimonyDraft.audioPreviewUrl = "";
    testimonyDraft.audioBlob = null;
    testimonyDraft.audioType = "";
    testimonyDraft.removeAudio = true;
    paintAudioPanel();
    return;
  }
  if (action === "thanks-local") {
    const story = library.testimonies.find((item) => item.id === button.dataset.id);
    if (!story) return;
    await setTestimonyThanks(story.id, !story.thanks);
    await reload();
    await render();
    return;
  }
  if (action === "thanks-remote") {
    await setTestimonyThanksRemote(supabase, sessionUser.id, button.dataset.id, button.dataset.thanks === "1");
    await refreshRemote();
    await render();
    return;
  }
  if (action === "share-testimony") return shareTestimony(button.dataset.id);
  if (action === "share-guestbook") return shareGuestbook(button.dataset.id);
  if (action === "mod-view") {
    state.modView = button.dataset.value === "removed" ? "removed" : "reports";
    await render();
    return;
  }
  if (action === "delete-testimony") return removeTestimony(button.dataset.id);
  if (action === "delete-person") return removePerson(button.dataset.id);
  if (action === "delete-memory") return removeMemory(button.dataset.id);
  if (action === "delete-guest") return removeGuest(button.dataset.id);
  if (action === "relation") {
    const input = document.getElementById("person-relation");
    if (input) input.value = button.dataset.value || "";
    syncRelationChips(button.dataset.value || "");
    return;
  }
  if (action === "remove-person-photo") {
    if (personDraft.previewUrl) URL.revokeObjectURL(personDraft.previewUrl);
    personDraft.previewUrl = "";
    personDraft.newPhotoBlob = null;
    personDraft.removePhoto = true;
    paintPersonPreview();
    return;
  }
  if (action === "drop-kept-photo") {
    memoryDraft.keepPhotoIds = memoryDraft.keepPhotoIds.filter((id) => id !== button.dataset.id);
    paintMemoryPreviews();
    return;
  }
  if (action === "drop-new-photo") {
    const item = memoryDraft.newBlobs.find((photo) => photo.localId === button.dataset.id);
    if (item) URL.revokeObjectURL(item.url);
    memoryDraft.newBlobs = memoryDraft.newBlobs.filter((photo) => photo.localId !== button.dataset.id);
    paintMemoryPreviews();
    return;
  }
  if (action === "dictate") return startDictation(button);
  if (action === "edit-guest") {
    const note = guestbookOf(state.personId).find((item) => item.id === button.dataset.id);
    if (!note) return;
    state.guestEditId = note.id;
    const author = document.getElementById("guest-author");
    const message = document.getElementById("guest-message");
    if (author) author.value = note.authorName === "Anonyme" ? "" : note.authorName;
    if (message) {
      message.value = note.message;
      message.focus();
    }
    const submit = document.getElementById("guest-submit");
    const cancel = document.getElementById("guest-cancel");
    if (submit) submit.textContent = "Enregistrer";
    if (cancel) cancel.hidden = false;
    return;
  }
  if (action === "cancel-guest") {
    state.guestEditId = null;
    document.getElementById("guest-form")?.reset();
    const submit = document.getElementById("guest-submit");
    const cancel = document.getElementById("guest-cancel");
    if (submit) submit.textContent = "Laisser un hommage";
    if (cancel) cancel.hidden = true;
    return;
  }
  if (action === "open-lightbox") {
    state.lightboxId = button.dataset.id;
    state.lightboxAlt = button.dataset.alt || "Photo";
    syncLightbox();
    return;
  }
  if (action === "close-lightbox") {
    state.lightboxId = "";
    syncLightbox();
    return;
  }
  if (action === "toggle-replies") {
    const box = document.getElementById(`composer-${button.dataset.id}`);
    if (!box) return;
    box.hidden = !box.hidden;
    button.setAttribute("aria-expanded", box.hidden ? "false" : "true");
    if (!box.hidden) box.querySelector("textarea")?.focus();
    return;
  }
  if (action === "auth-mode") {
    state.authMode = button.dataset.mode === "signup" ? "signup" : "login";
    await render();
    return;
  }
  if (action === "magic-link") return onMagicLink(button);
  if (action === "retry-remote") {
    await refreshRemote();
    toast(state.remoteError ? "Le serveur ne répond pas." : "C'est à jour.");
    await render();
    return;
  }
  if (action === "sign-out") {
    await supabase.auth.signOut();
    sessionUser = null;
    profile = null;
    forumPosts = [];
    blocks = [];
    reports = [];
    suspensions = [];
    state.suspended = false;
    toast("Tu es déconnecté.");
    await render();
    return;
  }
  if (action === "clear-chat") {
    const ok = await confirmDialog({
      title: "Effacer la conversation ?",
      message: "Les messages avec IA MEMORIA seront retirés de cet appareil.",
      confirmLabel: "Effacer",
      danger: true
    });
    if (!ok) return;
    await clearChat();
    await reload();
    toast("Conversation effacée.");
    await render();
    return;
  }
  if (action === "delete-content") {
    const ok = await confirmDialog({
      title: "Supprimer ce message ?",
      message: "Il sera retiré pour tout le monde.",
      confirmLabel: "Supprimer",
      danger: true
    });
    if (!ok) return;
    try {
      await setModeration(supabase, button.dataset.kind, button.dataset.id, "removed", "Suppression par l’auteur");
      if (button.dataset.kind === "testimony") {
        const local = library.testimonies.find((item) => item.sharedId === button.dataset.id);
        if (local) await attachTestimonyShare(local.id, null, null);
        await reload();
      }
      if (button.dataset.kind === "guestbook") {
        const local = library.guestbook.find((item) => item.sharedId === button.dataset.id);
        if (local) await attachGuestbookShare(local.id, null);
        await reload();
      }
      await refreshRemote();
      toast("Message supprimé.");
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "report") return onReport(button.dataset.kind, button.dataset.id);
  if (action === "block") {
    const ok = await confirmDialog({
      title: "Bloquer ce membre ?",
      message: "Tu ne verras plus ses messages, et cette personne ne pourra plus répondre aux tiens.",
      confirmLabel: "Bloquer",
      danger: true
    });
    if (!ok) return;
    try {
      await blockUser(supabase, sessionUser.id, button.dataset.id);
      await refreshRemote();
      toast("Membre bloqué.");
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "unblock") {
    try {
      await unblockUser(supabase, sessionUser.id, button.dataset.id);
      await refreshRemote();
      toast("Membre débloqué.");
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "moderate") {
    const status = button.dataset.status;
    let reason = "";
    if (status === "removed" || status === "hidden") {
      reason = await reasonDialog({
        title: status === "removed" ? "Retirer ce contenu ?" : "Masquer ce contenu ?",
        message: "Il ne sera plus visible. La raison reste notée, et tu pourras le rétablir."
      });
      if (!reason) return;
    }
    try {
      await setModeration(supabase, button.dataset.kind, button.dataset.id, status, reason);
      await refreshRemote();
      toast(status === "visible" ? "Contenu rétabli." : status === "hidden" ? "Contenu masqué." : "Contenu retiré.");
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "suspend") {
    const ok = await confirmDialog({
      title: "Suspendre ce membre ?",
      message: "Cette personne ne pourra plus publier tant que la suspension n'est pas levée.",
      confirmLabel: "Suspendre",
      danger: true
    });
    if (!ok) return;
    try {
      await suspendUser(supabase, sessionUser.id, button.dataset.id, "Suspension par la modération");
      await refreshRemote();
      toast("Membre suspendu.");
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
    return;
  }
  if (action === "unsuspend") {
    try {
      await unsuspendUser(supabase, button.dataset.id);
      await refreshRemote();
      toast("Suspension levée.");
      await render();
    } catch (error) {
      toast(mapWriteError(error));
    }
  }
  } finally {
    busy = false;
  }
}

async function handleSubmit(form) {
  if (busy) return;
  busy = true;
  try {
  const action = form.dataset.action;
  if (action === "save-person") return savePerson(form);
  if (action === "save-memory") return submitMemory(form);
  if (action === "save-testimony") return submitTestimony(form);
  if (action === "save-guest") return saveGuest(form);
  if (action === "save-post") return savePost(form);
  if (action === "save-reply") return saveReply(form);
  if (action === "send-proposal") return sendProposal(form);
  if (action === "reply-private") return sendPrivateReply(form);
  if (action === "create-live") return submitLive(form);
  if (action === "save-film") return submitFilm(form);
  if (action === "send-live-comment") return submitLiveComment(form);
  if (action === "send-chat") return sendChat(form);
  if (action === "sign-in") return onSignIn(form);
  if (action === "sign-up") return onSignUp(form);
  if (action === "accept-terms") {
    if (!document.getElementById("terms-check")?.checked) return;
    try {
      await acceptTerms(supabase, sessionUser.id);
      await refreshRemote();
      toast("Merci. Tu peux participer au forum.");
      await render();
    } catch (error) {
      setFormError(form, mapWriteError(error));
    }
    return;
  }
  if (action === "delete-account") {
    const mode = form.mode?.value || "anonymize";
    const ok = await confirmDialog({
      title: "Supprimer ton compte ?",
      message: mode === "delete_messages"
        ? "Ton compte et tes messages publiés seront effacés. Les proches et les souvenirs de cet appareil restent."
        : "Ton compte sera fermé. Tes messages restent, signés « Membre parti ». Les proches et les souvenirs de cet appareil restent.",
      confirmLabel: "Supprimer le compte",
      danger: true
    });
    if (!ok) return;
    try {
      await deleteMyAccount(supabase, mode);
      await supabase.auth.signOut();
      sessionUser = null;
      profile = null;
      toast(mode === "delete_messages" ? "Compte et messages effacés." : "Compte fermé. Les messages restent sous le nom Membre parti.");
      await render();
    } catch (error) {
      setFormError(form, mapWriteError(error));
    }
    return;
  }
  if (action === "save-profile") {
    const name = form.displayName.value.trim().replace(/\s+/g, " ").slice(0, 40);
    if (name.length < 2) {
      setFormError(form, "Le nom doit contenir au moins 2 caractères.");
      return;
    }
    if (isBlocked(name)) {
      setFormError(form, "Ce nom n'est pas accepté.");
      return;
    }
    try {
      await updateDisplayName(supabase, sessionUser.id, name);
      profile = { ...profile, display_name: name };
      toast("Nom enregistré.");
      await render();
    } catch (error) {
      setFormError(form, mapWriteError(error));
    }
  }
  } finally {
    busy = false;
  }
}

function registerServiceWorker() {
  if (!("serviceWorker" in navigator)) return;
  const hadController = Boolean(navigator.serviceWorker.controller);
  navigator.serviceWorker.addEventListener("controllerchange", () => {
    if (!hadController) return;
    const el = document.activeElement;
    if (el && (el.tagName === "INPUT" || el.tagName === "TEXTAREA")) {
      toast("Une nouvelle version est prête. Recharge la page quand tu peux.");
      return;
    }
    window.location.reload();
  });
  navigator.serviceWorker.register("./service-worker.js").catch(() => {});
}

async function init() {
  renderTabs();
  bind();
  try {
    library = await loadLibrary();
  } catch (error) {
    document.getElementById("contenu").replaceChildren(h("article", { class: "card stack" }, [
      h("h2", { text: "Souvenirs indisponibles" }),
      h("p", { text: localErrorMessage(error) })
    ]));
    updateChrome();
    registerServiceWorker();
    return;
  }
  await bootRemote();
  ready = true;
  registerServiceWorker();
  await render({ scroll: true });
}

void init();
