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
const DB_VERSION = 1;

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
  const [lovedOnes, memories, guestbook, chat] = await Promise.all([
    getAll("lovedOnes"),
    getAll("memories"),
    getAll("guestbook"),
    getAll("chat")
  ]);
  return {
    lovedOnes: active(lovedOnes).sort((a, b) => b.updatedAt.localeCompare(a.updatedAt)),
    memories: active(memories).sort((a, b) => {
      const left = b.memoryDate || b.createdAt;
      const right = a.memoryDate || a.createdAt;
      return String(left).localeCompare(String(right));
    }),
    guestbook: active(guestbook).sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
    chat: chat.sort((a, b) => a.createdAt.localeCompare(b.createdAt))
  };
}

export async function getPhoto(id) {
  if (!id) return null;
  return (await getRecord("photos", id)) || null;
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

const CHAT_LIMIT = 200;

export async function addChatMessage({ role, content, crisis = false }) {
  const row = {
    id: uid(),
    role,
    content: cleanText(content, 4000),
    crisis: Boolean(crisis),
    createdAt: nowIso()
  };
  await putRecord("chat", row);
  const rows = (await getAll("chat")).sort((a, b) => a.createdAt.localeCompare(b.createdAt));
  const extra = rows.length - CHAT_LIMIT;
  for (let index = 0; index < extra; index += 1) {
    await deleteRecord("chat", rows[index].id);
  }
  return row;
}

export async function clearChat() {
  const rows = await getAll("chat");
  for (const row of rows) await deleteRecord("chat", row.id);
}

export async function exportPending() {
  const pending = (rows) => rows.filter((row) => row.syncState === "pending");
  const [lovedOnes, memories, guestbook] = await Promise.all([
    getAll("lovedOnes"),
    getAll("memories"),
    getAll("guestbook")
  ]);
  return {
    lovedOnes: pending(lovedOnes),
    memories: pending(memories),
    guestbook: pending(guestbook)
  };
}

export async function markSynced(storeName, ids) {
  if (!["lovedOnes", "memories", "guestbook"].includes(storeName)) throw new Error("store");
  const wanted = new Set(ids);
  const rows = await getAll(storeName);
  for (const row of rows) {
    if (wanted.has(row.id)) {
      row.syncState = "synced";
      await putRecord(storeName, row);
    }
  }
}
