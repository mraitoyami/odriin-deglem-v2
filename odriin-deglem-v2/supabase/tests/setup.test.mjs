// supabase/setup/*.sql-ийг Supabase-тэй ижил дарааллаар PGlite дээр ажиллуулна.
// Шалгах: migration-аас өмнө үүссэн хэрэглэгч хадгалагдах, дахин ажиллуулахад аюулгүй, 07-ийн бүх мөр ok.
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const dir = join(dirname(fileURLToPath(import.meta.url)), "../setup");
const sql = (f) => readFileSync(join(dir, f), "utf8");
const db = new PGlite();
let pass = 0, fail = 0;
const ok = (c, m, extra = "") => { c ? pass++ : fail++; console.log(c ? "  ✓" : "  ✗", m, c ? "" : extra); };

await db.exec(`
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}', email_confirmed_at timestamptz, created_at timestamptz default now());
  create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated; grant execute on function auth.uid() to anon, authenticated;
  -- Migration-аас ӨМНӨ Dashboard-аас үүсгэсэн хэрэглэгч (таны нөхцөл)
  insert into auth.users (id, email, email_confirmed_at) values ('11111111-1111-1111-1111-111111111111', 'Tany.Ner@gmail.com', now());
`);

const r00 = await db.query(sql("00_check.sql"));
ok(r00.rows[0].value === "1" && r00.rows[1].value === "0" && r00.rows[2].value === "байхгүй", "00: хоосон database, 1 хэрэглэгч");

for (const round of [1, 2]) {
  for (const f of ["01_tables.sql", "02_functions_triggers.sql", "03_rls_policies.sql", "04_rpc.sql", "05_backfill_profiles.sql"]) {
    try { await db.exec(sql(f)); ok(true, `${round}-р удаа: ${f}`); }
    catch (e) { ok(false, `${round}-р удаа: ${f}`, e.message); }
  }
}
ok((await db.query(`select count(*)::int n from auth.users`)).rows[0].n === 1, "Authentication хэрэглэгч устаагүй");
ok((await db.query(`select count(*)::int n from public.profiles`)).rows[0].n === 1, "05: өмнөх хэрэглэгчид профайл үүссэн (давхардаагүй)");

try { await db.exec(sql("06_first_teacher.sql")); ok(false, "06: и-мэйл солиогүй бол зогсох ёстой"); }
catch (e) { ok(/TEACHER_EMAIL/.test(e.message), "06: и-мэйл солиогүй бол зогсоно"); }
try { await db.exec(sql("06_first_teacher.sql").replace("'TEACHER_EMAIL'", "'nobody@gmail.com'").replace("'TEACHER_NAME'", "'X'")); ok(false, "06: байхгүй и-мэйл"); }
catch (e) { ok(/олдсонгүй/.test(e.message), "06: Authentication-д байхгүй и-мэйлийг тайлбартай татгалзана"); }
const s06 = sql("06_first_teacher.sql").replace("'TEACHER_EMAIL'", "'tany.ner@gmail.com'").replace("'TEACHER_NAME'", "'Сараа багш'");
await db.exec(s06); await db.exec(s06);
const t = (await db.query(`select role, full_name from public.profiles where id = '11111111-1111-1111-1111-111111111111'`)).rows[0];
ok(t.role === "teacher" && t.full_name === "Сараа багш", "06: том/жижиг үсгээс үл хамааран багшийн эрх олгосон (2 удаа ажиллуулсан)");

// Migration-аас ХОЙШ шинэ хэрэглэгч → trigger автоматаар профайл үүсгэнэ
await db.exec(`insert into auth.users (id, email, raw_user_meta_data) values ('22222222-2222-2222-2222-222222222222', 'bat@students.51.local', '{"role":"teacher"}')`);
const p2 = (await db.query(`select role from public.profiles where id = '22222222-2222-2222-2222-222222222222'`)).rows[0];
ok(p2 && p2.role === null, "шинэ хэрэглэгчид trigger профайл үүсгэсэн, metadata-гийн role-ийг тооцоогүй");

const v = (await db.query(sql("07_verify.sql"))).rows;
for (const row of v) ok(row.ok === true, `07: ${row.check_name} = ${row.value}`);

// Багшаар нэвтэрсэн мэт: сайтын анхны дуудлагууд ажиллах уу
await db.exec(`select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', false); set role authenticated;`);
ok((await db.query(`select verify_login_role('teacher') v`)).rows[0].v === true, "багш нэвтрэх үед verify_login_role = true");
ok((await db.query(`select id, role, full_name from profiles where id = '11111111-1111-1111-1111-111111111111'`)).rows.length === 1, "багш өөрийн профайлаа уншина");
ok((await db.query(`select * from user_settings`)).rows.length === 0, "user_settings унших эрхтэй (хоосон)");
await db.exec(`reset role;`);

console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
