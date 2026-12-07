/**
 * Souvenirs conservés sur l'appareil (IndexedDB).
 *
 * Chaque fiche porte id, createdAt, updatedAt, deletedAt et syncState
 * ("pending" ou "synced"). Une future synchro pourra lire exportPending(),
 * envoyer les fiches, puis appeler markSynced(). Les photos sont des Blob
 * dans le magasin "photos" : elles ne partent pas dans exportPending().
 */
import { datesAreOrdered } from "./safety.js";

const DB_NAME = "memoria";
const DB_VERSION = 2;

export const TESTIMONY_CATEGORIES = Object.freeze([
  { id: "evp", label: "EVP et TCI" },
  { id: "astral", label: "Voyages astraux" },
  { id: "faith", label: "Témoignages de foi" },
  { id: "signs", label: "Signes reçus" }
]);

const TESTIMONY_IDS = new Set(TESTIMONY_CATEGORIES.map((item) => item.id));
const MAX_AUDIO_BYTES = 8 * 1024 * 1024;

let dbPromise;

function uid() {
  if (globalThis.crypto?.randomUUID) return crypto.randomUUID();
  return `id-${Date.now()}-${Math.random().toString(16).slice(2)}`;
}

function nowIso() {
  return new Date().toISOString();
}

function cleanLine(value, max) {
  return String(value || "").replace(/\s+/g, " ").trim().slice(0, max);
}

function cleanText(value, max) {
  return String(value || "").replace(/\r\n/g, "\n").trim().slice(0, max);
}

function openDatabase() {
  if (!dbPromise) {
    dbPromise = new Promise((resolve, reject) => {
      if (!globalThis.indexedDB) {
        reject(new Error("idb-missing"));
        return;
      }
      const request = indexedDB.open(DB_NAME, DB_VERSION);
      request.onupgradeneeded = () => {
        const db = request.result;
        if (!db.objectStoreNames.contains("lovedOnes")) {
          db.createObjectStore("lovedOnes", { keyPath: "id" });
        }
        if (!db.objectStoreNames.contains("memories")) {
          const store = db.createObjectStore("memories", { keyPath: "id" });
          store.createIndex("lovedOneId", "lovedOneId");
        }
        if (!db.objectStoreNames.contains("guestbook")) {
          const store = db.createObjectStore("guestbook", { keyPath: "id" });
          store.createIndex("lovedOneId", "lovedOneId");
        }
        if (!db.objectStoreNames.contains("photos")) {
          const store = db.createObjectStore("photos", { keyPath: "id" });
          store.createIndex("ownerId", "ownerId");
        }
        if (!db.objectStoreNames.contains("chat")) {
          db.createObjectStore("chat", { keyPath: "id" });
        }
        if (!db.objectStoreNames.contains("testimonies")) {
          const store = db.createObjectStore("testimonies", { keyPath: "id" });
          store.createIndex("category", "category");
        }
        if (!db.objectStoreNames.contains("audios")) {
          const store = db.createObjectStore("audios", { keyPath: "id" });
          store.createIndex("ownerId", "ownerId");
        }
      };
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error || new Error("idb"));
    });
    dbPromise.catch(() => {
      dbPromise = null;
    });
  }
  return dbPromise;
}

function idbRequest(request) {
  return new Promise((resolve, reject) => {
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error || new Error("idb"));
  });
}

function txComplete(tx) {
  return new Promise((resolve, reject) => {
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error || new Error("idb"));
    tx.onabort = () => reject(tx.error || new Error("idb"));
  });
}

async function getAll(storeName) {
  const db = await openDatabase();
  const tx = db.transaction(storeName, "readonly");
  const rows = await idbRequest(tx.objectStore(storeName).getAll());
  return rows || [];
}

async function getRecord(storeName, id) {
  const db = await openDatabase();
  const tx = db.transaction(storeName, "readonly");
  return idbRequest(tx.objectStore(storeName).get(id));
}

async function putRecord(storeName, value) {
  const db = await openDatabase();
  const tx = db.transaction(storeName, "readwrite");
  tx.objectStore(storeName).put(value);
  await txComplete(tx);
  return value;
}

async function deleteRecord(storeName, id) {
  const db = await openDatabase();
  const tx = db.transaction(storeName, "readwrite");
  tx.objectStore(storeName).delete(id);
  await txComplete(tx);
}

function active(rows) {
  return rows.filter((row) => row && !row.deletedAt);
}

function stamp(existing) {
  const now = nowIso();
  return {
    createdAt: existing?.createdAt || now,
    updatedAt: now,
    deletedAt: null,
    syncState: "pending"
  };
}

export async function loadLibrary() {
  const [lovedOnes, memories, guestbook, chat, testimonies] = await Promise.all([
    getAll("lovedOnes"),
    getAll("memories"),
    getAll("guestbook"),
    getAll("chat"),
    getAll("testimonies")
  ]);
  return {
    lovedOnes: active(lovedOnes).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)),
    memories: active(memories).sort((a, b) => {
      const left = b.memoryDate || b.createdAt;
      const right = a.memoryDate || a.createdAt;
      return String(left).localeCompare(String(right));
    }),
    guestbook: active(guestbook).sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
    chat: chat.sort((a, b) => a.createdAt.localeCompare(b.createdAt)),
    testimonies: active(testimonies).sort((a, b) => String(b.experienceDate || b.createdAt).localeCompare(String(a.experienceDate || a.createdAt)))
  };
}

export async function getPhoto(id) {
  if (!id) return null;
  return (await getRecord("photos", id)) || null;
}

export async function getAudio(id) {
  if (!id) return null;
  return (await getRecord("audios", id)) || null;
}

async function writePhoto(ownerId, blob) {
  const id = uid();
  await putRecord("photos", {
    id,
    ownerId,
    blob,
    contentType: blob.type || "image/jpeg",
    createdAt: nowIso()
  });
  return id;
}

export async function saveLovedOne(input) {
  const name = cleanLine(input.name, 80);
  const relation = cleanLine(input.relation, 40);
  if (!name) throw new Error("name");
  if (!relation) throw new Error("relation");
  const birthDate = input.birthDate || null;
  const deathDate = input.deathDate || null;
  if (!datesAreOrdered(birthDate, deathDate)) throw new Error("dates");
  const existing = input.id ? await getRecord("lovedOnes", input.id) : null;
  if (input.id && (!existing || existing.deletedAt)) throw new Error("missing");
  const id = existing?.id || uid();
  let photoId = existing?.photoId || null;
  const removedPhotoIds = [];
  if (input.removePhoto && photoId) {
    await deleteRecord("photos", photoId);
    removedPhotoIds.push(photoId);
    photoId = null;
  }
  if (input.photoBlob) {
    if (photoId) {
      await deleteRecord("photos", photoId);
      removedPhotoIds.push(photoId);
    }
    photoId = await writePhoto(id, input.photoBlob);
  }
  const record = {
    id,
    name,
    relation,
    birthDate,
    deathDate,
    photoId,
    ...stamp(existing)
  };
  await putRecord("lovedOnes", record);
  return { record, removedPhotoIds };
}

export async function deleteLovedOne(id) {
  const person = await getRecord("lovedOnes", id);
  if (!person || person.deletedAt) return { removedPhotoIds: [] };
  const memories = (await getAll("memories")).filter((row) => row.lovedOneId === id && !row.deletedAt);
  const notes = (await getAll("guestbook")).filter((row) => row.lovedOneId === id && !row.deletedAt);
  const stories = (await getAll("testimonies")).filter((row) => row.lovedOneId === id && !row.deletedAt);
  const now = nowIso();
  const removedPhotoIds = [];
  person.deletedAt = now;
  person.updatedAt = now;
  person.syncState = "pending";
  await putRecord("lovedOnes", person);
  if (person.photoId) {
    await deleteRecord("photos", person.photoId);
    removedPhotoIds.push(person.photoId);
  }
  for (const memory of memories) {
    memory.deletedAt = now;
    memory.updatedAt = now;
    memory.syncState = "pending";
    await putRecord("memories", memory);
    for (const photoId of memory.photoIds || []) {
      await deleteRecord("photos", photoId);
      removedPhotoIds.push(photoId);
    }
  }
  for (const note of notes) {
    note.deletedAt = now;
    note.updatedAt = now;
    note.syncState = "pending";
    await putRecord("guestbook", note);
  }
  for (const story of stories) {
    story.lovedOneId = null;
    story.updatedAt = now;
    story.syncState = "pending";
    await putRecord("testimonies", story);
  }
  return { removedPhotoIds };
}

export async function saveMemory(input) {
  const text = cleanText(input.text, 4000);
  const keep = Array.isArray(input.keepPhotoIds) ? input.keepPhotoIds.filter(Boolean) : [];
  const blobs = Array.isArray(input.photoBlobs) ? input.photoBlobs.filter(Boolean) : [];
  if (!text && keep.length + blobs.length === 0) throw new Error("memory");
  if (keep.length + blobs.length > 4) throw new Error("photos");
  const person = await getRecord("lovedOnes", input.lovedOneId);
  if (!person || person.deletedAt) throw new Error("missing");
  const existing = input.id ? await getRecord("memories", input.id) : null;
  if (input.id && (!existing || existing.deletedAt || existing.lovedOneId !== input.lovedOneId)) {
    throw new Error("missing");
  }
  const id = existing?.id || uid();
  const removedPhotoIds = [];
  for (const photoId of existing?.photoIds || []) {
    if (!keep.includes(photoId)) {
      await deleteRecord("photos", photoId);
      removedPhotoIds.push(photoId);
    }
  }
  const photoIds = [...keep];
  for (const blob of blobs) {
    photoIds.push(await writePhoto(id, blob));
  }
  const record = {
    id,
    lovedOneId: input.lovedOneId,
    text,
    memoryDate: input.memoryDate || null,
    photoIds,
    ...stamp(existing)
  };
  await putRecord("memories", record);
  const loved = { ...person, updatedAt: record.updatedAt, syncState: "pending" };
  await putRecord("lovedOnes", loved);
  return { record, removedPhotoIds };
}

export async function deleteMemory(id) {
  const memory = await getRecord("memories", id);
  if (!memory || memory.deletedAt) return { removedPhotoIds: [] };
  const now = nowIso();
  memory.deletedAt = now;
  memory.updatedAt = now;
  memory.syncState = "pending";
  await putRecord("memories", memory);
  const removedPhotoIds = [];
  for (const photoId of memory.photoIds || []) {
    await deleteRecord("photos", photoId);
    removedPhotoIds.push(photoId);
  }
  return { removedPhotoIds };
}

export async function saveGuestbook(input) {
  const message = cleanText(input.message, 1000);
  const authorName = cleanLine(input.authorName, 40) || "Anonyme";
  if (!message) throw new Error("message");
  const person = await getRecord("lovedOnes", input.lovedOneId);
  if (!person || person.deletedAt) throw new Error("missing");
  const existing = input.id ? await getRecord("guestbook", input.id) : null;
  if (input.id && (!existing || existing.deletedAt || existing.lovedOneId !== input.lovedOneId)) {
    throw new Error("missing");
  }
  const record = {
    id: existing?.id || uid(),
    lovedOneId: input.lovedOneId,
    authorName,
    message,
    sharedId: existing?.sharedId || null,
    ...stamp(existing)
  };
  await putRecord("guestbook", record);
  await putRecord("lovedOnes", { ...person, updatedAt: record.updatedAt, syncState: "pending" });
  return record;
}

export async function deleteGuestbook(id) {
  const note = await getRecord("guestbook", id);
  if (!note || note.deletedAt) return;
  const now = nowIso();
  note.deletedAt = now;
  note.updatedAt = now;
  note.syncState = "pending";
  await putRecord("guestbook", note);
}

export async function addChatMessage({ role, content, crisis = false }) {
  const row = {
    id: uid(),
    role,
    content: cleanText(content, 4000),
    crisis: Boolean(crisis),
    createdAt: nowIso()
  };
  await putRecord("chat", row);
  return row;
}

export async function clearChat() {
  const rows = await getAll("chat");
  for (const row of rows) await deleteRecord("chat", row.id);
}

function todayISO() {
  const date = new Date();
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, "0")}-${String(date.getDate()).padStart(2, "0")}`;
}

export async function saveTestimony(input) {
  const title = cleanLine(input.title, 120);
  const text = cleanText(input.text, 4000);
  const category = String(input.category || "");
  if (title.length < 2) throw new Error("title");
  if (!text) throw new Error("message");
  if (!TESTIMONY_IDS.has(category)) throw new Error("category");
  const experienceDate = input.experienceDate || null;
  if (experienceDate && !/^\d{4}-\d{2}-\d{2}$/.test(experienceDate)) throw new Error("dates");
  if (experienceDate && experienceDate > todayISO()) throw new Error("dates");
  const existing = input.id ? await getRecord("testimonies", input.id) : null;
  if (input.id && (!existing || existing.deletedAt)) throw new Error("missing");
  let lovedOneId = input.lovedOneId || null;
  if (lovedOneId) {
    const person = await getRecord("lovedOnes", lovedOneId);
    if (!person || person.deletedAt) lovedOneId = null;
  }
  const id = existing?.id || uid();
  const removedPhotoIds = [];
  const removedAudioIds = [];
  let photoId = existing?.photoId || null;
  if (input.removePhoto && photoId) {
    await deleteRecord("photos", photoId);
    removedPhotoIds.push(photoId);
    photoId = null;
  }
  if (input.photoBlob) {
    if (photoId) {
      await deleteRecord("photos", photoId);
      removedPhotoIds.push(photoId);
    }
    photoId = await writePhoto(id, input.photoBlob);
  }
  let audioId = existing?.audioId || null;
  let audioContentType = "";
  if (input.audioBlob) {
    if (input.audioBlob.size > MAX_AUDIO_BYTES) throw new Error("audio-size");
    audioContentType = String(input.audioType || input.audioBlob.type || "").split(";")[0].trim().toLowerCase();
    if (!audioContentType.startsWith("audio/")) throw new Error("audio-type");
  }
  if ((input.removeAudio || input.audioBlob) && audioId) {
    await deleteRecord("audios", audioId);
    removedAudioIds.push(audioId);
    audioId = null;
  }
  if (input.audioBlob) {
    audioId = uid();
    await putRecord("audios", {
      id: audioId,
      ownerId: id,
      blob: input.audioBlob,
      contentType: audioContentType,
      createdAt: nowIso()
    });
  }
  const record = {
    id,
    title,
    category,
    text,
    experienceDate,
    lovedOneId,
    photoId,
    audioId,
    thanks: typeof input.thanks === "boolean" ? input.thanks : Boolean(existing?.thanks),
    sharedId: input.sharedId === undefined ? (existing?.sharedId || null) : input.sharedId,
    sharedAudioPath: input.sharedAudioPath === undefined ? (existing?.sharedAudioPath || null) : input.sharedAudioPath,
    ...stamp(existing)
  };
  await putRecord("testimonies", record);
  return { record, removedPhotoIds, removedAudioIds };
}

export async function deleteTestimony(id) {
  const story = await getRecord("testimonies", id);
  if (!story || story.deletedAt) return { removedPhotoIds: [], removedAudioIds: [] };
  const now = nowIso();
  story.deletedAt = now;
  story.updatedAt = now;
  story.syncState = "pending";
  await putRecord("testimonies", story);
  const removedPhotoIds = [];
  const removedAudioIds = [];
  if (story.photoId) {
    await deleteRecord("photos", story.photoId);
    removedPhotoIds.push(story.photoId);
  }
  if (story.audioId) {
    await deleteRecord("audios", story.audioId);
    removedAudioIds.push(story.audioId);
  }
  return { removedPhotoIds, removedAudioIds };
}

export async function setTestimonyThanks(id, thanks) {
  const story = await getRecord("testimonies", id);
  if (!story || story.deletedAt) throw new Error("missing");
  story.thanks = Boolean(thanks);
  story.updatedAt = nowIso();
  story.syncState = "pending";
  await putRecord("testimonies", story);
  return story;
}

export async function attachGuestbookShare(id, sharedId) {
  const note = await getRecord("guestbook", id);
  if (!note || note.deletedAt) throw new Error("missing");
  note.sharedId = sharedId || null;
  note.updatedAt = nowIso();
  note.syncState = sharedId ? "synced" : "pending";
  await putRecord("guestbook", note);
  return note;
}

export async function attachTestimonyShare(id, sharedId, sharedAudioPath) {
  const story = await getRecord("testimonies", id);
  if (!story || story.deletedAt) throw new Error("missing");
  story.sharedId = sharedId || null;
  story.sharedAudioPath = sharedAudioPath || null;
  story.updatedAt = nowIso();
  story.syncState = sharedId ? "synced" : "pending";
  await putRecord("testimonies", story);
  return story;
}

export async function exportPending() {
  const pending = (rows) => rows.filter((row) => row.syncState === "pending");
  const [lovedOnes, memories, guestbook, testimonies] = await Promise.all([
    getAll("lovedOnes"),
    getAll("memories"),
    getAll("guestbook"),
    getAll("testimonies")
  ]);
  return {
    lovedOnes: pending(lovedOnes),
    memories: pending(memories),
    guestbook: pending(guestbook),
    testimonies: pending(testimonies)
  };
}

export async function markSynced(storeName, ids) {
  if (!["lovedOnes", "memories", "guestbook", "testimonies"].includes(storeName)) throw new Error("store");
  const wanted = new Set(ids);
  const rows = await getAll(storeName);
  for (const row of rows) {
    if (wanted.has(row.id)) {
      row.syncState = "synced";
      await putRecord(storeName, row);
    }
  }
}
