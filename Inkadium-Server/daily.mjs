// Once a day a copy of the database next to it. It helps against mistakes and damage, not against the loss of the server.
import { existsSync, mkdirSync, readdirSync, renameSync, rmSync, statfsSync, statSync } from "node:fs";
import { resolve } from "node:path";
import { Worker } from "node:worker_threads";

const DAY = 24 * 3600 * 1000;
export function daily({ directory, keep = 7, clock = Date.now, free = (d) => { const s = statfsSync(d); return s.bavail * s.bsize; } }) {
  const root = resolve(directory, "sicherungen");
  let busy = null, error = "";
  const list = () =>
    (existsSync(root) ? readdirSync(root) : []).filter((f) => /^kurse-\d{8}-\d{6}\.sqlite$/.test(f)).sort().reverse()
      .map((f) => ({ name: f, at: statSync(resolve(root, f)).mtimeMs, size: statSync(resolve(root, f)).size }));
  function make() {
    return (busy ??= (async () => {
      const part = resolve(root, "teil.sqlite");
      try {
        mkdirSync(root, { recursive: true, mode: 0o700 });
        rmSync(part, { force: true });
        const size = statSync(resolve(directory, "kurse.sqlite")).size;
        // The copy is written twice for a moment, and the server itself needs room.
        if (free(root) < 3 * size + 200 * 1024 ** 2) throw Error("Zu wenig freier Speicherplatz.");
        await new Promise((ok, no) => {
          const w = new Worker(new URL("./copy.mjs", import.meta.url), { workerData: { directory, copy: part } });
          let done = false;
          w.on("message", () => (done = true));
          w.on("error", no);
          w.on("exit", () => (done ? ok() : no(Error("Die Kopie wurde nicht fertig."))));
        });
        renameSync(part, resolve(root, `kurse-${new Date(clock()).toISOString().replace(/[-:]/g, "").replace("T", "-").slice(0, 15)}.sqlite`));
        for (const f of list().slice(keep)) rmSync(resolve(root, f.name), { force: true });
        error = "";
      } catch (e) {
        rmSync(part, { force: true });
        error = e.message.startsWith("Zu wenig") ? e.message : "Die letzte Sicherung ist fehlgeschlagen.";
        console.error("Sicherung fehlgeschlagen", e.code ?? e.message);
      } finally {
        busy = null;
      }
    })());
  }
  const due = () => clock() - (list()[0]?.at ?? 0) > DAY - 60000;
  let timer;
  return {
    make, due,
    state: () => ({ last: list()[0] ? { at: Math.floor(list()[0].at / 1000), size: list()[0].size } : null, count: list().length, error }),
    start() {
      // Not while the server starts, and again every hour in case it failed or was switched off.
      const look = () => { if (due()) make(); };
      timer = setTimeout(() => { look(); timer = setInterval(look, 3600 * 1000).unref(); }, 60 * 1000).unref();
    },
    async stop() { clearTimeout(timer); clearInterval(timer); await busy; },
  };
}
