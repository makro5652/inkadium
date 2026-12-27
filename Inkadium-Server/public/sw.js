// Offline copy of the web app. The server puts "edition" and "files" in front of this file.
// With a connection everything comes from the server as before. Notes are never in here.
const name = "inkadium-" + edition;
const known = new Set(files), offline = new Set();

addEventListener("install", (e) => {
  skipWaiting();
  e.waitUntil(caches.open(name).then((c) => c.addAll(files.map((f) => new Request(f, { cache: "no-cache" })))));
});
addEventListener("activate", (e) =>
  e.waitUntil((async () => {
    for (const key of await caches.keys()) if (key.startsWith("inkadium-") && key !== name) await caches.delete(key);
    await clients.claim();
  })()));

const copy = async (path) => (await caches.open(name)).match(path);
const later = (ms) => new Promise((_, no) => setTimeout(no, ms));
async function open(e, path) {
  const answer = fetch(e.request);
  answer.catch(() => {});
  try {
    const r = await Promise.race([answer, later(4000)]);
    if (r.status < 500) return r;
  } catch {}
  const old = await copy(path);
  // A page from the copy gets its scripts from there too, so that both fit together.
  if (old && e.resultingClientId) offline.add(e.resultingClientId);
  return old ?? answer;
}
async function part(e, path) {
  if (offline.has(e.clientId)) {
    const old = await copy(path);
    if (old) return old;
  }
  try {
    return await fetch(e.request);
  } catch (error) {
    const old = await copy(path);
    if (old) return old;
    throw error;
  }
}
addEventListener("fetch", (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== "GET" || url.origin !== location.origin || !known.has(url.pathname)) return;
  e.respondWith((e.request.mode === "navigate" ? open : part)(e, url.pathname));
});
