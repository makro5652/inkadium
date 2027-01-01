// A checked copy of the database without anything that lets somebody in. Also used as a thread of its own,
// because copying takes a while and nobody should have to wait for it.
import { DatabaseSync } from "node:sqlite";
import { chmodSync, rmSync } from "node:fs";
import { resolve } from "node:path";
import { parentPort, workerData } from "node:worker_threads";

export function copyTo(directory, file) {
  const db = new DatabaseSync(resolve(directory, "kurse.sqlite"), { readOnly: true });
  let copy;
  try {
    db.exec("PRAGMA busy_timeout=5000");
    db.prepare("VACUUM INTO ?").run(file);
    chmodSync(file, 0o600);
    copy = new DatabaseSync(file);
    if (copy.prepare("SELECT 1 FROM sqlite_schema WHERE type='table' AND name='mail_tokens'").get()) copy.exec("DELETE FROM mail_tokens");
    copy.exec("DELETE FROM sessions; DELETE FROM devices; DELETE FROM tokens; DELETE FROM sync_guests; VACUUM");
    if (copy.prepare("PRAGMA integrity_check").get().integrity_check !== "ok") throw Error("Datenbankfehler");
  } catch (e) {
    copy?.close();
    copy = null;
    rmSync(file, { force: true });
    throw e;
  } finally {
    copy?.close();
    db.close();
  }
}
if (parentPort && workerData?.copy) {
  copyTo(workerData.directory, workerData.copy);
  parentPort.postMessage("ok");
}
