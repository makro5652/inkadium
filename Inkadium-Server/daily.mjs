// Once a day a copy of the database next to it. It helps against mistakes and damage, not against the loss of the server.
import { mkdirSync, readdirSync, renameSync, rmSync, statfsSync, statSync } from "node:fs";
import { resolve } from "node:path";
import { Worker } from "node:worker_threads";

const DAY = 24 * 3600 * 1000;
export function daily({ directory, keep = 7, clock = Date.now, free = (d) => { const s = statfsSync(d); return s.bavail * s.bsize; } }) {
  const root = resolve(directory, "sicherungen");
  let busy = null, error = "";
  function failed(e) {
    error = e?.message?.startsWith("Zu wenig") ? e.message : "Die letzte Sicherung ist fehlgeschlagen.";
    console.error("Sicherung fehlgeschlagen", e?.code ?? e?.message);
  }
  function list() {
    let names;
    try {
      names = readdirSync(root);
      return names.filter((f) => /^kurse-\d{8}-\d{6}\.sqlite$/.test(f)).sort().reverse().map((name) => {
        const { mtimeMs, size } = statSync(resolve(root, name));
        return { name, at: mtimeMs, size };
      });
    } catch (e) {
      if (!names && e.code === "ENOENT") return [];
      failed(e);
      return null;
    }
  }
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
        const files = list();
        if (!files) return;
        for (const f of files.slice(keep)) rmSync(resolve(root, f.name), { force: true });
        error = "";
      } catch (e) {
        failed(e);
        try { rmSync(part, { force: true }); } catch (cleanup) { failed(cleanup); }
      }
    })().finally(() => { busy = null; }));
  }
  function due() {
    const files = list();
    try {
      return files !== null && clock() - (files[0]?.at ?? 0) > DAY - 60000;
    } catch (e) {
      failed(e);
      return false;
    }
  }
  let timer;
  return {
    make, due,
    state() {
      const files = list() ?? [], last = files[0];
      return { last: last ? { at: Math.floor(last.at / 1000), size: last.size } : null, count: files.length, error };
    },
    start() {
      // Not while the server starts, and again every hour in case it failed or was switched off.
      const look = () => { if (due()) make(); };
      timer = setTimeout(() => { look(); timer = setInterval(look, 3600 * 1000).unref(); }, 60 * 1000).unref();
    },
    async stop() { clearTimeout(timer); clearInterval(timer); await busy; },
  };
}
