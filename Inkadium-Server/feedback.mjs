// Feedback and points for the work of a pupil: a draft that only teachers see, and everything that was given back.
import { now, requireValue, str } from "./checks.mjs";

// Only adds tables, so that an older server still starts with the same database.
export const tables = `
 CREATE TABLE IF NOT EXISTS feedback_drafts(node TEXT PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,
  text TEXT NOT NULL,points REAL,rev INTEGER NOT NULL,updated INTEGER NOT NULL);
 CREATE TABLE IF NOT EXISTS feedback_returns(id INTEGER PRIMARY KEY,node TEXT NOT NULL REFERENCES nodes(id) ON DELETE CASCADE,
  state TEXT NOT NULL,text TEXT NOT NULL,points REAL,maximum REAL,at INTEGER);
 CREATE INDEX IF NOT EXISTS feedback_returns_node ON feedback_returns(node);
 CREATE TABLE IF NOT EXISTS task_points(node TEXT PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,maximum REAL NOT NULL);
 CREATE TABLE IF NOT EXISTS task_rubrics(node TEXT PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,criteria TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS feedback_scores(node TEXT PRIMARY KEY REFERENCES nodes(id) ON DELETE CASCADE,rev INTEGER NOT NULL,scores TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS return_scores(id INTEGER PRIMARY KEY REFERENCES feedback_returns(id) ON DELETE CASCADE,scores TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS rubric_templates(user TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,name TEXT NOT NULL,criteria TEXT NOT NULL,PRIMARY KEY(user,name));`;

const filled = (d) => !!d && (d.text !== "" || d.points !== null || !!d.scores);
const half = (x, most) => Number.isFinite(x) && x >= 0 && x <= most && Number.isInteger(x * 2);
const total = (scores) => (scores.some((x) => x.points !== null) ? scores.reduce((sum, x) => sum + (x.points ?? 0), 0) : null);
const sameRubric = (rubric, scores) =>
  !!rubric && rubric.length === scores.length && rubric.every((c, i) => c.name === scores[i]?.name && c.max === scores[i].max);
const outdated = "Das Bewertungsraster wurde geändert. Bitte die Punkte neu prüfen.";
// With a rubric nothing goes back without points for every criterion.
const complete = (rubric, scores) => !rubric || (!!scores && sameRubric(rubric, scores) && scores.every((s) => s.points !== null));
function criteria(list) {
  requireValue(Array.isArray(list) && list.length >= 1 && list.length <= 20, "1 bis 20 Kriterien.", 400);
  const done = list.map((c) => {
    requireValue(half(c?.max, 100) && c.max > 0, "Höchstpunkte je Kriterium von 0,5 bis 100, halbe erlaubt.", 400);
    return { name: str(c.name, 80), max: c.max };
  });
  requireValue(new Set(done.map((c) => c.name)).size === done.length, "Jedes Kriterium braucht einen eigenen Namen.", 400);
  requireValue(done.reduce((sum, c) => sum + c.max, 0) <= 1000, "Zusammen höchstens 1000 Punkte.", 400);
  return done;
}
const changed = "Inzwischen hat sich etwas geändert. Es wurde nichts zurückgegeben, bitte neu prüfen.";
function amount(x, most, text) {
  requireValue(x === null || (Number.isFinite(x) && x >= 0 && x <= most), text, 400);
  return x === null ? null : Math.round(x * 100) / 100;
}

export function feedback({ get, all, run, atomic }) {
  // The highest number of points belongs to the template. Pages without one have their own.
  const task = (n) => (n.source && get("select 1 from nodes where id=?", n.source) ? n.source : n.id);
  const maximum = (n) => get("select maximum from task_points where node=?", task(n))?.maximum ?? null;
  const rubric = (n) => {
    const r = get("select criteria from task_rubrics where node=?", task(n));
    return r ? JSON.parse(r.criteria) : null;
  };
  function draft(id) {
    const d = get("select text,points,rev,updated from feedback_drafts where node=?", id) ?? { text: "", points: null, rev: 0, updated: null };
    const kept = get("select rev,scores from feedback_scores where node=?", id);
    // A server without rubrics may have changed the draft since. Nothing goes until a teacher has seen it.
    return { ...d, scores: kept ? JSON.parse(kept.scores) : null, ...(kept && kept.rev !== d.rev && { stale: true }) };
  }
  // Points per criterion, only for the rubric the teacher was looking at.
  function graded(p, list) {
    requireValue(Array.isArray(list) && sameRubric(rubric(p), list), outdated, 412);
    const done = list.map((x) => {
      const points = x.points ?? null;
      requireValue(points === null || half(points, x.max), `${x.name}: Punkte von 0 bis ${String(x.max).replace(".", ",")}, halbe erlaubt.`, 400);
      return { name: x.name, max: x.max, points, comment: str(x.comment ?? "", 500, true) };
    });
    return done.some((x) => x.points !== null || x.comment) ? done : null;
  }
  function returns(p) {
    const list = all(
      "select r.state,r.text,r.points,r.maximum,r.at,s.scores from feedback_returns r left join return_scores s on s.id=r.id where r.node=? order by r.id desc", p.id,
    ).map(({ scores, ...r }) => (scores ? { ...r, scores: JSON.parse(scores) } : r));
    // Given back by a server that did not keep a list. Nobody knows when.
    if (p.feedback && list[0]?.text !== p.feedback)
      list.unshift({ state: p.state, text: p.feedback, points: null, maximum: null, at: null });
    return list;
  }
  function note(id, r) {
    const { lastInsertRowid } = run(
      "insert into feedback_returns(node,state,text,points,maximum,at) values(?,?,?,?,?,?)", id, r.state, r.text, r.points, r.maximum, r.at);
    if (r.scores) run("insert into return_scores values(?,?)", lastInsertRowid, JSON.stringify(r.scores));
  }
  // Work that was not handed in stays with the pupil. Its revision stays too, or the next save would fail.
  function give(p, state, text, points = null, scores = null) {
    requireValue(complete(rubric(p), scores), "Diese Aufgabe hat ein Bewertungsraster. Zurückgeben geht erst mit Punkten zu allen Kriterien (neue Version nutzen).", 400);
    const given = ["submitted", "reviewed"].includes(p.state);
    const next = state === "returned" ? state : given ? "reviewed" : p.state;
    const [last] = returns(p);
    if (last?.at === null && !get("select 1 from feedback_returns where node=? and at is null and text=?", p.id, last.text)) note(p.id, last);
    note(p.id, { state: next, text, points, scores, maximum: points === null ? null : maximum(p), at: now() });
    run("update leaves set feedback=?,state=?,rev=rev+?,updated=? where node=?", text, next, Number(given), now(), p.id);
    return { id: p.id, rev: p.rev + Number(given), state: next };
  }

  return {
    give,
    copyMaximum(from, to) {
      run("insert into task_points select ?,maximum from task_points where node=?", to, from);
      run("insert into task_rubrics select ?,criteria from task_rubrics where node=?", to, from);
    },
    // For one page. Pupils only get what was given back.
    page: (p, staff) => ({
      returns: returns(p), feedbackID: get("select max(id) as last from feedback_returns where node=?", p.id).last,
      ...(staff && {
        draft: draft(p.id), maximum: maximum(p), rubric: rubric(p),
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
      const noted = new Set(all("select s.node from feedback_scores s join nodes n on n.id=s.node where n.course=?", id).map((x) => x.node));
      const most = by("select t.node,t.maximum from task_points t join nodes n on n.id=t.node where n.course=?", id);
      const seen = by("select s.node,s.at from node_seen s join nodes n on n.id=s.node and n.owner=s.user where n.course=?", id);
      return (n) => {
        const r = last.get(n.id), d = drafts.get(n.id);
        return {
          feedbackID: r?.id ?? null, viewed: seen.get(n.id)?.at ?? null, returned: r?.at ?? null, points: r?.points ?? null, pointsOf: r?.maximum ?? null,
          maximum: (most.get(n.source) ?? most.get(n.id))?.maximum ?? null, draft: d?.rev ?? 0, drafted: filled(d) || noted.has(n.id),
        };
      };
    },
    ops(staff, leaf, me) {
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
          const text = str(a.text, 10000, true), most = maximum(p), current = rubric(p);
          // Points of another rubric or another server, or a total without parts: replaced only after a confirmation.
          const conflict = old.scores ? old.stale || !sameRubric(current, old.scores) : old.points !== null && !!current;
          if (a.scores !== undefined && (conflict || (old.scores && a.scores === null)))
            requireValue(a.confirmed === true, "Bewertungsraster oder Entwurf haben sich geändert. Bitte die Seite neu öffnen und prüfen.", 412);
          // Apps without rubrics send no scores. What is there stays, as long as they leave the total alone.
          const scores = a.scores === undefined ? old.scores : a.scores === null ? null : graded(p, a.scores);
          if (scores && a.scores === undefined)
            requireValue((a.points ?? null) === old.points, "Diese Bewertung nutzt ein Raster. Punkte bitte mit der neuen Version vergeben.", 400);
          const points = scores ? total(scores) : amount(a.points ?? null, most ?? -1, most === null ? "Zuerst die Höchstpunktzahl festlegen." : `Punkte von 0 bis ${String(most).replace(".", ",")}.`);
          run("insert or replace into feedback_drafts values(?,?,?,?,?)", p.id, text, points, old.rev + 1, now());
          // An app without rubrics must not turn a conflict into a plain draft.
          if (!(a.scores === undefined && old.stale)) {
            if (scores) run("insert or replace into feedback_scores values(?,?,?)", p.id, old.rev + 1, JSON.stringify(scores));
            else run("delete from feedback_scores where node=?", p.id);
          }
          return { rev: old.rev + 1, updated: now() };
        },
        // One page or many at once. Either all of them or none.
        returnFeedback(a) {
          requireValue(staff);
          requireValue(Array.isArray(a.pages) && a.pages.length > 0 && a.pages.length <= 500, "Personen auswählen.", 400);
          requireValue(["returned", "reviewed"].includes(a.state), "Eingaben prüfen.", 400);
          requireValue(new Set(a.pages.map((x) => x?.id)).size === a.pages.length, "Eingaben prüfen.", 400);
          return atomic(() => {
            // Says in one go whose points are missing.
            const missing = a.pages.map((x) => work(x?.id)).filter((p) => {
              const { scores, stale } = draft(p.id), current = rubric(p);
              return current && !stale && (!scores || (sameRubric(current, scores) && !complete(current, scores)));
            });
            requireValue(!missing.length,
              "Im Bewertungsraster fehlen noch Punkte bei: " + missing.map((p) => get("select name from users where id=?", p.owner).name).join(", ") + ".", 400);
            return { pages: a.pages.map((x) => {
              const p = work(x?.id), d = draft(p.id);
              requireValue(p.rev === x.rev && d.rev === x.draft, changed, 409);
              // An empty draft must not wipe what was given back before.
              requireValue(filled(d) || p.state === "submitted", "Ohne Abgabe braucht es eine Rückmeldung oder Punkte.", 400);
              if (d.points !== null && "maximum" in x) requireValue(maximum(p) === x.maximum, changed, 409);
              requireValue(!d.stale, "Ein Entwurf wurde von einem älteren Server geändert. Bitte erst öffnen und die Punkte bestätigen.", 409);
              if (d.scores) requireValue(sameRubric(rubric(p), d.scores), outdated, 409);
              const done = give(p, a.state, d.text, d.points, d.scores);
              if (d.rev) run("update feedback_drafts set text='',points=null,rev=rev+1,updated=? where node=?", now(), p.id);
              run("delete from feedback_scores where node=?", p.id);
              return { ...done, draft: d.rev + Number(d.rev > 0) };
            }) };
          });
        },
        setMaximum(a) {
          requireValue(staff);
          const p = leaf(a.id), key = task(p), old = maximum(p);
          requireValue(!rubric(p), "Die Höchstpunktzahl ergibt sich aus dem Bewertungsraster.", 409);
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
        setRubric(a) {
          requireValue(staff);
          const p = leaf(a.id), key = task(p), old = rubric(p);
          const before = a.before == null ? null : criteria(a.before);
          requireValue(JSON.stringify(old) === JSON.stringify(before), "Das Bewertungsraster wurde inzwischen geändert.", 409);
          const next = a.criteria == null ? null : criteria(a.criteria);
          if (!next) {
            // The highest number stays, points are then given as a whole again.
            run("delete from task_rubrics where node=?", key);
            return { rubric: null, maximum: maximum(p) };
          }
          const most = next.reduce((sum, c) => sum + c.max, 0);
          requireValue(
            all("select d.node from feedback_drafts d join nodes n on n.id=d.node where (n.source=? or n.id=?) and d.points>?", key, key, most)
              .every((x) => draft(x.node).scores),
            "In einem Entwurf stehen schon mehr Punkte.", 409,
          );
          return atomic(() => {
            run("insert or replace into task_rubrics values(?,?)", key, JSON.stringify(next));
            run("insert or replace into task_points values(?,?)", key, most);
            return { rubric: next, maximum: most };
          });
        },
        // Rubrics to use again, private to each teacher.
        rubricTemplates() {
          requireValue(staff);
          return { templates: all("select name,criteria from rubric_templates where user=? order by name", me.id).map((t) => ({ name: t.name, criteria: JSON.parse(t.criteria) })) };
        },
        saveRubricTemplate(a) {
          requireValue(staff);
          const name = str(a.name, 80);
          if (a.criteria == null) run("delete from rubric_templates where user=? and name=?", me.id, name);
          else {
            const list = criteria(a.criteria);
            requireValue(
              get("select 1 from rubric_templates where user=? and name=?", me.id, name) ||
                get("select count(*) as n from rubric_templates where user=?", me.id).n < 50,
              "Höchstens 50 Vorlagen.", 400,
            );
            run("insert or replace into rubric_templates values(?,?,?)", me.id, name, JSON.stringify(list));
          }
          return {};
        },
      };
    },
  };
}
