// 13_sample_seed.sql шалгалт: зөвхөн нэг сурагчид, зөвхөн 4 хүснэгтэд, бусад мөр хэвээр, давхардалгүй.
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
const dir = join(dirname(fileURLToPath(import.meta.url)), "../setup");
const sql = (f) => readFileSync(join(dir, f), "utf8");
let pass = 0, fail = 0;
const ok = (c, m, x = "") => { c ? pass++ : fail++; console.log(c ? "  ✓" : "  ✗", m, c ? "" : x); };
const S = "2861914b-a63c-4a8e-9c96-2f705fe6952a", T = "10000000-0000-0000-0000-000000000001", D = "40000000-0000-0000-0000-000000000001";

async function makeDb({ withDemo }) {
  const db = new PGlite();
  await db.exec(`create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
    alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
    alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
    create schema auth; create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}', created_at timestamptz default now());
    create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant usage on schema auth to anon, authenticated; grant execute on function auth.uid() to anon, authenticated;`);
  for (const f of ["01_tables", "02_functions_triggers", "03_rls_policies", "04_rpc"]) await db.exec(sql(`${f}.sql`));
  await db.exec(`insert into auth.users (id, email) values ('${T}', 'teacher@gmail.com'), ('${S}', 'aikoxth@gmail.com');
    update profiles set role = 'teacher' where id = '${T}'; update profiles set role = 'student', full_name = 'Айко' where id = '${S}';
    insert into student_teacher_assignments values ('${S}', '${T}'); select seed_student_plan('${S}');
    insert into user_settings (user_id, theme) values ('${S}', 'dark');
    insert into task_completions (task_id, student_id, log_date, status)
      select id, student_id, date '2026-11-08', 'done' from tasks where student_id = '${S}' and points = 5 order by category, sort limit 13;`);
  if (withDemo) {
    // Өмнө нь үүссэн байж болох нэмэлт: teacher_notes.kind багана ба demo.bat аккаунт (өгөгдөлтэй)
    await db.exec(`alter table public.teacher_notes add column kind text not null default 'note'
                     check (kind in ('note', 'observation', 'progress', 'support', 'recommendation'))`);
    await db.exec(`insert into auth.users (id, email) values ('${D}', 'demo.bat@students.51.local');
      update profiles set role = 'student' where id = '${D}';
      insert into student_teacher_assignments values ('${D}', '${T}'); select seed_student_plan('${D}');
      insert into task_completions (task_id, student_id, log_date, status) select id, student_id, date '2026-11-03', 'done' from tasks where student_id = '${D}' limit 4;
      insert into daily_logs (student_id, log_date, note) values ('${D}', date '2026-11-03', 'demo');`);
  }
  return db;
}
const q = async (db, s, p = []) => (await db.query(s, p)).rows;
const bal = async (db) => Number((await q(db, `select (select coalesce(sum(points),0) from task_completions where student_id = $1) + (select coalesce(sum(points),0) from reward_transactions where student_id = $1) b`, [S]))[0].b);
// Жишээ мөрөөс бусад бүх мөрийн агуулга
async function snapshot(db) {
  const tabs = (await q(db, `select table_name t from information_schema.tables where table_schema = 'public' and table_type = 'BASE TABLE' order by 1`)).map((r) => r.t);
  const out = {};
  for (const t of tabs) {
    const pred = ["task_completions", "daily_logs", "day_goals", "teacher_notes"].includes(t)
      ? `where not (student_id = '${S}' and log_date between '2026-11-01' and '2026-11-07' and (extract(microseconds from created_at)::bigint % 1000000) = 202611)` : "";
    out[t] = JSON.stringify(await q(db, `select to_jsonb(x)::text j from public.${t} x ${pred} order by 1`));
  }
  out.auth = JSON.stringify(await q(db, `select * from auth.users order by id`));
  return out;
}
const same = (a, b) => Object.keys(a).every((k) => a[k] === b[k]);
const seed = sql("13_sample_seed.sql");
const part1 = seed.slice(0, seed.indexOf("\ndo $$"));
const part2 = seed.slice(seed.indexOf("\ndo $$"));
const reg = async (db) => (await q(db, `select to_regclass('public.sample_data_rows') r`))[0].r;
const sampleRows = async (db) => (await reg(db)) ? (await q(db, `select table_name, count(*)::int n from sample_data_rows group by 1 order by 1`)).map((r) => `${r.table_name}:${r.n}`).join(" ") : "—";
async function snap(db) {
  const tabs = (await q(db, `select table_name t from information_schema.tables where table_schema = 'public' and table_type = 'BASE TABLE' and table_name <> 'sample_data_rows' order by 1`)).map((r) => r.t);
  const key = { task_completions: `jsonb_build_object('task_id', x.task_id, 'log_date', x.log_date)`, daily_logs: `jsonb_build_object('student_id', x.student_id, 'log_date', x.log_date)`,
    day_goals: `jsonb_build_object('student_id', x.student_id, 'log_date', x.log_date)`, teacher_notes: `jsonb_build_object('id', x.id)` };
  const r = await reg(db); const out = {};
  for (const t of tabs) {
    const pred = key[t] && r ? `where not exists (select 1 from sample_data_rows r where r.table_name = '${t}' and r.row_key = ${key[t]})` : "";
    out[t] = JSON.stringify(await q(db, `select to_jsonb(x)::text j from public.${t} x ${pred} order by 1`));
  }
  out.auth = JSON.stringify(await q(db, `select * from auth.users order by id`));
  return out;
}
async function expectFail(db, name, setup, re) {
  if (setup) await db.exec(setup);
  const before = await snap(db);
  try { await db.exec(part2); ok(false, `${name}: зогсох ёстой`); }
  catch (e) { ok(re.test(e.message) && same(before, await snap(db)) && !(await reg(db)), `${name}: зогссон, юу ч оруулаагүй, бүртгэлийн хүснэгт ч үүсээгүй`, e.message); }
}
const plusDays = (n) => `date '2026-11-0${n}'`;

for (const withDemo of [true, false]) {
  console.log(withDemo ? "08/09 ажилласан (demo.bat өгөгдөлтэй, kind бий)" : "08 ажиллаагүй (kind алга)");
  const db = await makeDb({ withDemo });
  // 1-р хэсэг
  const before0 = await snap(db);
  const p1 = await q(db, part1);
  ok(same(before0, await snap(db)) && !(await reg(db)), "1-р хэсэг юу ч өөрчлөөгүй");
  const bad = p1.filter((r) => r.ok === false);
  ok(bad.length === 0, `1-р хэсгийн бүх шалгалт ok (${p1.length} мөр)`, JSON.stringify(bad));
  const prev = p1.filter((r) => r["зүйл"].startsWith("Төлөвлөгөө"));
  ok(prev.length === 7, "7 өдрийн урьдчилсан төлөвлөгөө");
  const keep = JSON.stringify(await q(db, `select * from task_completions where student_id = $1 and log_date = '2026-11-08' order by task_id`, [S]));
  const before = await snap(db);
  const demoBefore = withDemo ? JSON.stringify(await q(db, `select (select count(*) from task_completions where student_id = $1) a, (select count(*) from daily_logs where student_id = $1) b, (select role from profiles where id = $1) r`, [D])) : "";
  await db.exec(part2);
  // урьдчилсан төлөвлөгөө = бодитоор оруулсан
  const per = await q(db, `select to_char(log_date, 'MM-DD') d, count(*) filter (where status = 'done')::int dn, count(*) filter (where status = 'partial')::int pa, count(*) filter (where status = 'help')::int he, sum(points)::int pt
    from task_completions where student_id = $1 and log_date between '2026-11-01' and '2026-11-07' group by 1 order by 1`, [S]);
  ok(per.length === 7 && per.every((r) => prev.find((x) => x["зүйл"].includes(r.d))["утга"].startsWith(`done ${r.dn} · partial ${r.pa} · help ${r.he}`) && prev.find((x) => x["зүйл"].includes(r.d))["утга"].includes(`оноо +${r.pt} `)),
    "1-р хэсгийн урьдчилсан харагдац оруулсан өгөгдөлтэй яг таарсан", JSON.stringify(per));
  const pcts = prev.map((x) => x["утга"].match(/биелэлт (\d+)%/)[1]);
  ok(new Set(pcts).size >= 5, `өдөр бүрийн биелэлтийн хувь өөр өөр: ${pcts.join(", ")}%`);
  const sp = per.reduce((a, r) => a + r.pt, 0);
  ok(await bal(db) === 65 + sp, `ADD: үлдэгдэл 65 + ${sp} = ${await bal(db)}`);
  ok((await q(db, `select count(*)::int bad from task_completions tc join tasks t on t.id = tc.task_id where tc.student_id = $1 and tc.points <> case when tc.status = 'done' then t.points else 0 end`, [S]))[0].bad === 0, "оноог trigger тооцсон");
  ok(JSON.stringify(await q(db, `select * from task_completions where student_id = $1 and log_date = '2026-11-08' order by task_id`, [S])) === keep, "2026-11-08-ны 13 мөр яг хэвээр");
  ok(same(before, await snap(db)), "бүртгэлгүй бүх мөр яг хэвээр (багш, сурагч, даалгавар, шагнал, хуваарь, тохиргоо)");
  if (withDemo) ok(JSON.stringify(await q(db, `select (select count(*) from task_completions where student_id = $1) a, (select count(*) from daily_logs where student_id = $1) b, (select role from profiles where id = $1) r`, [D])) === demoBefore, "demo.bat хөндөгдөөгүй");
  // Уялдаа
  const st = async (title, d) => (await q(db, `select tc.status from task_completions tc join tasks t on t.id = tc.task_id where t.student_id = $1 and t.title like $2 and tc.log_date = ${plusDays(d)}`, [S, title]))[0]?.status ?? "-";
  ok(await st("Дэлгэцийн цагаа%", 3) === "help" && await st("Дэлгэцийн цагаа%", 2) === "done" && await st("Дэлгэцийн цагаа%", 7) === "partial", "дэлгэцийн даалгавар = дэлгэцийн минуттай уялдсан (140→help, 60→done, 100→partial)");
  ok(await st("Бөмбөгтэй дасгал%", 3) === "partial" && await st("Бөмбөгтэй дасгал%", 1) === "done", "хөдөлгөөний даалгавар = хөдөлгөөний минуттай уялдсан");
  ok(await st("Монгол хэлний%", 3) === "help" && await st("Монгол хэлний%", 5) === "done", "Монгол хэлний уншлага: 11-03 help, 11-05 done (багшийн тэмдэглэлтэй уялдсан)");
  ok(await st("Хичээлдээ%", 1) === "-" && await st("Хичээлдээ%", 7) === "-" && await st("Хичээлдээ%", 2) === "done", "амралтын өдөр (ням, бямба) хичээлийн даалгавар хийгдээгүй");
  ok(await st("Дэлгэцгүй%", 3) === "-" && await st("Оройн ариун%", 3) === "partial", "11-03: дэлгэцгүй үйл ажиллагаа хийгээгүй, оройн ариун цэвэр сануулгатай");
  const tn = await q(db, `select to_char(log_date, 'DD') d from teacher_notes where student_id = $1 and body like 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · %' and author_id = '${T}'`, [S]);
  ok(tn.length === 8 && tn.every((r) => ["02", "03", "04", "05", "06"].includes(r.d)), "багшийн 8 тэмдэглэл зөвхөн хичээлийн өдрүүдэд, багшийн нэрээр");
  const m = (await q(db, `select (select count(*) from daily_logs where note like 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · %' and sleep_note like 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · %' and offscreen <@ array['draw','clay','ball','geo','other'])::int dl,
    (select count(*) from day_goals where goal like 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · %')::int dg`))[0];
  ok(m.dl === 7 && m.dg === 7, `«ЖИШЭЭ ӨГӨГДӨЛ (тест)» тэмдэгтэй: бүртгэл ${m.dl}, зорилго ${m.dg}; offscreen сайтын утгууд`);
  ok((await sampleRows(db)) === `daily_logs:7 day_goals:7 task_completions:${per.reduce((a, r) => a + r.dn + r.pa + r.he, 0)} teacher_notes:8`, `бүртгэл: ${await sampleRows(db)}`);
  ok((await q(db, `select obj_description('public.sample_data_rows'::regclass) c`))[0].c.includes("ТЕСТ"), "DB дээр хүснэгтийн тайлбар: тестийн өгөгдөл");
  if (withDemo) ok((await q(db, `select count(distinct kind)::int n from teacher_notes where student_id = $1`, [S]))[0].n === 4, "kind багана байгаа үед төрөл бичигдсэн");
  ok(!(await q(db, `select has_table_privilege('authenticated', 'public.sample_data_rows', 'select') p`))[0].p && !(await q(db, `select has_table_privilege('anon', 'public.sample_data_rows', 'select') p`))[0].p, "бүртгэлийн хүснэгт сайтаас хаалттай");
  // Давхар ажиллуулах
  const c1 = await sampleRows(db), b1 = await bal(db), s1 = JSON.stringify(await snap(db));
  await db.exec(seed);
  ok(await sampleRows(db) === c1 && await bal(db) === b1 && JSON.stringify(await snap(db)) === s1, "бүтэн файлыг дахин ажиллуулахад юу ч нэмэгдээгүй");
  // Сурагч сайтаас засварласан ч танигдана
  // Сайтаас засварласантай адил: note өөрчлөгдөж, updated_at trigger-ээр шинэчлэгдэнэ (огноо тогтмол — 7 хоногийн хязгаараас үл хамаарна)
  await db.query(`update daily_logs set note = 'Сурагч өөрөө зассан' where student_id = $1 and log_date = date '2026-11-07'`, [S]);
  ok((await q(db, `select count(*)::int n from daily_logs l join sample_data_rows r on r.table_name = 'daily_logs' and r.row_key = jsonb_build_object('student_id', l.student_id, 'log_date', l.log_date) and r.row_created_at = l.created_at where l.note = 'Сурагч өөрөө зассан'`))[0].n === 1,
    "сурагч сайтаас зассан жишээ мөр бүртгэлээр танигдана");
  await db.exec(`select set_config('request.jwt.claim.sub', '${T}', false); set role authenticated;`);
  ok((await q(db, `select count(*)::int n from daily_logs where student_id = $1 and log_date between '2026-11-01' and '2026-11-07'`, [S]))[0].n === 7, "багш RLS-ээр 7 өдрийн бүртгэлийг харна");
  await db.exec(`reset role; select set_config('request.jwt.claim.sub', '', false);`);
}

console.log("Шалгалт унах үед (юу ч оруулахгүй)");
for (const [name, setup, re] of [
  ["үлдэгдэл 65 биш", `insert into reward_transactions (student_id, kind, points, title) values ('${S}', 'adjust', 5, 'x')`, /Онооны үлдэгдэл/],
  ["11-08-нд 14 мөр", `insert into task_completions (task_id, student_id, log_date, status) select id, student_id, date '2026-11-08', 'partial' from tasks t where student_id = '${S}' and not exists (select 1 from task_completions c where c.task_id = t.id and c.log_date = '2026-11-08') limit 1`, /2026-11-08/],
  ["шалгагдаагүй INSERT trigger", `create function zz() returns trigger language plpgsql as $$ begin return new; end $$; create trigger zz before insert on daily_logs for each row execute function zz();`, /шалгагдаагүй INSERT trigger/],
  ["stamp_completion_points унтраалттай", `alter table public.task_completions disable trigger stamp_points;`, /stamp_completion_points/],
  ["дэлгэцийн хязгаар 90 биш", `update student_profiles set screen_limit_min = 60 where student_id = '${S}'`, /хязгаар 90/],
  ["сурагч өөр багштай ч холбоотой", `insert into auth.users (id, email) values ('10000000-0000-0000-0000-000000000009', 't2@x'); update profiles set role = 'teacher' where id = '10000000-0000-0000-0000-000000000009'; insert into student_teacher_assignments values ('${S}', '10000000-0000-0000-0000-000000000009')`, /1 багш/],
]) { const db = await makeDb({ withDemo: false }); await expectFail(db, name, setup, re); }

{
  console.log("Бодит мөр давхцах үед");
  const db = await makeDb({ withDemo: false });
  await db.exec(`insert into daily_logs (student_id, log_date, note, screen_minutes) values ('${S}', '2026-11-03', 'Бодит тэмдэглэл', 33)`);
  await db.exec(part2);
  const r = (await q(db, `select note, screen_minutes from daily_logs where student_id = $1 and log_date = '2026-11-03'`, [S]))[0];
  ok(r.note === "Бодит тэмдэглэл" && r.screen_minutes === 33 && !(await q(db, `select 1 from sample_data_rows where table_name = 'daily_logs' and row_key ->> 'log_date' = '2026-11-03'`)).length,
    "бодит бүртгэлийг дарж бичээгүй, бүртгэлд ч оруулаагүй");
}
console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
