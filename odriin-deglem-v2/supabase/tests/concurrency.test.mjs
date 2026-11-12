// Жинхэнэ Postgres сервер дээр хоёр зэрэгцээ холболтоор онооны race condition-ыг шалгана.
// Суулгах:     npm i --no-save embedded-postgres@17.2.0-beta.15 pg@8.13.1   (Linux x64, root биш хэрэглэгч)
// Ажиллуулах:  node supabase/tests/concurrency.test.mjs [хуучин_02.sql]
//   Хоёр дахь аргумент өгвөл 02-ын оронд тэр файлыг ашиглана (хуучин кодтой харьцуулахад).
import pg from "pg";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const dir = join(dirname(fileURLToPath(import.meta.url)), "../setup");
const file02 = process.argv[2] || join(dir, "02_functions_triggers.sql");
const file04 = process.argv[3] || join(dir, "04_rpc.sql");
// embedded-postgres багцын Postgres binary-г шууд ашиглана (root биш хэрэглэгчээр ажиллуулна)
const bin = process.env.PG_BIN || join(dirname(fileURLToPath(import.meta.url)), "../../node_modules/@embedded-postgres/linux-x64/native/bin");
const work = mkdtempSync(join(tmpdir(), "odriin-pg-")), dataDir = join(work, "data");
writeFileSync(join(work, "pw"), "pw\n");
execFileSync(join(bin, "initdb"), ["-D", dataDir, "-U", "postgres", "--pwfile", join(work, "pw"), "-A", "md5"], { stdio: "ignore" });
execFileSync(join(bin, "pg_ctl"), ["-D", dataDir, "-o", `-p 54329 -k ${work} -c listen_addresses=localhost`, "-w", "-l", join(work, "log"), "start"], { stdio: "ignore" });
const server = { stop: async () => execFileSync(join(bin, "pg_ctl"), ["-D", dataDir, "-m", "fast", "-w", "stop"], { stdio: "ignore" }) };
const conn = () => new pg.Client({ host: "localhost", port: 54329, user: "postgres", password: "pw", database: "postgres" });

const admin = conn(); await admin.connect();
await admin.query(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated; grant execute on function auth.uid() to anon, authenticated;`);
for (const f of [join(dir, "01_tables.sql"), file02, join(dir, "03_rls_policies.sql"), file04]) await admin.query(readFileSync(f, "utf8"));

const S = "00000000-0000-0000-0000-0000000000a1";
await admin.query(`insert into auth.users (id, email) values ($1, 's@t.mn')`, [S]);
await admin.query(`update profiles set role = 'student' where id = $1`, [S]);
await admin.query(`select seed_student_plan($1)`, [S]);
const T = "00000000-0000-0000-0000-0000000000b1";
await admin.query(`insert into auth.users (id, email) values ($1, 't@t.mn')`, [T]);
await admin.query(`update profiles set role = 'teacher' where id = $1`, [T]);
await admin.query(`insert into student_teacher_assignments (student_id, teacher_id) values ($1, $2)`, [S, T]);
const tasks = (await admin.query(`select id from tasks where student_id = $1 order by category, sort limit 2`, [S])).rows.map((r) => r.id);
await admin.query(`update tasks set points = 10 where id = any($1)`, [tasks]);
const R10 = (await admin.query(`insert into rewards (student_id, title, cost) values ($1, 'Тест 10', 10) returning id`, [S])).rows[0].id;

async function student(uid = S) {
  const c = conn(); await c.connect();
  await c.query(`select set_config('request.jwt.claim.sub', $1, false)`, [uid]);
  await c.query(`set role authenticated`);
  return c;
}
async function reset(completions) {
  // Тестийн өгөгдлийг цэвэрлэнэ (зөвхөн энэ түр database дээр; trigger-ийг түр унтраана)
  await admin.query(`alter table task_completions disable trigger guard_balance`);
  await admin.query(`delete from reward_transactions where student_id = $1`, [S]);
  await admin.query(`delete from task_completions where student_id = $1`, [S]);
  await admin.query(`alter table task_completions enable trigger guard_balance`);
  await admin.query(`update rewards set cost = 10, active = true where id = $1`, [R10]);
  for (const t of tasks.slice(0, completions)) await admin.query(`insert into task_completions (student_id, task_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [S, t]);
}
const balance = async () => (await admin.query(`select points_raw($1) b`, [S])).rows[0].b;
const settle = (p) => p.then(() => "ok", (e) => "error: " + e.message.slice(0, 60));
const waits = async (p) => (await Promise.race([p.then(() => false, () => false), new Promise((r) => setTimeout(() => r(true), 400))]));

let pass = 0, fail = 0;
const ok = (c, m) => { c ? pass++ : fail++; console.log(c ? "  ✓" : "  ✗", m); };

// 1) Даалгавар буцааж байх үед шагнал авах
{
  await reset(1);                                   // үлдэгдэл 10
  const A = await student(), B = await student();
  await A.query("begin"); await B.query("begin");
  await A.query(`delete from task_completions where task_id = $1`, [tasks[0]]);   // дангаараа: 0 → зөвшөөрөгдөнө
  const pB = B.query(`select redeem_reward($1)`, [R10]);                         // дангаараа: 10 ≥ 10 → зөвшөөрөгдөнө
  const blocked = await waits(pB);
  await A.query("commit");
  const rB = await settle(pB); await B.query(rB === "ok" ? "commit" : "rollback");
  const b = await balance();
  console.log(`  [1] даалгавар буцаах ‖ шагнал авах → B: ${rB}, B хүлээсэн: ${blocked}, үлдэгдэл: ${b}`);
  ok(b >= 0, "1: оноо сөрөг болоогүй");
  await A.end(); await B.end();
}
// 2) Шагнал авч байх үед даалгавар буцаах (эсрэг дараалал)
{
  await reset(1);
  const A = await student(), B = await student();
  await A.query("begin"); await B.query("begin");
  await B.query(`select redeem_reward($1)`, [R10]);
  const pA = A.query(`delete from task_completions where task_id = $1`, [tasks[0]]);
  const blocked = await waits(pA);
  await B.query("commit");
  const rA = await settle(pA); await A.query(rA === "ok" ? "commit" : "rollback");
  const b = await balance();
  console.log(`  [2] шагнал авах ‖ даалгавар буцаах → A: ${rA}, A хүлээсэн: ${blocked}, үлдэгдэл: ${b}`);
  ok(b >= 0, "2: оноо сөрөг болоогүй");
  await A.end(); await B.end();
}
// 3) Хоёр даалгаврыг зэрэг буцаах (үлдэгдэл 10, тус бүр 10 оноотой)
{
  await reset(2);
  await (await student()).query(`select redeem_reward($1)`, [R10]);   // 20 − 10 = 10
  const A = await student(), B = await student();
  await A.query("begin"); await B.query("begin");
  await A.query(`update task_completions set status = 'partial' where task_id = $1`, [tasks[0]]);
  const pB = B.query(`delete from task_completions where task_id = $1`, [tasks[1]]);
  const blocked = await waits(pB);
  await A.query("commit");
  const rB = await settle(pB); await B.query(rB === "ok" ? "commit" : "rollback");
  const b = await balance();
  console.log(`  [3] буцаах ‖ буцаах → B: ${rB}, B хүлээсэн: ${blocked}, үлдэгдэл: ${b}`);
  ok(b >= 0, "3: оноо сөрөг болоогүй");
  await A.end(); await B.end();
}
// 4) Хоёр шагналыг зэрэг авах (үлдэгдэл 10)
{
  await reset(1);
  const A = await student(), B = await student();
  await A.query("begin"); await B.query("begin");
  await A.query(`select redeem_reward($1)`, [R10]);
  const pB = B.query(`select redeem_reward($1)`, [R10]);
  await waits(pB);
  await A.query("commit");
  const rB = await settle(pB); await B.query(rB === "ok" ? "commit" : "rollback");
  const b = await balance();
  console.log(`  [4] шагнал ‖ шагнал → B: ${rB}, үлдэгдэл: ${b}`);
  ok(b >= 0, "4: оноо сөрөг болоогүй");
  await A.end(); await B.end();
}
// 5) Даалгавар буцаах үеийн түгжээ бусад энгийн бичилтийг саатуулахгүй
{
  await reset(1);
  const A = await student(), B = await student();
  await A.query("begin");
  await A.query(`delete from task_completions where task_id = $1`, [tasks[0]]);   // guard_balance түгжээ авна
  const pB = B.query(`insert into task_completions (student_id, task_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [S, tasks[1]]);
  const pB2 = B.query(`insert into daily_logs (student_id, log_date, note) values ($1, today_ub(), 'x')`, [S]);
  const blocked = await waits(Promise.all([pB, pB2]));
  await A.query("commit"); const rB = await settle(Promise.all([pB, pB2]));
  ok(!blocked && rB === "ok", "5: түгжээтэй үед шинэ даалгавар тэмдэглэх, өдрийн бүртгэл бичих саатаагүй");
  await A.end(); await B.end();
}

// 6) Багш шагналын үнийг 10 → 100 болгох үед шагнал авах (үлдэгдэл 10)
{
  await reset(1);
  const A = await student(T), B = await student();
  await A.query("begin");
  await A.query(`update rewards set cost = 100 where id = $1`, [R10]);
  const pB = B.query(`select (redeem_reward($1)).points p`, [R10]);
  const blocked = await waits(pB);
  await A.query("commit");
  const rB = await settle(pB);
  const tx = (await admin.query(`select points from reward_transactions where student_id = $1`, [S])).rows.map((r) => r.points);
  console.log(`  [6] үнэ өөрчлөх ‖ шагнал авах → B: ${rB}, B хүлээсэн: ${blocked}, гүйлгээ: ${JSON.stringify(tx)}`);
  ok(blocked && rB.startsWith("error") && tx.length === 0, "6: шинэ үнэ (100)-ээр шалгаж, хуучин үнээр авагдаагүй");
  await A.end(); await B.end();
}
// 7) Багш шагналыг нуух үед шагнал авах
{
  await reset(1);
  const A = await student(T), B = await student();
  await A.query("begin");
  await A.query(`update rewards set active = false where id = $1`, [R10]);
  const pB = B.query(`select redeem_reward($1)`, [R10]);
  const blocked = await waits(pB);
  await A.query("commit");
  const rB = await settle(pB);
  const n = (await admin.query(`select count(*)::int n from reward_transactions where student_id = $1`, [S])).rows[0].n;
  console.log(`  [7] шагнал нуух ‖ шагнал авах → B: ${rB}, B хүлээсэн: ${blocked}, гүйлгээ: ${n}`);
  ok(blocked && /идэвхгүй/.test(rB) && n === 0, "7: нуусан шагнал авагдаагүй");
  await A.end(); await B.end();
}
// 8) Шагнал авч байх үед багш үнэ өөрчлөх: гүйлгээ дуустал хүлээнэ, гүйлгээ хуучин үнээр
{
  await reset(1);
  const A = await student(), B = await student(T);
  await A.query("begin");
  await A.query(`select redeem_reward($1)`, [R10]);
  const pB = B.query(`update rewards set cost = 100 where id = $1`, [R10]);
  const blocked = await waits(pB);
  await A.query("commit"); await settle(pB);
  const tx = (await admin.query(`select points from reward_transactions where student_id = $1`, [S])).rows.map((r) => r.points);
  const cost = (await admin.query(`select cost from rewards where id = $1`, [R10])).rows[0].cost;
  console.log(`  [8] шагнал авах ‖ үнэ өөрчлөх → багш хүлээсэн: ${blocked}, гүйлгээ: ${JSON.stringify(tx)}, шинэ үнэ: ${cost}`);
  ok(blocked && JSON.stringify(tx) === "[-10]" && cost === 100 && (await balance()) === 0, "8: гүйлгээ дуустал үнэ өөрчлөгдөөгүй, дараа нь шинэчлэгдсэн");
  await A.end(); await B.end();
}
// 9) Шагнал авч байх үед тухайн сурагч шинэ даалгавар тэмдэглэх нь саатахгүй
{
  await reset(1);
  const A = await student(), B = await student();
  await A.query("begin");
  await A.query(`select redeem_reward($1)`, [R10]);
  const pB = B.query(`insert into task_completions (student_id, task_id, log_date, status) values ($1, $2, today_ub(), 'done')`, [S, tasks[1]]);
  const blocked = await waits(pB);
  await A.query("commit"); await settle(pB);
  ok(!blocked, "9: шагнал авах гүйлгээ шинэ даалгавар тэмдэглэхийг саатуулаагүй");
  await A.end(); await B.end();
}
// 10) Өөр сурагчийн шагналыг авах оролдлого
{
  await reset(1);
  const O = "00000000-0000-0000-0000-0000000000c1";
  await admin.query(`insert into auth.users (id, email) values ($1, 'o@t.mn') on conflict do nothing`, [O]);
  await admin.query(`update profiles set role = 'student' where id = $1`, [O]);
  const C = await student(O);
  const r = await settle(C.query(`select redeem_reward($1)`, [R10]));
  ok(/эрх/.test(r), "10: өөр сурагчийн шагналыг авч чадахгүй");
  await C.end();
}

await admin.end(); await server.stop();
rmSync(work, { recursive: true, force: true });
console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
