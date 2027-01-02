// Feedback and points for the work of a pupil: a draft that only teachers see, and everything that was given back.
import { now, requireValue, str } from "./checks.mjs";

// Only adds tables, so that an older server still starts with the same database.
export const tables = `
 CREATE TABLE IF NOT EXISTS feedback_drafts(node TEXT PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,
  text TEXT NOT NULL,points REAL,rev INTEGER NOT NULL,updated INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS feedback_returns(id INTEGER PRIMARY KEY,node TEXT NOT NULL REFERENCES nodes(id) ON DELETE CASCADE,
  state TEXT NOT NULL,text TEXT NOT NULL,points REAL,maximum REAL,at INTEGER);
 CREATE INDEX IF NOT EXISTS feedback_returns_node ON feedback_returns(node);
 CREATE TABLE IF NOT EXISTS task_points(node TEXT PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,maximum REAL NOT NULL);`;

const filled = (d) => !!d && (d.text !== "" || d.points !== null);
const changed = "Inzwischen hat sich etwas geändert. Es wurde nichts zurückgegeben, bitte neu prüfen.";
function amount(x, most, text) {
  requireValue(x === null || (Number.isFinite(x) && x >= 0 && x <= most), text, 400);
  return x === null ? null : Math.round(x * 100) / 100;
}

export function feedback({ get, all, run, atomic }) {
  // The highest number of points belongs to the template. Pages without one have their own.
  const task = (n) => (n.source && get("select 1 from nodes where id=?", n.source) ? n.source : n.id);
  const maximum = (n) => get("select maximum from task_points where node=?", task(n))?.maximum ?? null;
  const draft = (id) =>
    get("select text,points,rev,updated from feedback_drafts where node=?", id) ?? { text: "", points: null, rev: 0, updated: null };
  function returns(p) {
    const list = all("select state,text,points,maximum,at from feedback_returns where node=? order by id desc", p.id);
    // Given back by a server that did not keep a list. Nobody knows when.
    if (p.feedback && list[0]?.text !== p.feedback)
      list.unshift({ state: p.state, text: p.feedback, points: null, maximum: null, at: null });
    return list;
  }
  const note = (id, r) =>
    run("insert into feedback_returns(node,state,text,points,maximum,at) values(?,?,?,?,?,?)", id, r.state, r.text, r.points, r.maximum, r.at);
  // Work that was not handed in stays with the pupil. Its revision stays too, or the next save would fail.
  function give(p, state, text, points = null) {
    const given = ["submitted", "reviewed"].includes(p.state);
    const next = state === "returned" ? state : given ? "reviewed" : p.state;
    const [last] = returns(p);
    if (last?.at === null && !get("select 1 from feedback_returns where node=? and at is null and text=?", p.id, last.text)) note(p.id, last);
    note(p.id, { state: next, text, points, maximum: points === null ? null : maximum(p), at: now() });
    run("update leaves set feedback=?,state=?,rev=rev+?,updated=? where node=?", text, next, Number(given), now(), p.id);
    return { id: p.id, rev: p.rev + Number(given), state: next };
  }

  return {
    give,
    copyMaximum: (from, to) => run("insert into task_points select ?,maximum from task_points where node=?", to, from),
    // For one page. Pupils only get what was given back.
    page: (p, staff) => ({
      returns: returns(p), feedbackID: get("select max(id) as last from feedback_returns where node=?", p.id).last,
      ...(staff && {
        draft: draft(p.id), maximum: maximum(p),
        viewed: get("select at from node_seen where user=? and node=?", p.owner, p.id)?.at ?? null,
      }),
    }),
    // For the list of a course, by page.
    course(id, staff) {
      const by = (query, ...v) => new Map(all(query, ...v).map((x) => [x.node, x]));
      const last = by(
        "select r.id,r.node,r.at,r.points,r.maximum from feedback_returns r where r.id in (select max(x.id) from feedback_returns x join nodes n on n.id=x.node where n.course=? group by x.node)", id);
      if (!staff) return (n) => ({ ...(last.has(n.id) && { returned: last.get(n.id).at, feedbackID: last.get(n.id).id }) });
      const drafts = by("select d.node,d.text,d.points,d.rev from feedback_drafts d join nodes n on n.id=d.node where n.course=?", id);
      const most = by("select t.node,t.maximum from task_points t join nodes n on n.id=t.node where n.course=?", id);
      const seen = by("select s.node,s.at from node_seen s join nodes n on n.id=s.node and n.owner=s.user where n.course=?", id);
      return (n) => {
        const r = last.get(n.id), d = drafts.get(n.id);
        return {
          feedbackID: r?.id ?? null, viewed: seen.get(n.id)?.at ?? null, returned: r?.at ?? null, points: r?.points ?? null, pointsOf: r?.maximum ?? null,
          maximum: (most.get(n.source) ?? most.get(n.id))?.maximum ?? null, draft: d?.rev ?? 0, drafted: filled(d),
        };
      };
    },
    ops(staff, leaf) {
      const work = (id) => {
        requireValue(staff);
        const p = leaf(id);
        requireValue(p.area === "student");
        return p;
      };
      return {
        draftFeedback(a) {
          const p = work(a.id), old = draft(p.id);
          requireValue(old.rev === a.rev, "Der Entwurf wurde auf einem anderen Gerät oder von einer anderen Lehrkraft geändert.", 409);
          const text = str(a.text, 10000, true), most = maximum(p);
          const points = amount(a.points ?? null, most ?? -1, most === null ? "Zuerst die Höchstpunktzahl festlegen." : `Punkte von 0 bis ${String(most).replace(".", ",")}.`);
          run("insert or replace into feedback_drafts values(?,?,?,?,?)", p.id, text, points, old.rev + 1, now());
          return { rev: old.rev + 1, updated: now() };
        },
        // One page or many at once. Either all of them or none.
        returnFeedback(a) {
          requireValue(staff);
          requireValue(Array.isArray(a.pages) && a.pages.length > 0 && a.pages.length <= 500, "Personen auswählen.", 400);
          requireValue(["returned", "reviewed"].includes(a.state), "Eingaben prüfen.", 400);
          requireValue(new Set(a.pages.map((x) => x?.id)).size === a.pages.length, "Eingaben prüfen.", 400);
          return atomic(() => ({
            pages: a.pages.map((x) => {
              const p = work(x?.id), d = draft(p.id);
              requireValue(p.rev === x.rev && d.rev === x.draft, changed, 409);
              // An empty draft must not wipe what was given back before.
              requireValue(filled(d) || p.state === "submitted", "Ohne Abgabe braucht es eine Rückmeldung oder Punkte.", 400);
              if (d.points !== null && "maximum" in x) requireValue(maximum(p) === x.maximum, changed, 409);
              const done = give(p, a.state, d.text, d.points);
              if (d.rev) run("update feedback_drafts set text='',points=null,rev=rev+1,updated=? where node=?", now(), p.id);
              return { ...done, draft: d.rev + Number(d.rev > 0) };
            }),
          }));
        },
        setMaximum(a) {
          requireValue(staff);
          const p = leaf(a.id), key = task(p), old = maximum(p);
          requireValue(old === (a.before ?? null), "Die Höchstpunktzahl wurde inzwischen geändert.", 409);
          const most = amount(a.maximum ?? null, 1000, "Höchstpunktzahl von 1 bis 1000.");
          requireValue(most === null || most > 0, "Höchstpunktzahl von 1 bis 1000.", 400);
          requireValue(
            !get("select 1 from feedback_drafts d join nodes n on n.id=d.node where (n.source=? or n.id=?) and d.points>?", key, key, most ?? -1),
            "In einem Entwurf stehen schon mehr Punkte.", 409,
          );
          if (most === null) run("delete from task_points where node=?", key);
          else run("insert or replace into task_points values(?,?)", key, most);
          return { maximum: most };
        },
      };
    },
  };
}
