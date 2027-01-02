import { app } from "./server.mjs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { randomUUID } from "node:crypto";
import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { DatabaseSync } from "node:sqlite";

const now = () => Math.floor(Date.now() / 1000);

async function school(t, start = app) {
  const directory = mkdtempSync(tmpdir() + "/nw-tasks-"), password = randomUUID();
  let srv;
  const s = { directory };
  s.boot = async (make = app) => {
    srv = await make({ directory, admin: "admin", password, local: true });
    await new Promise((ok) => srv.listen(0, "127.0.0.1", ok));
  };
  s.stop = async () => {
    if (!srv.listening) return;
    srv.closeAllConnections();
    await new Promise((ok) => srv.close(ok));
  };
  await s.boot(start);
  t.after(async () => {
    await s.stop();
    rmSync(directory, { recursive: true });
  });
  s.client = () => {
    const jar = new Map();
    return async (op, data = {}, status = 200) => {
      const r = await fetch(`http://127.0.0.1:${srv.address().port}/api`, {
        method: "POST",
        headers: { "X-Inkadium": "1", "X-Notizwerk": "1", "Content-Type": "application/json", cookie: [...jar].map((x) => x.join("=")).join("; ") },
        body: JSON.stringify({ op, api: 2, ...data }),
      });
      const v = await r.json();
      assert.equal(r.status, status, op + " " + JSON.stringify(v));
      for (const x of r.headers.getSetCookie()) jar.set(...x.split(";")[0].split("="));
      return v;
    };
  };
  s.admin = s.client();
  await s.admin("login", { login: "admin", password });
  s.person = async (login, role, name = login) => {
    const first = randomUUID(), pass = randomUUID(), c = s.client();
    await s.admin("createUser", { login, name, role, password: first });
    await c("login", { login, password: first });
    await c("password", { current: first, password: pass });
    Object.assign(c, { login, password: pass, id: (await s.admin("users")).users.find((u) => u.login === login).id });
    return c;
  };
  s.sql = (query, ...v) => {
    const db = new DatabaseSync(directory + "/kurse.sqlite");
    db.exec("PRAGMA busy_timeout=2000");
    try {
      return db.prepare(query).all(...v);
    } finally {
      db.close();
    }
  };
  // Times are whole seconds. Instead of waiting, everything so far moves into the past.
  s.age = () => {
    for (const [table, column] of [["leaves", "updated"], ["corrections", "updated"], ["course_seen", "since"], ["node_seen", "at"], ["tasks", "handed"]])
      s.sql(`update ${table} set ${column}=${column}-10`);
  };
  return s;
}

const make = async (who, course, title, more = {}, status = 200) => {
  const kind = more.kind ?? "page";
  return (await who("createNode", { course, area: "library", kind, title, ...(kind === "page" && { pages: [{ title }] }), ...more }, status)).id;
};
const nodes = async (who, course) => (await who("course", { course })).nodes;
const node = async (who, course, id) => (await nodes(who, course)).find((n) => n.id === id);
const freshIDs = async (who, course) => (await nodes(who, course)).filter((n) => n.fresh).map((n) => n.id).sort();
const content = [{ answer: "Lösung" }];

test("Aufgaben, Neues, Archiv, Lehrkräfte und Passwörter", async (t) => {
  const s = await school(t);
  const { admin, person } = s;
  const teacher = await person("lehrer", "teacher", "Lehrer"), co = await person("zweit", "teacher", "Zweit"),
    foreign = await person("fremd", "teacher", "Fremd"), locked = await person("gesperrt", "teacher", "Gesperrt"),
    anna = await person("anna", "student"), ben = await person("ben", "student"), outside = await person("cleo", "student");
  await admin("disable", { user: locked.id, disabled: true });
  const { id: course } = await teacher("createCourse", { title: "Chemie 9" });
  for (const user of [anna.id, ben.id]) await teacher("member", { course, user, add: true });

  // Teachers and co-teachers.
  assert.deepEqual((await teacher("teachers")).teachers.map((u) => u.name), ["Fremd", "Lehrer", "Zweit"]);
  assert.deepEqual(Object.keys((await admin("teachers")).teachers[0]), ["id", "name"]);
  await anna("teachers", {}, 403);
  await co("course", { course }, 403);
  for (const c of [co, foreign, anna]) await c("coTeacher", { course, user: co.id, add: true }, 403);
  for (const user of [anna.id, teacher.id, locked.id, "gibt-es-nicht", undefined]) await teacher("coTeacher", { course, user, add: true }, 400);
  await teacher("coTeacher", { course, user: co.id }, 400);
  await teacher("coTeacher", { course: "gibt-es-nicht", user: co.id, add: true }, 403);
  await teacher("coTeacher", { course, user: co.id, add: true });
  await admin("coTeacher", { course, user: co.id, add: true });
  await co("coTeacher", { course, user: foreign.id, add: true }, 403);
  await co("coTeacher", { course, user: co.id, add: false }, 403);
  await teacher("coTeacher", { course, user: teacher.id, add: false }, 400);
  const coPage = await make(co, course, "Von Zweit");
  await teacher("coTeacher", { course, user: co.id, add: false });
  await co("course", { course }, 403);
  assert.ok(await node(teacher, course, coPage), "Inhalte bleiben");
  await teacher("coTeacher", { course, user: co.id, add: true });

  // Renaming.
  for (const c of [co, foreign, anna]) await c("renameCourse", { course, title: "X" }, 403);
  for (const title of ["", " ", "x".repeat(151), 5]) await teacher("renameCourse", { course, title }, 400);
  await teacher("renameCourse", { course, title: "Chemie 9b" });
  assert.equal((await anna("course", { course })).course.title, "Chemie 9b");
  await admin("renameCourse", { course, title: "Chemie 9b" });

  // Due dates.
  const soon = () => now() + 3600;
  const sheet = await make(teacher, course, "Blatt"), other = await make(teacher, course, "Ohne Frist");
  for (const due of [now() - 1, now() + 3 * 366 * 86400, "morgen", 1.5, -1])
    for (const check of [true, false]) await teacher("distribute", { id: sheet, all: true, due, check }, 400);
  for (const c of [anna, foreign]) await c("distribute", { id: sheet, all: true, due: soon() }, 403);
  const due = soon();
  await teacher("distribute", { id: sheet, all: true, due });
  await teacher("distribute", { id: other, all: true, due: null });
  const copy = async (who, source) => (await nodes(who, course)).find((n) => n.owner === who.id && n.kind === "page" &&
    s.sql("select 1 from nodes where id=? and source=?", n.id, source).length);
  const mine = (await copy(anna, sheet)).id, bens = (await copy(ben, sheet)).id, free = (await copy(anna, other)).id;
  assert.deepEqual([(await node(anna, course, mine)).due, (await node(anna, course, mine)).handed], [due, null]);
  const waiting = async (c) => (await c("courses")).courses.find((x) => x.id === course).waiting;
  assert.deepEqual([await waiting(teacher), await waiting(anna)], [0, 2], "Zwei offene Aufgaben, nichts abgegeben");
  assert.equal((await node(anna, course, free)).due, null);
  assert.ok(!("due" in (await node(anna, course, sheet))), "nur im Schülerheft");
  assert.ok((await nodes(anna, course)).every((n) => n.area !== "student" || n.owner === anna.id));

  for (const c of [anna, ben, foreign, outside]) await c("setDue", { id: mine, due: null }, 403);
  for (const bad of [now() - 1, now() + 3 * 366 * 86400, "x", undefined]) await teacher("setDue", { id: mine, due: bad }, 400);
  const folder = await make(teacher, course, "Ordner", { kind: "folder" });
  await teacher("setDue", { id: folder, due: soon() }, 403);
  await teacher("setDue", { id: "gibt-es-nicht", due: soon() }, 403);
  const later = now() + 86400;
  assert.deepEqual(await co("setDue", { id: mine, due: later }), { count: 1 });
  assert.deepEqual([(await node(anna, course, mine)).due, (await node(ben, course, bens)).due], [later, due]);
  assert.deepEqual(await admin("setDue", { id: sheet, due: later + 1 }), { count: 2 });
  assert.equal((await node(ben, course, bens)).due, later + 1);
  assert.deepEqual(await teacher("setDue", { id: sheet, due: null }), { count: 2 });
  assert.equal((await node(teacher, course, mine)).due, null);
  assert.deepEqual(await teacher("setDue", { id: coPage, due: later }), { count: 0 });
  await teacher("setDue", { id: sheet, due: later });
  // A pupil's own page can get a date, too.
  const note = await make(anna, course, "Notiz", { area: undefined });
  assert.deepEqual(await teacher("setDue", { id: note, due: later }), { count: 1 });
  await teacher("setDue", { id: note, due: null });

  // Handing in, taking back, late and again.
  await anna("save", { id: mine, rev: 0, content });
  assert.equal((await node(anna, course, mine)).handed, null);
  await anna("withdraw", { id: mine, rev: 1 }, 409);
  await anna("save", { id: mine, rev: 1, content, submit: true });
  assert.ok((await node(anna, course, mine)).handed >= now() - 2);
  for (const c of [ben, teacher, co, foreign, admin, outside]) await c("withdraw", { id: mine, rev: 2 }, 403);
  await anna("withdraw", { id: mine, rev: 1 }, 409);
  const queue = [await waiting(teacher), await waiting(anna)];
  assert.deepEqual(await anna("withdraw", { id: mine, rev: 2 }), { rev: 3, state: "open" });
  assert.deepEqual([await waiting(teacher), await waiting(anna)], [queue[0] - 1, queue[1] + 1]);
  assert.deepEqual([(await node(anna, course, mine)).handed, (await node(anna, course, mine)).state], [null, "open"]);
  await teacher("setDue", { id: mine, due: now() + 60 });
  s.sql("update tasks set due=due-3600 where node=?", mine);
  await anna("save", { id: mine, rev: 3, content, submit: true });
  let state = await node(teacher, course, mine);
  assert.ok(state.handed > state.due, "Abgeben bleibt nach der Frist möglich");
  await teacher("correct", { id: mine, rev: 0, base: 1, content: [{}] });
  const refused = await anna("withdraw", { id: mine, rev: 4 }, 409);
  assert.equal(refused.error, "Die Korrektur hat schon begonnen.");
  s.age();
  const first = (await node(teacher, course, mine)).handed;
  await teacher("review", { id: mine, rev: 4, state: "returned", feedback: "Noch einmal" });
  assert.equal((await node(anna, course, mine)).handed, first, "Rückgabe lässt handed stehen");
  await anna("save", { id: mine, rev: 5, content: [{ answer: "Neu" }], submit: true });
  assert.ok((await node(anna, course, mine)).handed > first);
  // A correction of an older version does not stop taking back.
  await anna("withdraw", { id: mine, rev: 6 });

  // New pages for pupils.
  s.sql("delete from course_seen");
  s.sql("delete from node_seen");
  s.age();
  assert.deepEqual(await freshIDs(anna, course), [], "beim ersten Aufruf ist nichts neu");
  await freshIDs(ben, course);
  s.age();
  const news = await make(teacher, course, "Neu");
  assert.deepEqual(await freshIDs(anna, course), [news]);
  await anna("page", { id: news });
  assert.deepEqual(await freshIDs(anna, course), [news], "page markiert nicht");
  await ben("seen", { ids: [news, mine, "x", 7, null] });
  assert.deepEqual(await freshIDs(anna, course), [news]);
  assert.equal(s.sql("select 1 from node_seen where user=? and node=?", ben.id, mine).length, 0, "Fremdes wird übergangen");
  assert.deepEqual(await anna("seen", { ids: [news] }), {});
  assert.deepEqual(await freshIDs(anna, course), []);
  await foreign("seen", { ids: [news] });
  await outside("seen", { ids: [news] });
  assert.equal(s.sql("select 1 from node_seen where user in (?,?)", foreign.id, outside.id).length, 0);
  await anna("seen", { ids: Array(201).fill(news) }, 400);
  await anna("seen", { ids: news }, 400);
  await anna("seen", {}, 400);
  await anna("seen", { ids: Array(200).fill(news) });

  s.age();
  await teacher("putPage", { id: news, rev: 1, title: "Neu 2", pages: [{ title: "Neu 2" }] });
  assert.deepEqual(await freshIDs(anna, course), [news]);
  await anna("seen", { ids: [news] });
  s.age();
  await teacher("renameNode", { id: news, title: "Neu 3" });
  await teacher("setDue", { id: mine, due: later });
  assert.deepEqual(await freshIDs(anna, course), [], "Umbenennen und Frist machen nicht neu");

  // Moving from the preparation to the library counts, also for pages deep inside.
  const prep = await make(teacher, course, "Planung", { kind: "folder", area: "prep" });
  const hidden = await make(teacher, course, "Später", { parent: prep });
  s.sql("update leaves set updated=updated-100 where node=?", hidden);
  await teacher("moveNode", { id: prep, area: "library", parent: null });
  assert.deepEqual(await freshIDs(anna, course), [hidden]);
  await anna("seen", { ids: [hidden] });

  s.age();
  const task = await make(teacher, course, "Aufgabe", { area: "prep" });
  await teacher("distribute", { id: task, users: [anna.id] });
  const given = (await copy(anna, task)).id;
  assert.deepEqual(await freshIDs(anna, course), [given]);
  s.age();
  await anna("save", { id: given, rev: 0, content });
  assert.deepEqual(await freshIDs(anna, course), [], "eigenes Speichern gilt als gesehen");
  s.age();
  const own = await make(anna, course, "Eigene", { area: undefined });
  assert.deepEqual(await freshIDs(anna, course), []);
  s.age();
  await teacher("correct", { id: given, rev: 0, base: 1, content: [{}] });
  assert.deepEqual(await freshIDs(anna, course), [given]);
  await anna("seen", { ids: [given] });
  assert.deepEqual(await freshIDs(anna, course), []);

  // New hand-ins for teachers, each on their own.
  for (const c of [teacher, co]) await c("seen", { ids: (await nodes(c, course)).map((n) => n.id).slice(0, 200) });
  s.age();
  await anna("save", { id: own, rev: 0, content });
  assert.deepEqual(await freshIDs(teacher, course), [], "offene Seiten sind nicht neu");
  await anna("save", { id: given, rev: 1, content, submit: true });
  await make(teacher, course, "Nur Bibliothek");
  assert.deepEqual(await freshIDs(teacher, course), [given]);
  assert.deepEqual(await freshIDs(co, course), [given]);
  await teacher("seen", { ids: [given] });
  assert.deepEqual(await freshIDs(teacher, course), []);
  assert.deepEqual(await freshIDs(co, course), [given]);
  s.age();
  await teacher("correct", { id: given, rev: 1, base: 1, content: [{}] });
  assert.deepEqual(await freshIDs(teacher, course), [], "die eigene Korrektur ist nichts Neues");
  await anna("seen", { ids: (await freshIDs(anna, course)) });
  s.age();
  await teacher("review", { id: given, rev: 2, state: "returned", feedback: "Gut" });
  assert.deepEqual(await freshIDs(anna, course), [given]);
  assert.deepEqual(await freshIDs(co, course), [], "zurückgegeben ist für Lehrkräfte nicht neu");
  s.age();
  await anna("save", { id: given, rev: 3, content, submit: true });
  assert.deepEqual(await freshIDs(teacher, course), [given], "erneute Abgabe");
  // Taken back by the pupil: nothing new for anybody.
  const again = await make(anna, course, "Zurück", { area: undefined });
  await anna("save", { id: again, rev: 0, content, submit: true });
  await anna("withdraw", { id: again, rev: 1 });
  assert.ok(!(await freshIDs(teacher, course)).includes(again));
  assert.ok(!(await freshIDs(anna, course)).includes(again));

  // Archive.
  const { id: second } = await teacher("createCourse", { title: "Bio" });
  const code = (await teacher("setCode", { id: news, expires: soon() })).code;
  const guest = s.client();
  await guest("openCode", { code });
  for (const c of [co, foreign, anna]) await c("archiveCourse", { course, archived: true }, 403);
  await teacher("archiveCourse", { course }, 400);
  await teacher("archiveCourse", { course, archived: "ja" }, 400);
  await teacher("archiveCourse", { course: "gibt-es-nicht", archived: true }, 403);
  await teacher("archiveCourse", { course, archived: true });
  await teacher("archiveCourse", { course, archived: true });
  const ids = async (c, archived) => (await c("courses", { archived })).courses.map((x) => x.id).sort();
  for (const c of [teacher, admin]) assert.deepEqual([await ids(c), await ids(c, true)], [[second], [course]]);
  assert.deepEqual([await ids(co), await ids(co, true)], [[], [course]]);
  assert.deepEqual([await ids(foreign), await ids(foreign, true)], [[], []]);
  assert.deepEqual(await ids(anna), []);
  await anna("courses", { archived: true }, 403);
  const before = s.sql("select count(*) as n from node_seen")[0].n;
  await anna("course", { course }, 403);
  for (const id of [news, mine]) {
    await anna("page", { id }, 403);
    await anna("find", { id }, 403);
  }
  await anna("save", { id: own, rev: 1, content }, 403);
  await anna("withdraw", { id: given, rev: 4 }, 403);
  await anna("createNode", { course, kind: "page", title: "X" }, 403);
  await anna("createNode", { course, kind: "page", title: "X", parent: (await node(teacher, course, own)).parent }, 403);
  await anna("renameNode", { id: own, title: "X" }, 403);
  await anna("deleteNode", { id: own }, 403);
  await anna("seen", { ids: [news] });
  assert.equal(s.sql("select count(*) as n from node_seen")[0].n, before);
  for (const c of [teacher, co, admin]) {
    assert.ok((await nodes(c, course)).length);
    await c("page", { id: given });
  }
  await teacher("review", { id: given, rev: 4, state: "reviewed", feedback: "" });
  await guest("openCode", { code }, 401);
  await teacher("setCode", { id: news, expires: soon() }, 409);
  await teacher("archiveCourse", { course, archived: false });
  await anna("page", { id: mine });
  assert.deepEqual(await ids(anna), [course]);
  await guest("openCode", { code }, 401);
  assert.equal((await teacher("code", { id: news })).code, null);
  await admin("archiveCourse", { course, archived: true });
  await admin("archiveCourse", { course, archived: false });

  // Forgotten passwords.
  const reset = (who, user, status = 200, at = course) => who("resetPupil", { course: at, user }, status);
  for (const c of [foreign, anna, ben]) await reset(c, ben.id, 403);
  for (const user of [teacher.id, co.id, outside.id, "gibt-es-nicht", undefined]) await reset(teacher, user, 403);
  await reset(admin, (await admin("me")).user.id, 403);
  await reset(teacher, anna.id, 403, second);
  await reset(admin, anna.id, 403, "gibt-es-nicht");
  await admin("disable", { user: ben.id, disabled: true });
  await reset(teacher, ben.id, 403);
  await admin("disable", { user: ben.id, disabled: false });
  await teacher("archiveCourse", { course, archived: true });
  for (const c of [teacher, co, admin]) await reset(c, anna.id, 403);
  await teacher("archiveCourse", { course, archived: false });
  // Who was taken into the course by a teacher gets a new password from the administration only.
  await reset(admin, ben.id);
  for (const c of [teacher, co]) await reset(c, ben.id, 403);
  for (const user of [anna.id, ben.id]) await admin("member", { course, user, add: true });
  await reset(co, ben.id);
  await teacher("member", { course, user: ben.id, add: false });
  await teacher("member", { course, user: ben.id, add: true });
  await reset(teacher, ben.id, 403);
  const { list } = await teacher("createUsers", { course, list: [{ name: "Frisch Angelegt", class: "9b" }] });
  await reset(teacher, (await teacher("users")).users.find((u) => u.login === list[0].login).id);
  const { token } = await anna("linkDevice", { name: "iPad" });
  await s.client()("resume", { token });
  const answer = await reset(teacher, anna.id);
  assert.deepEqual(Object.keys(answer).sort(), ["login", "name", "password"]);
  assert.deepEqual([answer.name, answer.login], ["anna", "anna"]);
  await anna("me", {}, 401);
  await s.client()("resume", { token }, 401);
  assert.equal(s.sql("select 1 from devices where user=?", anna.id).length, 0);
  await s.client()("login", { login: "anna", password: anna.password }, 401);
  const next = s.client();
  assert.equal((await next("login", { login: "anna", password: answer.password })).user.reset, true);
  await next("course", { course }, 403);
  await next("password", { current: answer.password, password: randomUUID() });
  await next("course", { course });
  await teacher("member", { course, user: anna.id, add: false });
  await reset(teacher, anna.id, 403);
  await next("me");

  // A brake per teacher. The co-teacher has used one of theirs, the teacher two.
  await admin("member", { course, user: ben.id, add: true });
  await Promise.all(Array.from({ length: 58 }, () => reset(teacher, ben.id)));
  await reset(teacher, ben.id, 429);
  await reset(co, ben.id);
});

test("Kurs für ein neues Schuljahr kopieren", async (t) => {
  const s = await school(t);
  const teacher = await s.person("lehrer", "teacher"), co = await s.person("zweit", "teacher"),
    foreign = await s.person("fremd", "teacher"), anna = await s.person("anna", "student");
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  await teacher("member", { course, user: anna.id, add: true });
  await teacher("coTeacher", { course, user: co.id, add: true });
  await teacher("standards", { course, titles: ["Mitschrift", "Hausaufgaben"] });
  await teacher("saveGroup", { course, title: "Eins", members: [anna.id] });
  const make_ = (title, more) => make(teacher, course, title, more);
  // Older than the folder it is moved into, so it is listed before its parent.
  const early = await make_("Früh", { area: "prep" });
  const prep = await make_("Planung", { kind: "folder", area: "prep" });
  await teacher("moveNode", { id: early, parent: prep });
  const book = await make_("Buch", { kind: "book" });
  const section = await make_("Alkane", { kind: "section", parent: book });
  const gone = await make_("Gelöscht", { kind: "folder" });
  const below = await make_("Darunter", { parent: gone });
  await teacher("deleteNode", { id: gone });
  const pages = [];
  for (let i = 0; i < 200; i++) pages.push(await make_("Seite " + i, { parent: section }));
  await teacher("distribute", { id: pages[0], all: true, due: now() + 3600 });
  const work = (await nodes(teacher, course)).find((n) => n.owner === anna.id && n.kind === "page").id;
  await teacher("setCode", { id: pages[0], expires: now() + 3600 });
  const links = [pages[1], section, early, below, work, randomUUID(), null].map((target) => ({ page: 0, x: 0, y: 0, w: 0.1, h: 0.1, target }));
  await teacher("putPage", { id: pages[0], rev: 1, title: "Seite 0", pages: [{ title: "Seite 0", body: "alt" }], links });
  await teacher("moveNode", { id: pages[199], parent: section, before: pages[0] });

  for (const c of [foreign, anna]) await c("copyCourse", { course, title: "X" }, 403);
  await teacher("copyCourse", { course: "gibt-es-nicht", title: "X" }, 403);
  for (const title of ["", "x".repeat(151), undefined]) await teacher("copyCourse", { course, title }, 400);
  await teacher("archiveCourse", { course, archived: true });
  const { id } = await co("copyCourse", { course, title: "Chemie neu" });
  await teacher("archiveCourse", { course, archived: false });
  await teacher("course", { course: id }, 403);
  const made = await co("course", { course: id });
  assert.equal(made.course.owner, co.id);
  assert.deepEqual(made.standards, ["Mitschrift", "Hausaufgaben"]);
  assert.deepEqual([made.members, made.groups, made.trash], [[], [], []]);
  const source = (await nodes(teacher, course)).filter((n) => n.area !== "student");
  const outline = (list) => {
    const title = new Map(list.map((n) => [n.id, n.title]));
    return list.map((n) => [n.area, n.kind, n.title, title.get(n.parent) ?? null]);
  };
  assert.deepEqual(outline(made.nodes), outline(source));
  assert.equal(made.nodes.filter((n) => n.kind === "page").length, 201);
  const old = new Set(source.map((n) => n.id));
  assert.ok(made.nodes.every((n) => !old.has(n.id) && !n.shown && !n.due));
  assert.ok(made.nodes.filter((n) => n.kind === "page").every((n) => n.rev === 1 && n.mine && n.state === null));
  const by = (title) => made.nodes.find((n) => n.title === title).id;
  const copied = await co("page", { id: by("Seite 0") });
  assert.deepEqual(copied.links.map((l) => l.target), [by("Seite 1"), by("Alkane"), by("Früh"), null, null, null, null]);
  assert.equal(copied.pages[0].body, "alt");
  assert.deepEqual(s.sql("pragma foreign_key_check"), []);

  // Both sides go their own way.
  await co("putPage", { id: by("Seite 0"), rev: 1, title: "Kopie", pages: [{ title: "K", body: "Kopie" }] });
  assert.equal((await teacher("page", { id: pages[0] })).pages[0].body, "alt");
  await teacher("putPage", { id: pages[1], rev: 1, title: "Original", pages: [{ title: "O", body: "Original" }] });
  assert.equal((await co("page", { id: by("Seite 1") })).pages[0].body, "");
  await teacher("renameNode", { id: book, title: "Anders" });
  assert.ok(by("Buch"));
  assert.equal((await s.admin("copyCourse", { course, title: "Noch eine" })).id.length, 36);
});

// The released server 0.18, taken from the history. A shallow clone does not have it.
async function released(directory) {
  mkdirSync(directory, { recursive: true });
  for (const file of ["server.mjs", "checks.mjs", "notebook.mjs", "sync.mjs", "web.mjs", "codes.mjs"])
    writeFileSync(
      directory + "/" + file,
      execFileSync("git", ["show", "7daa96a:Notizwerk-Server/" + file], { cwd: import.meta.dirname, stdio: "pipe" }),
    );
  return (await import(pathToFileURL(directory + "/server.mjs").href)).app;
}

test("Server 0.18 läuft mit derselben Datenbank weiter", async (t) => {
  const code = mkdtempSync(tmpdir() + "/nw-018-");
  t.after(() => rmSync(code, { recursive: true }));
  let old;
  try {
    old = await released(code);
  } catch {
    return t.skip("Stand 0.18 nicht in der Git-Historie");
  }
  const s = await school(t, old);
  const teacher = await s.person("lehrer", "teacher"), anna = await s.person("anna", "student");
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  await teacher("member", { course, user: anna.id, add: true });
  const folder = await make(teacher, course, "Ordner", { kind: "folder" });
  const page = await make(teacher, course, "Blatt", { parent: folder });
  await teacher("distribute", { id: page, all: true });
  const second = await make(teacher, course, "Zweites Blatt");
  await teacher("distribute", { id: second, all: true });
  const noted = (await nodes(teacher, course)).find((n) => n.source === second).id;
  await anna("save", { id: noted, rev: 0, content, submit: true });
  await teacher("review", { id: noted, rev: 1, state: "returned", feedback: "Vom alten Server" });
  await s.stop();

  await s.boot();
  const work = (await nodes(anna, course)).find((n) => n.owner === anna.id && n.kind === "page" && n.id !== noted).id;
  // Feedback given before the update is kept, also after the next one.
  const earlier = { at: null, state: "returned", text: "Vom alten Server", points: null, maximum: null };
  assert.deepEqual((await anna("page", { id: noted })).returns, [earlier]);
  await teacher("setMaximum", { id: second, maximum: 10 });
  await teacher("draftFeedback", { id: noted, rev: 0, text: "Neu", points: 4 });
  await teacher("returnFeedback", { state: "returned", pages: [{ id: noted, rev: 2, draft: 1 }] });
  assert.deepEqual((await anna("page", { id: noted })).returns.map((x) => x.text), ["Neu", "Vom alten Server"]);
  await teacher("draftFeedback", { id: noted, rev: 2, text: "Bleibt liegen", points: null });
  await teacher("setDue", { id: work, due: now() + 3600 });
  await anna("save", { id: work, rev: 0, content, submit: true });
  await anna("seen", { ids: [page, work] });
  await teacher("course", { course });
  const { id: gone } = await teacher("createCourse", { title: "Alt" });
  await teacher("archiveCourse", { course: gone, archived: true });
  await s.stop();

  await s.boot(old);
  assert.equal((await teacher("courses")).courses.length, 2, "0.18 kennt kein Archiv");
  await anna("course", { course });
  await teacher("review", { id: work, rev: 1, state: "returned", feedback: "x" });
  await anna("save", { id: work, rev: 2, content, submit: true });
  assert.equal((await anna("page", { id: noted })).feedback, "Neu");
  await anna("save", { id: noted, rev: 2, content, submit: true });
  await teacher("review", { id: noted, rev: 3, state: "reviewed", feedback: "Wieder alt" });
  await teacher("renameNode", { id: page, title: "Umbenannt" });
  await teacher("moveNode", { id: page, area: "prep", parent: null });
  await teacher("deleteNode", { id: folder });
  await teacher("restoreNode", { id: folder });
  await teacher("deleteNode", { id: page });
  await teacher("member", { course, user: anna.id, add: false });
  await teacher("member", { course, user: anna.id, add: true });
  assert.deepEqual(s.sql("pragma foreign_key_check"), []);
  assert.equal(s.sql("pragma user_version")[0].user_version, 2);
  await s.stop();

  await s.boot();
  assert.deepEqual((await teacher("courses", { archived: true })).courses.map((c) => c.id), [gone]);
  assert.ok((await node(anna, course, work)).due);
  assert.deepEqual((await anna("page", { id: noted })).returns.map((x) => [x.text, x.points]), [["Wieder alt", null], ["Neu", 4], ["Vom alten Server", null]]);
  const kept = await teacher("page", { id: noted });
  assert.deepEqual([kept.draft.text, kept.draft.rev, kept.maximum], ["Bleibt liegen", 3, 10]);
});

test("Archivierten Kurs endgültig löschen", async (t) => {
  const s = await school(t);
  const teacher = await s.person("lehrer", "teacher"), co = await s.person("zweit", "teacher"), anna = await s.person("anna", "student");
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  await teacher("member", { course, user: anna.id, add: true });
  await teacher("coTeacher", { course, user: co.id, add: true });
  await teacher("saveGroup", { course, title: "A", members: [anna.id] });
  const folder = await make(teacher, course, "Ordner", { kind: "folder" });
  const page = await make(teacher, course, "Blatt", { parent: folder });
  await teacher("distribute", { id: page, all: true, due: now() + 3600 });
  const work = (await nodes(anna, course)).find((n) => n.owner === anna.id && n.kind === "page").id;
  await anna("save", { id: work, rev: 0, content, submit: true });
  await teacher("correct", { id: work, rev: 0, base: 1, content });
  const { id: copy } = await teacher("copyCourse", { course, title: "Neu" });

  await teacher("deleteCourse", { course }, 409);
  await teacher("archiveCourse", { course, archived: true });
  for (const c of [co, anna]) await c("deleteCourse", { course }, 403);
  await teacher("deleteCourse", { course });
  await teacher("deleteCourse", { course }, 403);
  assert.deepEqual((await teacher("courses", { archived: true })).courses, []);
  assert.equal(s.sql(`select count(*) as n from nodes where course='${course}'`)[0].n, 0);
  assert.deepEqual(s.sql("pragma foreign_key_check"), []);
  assert.equal(s.sql("select count(*) as n from sheets where id not in (select sheet from leaves)")[0].n, 0, "Keine Reste");
  const left = (await nodes(teacher, copy)).find((n) => n.kind === "page").id;
  assert.equal((await teacher("page", { id: left })).pages.length, 1, "Kopie des Kurses bleibt vollständig");
});

test("Vorschau beim Verteilen nennt neue Kopien je Person", async (t) => {
  const s = await school(t);
  const teacher = await s.person("lehrer", "teacher"), co = await s.person("zweit", "teacher"), foreign = await s.person("fremd", "teacher");
  const pupils = [];
  for (let i = 0; i < 4; i++) pupils.push(await s.person("kind" + i, "student"));
  const [anna, ben, cem, twin] = pupils;
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  for (const p of pupils) await teacher("member", { course, user: p.id, add: true });
  await teacher("coTeacher", { course, user: co.id, add: true });
  const folder = await make(teacher, course, "Ordner", { kind: "folder" });
  const pages = [];
  for (let i = 0; i < 5; i++) pages.push(await make(teacher, course, "Blatt " + i, { parent: folder }));
  const look = async (more, who = teacher) => {
    const plan = await who("distribute", { id: folder, all: true, ...more, check: true });
    assert.equal(plan.count, plan.recipients.reduce((sum, r) => sum + r.newCount, 0), "Summe");
    return Object.fromEntries(plan.recipients.map((r) => [r.id, r.newCount]));
  };
  const all = (...counts) => Object.fromEntries(pupils.map((p, i) => [p.id, counts[i]]));

  assert.deepEqual(await look({}), all(5, 5, 5, 5));
  // Parts of the folder are there already.
  await teacher("distribute", { id: folder, users: [anna.id, twin.id] });
  await teacher("distribute", { id: pages[0], users: [ben.id] });
  await teacher("distribute", { id: pages[3], users: [ben.id, cem.id] });
  const before = s.sql("select count(*) as n from nodes")[0].n;
  assert.deepEqual(await look({}), all(0, 3, 4, 0));
  assert.deepEqual(await look({ fresh: true }), all(5, 5, 5, 5), "Neue Fassung für alle");
  // Overlapping groups and single people.
  const one = (await teacher("saveGroup", { course, title: "Eins", members: [anna.id, ben.id] })).id;
  const two = (await teacher("saveGroup", { course, title: "Zwei", members: [ben.id] })).id;
  assert.deepEqual(await look({ all: false, groups: [one, two], users: [ben.id] }), { [anna.id]: 0, [ben.id]: 3 });
  assert.equal(s.sql("select count(*) as n from nodes")[0].n, before, "Prüfen legt nichts an");

  // Nobody else learns who has what.
  for (const c of [anna, foreign]) {
    const answer = await c("distribute", { id: folder, all: true, check: true }, 403);
    assert.deepEqual(Object.keys(answer), ["error"]);
  }
  const seen = await anna("course", { course });
  assert.ok(seen.nodes.every((n) => (n.area !== "student" || n.owner === anna.id) && !("source" in n)));
  assert.deepEqual([seen.members, seen.groups], [[], []], "Lernende sehen keine anderen Personen");

  // Two teachers look, both distribute. The second one only gets what is left.
  assert.deepEqual(await look({}, co), await look({}));
  assert.equal((await co("distribute", { id: folder, users: [ben.id] })).count, 3);
  assert.equal((await teacher("distribute", { id: folder, all: true })).count, 4);
  assert.deepEqual(await look({}), all(0, 0, 0, 0));
  await teacher("coTeacher", { course, user: co.id, add: false });
  await co("distribute", { id: folder, all: true, check: true }, 403);
  await co("course", { course }, 403);
});

test("Rückmeldung: Entwurf, Punkte, Rückgabe und was Lernende davon sehen", async (t) => {
  const s = await school(t);
  const teacher = await s.person("lehrer", "teacher"), co = await s.person("zweit", "teacher"), foreign = await s.person("fremd", "teacher");
  const anna = await s.person("anna", "student"), ben = await s.person("ben", "student"), cem = await s.person("cem", "student");
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  for (const p of [anna, ben, cem]) await teacher("member", { course, user: p.id, add: true });
  await teacher("coTeacher", { course, user: co.id, add: true });
  const sheet = await make(teacher, course, "Blatt");
  await teacher("distribute", { id: sheet, all: true, due: now() + 3600 });
  const copies = (await nodes(teacher, course)).filter((n) => n.source === sheet);
  const [a, b, c] = [anna, ben, cem].map((p) => copies.find((n) => n.owner === p.id).id);
  const list = (id, who = teacher) => node(who, course, id);
  assert.equal((await teacher("courses")).feedback, true);

  // Looked at: teachers only.
  assert.equal((await list(a)).viewed, null);
  await anna("seen", { ids: [a] });
  assert.ok((await list(a)).viewed > 0);

  // Points need a maximum, and two teachers cannot change it unnoticed.
  await teacher("draftFeedback", { id: a, rev: 0, text: "", points: 3 }, 400);
  for (const maximum of [0, -1, 1001, "10"]) await teacher("setMaximum", { id: sheet, maximum }, 400);
  await teacher("setMaximum", { id: sheet, maximum: 10 });
  await co("setMaximum", { id: sheet, maximum: 12 }, 409);
  await co("setMaximum", { id: b, maximum: 12, before: 10 });
  assert.equal((await list(a)).maximum, 12, "Gilt für die ganze Aufgabe");
  await teacher("setMaximum", { id: sheet, maximum: 10, before: 12 });

  const secret = "Geheimer Entwurf 4711";
  for (const points of [-1, 10.5, "7"]) await teacher("draftFeedback", { id: a, rev: 0, text: secret, points }, 400);
  await teacher("draftFeedback", { id: a, rev: 0, text: "x".repeat(10001) }, 400);
  assert.equal((await teacher("draftFeedback", { id: a, rev: 0, text: secret, points: 7.5 })).rev, 1);
  // No silent overwriting.
  await co("draftFeedback", { id: a, rev: 0, text: "Anderer Text" }, 409);
  const seen = await co("page", { id: a });
  assert.deepEqual([seen.draft.text, seen.draft.points, seen.draft.rev, seen.maximum], [secret, 7.5, 1, 10]);
  await teacher("setMaximum", { id: sheet, maximum: 5, before: 10 }, 409);
  await teacher("setMaximum", { id: sheet, maximum: null, before: 10 }, 409);

  // Nothing of it reaches a pupil, whatever is asked.
  const nothing = async (who) => {
    for (const [op, data] of [["courses"], ["course", { course }], ["page", { id: a }], ["page", { id: sheet }], ["find", { id: a }], ["exportAccount"], ["me"], ["account"]]) {
      const answer = await who(op, data, op === "page" && data.id === a && who !== anna || op === "find" && who !== anna ? 403 : 200);
      const text = JSON.stringify(answer);
      assert.ok(!text.includes("4711") && !text.includes("7.5"), op);
      for (const word of ["draft", "drafted", "viewed", "maximum"]) assert.ok(!text.includes(`"${word}":`), op + " " + word);
    }
  };
  await nothing(anna);
  await nothing(ben);
  for (const who of [anna, ben, foreign]) {
    await who("draftFeedback", { id: a, rev: 1, text: "" }, 403);
    await who("returnFeedback", { state: "reviewed", pages: [{ id: a, rev: 0, draft: 1 }] }, 403);
    await who("setMaximum", { id: sheet, maximum: 1, before: 10 }, 403);
  }
  for (const op of ["draftFeedback", "returnFeedback"]) await teacher(op, { id: sheet, rev: 0, text: "", state: "reviewed", pages: [{ id: sheet, rev: 1, draft: 0 }] }, 403);

  // Without a submission the pupil goes on working, the next save still fits.
  await teacher("returnFeedback", { state: "reviewed", pages: [{ id: b, rev: 0, draft: 0 }] }, 400);
  await teacher("draftFeedback", { id: b, rev: 0, text: "Bitte noch abgeben" });
  s.age();
  const open = await teacher("returnFeedback", { state: "reviewed", pages: [{ id: b, rev: 0, draft: 1 }] });
  assert.deepEqual(open.pages, [{ id: b, rev: 0, state: "open", draft: 2 }]);
  assert.equal((await ben("page", { id: b })).feedback, "Bitte noch abgeben");
  assert.ok((await list(b, ben)).fresh && (await list(b, ben)).returned);
  await ben("save", { id: b, rev: 0, content, submit: true });

  // Many at once: all or nothing.
  await anna("save", { id: a, rev: 0, content, submit: true });
  const both = [{ id: a, rev: 1, draft: 1 }, { id: b, rev: 1, draft: 2 }];
  await teacher("returnFeedback", { state: "reviewed", pages: [{ ...both[0], maximum: 20 }] }, 409);
  await teacher("returnFeedback", { state: "reviewed", pages: [both[0], { ...both[1], rev: 0 }] }, 409);
  await teacher("returnFeedback", { state: "reviewed", pages: [{ ...both[0], draft: 0 }, both[1]] }, 409);
  for (const pages of [[], null, [both[0], both[0]], [null]]) assert.ok(await teacher("returnFeedback", { state: "reviewed", pages }, pages?.[0] === null ? 403 : 400));
  await teacher("returnFeedback", { state: "open", pages: both }, 400);
  assert.equal((await list(a)).state, "submitted", "Nichts halb zurückgegeben");
  await nothing(anna);
  await teacher("returnFeedback", { state: "returned", pages: [both[0]] });
  await teacher("returnFeedback", { state: "reviewed", pages: [both[1]] });
  assert.deepEqual([(await list(a)).state, (await list(b)).state], ["returned", "reviewed"]);
  let mine = await anna("page", { id: a });
  assert.deepEqual([mine.feedback, mine.returns.length, mine.returns[0].points, mine.returns[0].maximum], [secret, 1, 7.5, 10]);
  assert.ok(!("draft" in mine) && !("maximum" in mine) && !("viewed" in mine));
  await ben("page", { id: a }, 403);
  const after = await list(a);
  assert.deepEqual([after.drafted, after.draft, after.points, after.pointsOf], [false, 2, 7.5, 10]);

  // The old draft is gone for good: a device that still has it cannot bring it back.
  await co("draftFeedback", { id: a, rev: 1, text: "Alt" }, 409);
  // Handed in again: the earlier feedback stays readable, the new draft stays hidden.
  await anna("save", { id: a, rev: 2, content: [{ answer: "Besser" }], submit: true });
  await teacher("draftFeedback", { id: a, rev: 2, text: "Zweiter Entwurf", points: 9 });
  mine = await anna("page", { id: a });
  assert.ok(mine.returns.length === 1 && !JSON.stringify(mine).includes("Zweiter Entwurf"));
  await teacher("returnFeedback", { state: "reviewed", pages: [{ id: a, rev: 3, draft: 3 }] });
  assert.deepEqual((await anna("page", { id: a })).returns.map((x) => [x.text, x.points, x.state]), [["Zweiter Entwurf", 9, "reviewed"], [secret, 7.5, "returned"]]);
  // A correction of the feedback, and nobody loses it through an empty one.
  await teacher("returnFeedback", { state: "reviewed", pages: [{ id: a, rev: 4, draft: 4 }] }, 400);
  await teacher("draftFeedback", { id: a, rev: 4, text: "Doch nochmal", points: null });
  await teacher("returnFeedback", { state: "returned", pages: [{ id: a, rev: 4, draft: 5 }] });
  assert.equal((await anna("page", { id: a })).page.state, "returned");
  // An app before 1.10 corrects: the list goes on.
  await anna("save", { id: a, rev: 5, content, submit: true });
  assert.deepEqual(await teacher("review", { id: a, rev: 6, state: "reviewed", feedback: "Alte App" }), { rev: 7, state: "reviewed" });
  assert.deepEqual((await anna("page", { id: a })).returns.map((x) => x.text), ["Alte App", "Doch nochmal", "Zweiter Entwurf", secret]);

  // A new school year takes the points of the task, never those of people. Accounts can still go.
  const copy = await teacher("copyCourse", { course, title: "Neu" });
  assert.equal(s.sql("select count(*) as n from task_points t join nodes n on n.id=t.node where n.course=?", copy.id)[0].n, 1);
  assert.equal(s.sql("select count(*) as n from feedback_returns r join nodes n on n.id=r.node where n.course=?", copy.id)[0].n, 0);
  await teacher("draftFeedback", { id: c, rev: 0, text: "Entwurf", points: 1 });
  for (const who of [cem, teacher]) await s.admin("deleteUser", { user: who.id });
  assert.equal(s.sql("select count(*) as n from feedback_drafts where node=?", c)[0].n, 0);
  assert.equal((await anna("page", { id: a })).returns.length, 4);
  assert.deepEqual(s.sql("pragma foreign_key_check"), []);
});

test("Bewertungsraster: Rechte, Grenzen, Konflikte, alte Apps und Sichtbarkeit erst nach der Rückgabe", async (t) => {
  const s = await school(t);
  const teacher = await s.person("lehrer", "teacher"), co = await s.person("zweit", "teacher"), foreign = await s.person("fremd", "teacher");
  const anna = await s.person("anna", "student"), ben = await s.person("ben", "student");
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  for (const p of [anna, ben]) await teacher("member", { course, user: p.id, add: true });
  await teacher("coTeacher", { course, user: co.id, add: true });
  const sheet = await make(teacher, course, "Versuch");
  await teacher("distribute", { id: sheet, all: true });
  const copies = (await nodes(teacher, course)).filter((n) => n.source === sheet);
  const [a, b] = [anna, ben].map((p) => copies.find((n) => n.owner === p.id).id);
  const rubric = [{ name: "Beobachtung", max: 3 }, { name: "Deutung", max: 4 }, { name: "Fachsprache", max: 2 }];
  const scores = (x, y, z, comment = "") => rubric.map((c, i) => ({ ...c, points: [x, y, z][i], comment: i ? "" : comment }));

  for (const who of [anna, foreign]) {
    await who("setRubric", { id: sheet, criteria: rubric }, 403);
    await who("draftFeedback", { id: a, rev: 0, text: "", scores: scores(1, 1, 1) }, 403);
  }
  await anna("rubricTemplates", {}, 403);
  await anna("saveRubricTemplate", { name: "x", criteria: rubric }, 403);
  const one = { name: "K", max: 1 };
  for (const criteria of [[], "x", Array(21).fill(0).map((_, i) => ({ name: "K" + i, max: 1 })), [{ ...one, max: 0 }], [{ ...one, max: 1.25 }], [{ ...one, max: 101 }], [{ ...one, max: "3" }],
    [{ ...one, name: " " }], [{ ...one, name: "x".repeat(81) }], [one, one]])
    await teacher("setRubric", { id: sheet, criteria }, 400);
  await teacher("draftFeedback", { id: a, rev: 0, text: "", scores: scores(1, 1, 1) }, 412);
  assert.equal((await teacher("setRubric", { id: sheet, criteria: rubric })).maximum, 9);
  await co("setRubric", { id: a, criteria: [one] }, 409);
  await teacher("setMaximum", { id: sheet, maximum: 12, before: 9 }, 409);

  for (const points of [3.5, -1, 1.2, "2"]) await teacher("draftFeedback", { id: a, rev: 0, text: "", scores: scores(points, 1, 1) }, 400);
  await teacher("draftFeedback", { id: a, rev: 0, text: "", scores: scores(1, 1, 1, "x".repeat(501)) }, 400);
  await teacher("draftFeedback", { id: a, rev: 0, text: "", scores: scores(1, 1, 1).slice(1) }, 412);
  await teacher("draftFeedback", { id: a, rev: 0, text: "", scores: scores(2.5, null, null, "Geheim 4711") });
  await co("draftFeedback", { id: a, rev: 0, text: "", scores: scores(0, 0, 0) }, 409);
  let draft = (await co("page", { id: a })).draft;
  assert.deepEqual([draft.points, draft.scores[0].comment], [2.5, "Geheim 4711"]);
  assert.equal((await node(teacher, course, a)).drafted, true);
  await teacher("returnFeedback", { state: "reviewed", pages: [{ id: a, rev: 0, draft: 1 }] }, 400);

  // An app without rubrics may change the text, never the scores.
  await teacher("draftFeedback", { id: a, rev: 1, text: "Gut", points: 2.5 });
  await teacher("draftFeedback", { id: a, rev: 2, text: "Gut", points: 5 }, 400);
  await teacher("draftFeedback", { id: a, rev: 2, text: "Gut", points: null }, 400);
  assert.equal((await teacher("page", { id: a })).draft.scores[0].points, 2.5);
  await teacher("draftFeedback", { id: a, rev: 2, text: "Gut", scores: scores(2.5, 4, 1.5, "Genau") });

  for (const [op, data] of [["course", { course }], ["page", { id: a }]]) {
    const text = JSON.stringify(await anna(op, data));
    assert.ok(!text.includes("Beobachtung") && !text.includes("Genau") && !text.includes('"scores"') && !text.includes('"rubric"'), op);
  }

  // A changed rubric: the draft must be looked at again.
  await teacher("setRubric", { id: sheet, before: rubric, criteria: [{ name: "Neu", max: 10 }] });
  await teacher("returnFeedback", { state: "reviewed", pages: [{ id: a, rev: 0, draft: 3 }] }, 409);
  await teacher("draftFeedback", { id: a, rev: 3, text: "Gut", scores: scores(1, 1, 1) }, 412);
  await teacher("setRubric", { id: sheet, before: [{ name: "Neu", max: 10 }], criteria: rubric });
  await teacher("returnFeedback", { state: "reviewed", pages: [{ id: a, rev: 0, draft: 3, maximum: 9 }] });
  const got = (await anna("page", { id: a })).returns[0];
  assert.deepEqual([got.points, got.maximum, got.scores], [8, 9, scores(2.5, 4, 1.5, "Genau")]);
  await ben("page", { id: a }, 403);

  // Later changes leave what was given back alone.
  await teacher("setRubric", { id: sheet, before: rubric, criteria: [one] });
  assert.deepEqual((await anna("page", { id: a })).returns[0], got);
  await teacher("setRubric", { id: sheet, before: [one], criteria: null });
  assert.equal((await teacher("page", { id: b })).rubric, null);
  await teacher("draftFeedback", { id: b, rev: 0, text: "", points: 1 });

  await teacher("setRubric", { id: sheet, criteria: rubric });
  const copy = await teacher("copyCourse", { course, title: "Neu" });
  assert.equal(s.sql("select count(*) as n from task_rubrics r join nodes n on n.id=r.node where n.course=?", copy.id)[0].n, 1);

  await teacher("saveRubricTemplate", { name: "Protokoll", criteria: rubric });
  assert.deepEqual((await teacher("rubricTemplates")).templates, [{ name: "Protokoll", criteria: rubric }]);
  assert.deepEqual((await co("rubricTemplates")).templates, []);
  await teacher("saveRubricTemplate", { name: "Protokoll", criteria: null });
  assert.deepEqual((await teacher("rubricTemplates")).templates, []);
  await co("saveRubricTemplate", { name: "Bleibt nicht", criteria: rubric });
  await s.admin("deleteUser", { user: co.id });
  assert.equal(s.sql("select count(*) as n from rubric_templates")[0].n, 0);
  assert.deepEqual(s.sql("pragma foreign_key_check"), []);
});

test("Raster: kein stilles Verwerfen, keine Rückgabe ohne Teilpunkte", async (t) => {
  const s = await school(t);
  const teacher = await s.person("lehrer", "teacher");
  const anna = await s.person("anna", "student", "Anna Muster"), ben = await s.person("ben", "student", "Ben Muster");
  const { id: course } = await teacher("createCourse", { title: "Chemie" });
  for (const p of [anna, ben]) await teacher("member", { course, user: p.id, add: true });
  const sheet = await make(teacher, course, "Versuch");
  await teacher("distribute", { id: sheet, all: true });
  const copies = (await nodes(teacher, course)).filter((n) => n.source === sheet);
  const [a, b] = [anna, ben].map((p) => copies.find((n) => n.owner === p.id).id);
  for (const [who, id] of [[anna, a], [ben, b]]) await who("save", { id, rev: 0, content, submit: true });
  const draftOf = async (id) => (await teacher("page", { id })).draft;
  const rubric = [{ name: "A", max: 4 }, { name: "B", max: 6 }];
  const scores = (x, y, comment = "") => rubric.map((c, i) => ({ ...c, points: [x, y][i], comment: i ? "" : comment }));

  // A total from before the rubric is no breakdown.
  await teacher("setMaximum", { id: sheet, maximum: 10 });
  await teacher("draftFeedback", { id: a, rev: 0, text: "Gut", points: 6 });
  await teacher("setRubric", { id: sheet, criteria: rubric });
  const give = (pages, status) => teacher("returnFeedback", { state: "reviewed", pages }, status);
  await give([{ id: a, rev: 1, draft: 1 }], 400);
  await teacher("draftFeedback", { id: a, rev: 1, text: "Gut", scores: scores(null, null) }, 412);
  await teacher("draftFeedback", { id: a, rev: 1, text: "Gut", scores: scores(2, 4, "Merke"), confirmed: true });

  // Neither does a text alone go out, nor with an app before rubrics. The names are said.
  const missing = await give([{ id: a, rev: 1, draft: 2 }, { id: b, rev: 1, draft: 0 }], 400);
  assert.match(missing.error, /Ben Muster/);
  assert.ok(!missing.error.includes("Anna"));
  await teacher("review", { id: b, rev: 1, state: "reviewed", feedback: "Nur Text" }, 400);

  // Another rubric, or none: points and comments only go after a confirmation.
  const other = [{ name: "A2", max: 4 }, { name: "B", max: 6 }];
  await teacher("setRubric", { id: sheet, before: rubric, criteria: other });
  const changedTo = other.map((c) => ({ ...c, points: 1, comment: "" }));
  await teacher("draftFeedback", { id: a, rev: 2, text: "Gut", scores: changedTo }, 412);
  await teacher("setRubric", { id: sheet, before: other, criteria: null });
  await teacher("draftFeedback", { id: a, rev: 2, text: "Gut", points: 6, scores: null }, 412);
  assert.equal((await draftOf(a)).scores[0].comment, "Merke");

  // A server without rubrics wrote in between, with the same total or only text.
  await teacher("setRubric", { id: sheet, criteria: rubric });
  s.sql("update feedback_drafts set text='Alt gespeichert',rev=rev+1 where node=?", a);
  let draft = await draftOf(a);
  assert.deepEqual([draft.stale, draft.scores[0].comment], [true, "Merke"]);
  await give([{ id: a, rev: 1, draft: 3 }], 409);
  await teacher("draftFeedback", { id: a, rev: 3, text: "Neu", scores: scores(3, 3) }, 412);
  await teacher("draftFeedback", { id: a, rev: 3, text: "Alte App", points: 6 });
  draft = await draftOf(a);
  assert.deepEqual([draft.stale, draft.scores[0].comment], [true, "Merke"]);
  s.sql("update feedback_drafts set points=null,rev=rev+1 where node=?", a);
  assert.equal((await draftOf(a)).scores[0].comment, "Merke", "Kommentare bleiben");
  await teacher("draftFeedback", { id: a, rev: 5, text: "Neu", scores: scores(3, 3), confirmed: true });
  assert.equal((await draftOf(a)).stale, undefined);
  await give([{ id: a, rev: 1, draft: 6 }]);
});
