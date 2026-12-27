// Staying signed in, starting without a connection, and the offline copy of the web app.
const flag = "inkadium-bleibt", account = "inkadium-konto";
const read = (key) => {
  try {
    return JSON.parse(localStorage.getItem(key));
  } catch {
    return null;
  }
};
const write = (key, value) => {
  try {
    if (value) localStorage.setItem(key, JSON.stringify(value));
    else localStorage.removeItem(key);
  } catch {}
};
export const installed = !!globalThis.matchMedia?.("(display-mode: standalone)").matches;
export const device = (/Android/.test(navigator.userAgent) ? "Android" : "Browser") + (installed ? " · App" : "");

// Only a device that stays signed in remembers whose notebooks it holds.
export const remembered = () => (read(flag) ? read(account) : null);
export const remember = (me) => read(flag) && write(account, { user: me.user, license: me.license });
export function keep(on) {
  write(flag, on);
  write(account, null);
}

const post = (options) => fetch("/api", { method: "POST", ...options });
let renewing;
// The access itself is in a cookie that no script can read. True if it opened a new session.
const renew = () =>
  (renewing ??= post({ headers: { "X-Inkadium": "1", "Content-Type": "application/json" }, body: '{"op":"resume","api":2}' })
    .then((r) => {
      if (r.status === 401) keep(false);
      return r.ok;
    }, () => false)
    .finally(() => (renewing = null)));
// A call to the server. After twelve hours the session is over, then once more with a new one.
export async function ask(options) {
  const r = await post(options);
  if (r.status !== 401 || !read(flag) || /^\{"op":"login"/.test(options.body)) return r;
  return (await renew()) ? post(options) : r;
}

if ("serviceWorker" in navigator) navigator.serviceWorker.register("/sw.js").catch(() => {});
