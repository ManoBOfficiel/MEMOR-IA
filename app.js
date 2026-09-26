const blockedTerms = [
  "raciste", "racistes", "racisme", "nazi", "haine", "haineux", "haineuse",
  "insulte", "insultes", "vulgaire", "vulgaires", "mensonge", "mensonges",
  "malhonnete", "malhonnête"
];

const input = document.querySelector("#message-input");
const postsElement = document.querySelector("#posts");
const statusElement = document.querySelector("#speech-status");
const micButton = document.querySelector("#mic-button");
const toast = document.querySelector("#toast");
let posts = JSON.parse(localStorage.getItem("memoria-posts") || "[]");

function normalize(text) {
  return text.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "");
}

function isBlocked(text) {
  const value = normalize(text);
  return blockedTerms.some(term => value.includes(normalize(term)));
}

function showToast(message) {
  toast.textContent = message;
  toast.classList.add("visible");
  window.setTimeout(() => toast.classList.remove("visible"), 3500);
}

function renderPosts() {
  postsElement.innerHTML = posts.length
    ? posts.map(post => `<article class="post"></article>`).join("")
    : `<article class="card empty-card"><div class="large-icon">♧</div><h3>Aucun message pour le moment</h3><p>Les messages des membres inscrits apparaîtront ici après modération.</p></article>`;
  posts.forEach((post, index) => { postsElement.children[index].textContent = post; });
}

function publish() {
  const message = input.value.trim();
  if (!message) return;
  if (isBlocked(message)) {
    input.value = "";
    showToast("Message supprimé automatiquement : contenu interdit.");
    return;
  }
  posts.unshift(message);
  localStorage.setItem("memoria-posts", JSON.stringify(posts));
  input.value = "";
  renderPosts();
  showToast("Message publié.");
}

document.querySelector("#publish-button").addEventListener("click", publish);

document.querySelectorAll("[data-screen]").forEach(button => button.addEventListener("click", () => {
  const screen = button.dataset.screen;
  document.querySelectorAll(".screen").forEach(item => item.classList.toggle("active", item.id === screen));
  document.querySelectorAll(".tab").forEach(item => item.classList.toggle("active", item.dataset.screen === screen));
}));

const SpeechRecognition = window.SpeechRecognition || window.webkitSpeechRecognition;
if (!SpeechRecognition) {
  micButton.addEventListener("click", () => showToast("La dictée vocale n'est pas disponible dans ce navigateur."));
} else {
  const recognition = new SpeechRecognition();
  recognition.lang = "fr-FR";
  recognition.interimResults = true;
  recognition.continuous = false;

  micButton.addEventListener("click", () => {
    try {
      recognition.start();
      micButton.classList.add("recording");
      statusElement.textContent = "Écoute en cours…";
    } catch (_) { /* Une écoute est déjà en cours. */ }
  });

  recognition.onresult = event => {
    input.value = Array.from(event.results).map(result => result[0].transcript).join("");
  };
  recognition.onerror = () => { statusElement.textContent = "Microphone indisponible ou autorisation refusée."; };
  recognition.onend = () => { micButton.classList.remove("recording"); statusElement.textContent = ""; };
}

if ("serviceWorker" in navigator) window.addEventListener("load", () => navigator.serviceWorker.register("service-worker.js"));
renderPosts();
