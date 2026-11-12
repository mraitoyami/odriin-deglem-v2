// public/app.js-ийн хэрэглэдэг хүснэгт, багана, RPC болон параметр бүр schema-д байгааг шалгана.
import { PGlite } from "@electric-sql/pglite";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
const root = join(dirname(fileURLToPath(import.meta.url)), "../..");
const db = new PGlite();
await db.exec(`create role anon nologin; create role authenticated nologin; create schema auth;
  create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb default '{}');
  create function auth.uid() returns uuid language sql stable as $$ select null::uuid $$;`);
for (const f of ["01_tables", "02_functions_triggers", "03_rls_policies", "04_rpc", "14_parent_tasks"]) await db.exec(readFileSync(join(root, `supabase/setup/${f}.sql`), "utf8"));
const cols = {};
for (const r of (await db.query(`select table_name t, column_name c from information_schema.columns where table_schema = 'public'`)).rows) (cols[r.t] ||= new Set()).add(r.c);
const fns = {};
for (const r of (await db.query(`select p.proname n, coalesce(p.proargnames, '{}') a from pg_proc p where p.pronamespace = 'public'::regnamespace`)).rows) fns[r.n] = r.a;

const src = readFileSync(join(root, "public/app.js"), "utf8");
let pass = 0, fail = 0;
const ok = (c, m) => { c ? pass++ : fail++; if (!c) console.log("  ✗", m); };
// from("t").select("a, b") ба .eq("c"…), .order("c"), insert/upsert/update({ k: … })
const privChecks = [];
const calls = [...src.matchAll(/sb\.from\("(\w+)"\)([\s\S]*?)(?=\)\s*[,;\]]\s*(?:\n|$)|must\(|sb\.from)/g)];
let nCols = 0;
for (const [, t, chain] of calls) {
  ok(cols[t], `хүснэгт байхгүй: ${t}`);
  if (!cols[t]) continue;
  for (const m of chain.matchAll(/\.select\("([^"]+)"\)/g)) for (const c of m[1].split(",").map((x) => x.trim())) if (c !== "*") { nCols++; ok(cols[t].has(c), `${t}.${c} багана байхгүй`); }
  for (const m of chain.matchAll(/\.(?:eq|in|gte|lte|order)\("(\w+)"/g)) { nCols++; ok(cols[t].has(m[1]), `${t}.${m[1]} багана байхгүй (шүүлт)`); }
  for (const m of chain.matchAll(/onConflict: "([^"]+)"/g)) for (const c of m[1].split(",")) { nCols++; ok(cols[t].has(c), `${t}.${c} onConflict багана байхгүй`); }
  for (const m of chain.matchAll(/\.(insert|upsert)\(\{([^}]*)\}/g)) for (const k of m[2].matchAll(/(\w+):/g)) {
    nCols++; ok(cols[t].has(k[1]), `${t}.${k[1]} бичих багана байхгүй`);
    // authenticated энэ баганад INSERT (upsert бол UPDATE ч) эрхтэй эсэх
    const need = m[1] === "upsert" ? ["INSERT", "UPDATE"] : ["INSERT"];
    for (const priv of need) privChecks.push([t, k[1], priv]);
  }
}
// app.js-ийн бичдэг багана бүрт authenticated эрхтэй эсэх
for (const [t, c, priv] of privChecks) {
  const r = (await db.query(`select has_column_privilege('authenticated', $1, $2, $3) p`, [`public.${t}`, c, priv])).rows[0].p;
  ok(r, `authenticated: ${t}.${c} ${priv} эрхгүй`);
}
console.log(`Баганын эрх шалгасан: ${privChecks.length}`);
// daily_logs-д бичих талбарууд (fields объект)
const daily = src.match(/const fields = \{([\s\S]*?)\};/)[1];
for (const k of daily.matchAll(/(\w+):/g)) { nCols++; ok(cols.daily_logs.has(k[1]), `daily_logs.${k[1]} байхгүй`); }
// task/reward засварын талбарууд
for (const re of [/const v = \{ title, description: str\("description"\), category[^}]*\}/, /const v = \{ title, description: str\("description"\), icon[^}]*\}/]) {
  const body = src.match(re)[0];
  const tbl = body.includes("category") ? "tasks" : "rewards";
  for (const k of ["title", "description", ...[...body.matchAll(/(\w+):/g)].map((x) => x[1]).filter((k) => k !== "description")]) { nCols++; ok(cols[tbl].has(k), `${tbl}.${k} байхгүй`); }
}
// RPC ба параметрийн нэр
let nRpc = 0;
for (const [, name, args] of src.matchAll(/sb\.rpc\("(\w+)",\s*\{([^}]*)\}/g)) {
  nRpc++; ok(fns[name], `RPC байхгүй: ${name}`);
  for (const part of args.split(",")) { const key = part.split(":")[0].trim(); if (key) ok(fns[name]?.includes(key), `${name}(${key}) параметр байхгүй`); }
}
console.log(`Шалгасан: ${calls.length} хүснэгтийн дуудлага, ${nCols} багана, ${nRpc} RPC`);
console.log(`${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
