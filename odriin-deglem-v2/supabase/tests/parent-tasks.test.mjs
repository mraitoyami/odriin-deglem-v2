// 14_parent_tasks.sql: эцэг эхийн даалгаврын эрх (RLS), багшийн эцэг эхийн жагсаалт, ашиглагдаагүй даалгавар устгах.
// Жинхэнэ Postgres (PGlite) дээр Supabase-ийн анхдагч эрхийг дуурайж (шинэ хүснэгтэд anon/authenticated-д ALL) шалгана.
// Ажиллуулах: node supabase/tests/parent-tasks.test.mjs
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const dir = join(dirname(fileURLToPath(import.meta.url)), "../setup");
const sql = (f) => readFileSync(join(dir, f), "utf8");
const db = new PGlite();
await db.exec(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
  alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated; grant execute on function auth.uid() to anon, authenticated;`);
for (const f of ["01_tables", "02_functions_triggers", "03_rls_policies", "04_rpc"]) await db.exec(sql(`${f}.sql`));

const U = { S: "00000000-0000-0000-0000-000000000001", S2: "00000000-0000-0000-0000-000000000002", T: "00000000-0000-0000-0000-000000000003",
  T2: "00000000-0000-0000-0000-000000000004", P: "00000000-0000-0000-0000-000000000005", P2: "00000000-0000-0000-0000-000000000006",
  P3: "00000000-0000-0000-0000-000000000007" };
for (const [k, id] of Object.entries(U)) await db.query(`insert into auth.users (id, email, raw_user_meta_data) values ($1, $2, $3)`, [id, `${k.toLowerCase()}@t.mn`, JSON.stringify({ full_name: k })]);
await db.exec(`
  update profiles set role = 'student' where id in ('${U.S}', '${U.S2}');
  update profiles set role = 'teacher' where id in ('${U.T}', '${U.T2}');
  update profiles set role = 'guardian' where id in ('${U.P}', '${U.P2}', '${U.P3}');
  insert into student_teacher_assignments values ('${U.S}', '${U.T}'), ('${U.S2}', '${U.T2}');
  insert into parent_student_assignments values ('${U.P}', '${U.S}'), ('${U.P2}', '${U.S2}'), ('${U.P3}', '${U.S}');
  select seed_student_plan('${U.S}'); select seed_student_plan('${U.S2}');
  insert into task_completions (task_id, student_id, log_date, status)
    select id, student_id, today_ub(), 'done' from tasks where student_id = '${U.S}' order by sort limit 3;`);

let pass = 0, fail = 0;
const ok = (c, m, x = "") => { c ? pass++ : fail++; console.log(c ? "  ✓" : "  ✗", m, c ? "" : x); };
async function as(uid, fn) {
  await db.exec(`reset role; select set_config('request.jwt.claim.sub', '${uid || ""}', false); set role ${uid ? "authenticated" : "anon"};`);
  try { return await fn(); } finally { await db.exec(`reset role; select set_config('request.jwt.claim.sub', '', false);`); }
}
const q = async (s, p = []) => (await db.query(s, p));
const tryq = async (s, p = []) => { try { const r = await db.query(s, p); return { rows: r.rows, n: r.affectedRows ?? r.rows.length }; } catch (e) { return { err: e.message }; } };
async function snapshot() {
  const tabs = (await q(`select table_name t from information_schema.tables where table_schema = 'public' and table_type = 'BASE TABLE' and table_name not like 'parent_task%' order by 1`)).rows.map((r) => r.t);
  const o = {}; for (const t of tabs) o[t] = JSON.stringify((await q(`select to_jsonb(x)::text j from public.${t} x order by 1`)).rows);
  return JSON.stringify(o);
}

console.log("Migration");
const before = await snapshot();
await db.exec(sql("14_parent_tasks.sql"));
await db.exec(sql("14_parent_tasks.sql"));
ok(before === await snapshot(), "14-ийг 2 удаа ажиллуулсан ч одоо байгаа бүх хүснэгтийн мөр яг хэвээр");
ok((await q(`select count(*)::int n from pg_policies where tablename in ('parent_tasks', 'parent_task_responses')`)).rows[0].n === 7, "7 policy (давхардаагүй)");
ok((await q(`select bool_and(relrowsecurity) b from pg_class where relname in ('parent_tasks', 'parent_task_responses')`)).rows[0].b, "RLS асаалттай");

console.log("Багш: эцэг эхийн жагсаалт");
await as(U.T, async () => {
  const r = (await q(`select * from teacher_parents()`)).rows;
  ok(r.length === 2 && r.every((x) => x.student_id === U.S) && r.some((x) => x.email === "p@t.mn" && x.full_name === "P"), "зөвхөн өөрийн сурагчийн 2 эцэг эх (нэр, и-мэйл)", JSON.stringify(r));
  ok((await q(`select * from parent_student_assignments`)).rows.length === 0, "холбоосын хүснэгтийг шууд уншихгүй (зөвхөн функцээр)");
});
await as(U.T2, async () => {
  const r = (await q(`select * from teacher_parents()`)).rows;
  ok(r.length === 1 && r[0].parent_id === U.P2, "өөр багш зөвхөн өөрийн сурагчийн эцэг эхийг харна");
});
await as(U.S, async () => ok((await q(`select * from teacher_parents()`)).rows.length === 0, "сурагч эцэг эхийн жагсаалт харахгүй"));
await as(U.P, async () => ok((await q(`select * from teacher_parents()`)).rows.length === 0, "эцэг эх бусад эцэг эхийн и-мэйл харахгүй"));
await as(null, async () => ok(!!(await tryq(`select * from teacher_parents()`)).err, "нэвтрээгүй хэрэглэгч дуудаж чадахгүй"));

console.log("Багш: эцэг эхэд даалгавар өгөх");
let taskId;
await as(U.T, async () => {
  const r = await tryq(`insert into parent_tasks (student_id, parent_id, title, description, due_date) values ($1, $2, 'Унтахын өмнө 10 минут хамт ном унших', 'Өдөр бүр', today_ub() + 3) returning id, created_by`, [U.S, U.P]);
  taskId = r.rows?.[0]?.id;
  ok(taskId && r.rows[0].created_by === U.T, "хариуцсан сурагчийн эцэг эхэд даалгавар өгсөн, үүсгэгч = багш", r.err);
  ok(!!(await tryq(`insert into parent_tasks (student_id, parent_id, title) values ($1, $2, 'x')`, [U.S, U.P2])).err, "тухайн сурагчтай холбоогүй эцэг эхэд өгөхгүй");
  ok(!!(await tryq(`insert into parent_tasks (student_id, parent_id, title) values ($1, $2, 'x')`, [U.S2, U.P2])).err, "хариуцаагүй сурагчийн эцэг эхэд өгөхгүй");
  ok(!!(await tryq(`insert into parent_tasks (student_id, parent_id, title) values ($1, $2, 'x')`, [U.S, U.S])).err, "сурагчид «эцэг эхийн даалгавар» өгөхгүй");
  ok(!!(await tryq(`insert into parent_tasks (student_id, parent_id, title, created_by) values ($1, $2, 'x', $3)`, [U.S, U.P, U.T2])).err, "үүсгэгчийг хуурамчаар бичих эрхгүй");
  ok(!!(await tryq(`update parent_tasks set parent_id = $1 where id = $2`, [U.P3, taskId])).err, "даалгаврыг өөр эцэг эх рүү шилжүүлэхгүй");
  const u = await tryq(`update parent_tasks set title = 'Ном унших (15 мин)' where id = $1 returning title`, [taskId]);
  ok(u.rows?.[0]?.title === "Ном унших (15 мин)", "даалгавраа засна");
});
await as(U.T2, async () => {
  ok((await q(`select * from parent_tasks`)).rows.length === 0, "өөр багш энэ даалгаврыг харахгүй");
  ok((await tryq(`update parent_tasks set title = 'x' where id = $1`, [taskId])).n === 0, "өөр багш засаж чадахгүй");
  ok((await tryq(`delete from parent_tasks where id = $1`, [taskId])).n === 0, "өөр багш устгаж чадахгүй");
});

console.log("Эцэг эх: даалгавар биелүүлэх");
await as(U.P, async () => {
  ok((await q(`select id from parent_tasks`)).rows.map((r) => r.id).join() === taskId, "зөвхөн өөрт нь өгсөн даалгавар харагдана");
  ok(!!(await tryq(`update parent_tasks set title = 'x' where id = $1`, [taskId])).err || (await tryq(`update parent_tasks set title = 'x' where id = $1`, [taskId])).n === 0, "даалгаврын агуулгыг засахгүй");
  const r = await tryq(`insert into parent_task_responses (task_id, done, comment) values ($1, true, 'Хамт уншлаа') returning parent_id, done_at`, [taskId]);
  ok(r.rows?.[0]?.parent_id === U.P && r.rows[0].done_at, "биелсэн гэж тэмдэглэж, тайлбар бичсэн (хэн, хэзээг сервер тогтоосон)", r.err);
  ok(!!(await tryq(`insert into parent_task_responses (task_id, done) values ($1, true)`, [taskId])).err, "ижил даалгаварт давхар хариу үүсэхгүй");
  const un = await tryq(`update parent_task_responses set done = false where task_id = $1 returning done, done_at`, [taskId]);
  ok(un.rows?.[0]?.done === false && un.rows[0].done_at === null, "буцааж «биелээгүй» болгоно");
  await q(`update parent_task_responses set done = true, comment = 'Дахин хийлээ' where task_id = $1`, [taskId]);
  ok(!!(await tryq(`delete from parent_task_responses where task_id = $1`, [taskId])).err, "хариуг устгах эрхгүй");
  ok(!!(await tryq(`update parent_task_responses set parent_id = $1 where task_id = $2`, [U.P3, taskId])).err, "хариуг өөр эцэг эхийн нэр дээр шилжүүлэхгүй");
  ok((await q(`select * from tasks`)).rows.length > 0 && (await q(`select * from parent_tasks where student_id = $1`, [U.S2])).rows.length === 0, "өөрийн хүүхдийн мэдээлэл л харагдана");
});
await as(U.P3, async () => {
  ok((await q(`select * from parent_tasks`)).rows.length === 0 && (await q(`select * from parent_task_responses`)).rows.length === 0, "нөгөө эцэг эх (P3) бусдад өгсөн даалгавар, хариуг харахгүй");
  ok(!!(await tryq(`insert into parent_task_responses (task_id, done) values ($1, true)`, [taskId])).err, "бусдын даалгаварт хариулахгүй");
});
await as(U.S, async () => ok((await q(`select * from parent_tasks`)).rows.length === 0 && (await q(`select * from parent_task_responses`)).rows.length === 0, "сурагч эцэг эхийн даалгаврыг харахгүй (хоорондоо холилдохгүй)"));
await as(U.T, async () => {
  const r = (await q(`select done, comment from parent_task_responses where task_id = $1`, [taskId])).rows[0];
  ok(r?.done === true && r.comment === "Дахин хийлээ", "багш биелэлт, тайлбарыг харна");
  ok((await tryq(`update parent_task_responses set done = false where task_id = $1`, [taskId])).n === 0 || !!(await tryq(`update parent_task_responses set done = false where task_id = $1`, [taskId])).err, "багш эцэг эхийн хариуг өөрчлөхгүй");
  ok((await tryq(`delete from parent_tasks where id = $1`, [taskId])).n === 0, "биелсэн даалгаврыг устгахгүй (түүх хадгалагдана)");
  ok((await tryq(`update parent_tasks set active = false where id = $1 returning id`, [taskId])).n === 1, "архивлана");
  const t2 = (await q(`insert into parent_tasks (student_id, parent_id, title) values ($1, $2, 'Түр') returning id`, [U.S, U.P3])).rows[0].id;
  ok((await tryq(`delete from parent_tasks where id = $1`, [t2])).n === 1, "хариугүй даалгаврыг устгана");
});
await as(U.P, async () => {
  ok((await q(`select * from parent_tasks where active`)).rows.length === 0, "архивласан даалгавар идэвхтэйд харагдахгүй");
  ok(!!(await tryq(`update parent_task_responses set done = false where task_id = $1`, [taskId])).err || (await tryq(`update parent_task_responses set done = false where task_id = $1`, [taskId])).n === 0, "архивласан даалгаврын хариуг өөрчлөхгүй");
});

console.log("Сурагчийн даалгавар устгах");
await as(U.T, async () => {
  const used = (await q(`select task_id from task_completions limit 1`)).rows[0].task_id;
  const unused = (await q(`select id from tasks t where student_id = $1 and not exists (select 1 from task_completions c where c.task_id = t.id) limit 1`, [U.S])).rows[0].id;
  ok((await tryq(`delete from tasks where id = $1`, [used])).n === 0, "тэмдэглэгдсэн (түүхтэй) даалгаврыг устгахгүй — оноо, түүх хадгалагдана");
  ok((await tryq(`delete from tasks where id = $1`, [unused])).n === 1, "нэг ч удаа тэмдэглэгдээгүй даалгаврыг устгана");
  const other = (await q(`select id from tasks where student_id = $1 limit 1`, [U.S2])).rows[0];
  ok(!other, "хариуцаагүй сурагчийн даалгавар харагдахгүй");
});
await as(U.T2, async () => {
  const t = (await q(`select id from tasks t where student_id = $1 and not exists (select 1 from task_completions c where c.task_id = t.id) limit 1`, [U.S2])).rows[0].id;
  await as(U.T, async () => ok((await tryq(`delete from tasks where id = $1`, [t])).n === 0, "өөр багшийн сурагчийн даалгаврыг устгахгүй"));
});
await as(U.S, async () => ok((await tryq(`delete from tasks where student_id = $1`, [U.S])).n === 0, "сурагч даалгавар устгахгүй"));
await as(U.P, async () => ok((await tryq(`delete from tasks where student_id = $1`, [U.S])).n === 0, "эцэг эх даалгавар устгахгүй"));

console.log("Нэвтрээгүй (anon)");
await as(null, async () => {
  ok(!!(await tryq(`select * from parent_tasks`)).err, "parent_tasks унших эрхгүй");
  ok(!!(await tryq(`insert into parent_task_responses (task_id, done) values ($1, true)`, [taskId])).err, "хариу бичих эрхгүй");
});

console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
