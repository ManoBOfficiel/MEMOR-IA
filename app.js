import { configStatus, TERMS_VERSION } from "./config.js";
import {
  acceptTerms,
  blockUser,
  deleteContent,
  ensureProfile,
  getSupabase,
  loadBlocks,
  loadForum,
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
  deleteLovedOne,
  deleteMemory,
  getPhoto,
  loadLibrary,
  saveGuestbook,
  saveLovedOne,
  saveMemory
} from "./storage.js";

const RELATIONS = ["Maman", "Papa", "Grand-mère", "Grand-père", "Conjoint", "Conjointe", "Enfant", "Frère", "Sœur", "Ami", "Amie"];
const REPORT_REASONS = ["Message blessant", "Haine ou insulte", "Spam", "Usurpation ou contenu trompeur", "Autre"];
const ICONS = {
  home: '<path d="M4 11.5 12 4l8 7.5"/><path d="M7 10.5V20h10v-9.5"/>',
  heart: '<path d="M12 19s-6.5-4.1-6.5-7.6C5.5 8.6 7.1 7.2 8.8 7.2c1.1 0 2 .5 3.2 1.8 1.2-1.3 2.1-1.8 3.2-1.8 1.7 0 3.3 1.4 3.3 4.2C18.5 14.9 12 19 12 19z"/>',
  chat: '<path d="M6 16.5 4 20l4.2-1.6A8 8 0 1 0 6 16.5z"/>',
  forum: '<path d="M5 7h14v8H8l-3 3z"/><path d="M8 11h8M8 14h5"/>',
  user: '<circle cx="12" cy="8" r="3"/><path d="M5.5 19c1.2-2.6 3.4-4 6.5-4s5.3 1.4 6.5 4"/>',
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
  lightboxId: "",
  lightboxAlt: "",
  focusId: "",
  scrollTo: ""
};

let library = { lovedOnes: [], memories: [], guestbook: [], chat: [] };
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
let personDraft = { newPhotoBlob: null, previewUrl: "", removePhoto: false };
let memoryDraft = { newBlobs: [], keepPhotoIds: [] };
let recognition = null;
let dictateBase = "";
let dictateTarget = null;
let toastTimer = 0;

const BOOL_PROPS = new Set(["checked", "disabled", "hidden", "multiple", "readOnly"]);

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

function authorOf(row) {
  const author = Array.isArray(row?.author) ? row.author[0] : row?.author;
  return author?.display_name || "Membre";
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
    case "chat": return { title: "IA MEMORIA", eyebrow: "Présence douce", back: null, tab: "chat" };
    case "forum": return { title: "Forum", eyebrow: "Communauté", back: null, tab: "forum" };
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
  document.querySelectorAll(".tab").forEach((button) => {
    const on = button.dataset.screen === meta.tab;
    button.classList.toggle("active", on);
    if (on) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  });
}

function renderTabs() {
  const nav = document.getElementById("tabbar");
  const tabs = [
    ["home", "home", "Accueil"],
    ["people", "heart", "Proches"],
    ["chat", "chat", "IA"],
    ["forum", "forum", "Forum"],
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
  if (["person", "person-form", "memory-form"].includes(state.screen)) {
    const person = currentPerson();
    const ids = person?.photoId ? [person.photoId] : [];
    for (const memory of memoriesOf(state.personId)) ids.push(...(memory.photoIds || []));
    return ids;
  }
  return [];
}

function forgetPhotos(ids) {
  for (const id of ids || []) {
    const url = photoUrls.get(id);
    if (url) URL.revokeObjectURL(url);
    photoUrls.delete(id);
  }
}

async function reload() {
  library = await loadLibrary();
}

async function render(options = {}) {
  const token = ++renderToken;
  try {
    await warm(photoIdsForScreen());
  } catch {
    /* Une photo illisible n'empêche pas le reste. */
  }
  if (token !== renderToken) return;
  const node = renderScreen();
  if (options.scroll) node.classList.add("rise");
  document.getElementById("contenu").replaceChildren(node);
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
    case "chat": return renderChat();
    case "forum": return renderForum();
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
      h("p", { class: "meta", text: "Un livre d'or conservé sur cet appareil, pour cette personne." }),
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
            h("button", { type: "button", class: "btn btn-danger", dataset: { action: "delete-guest", id: note.id }, text: "Supprimer" })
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

function renderForum() {
  if (state.configStatus !== "ok") return stack([closedCard("forum")]);
  if (!supabase || (state.remoteError && !sessionUser)) return stack([serverProblemCard()]);
  if (!sessionUser) return stack([loginPrompt("forum")]);
  if (state.remoteError || !profile) return stack([serverProblemCard(), signOutButton()]);
  if (!termsOk()) return stack([termsCard()]);
  const visible = forumPosts.filter((post) => !hiddenAuthors().has(post.author_id) || post.author_id === sessionUser.id || isMod());
  return stack([
    h("article", { class: "card stack" }, [
      h("p", { text: "Échange avec des personnes du monde entier autour de la mémoire." }),
      h("p", { class: "meta", text: "Les messages interdits sont refusés automatiquement avant publication." })
    ]),
    state.suspended ? h("article", { class: "card" }, [
      h("h2", { text: "Écriture suspendue" }),
      h("p", { text: "La modération a suspendu ta participation. Tu peux encore lire les messages." })
    ]) : postComposer(),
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
  if (status === "flagged") return h("span", { class: "badge", text: "En revue" });
  if (status === "hidden") return h("span", { class: "badge", text: "Retiré" });
  return null;
}

function postCard(post) {
  const replies = (post.replies || []).filter(visibleReply);
  return h("article", { class: "card stack post", id: `post-${post.id}` }, [
    h("div", { class: "post-head" }, [
      h("strong", { text: authorOf(post) }),
      h("span", { class: "meta", text: formatStamp(post.created_at) }),
      badge(post.moderation_status)
    ]),
    h("p", { class: "post-body", text: post.body }),
    postActions(post, "post"),
    replies.length ? h("div", { class: "replies" }, replies.map((reply) => h("div", { class: "reply stack" }, [
      h("div", { class: "post-head" }, [
        h("strong", { text: authorOf(reply) }),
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
  if (["hidden", "flagged"].includes(reply.moderation_status) && reply.author_id !== sessionUser.id && !isMod()) return false;
  if (hiddenAuthors().has(reply.author_id) && reply.author_id !== sessionUser.id && !isMod()) return false;
  return true;
}

function postActions(row, kind) {
  const mine = row.author_id === sessionUser.id;
  const actions = [];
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
      actions.push(h("button", {
        type: "button",
        class: "btn btn-secondary",
        dataset: { action: "moderate", kind, id: row.id, status: row.moderation_status === "hidden" ? "visible" : "hidden" },
        text: row.moderation_status === "hidden" ? "Rétablir" : "Retirer"
      }));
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
    "Tu peux signaler un message et bloquer un membre. Un message signalé est retiré de la vue publique en attendant une relecture.",
    "L'équipe Memor'ia peut masquer un contenu et suspendre un compte.",
    "Memor'ia n'est pas un service médical ni un espace d'urgence. En cas de détresse : 3114. En cas d'urgence : 112.",
    "Les proches, souvenirs et livres d'or restent sur ton appareil. Les messages du forum sont partagés avec les membres connectés."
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
      if (isMod()) nodes.push(moderationCard());
    }
  }
  nodes.push(h("p", { class: "hint", text: "Les proches, les souvenirs et les livres d'or de cet appareil ne sont pas envoyés sur le serveur. Ils restent ici." }));
  return stack(nodes);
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
        h("span", { text: blockedName(row) }),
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
        h("span", { text: person?.display_name || "Membre" }),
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
}

async function show(screen, extra = {}) {
  clearDraftsIfLeaving(screen);
  if (Object.prototype.hasOwnProperty.call(extra, "personId") && extra.personId !== state.personId) {
    state.guestEditId = null;
  }
  state.screen = screen;
  if (Object.prototype.hasOwnProperty.call(extra, "personId")) state.personId = extra.personId;
  if (Object.prototype.hasOwnProperty.call(extra, "editId")) state.editId = extra.editId;
  else if (screen !== "person-form" && screen !== "memory-form") state.editId = null;
  if (screen !== "person") state.guestEditId = null;
  if (screen === "person-form") preparePersonDraft();
  if (screen === "memory-form") prepareMemoryDraft();
  await render({ scroll: true });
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
    state.suspended = Boolean(await loadOwnSuspension(supabase, sessionUser.id));
    blocks = await loadBlocks(supabase, sessionUser.id);
    if (profile?.role === "moderator") {
      reports = await loadReports(supabase);
      suspensions = await loadSuspensions(supabase);
    } else {
      reports = [];
      suspensions = [];
    }
    forumPosts = termsOk() ? await loadForum(supabase, sessionUser.id, { moderator: isMod() }) : [];
    state.remoteError = "";
  } catch {
    state.remoteError = "offline";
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
      await refreshRemote();
      if (["account", "forum", "chat"].includes(state.screen)) await render();
    });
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
    toast(kind === "user"
      ? "Signalement envoyé. Une relecture pourra suivre."
      : "Signalement envoyé. Le message est retiré en attendant une relecture.");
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

function bind() {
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
  });

  document.addEventListener("input", (event) => {
    if (event.target.id === "person-relation") syncRelationChips(event.target.value);
  });

  document.addEventListener("keydown", (event) => {
    if (event.key === "Escape" && !dialogOpen && state.lightboxId) {
      state.lightboxId = "";
      syncLightbox();
    }
  });
}

async function handleAction(action, button) {
  busy = true;
  try {
  if (action === "go") return navigate(button.dataset.screen);
  if (action === "add-person") return navigate("person-form", { editId: null });
  if (action === "open-person") return navigate("person", { personId: button.dataset.id, editId: null });
  if (action === "edit-person") return navigate("person-form", { personId: button.dataset.id, editId: button.dataset.id });
  if (action === "add-memory") return navigate("memory-form", { personId: state.personId, editId: null });
  if (action === "edit-memory") return navigate("memory-form", { personId: state.personId, editId: button.dataset.id });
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
      await deleteContent(supabase, button.dataset.kind, button.dataset.id);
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
    const hiding = button.dataset.status === "hidden";
    const ok = await confirmDialog({
      title: hiding ? "Retirer ce message ?" : "Laisser ce message visible ?",
      message: hiding ? "Il ne sera plus visible dans le forum." : "Il réapparaîtra pour les membres.",
      confirmLabel: hiding ? "Retirer" : "Rétablir",
      danger: hiding
    });
    if (!ok) return;
    try {
      await setModeration(supabase, button.dataset.kind, button.dataset.id, button.dataset.status);
      await refreshRemote();
      toast(hiding ? "Message retiré." : "Message rétabli.");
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
  if (action === "save-guest") return saveGuest(form);
  if (action === "save-post") return savePost(form);
  if (action === "save-reply") return saveReply(form);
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
