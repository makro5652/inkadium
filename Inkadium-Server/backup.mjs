import { resolve } from "node:path";
import { createReadStream, unlinkSync } from "node:fs";
import { pipeline } from "node:stream/promises";
import { randomUUID } from "node:crypto";
import { copyTo } from "./copy.mjs";
if (process.stdout.isTTY) throw Error("Bitte Ausgabe in eine Datei umleiten.");
const directory = process.env.DATA_DIR || "./data";
const file = resolve(directory, randomUUID() + ".sqlite");
try {
  copyTo(directory, file);
  await pipeline(createReadStream(file), process.stdout);
} finally {
  try {
    unlinkSync(file);
  } catch {}
}
