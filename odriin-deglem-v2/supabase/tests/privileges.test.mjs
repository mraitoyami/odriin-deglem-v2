// 01–04-ийн хоорондох эрх, RLS, trigger-ийн нийцлийг шалгана.
// Supabase-ийн анхдагч эрхийг дуурайна: шинэ хүснэгт, функц бүрт anon/authenticated-д автоматаар эрх олгодог.
// Ажиллуулах: node supabase/tests/privileges.test.mjs
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const dir = join(dirname(fileURLToPath(import.meta.url)), "../setup");
const db = new PGlite();
let pass = 0, fail = 0;
const ok = (c, m, extra = "") => { c ? pass++ : fail++; console.log(c ? "  ✓" : "  ✗", m, c ? "" : extra); };

await db.exec(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  -- Supabase: public schema-д шинээр үүсэх хүснэгт, функц бүрт anon, authenticated эрх автоматаар авна
  alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
  alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
  alter default privileges in schema public grant all on sequences to anon, authenticated, service_role;
  grant usage on schema public to anon, authenticated, service_role;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}', email_confirmed_at timestamptz, created_at timestamptz default now());
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated; grant execute on function auth.uid() to anon, authenticated;
`);
const files = ["01_tables", "02_functions_triggers", "03_rls_policies", "04_rpc"];
for (const f of files) await db.exec(readFileSync(join(dir, `${f}.sql`), "utf8"));

const q = async (sql, p = []) => (await db.query(sql, p)).rows;
const S1 = "00000000-0000-0000-0000-000000000001", S2 = "00000000-0000-0000-0000-000000000002", T1 = "00000000-0000-0000-0000-000000000003";
await db.exec(`
  insert into auth.users (id, email) values ('${S1}', 's1@t.mn'), ('${S2}', 's2@t.mn'), ('${T1}', 't1@t.mn');
  update profiles set role = 'student' where id in ('${S1}', '${S2}');
  update profiles set role = 'teacher' where id = '${T1}';
  insert into student_teacher_assignments values ('${S1}', '${T1}');
  select seed_student_plan('${S1}'); select seed_student_plan('${S2}');`);
const own = (await q(`select id from tasks where student_id = $1 order by category, sort limit 2`, [S1])).map((r) => r.id);
const other = (await q(`select id from tasks where student_id = $1 limit 1`, [S2]))[0].id;
const paused = (await q(`update tasks set active = false where id = (select id from tasks where student_id = $1 order by category, sort offset 2 limit 1) returning id`, [S1]))[0].id;

async function as(uid, fn) {
  await db.exec(`reset role; select set_config('request.jwt.claim.sub', '${uid || ""}', false); set role ${uid ? "authenticated" : "anon"};`);
  try { return await fn(); } finally { await db.exec(`reset role; select set_config('request.jwt.claim.sub', '', false);`); }
}
async function denied(name, sql, p = []) {
  // DML: өөрчилсөн мөрийн тоо 0 байх ёстой; SELECT: буцаасан мөр 0 байх ёстой
  try { const r = await db.query(sql, p); const dml = /^\s*(insert|update|delete)/i.test(sql);
    const d = dml ? !r.affectedRows : r.rows.length === 0; ok(d, name, d ? "" : `ЗӨВШӨӨРӨГДЛӨӨ (${r.affectedRows ?? r.rows.length})`); }
  catch (e) { ok(true, `${name} (${e.message.slice(0, 60)})`); }
}
async function allowed(name, sql, p = [], check) {
  try { const r = await db.query(sql, p); const good = check ? check(r) : true; ok(good, name, JSON.stringify(r.rows).slice(0, 120)); }
  catch (e) { ok(false, name, "→ " + e.message); }
}

console.log("1. RLS-д хэрэглэгдэх функцийн EXECUTE эрх (04-ийн revoke-ийн дараа)");
const helpers = ["can_read_student(uuid)", "is_self(uuid)", "is_admin()", "is_teacher_of(uuid)", "is_parent_of(uuid)", "editable_day(date)", "today_ub()"];
for (const h of helpers) {
  const [r] = await q(`select has_function_privilege('authenticated', 'public.${h}', 'execute') a, has_function_privilege('anon', 'public.${h}', 'execute') n`);
  ok(r.a && !r.n, `${h}: authenticated = ${r.a}, anon = ${r.n}`);
}
const anonFns = await q(`select p.oid::regprocedure::text f from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.prorettype <> 'trigger'::regtype and has_function_privilege('anon', p.oid, 'execute')`);
ok(anonFns.length === 0, `anon дуудаж чадах функц: ${anonFns.length}`, JSON.stringify(anonFns));
const expected = new Set(["my_role()", "is_admin()", "is_self(uuid)", "is_teacher_of(uuid)", "is_parent_of(uuid)", "can_read_student(uuid)",
  "editable_day(date)", "today_ub()", "verify_login_role(app_role)", "points_summary(uuid)", "redeem_reward(uuid)", "adjust_points(uuid,integer,text)", "seed_student_plan(uuid)"]);
const authFns = (await q(`select replace(p.oid::regprocedure::text, 'public.', '') f from pg_proc p where p.pronamespace = 'public'::regnamespace
  and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute')`)).map((r) => r.f.replace(/ /g, ""));
const extra = authFns.filter((f) => !expected.has(f)), missing = [...expected].filter((f) => !authFns.includes(f));
ok(!extra.length && !missing.length, `authenticated-ийн функц яг хүлээгдэх жагсаалттай`, `илүү: ${extra} дутуу: ${missing}`);
const anonTables = await q(`select table_name from information_schema.role_table_grants where grantee = 'anon' and table_schema = 'public'`);
ok(anonTables.length === 0, `anon хүснэгтийн эрх: ${anonTables.length}`);
await as(S1, async () => {
  await allowed("сурагч RLS-ээр өөрийн мөрийг уншина (helper функц ажиллана)", `select count(*)::int n from tasks`, [], (r) => r.rows[0].n === 18);
  await allowed("сурагч өдрийн бүртгэл бичнэ (editable_day ажиллана)", `insert into daily_logs (student_id, log_date) values ($1, today_ub())`, [S1]);
});
await as(T1, async () => {
  await allowed("багш тэмдэглэл бичнэ (log_date default today_ub())", `insert into teacher_notes (student_id, body) values ($1, 'x')`, [S1]);
});
await as(null, async () => {
  await denied("anon: is_self() дуудах", `select is_self($1)`, [S1]);
  await denied("anon: tasks унших", `select * from tasks`);
});

console.log("2. task_completions: task_id нь student_id-д харьяалагдах");
await as(S1, async () => {
  await denied("өөрийн student_id + өөр сурагчийн task_id-аар INSERT", `insert into task_completions (task_id, student_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [other, S1]);
  await allowed("өөрийн даалгавар INSERT", `insert into task_completions (task_id, student_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [own[0], S1]);
  await denied("UPDATE-ээр task_id-г өөр сурагчийнх болгох", `update task_completions set task_id = $1 where task_id = $2`, [other, own[0]]);
  await denied("UPDATE-ээр student_id-г өөр сурагчийнх болгох", `update task_completions set student_id = $1 where task_id = $2`, [S2, own[0]]);
  await denied("түр зогсоосон даалгаврыг INSERT (оноо авах)", `insert into task_completions (task_id, student_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [paused, S1]);
  await denied("UPDATE-ээр түр зогсоосон даалгавар руу шилжүүлэх", `update task_completions set task_id = $1 where task_id = $2`, [paused, own[0]]);
});
// service role (RLS-гүй) ч FK-аар хамгаалагдсан эсэх
try { await db.query(`insert into task_completions (task_id, student_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [other, S1]); ok(false, "service role: бусдын task_id"); }
catch (e) { ok(/foreign key/.test(e.message), "service role ч FK (task_id, student_id)-ээр татгалзана"); }

console.log("3. Хамгаалагдсан талбарууд");
await as(S1, async () => {
  await denied("points-г шууд UPDATE", `update task_completions set points = 999 where task_id = $1`, [own[0]]);
  await denied("updated_by-г шууд UPDATE", `update task_completions set updated_by = $1 where task_id = $2`, [T1, own[0]]);
  await denied("created_at-г шууд UPDATE", `update task_completions set created_at = '2000-01-01' where task_id = $1`, [own[0]]);
  await denied("updated_at-г шууд UPDATE", `update task_completions set updated_at = '2000-01-01' where task_id = $1`, [own[0]]);
  await denied("INSERT-д points өгөх", `insert into task_completions (task_id, student_id, log_date, status, points) values ($1, $2, today_ub() - 1, 'done', 999)`, [own[1], S1]);
  await denied("INSERT-д created_at, updated_by өгөх", `insert into task_completions (task_id, student_id, log_date, status, created_at, updated_by) values ($1, $2, today_ub() - 1, 'done', '2000-01-01', $3)`, [own[1], S1, T1]);
  // app.js (PostgREST upsert) яг ингэж дуудна: payload-ийн бүх баганыг DO UPDATE SET-д оруулна
  await allowed("app.js-ийн upsert (task_id, student_id, log_date, status) ажиллана",
    `insert into task_completions (task_id, student_id, log_date, status) values ($1, $2, today_ub(), 'partial')
     on conflict (task_id, log_date) do update set task_id = excluded.task_id, student_id = excluded.student_id, log_date = excluded.log_date, status = excluded.status
     returning points, status, updated_by`, [own[0], S1], (r) => r.rows[0].status === "partial" && r.rows[0].points === 0 && r.rows[0].updated_by === S1);
  await allowed("status UPDATE → оноо trigger-ээр (5)", `update task_completions set status = 'done' where task_id = $1 returning points`, [own[0]], (r) => r.rows[0].points === 5);
  await allowed("DELETE (буцаах) ажиллана", `delete from task_completions where task_id = $1 returning task_id`, [own[0]], (r) => r.rows.length === 1);
});
// service role-оор points-г хуурамчаар бичих оролдлого → 02-ын trigger хамгаална
await db.query(`insert into task_completions (task_id, student_id, log_date, status, points) values ($1, $2, today_ub(), 'done', 999)`, [own[0], S1]);
ok((await q(`select points from task_completions where task_id = $1`, [own[0]]))[0].points === 5, "service role-оор points = 999 өгсөн ч trigger 5 болгосон");

console.log("4. 01–04 хоорондын нийцэл");
const policies = (await q(`select count(*)::int n from pg_policies where schemaname = 'public'`))[0].n;
ok(policies === 34, `policy: ${policies}`);
const rls = (await q(`select count(*)::int n from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and relrowsecurity`))[0].n;
ok(rls === 13, `RLS идэвхтэй: ${rls}/13`);
const trig = await q(`select tgname, tgrelid::regclass::text t from pg_trigger where not tgisinternal and tgrelid::regclass::text like 'task_completions' order by tgname`);
ok(trig.map((r) => r.tgname).join(",") === "guard_balance,set_updated_at,stamp_by,stamp_points", `task_completions trigger: ${trig.map((r) => r.tgname)}`);
// Дахин ажиллуулахад (01→04) эрх, policy өөрчлөгдөхгүй
for (const f of files) await db.exec(readFileSync(join(dir, `${f}.sql`), "utf8"));
const authFns2 = (await q(`select count(*)::int n from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prorettype <> 'trigger'::regtype and has_function_privilege('authenticated', p.oid, 'execute')`))[0].n;
const anonFns2 = (await q(`select count(*)::int n from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prorettype <> 'trigger'::regtype and has_function_privilege('anon', p.oid, 'execute')`))[0].n;
ok(authFns2 === expected.size && anonFns2 === 0, `дахин ажиллуулсны дараа: authenticated ${authFns2}, anon ${anonFns2}`);
// 02-ыг дангаар нь дахин ажиллуулахад (04-гүй) anon эрх нээгдэхгүй
await db.exec(readFileSync(join(dir, "02_functions_triggers.sql"), "utf8"));
const anonAfter02 = await q(`select p.oid::regprocedure::text f from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prorettype <> 'trigger'::regtype and has_function_privilege('anon', p.oid, 'execute')`);
ok(anonAfter02.length === 0, `02-ыг дангаар дахин ажиллуулсны дараа anon функц: ${anonAfter02.length}`, JSON.stringify(anonAfter02));
// 03-ыг дангаар нь дахин ажиллуулахад helper эрх хэвээр
await db.exec(readFileSync(join(dir, "03_rls_policies.sql"), "utf8"));
await as(S1, async () => { await allowed("03-ыг дангаар дахин ажиллуулсны дараа сурагчийн RLS ажиллана", `select count(*)::int n from tasks`, [], (r) => r.rows[0].n === 18); });

console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
