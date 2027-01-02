import { test } from "node:test";
import assert from "node:assert/strict";
import { add, clock, due, expire, load, pause, remaining, running, set, start } from "./public/app/timer.js";

test("Timer: benannt, krumme Dauer, Endzeit, einmal abgelaufen", () => {
  const list = add(load(null), 90, 3);
  assert.deepEqual(list.map((t) => t.name), ["Timer", "Gruppe 1", "Gruppe 2", "Gruppe 3"]);
  assert.equal(clock(remaining(list[1], 0)), "01:30");
  list.splice(1, 1);
  assert.equal(add(list, 30).at(-1).name, "Gruppe 1");
  const [, a, , c] = list;
  start(a, 0);
  start(c, 0);
  assert.equal(running(list)[0], c);
  pause(a, 10_000);
  assert.equal(remaining(a, 99_000), 80);
  start(a, 20_000);
  // A reload long after: everything that ran out rings, once.
  const back = load(JSON.stringify(list));
  assert.equal(expire(back, 1_000_000), true);
  assert.equal(expire(back, 1_000_000), false);
  assert.equal(back.filter((t) => t.rang).length, 2);
  start(back[1], 0);
  assert.equal(remaining(back[1], 0), 90);
  set(back[1]);
  assert.equal(running(back).length, 0);
  assert.equal(load("kaputt")[0].duration, 300);
});

test("Timer: ein verpasstes Signal bleibt offen, bis es gehört wurde", () => {
  const list = add(load(null), 2, 2);
  start(list[1], 0);
  expire(list, 5000);
  assert.deepEqual(due(list, []), [list[1].id + ":2000"]);
  assert.deepEqual(due(list, [list[1].id + ":2000"]), []);
  // Started again it is a new signal.
  start(list[1], 10_000);
  expire(list, 20_000);
  assert.equal(due(list, [list[1].id + ":2000"]).length, 1);
});
