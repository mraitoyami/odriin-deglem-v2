// 13_sample_seed.sql-ийг ЖИНХЭНЭ Postgres дээр хоёр холболтоор ЗЭРЭГ ажиллуулахад давхардал үүсэхгүйг шалгана.
// Ажиллуулах: (root биш хэрэглэгч) node supabase/tests/sample-concurrency.test.mjs
import pg from "pg";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
const dir = join(dirname(fileURLToPath(import.meta.url)), "../setup");
const sql = (f) => readFileSync(join(dir, f), "utf8");
const bin = process.env.PG_BIN || join(dirname(fileURLToPath(import.meta.url)), "../../node_modules/@embedded-postgres/linux-x64/native/bin");
const work = mkdtempSync(join(tmpdir(), "pgs-")), dataDir = join(work, "data");
writeFileSync(join(work, "pw"), "pw");
execFileSync(join(bin, "initdb"), ["-D", dataDir, "-U", "postgres", "--pwfile", join(work, "pw"), "-A", "md5"], { stdio: "ignore" });
execFileSync(join(bin, "pg_ctl"), ["-D", dataDir, "-o", `-p 54331 -k ${work} -c listen_addresses=localhost`, "-w", "-l", join(work, "log"), "start"], { stdio: "ignore" });
const conn = () => new pg.Client({ host: "localhost", port: 54331, user: "postgres", password: "pw", database: "postgres" });
let pass = 0, fail = 0;
const ok = (c, m, x = "") => { c ? pass++ : fail++; console.log(c ? "  ✓" : "  ✗", m, c ? "" : x); };
const S = "2861914b-a63c-4a8e-9c96-2f705fe6952a", T = "10000000-0000-0000-0000-000000000001";
try {
  const a = conn(); await a.connect();
  await a.query(`create role anon nologin; create role authenticated nologin;
    create schema auth; create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
    create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;`);
  for (const f of ["01_tables", "02_functions_triggers", "03_rls_policies", "04_rpc", "14_parent_tasks"]) await a.query(sql(`${f}.sql`));
  await a.query(`insert into auth.users (id, email) values ('${T}', 'teacher@gmail.com'), ('${S}', 'aikoxth@gmail.com');
    update profiles set role = 'teacher' where id = '${T}'; update profiles set role = 'student' where id = '${S}';
    insert into student_teacher_assignments values ('${S}', '${T}'); select seed_student_plan('${S}');
    insert into task_completions (task_id, student_id, log_date, status) select id, student_id, date '2026-11-08', 'done' from tasks where points = 5 order by category, sort limit 13;`);
  const seed = sql("13_sample_seed.sql");
  const cs = [conn(), conn(), conn()]; for (const c of cs) await c.connect();
  const notices = [];
  cs.forEach((c, i) => c.on("notice", (n) => notices.push(`${i}: ${n.message.slice(0, 60)}`)));
  const res = await Promise.allSettled(cs.map((c) => c.query(seed)));
  ok(res.every((r) => r.status === "fulfilled"), "3 зэрэг ажиллуулалт алдаагүй дууссан", JSON.stringify(res.map((r) => r.reason?.message)));
  ok(notices.filter((n) => n.includes("аль хэдийн")).length === 2, "нэг нь оруулж, нөгөө 2 нь «аль хэдийн оруулсан» гээд юу ч нэмээгүй", notices.join(" | "));
  const r = (await a.query(`select (select count(*) from sample_data_rows)::int reg,
     (select count(*) from task_completions where student_id = $1 and log_date between '2026-11-01' and '2026-11-07')::int tc,
     (select count(*) from teacher_notes where student_id = $1)::int tn, (select count(*) from reward_transactions where student_id = $1)::int rt,
     (select coalesce(sum(points),0) from task_completions where student_id = $1 and log_date between '2026-11-01' and '2026-11-07')::int sp,
     (select (select coalesce(sum(points),0) from task_completions where student_id = $1) + (select coalesce(sum(points),0) from reward_transactions where student_id = $1))::int bal`, [S])).rows[0];
  ok(r.tn === 8 && r.rt === 0 && r.reg === r.tc + 7 + 7 + 8 && r.bal === 65 + r.sp, `давхардалгүй: тэмдэглэл ${r.tn}, гүйлгээ ${r.rt}, бүртгэл ${r.reg}, үлдэгдэл ${r.bal} = 65 + ${r.sp}`);
  for (const c of [a, ...cs]) await c.end();
} finally {
  try { execFileSync(join(bin, "pg_ctl"), ["-D", dataDir, "-m", "fast", "stop"], { stdio: "ignore" }); } catch {}
  rmSync(work, { recursive: true, force: true });
}
console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
