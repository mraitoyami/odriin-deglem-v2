// Утас ба компьютер дээрх харагдацын тест: жинхэнэ Chromium (Playwright) дээр бүх хуудсыг нээж,
//   * дэлгэцээс баруун тийш халих (хэвтээ гүйлгэх) эсэх,
//   * товч, оролтын хэмжээ (дарахад хялбар эсэх),
//   * товч, холбоос хоорондоо давхцах эсэх,
//   * dialog / popup дэлгэцэнд бүрэн багтах эсэх,
//   * JavaScript / console алдаа
// -г шалгана. Supabase-ийг tests/mock-supabase.mjs-ээр орлуулна.
// Ажиллуулах: node tests/mobile.test.mjs   (SHOTS=хавтас — зураг хадгална)
import { createServer } from "node:http";
import { readFileSync, mkdirSync } from "node:fs";
import { createRequire } from "node:module";
import { fileURLToPath } from "node:url";
import { dirname, join, extname } from "node:path";

const require = createRequire(import.meta.url);
const { chromium, devices } = require("playwright");
const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const SHOTS = process.env.SHOTS || "";
if (SHOTS) mkdirSync(SHOTS, { recursive: true });

// ---- Туршилтын хуудас: index.html + mock Supabase + жишээ өгөгдөл ----
const index = readFileSync(join(root, "public/index.html"), "utf8")
  .replace(/<link[^>]*fonts[^>]*>/g, "")
  .replace(/<script src="https:\/\/cdn[^>]*><\/script>/, "")
  .replace('<script src="config.js"></script>', "")
  .replace('<script src="app.js"></script>', `<script type="module">
    import { createMockSupabase } from "/mock-supabase.mjs";
    const p = new URLSearchParams(location.search);
    const today = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Ulaanbaatar", year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date());
    const add = (d, n) => { const x = new Date(d + "T00:00:00Z"); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
    const s = createMockSupabase({ today }), A = s.admin;
    const bat = A.user("bat@students.51.local", "batpass123", "student", "Бат-Эрдэнэ Ганбаатар");
    const nomin = A.user("nomin@students.51.local", "nominpass1", "student", "Номин-Эрдэнэ");
    const t = A.user("saraa@51.mn", "teacher123", "teacher", "Сараа багш");
    const g = A.user("dulmaa.batbayar.long.email@gmail.com", "parent1234", "guardian", "Дулмаа Батбаяр");
    A.link("student_teacher_assignments", { student_id: bat, teacher_id: t }); A.link("student_teacher_assignments", { student_id: nomin, teacher_id: t });
    A.link("parent_student_assignments", { parent_id: g, student_id: bat });
    A.seed(bat); A.seed(nomin);
    const tasks = s.D.tasks.filter((x) => x.student_id === bat);
    for (let d = 0; d < 7; d++) tasks.slice(0, 5 - (d % 3)).forEach((x, i) => s.D.task_completions.push({ task_id: x.id, student_id: bat, log_date: add(today, -d), status: i === 3 ? "help" : i === 2 ? "partial" : "done", points: i < 2 ? x.points : 0 }));
    for (let d = 0; d < 7; d++) s.D.daily_logs.push({ student_id: bat, log_date: add(today, -d), note: d ? "Өмнөх өдөр" : "Бөмбөгтэй дасгал хийлээ, Монгол хэлний уншлагаа дуусгалаа.", screen_minutes: 60 + d * 20, movement_minutes: 30, offscreen: ["draw"], chore: "Аяга угаасан", hygiene_morning: true, hygiene_evening: true, hygiene_reminded: false, bed_time: "21:30", wake_time: "07:00", mood: "great", sleep_note: "Сайн унтсан" });
    s.D.teacher_notes.push({ id: "n1", student_id: bat, author_id: t, log_date: today, body: "Өнөөдөр маш идэвхтэй байлаа. Маргааш уншлагаа хоёр хувааж хийгээрэй.", share_with_parent: true, created_at: new Date().toISOString() });
    s.D.parent_tasks.push({ id: "pt1", student_id: bat, parent_id: g, title: "Унтахын өмнө 10 минут хамт ном унших", description: "Өдөр бүр, хүүхэд өөрөө уншаад та сонсоно.", due_date: add(today, 2), active: true, created_by: t, created_at: new Date().toISOString() },
                         { id: "pt2", student_id: bat, parent_id: g, title: "Долоо хоногийн дэлгэцийн цагийг хамт төлөвлөх", description: "", due_date: add(today, -1), active: true, created_by: t, created_at: new Date().toISOString() });
    s.D.parent_task_responses.push({ task_id: "pt2", parent_id: g, done: true, comment: "Ням гарагт хамт төлөвлөлөө", done_at: new Date().toISOString() });
    s.D.reward_transactions.push({ id: "tx1", student_id: bat, kind: "adjust", points: 600, title: "Багшийн тохируулга", icon: "gift", note: "Долоо хоногийн идэвх", created_at: new Date().toISOString() });
    window.APP_CONFIG = { SUPABASE_URL: "https://abc.supabase.co", SUPABASE_ANON_KEY: "anon", USERNAME_DOMAIN: "students.51.local" };
    window.supabase = { createClient: () => s.client };
    window.__ids = { bat, nomin, today, yesterday: add(today, -1) };
    const who = { student: ["bat@students.51.local", "batpass123"], teacher: ["saraa@51.mn", "teacher123"], guardian: ["dulmaa.batbayar.long.email@gmail.com", "parent1234"] }[p.get("as")];
    if (who) await s.client.auth.signInWithPassword({ email: who[0], password: who[1] });
    const sc = document.createElement("script"); sc.src = "/app.js"; document.body.appendChild(sc);
  </script>`);
const types = { ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".html": "text/html" };
const server = createServer((req, res) => {
  const u = new URL(req.url, "http://x");
  if (u.pathname === "/" || u.pathname === "/index.html") { res.writeHead(200, { "content-type": "text/html; charset=utf-8" }); return res.end(index); }
  const file = u.pathname === "/mock-supabase.mjs" ? join(root, "tests/mock-supabase.mjs") : join(root, "public", u.pathname);
  try { const b = readFileSync(file); res.writeHead(200, { "content-type": (types[extname(file)] || "application/octet-stream") + "; charset=utf-8" }); res.end(b); }
  catch { res.writeHead(404); res.end(); }
}).listen(0);
const base = `http://localhost:${server.address().port}/`;

// ---- Шалгалтын функц (хуудсан дотор ажиллана) ----
function audit() {
  const W = document.documentElement.clientWidth, H = window.innerHeight, out = { overflow: [], small: [], overlap: [], dialog: null };
  if (document.documentElement.scrollWidth > W + 1) out.page = `хуудас ${document.documentElement.scrollWidth}px > ${W}px`;
  const inScroller = (el) => { for (let p = el.parentElement; p; p = p.parentElement) { const o = getComputedStyle(p).overflowX; if (o === "auto" || o === "scroll" || o === "hidden") return p !== document.body && p !== document.documentElement; } return false; };
  const vis = (el) => { const r = el.getBoundingClientRect(), cs = getComputedStyle(el); return r.width > 0 && r.height > 0 && cs.visibility !== "hidden" && cs.display !== "none"; };
  const label = (el) => `${el.tagName.toLowerCase()}${el.id ? "#" + el.id : ""}${el.className && typeof el.className === "string" ? "." + el.className.trim().split(/\s+/).join(".") : ""} «${(el.getAttribute("aria-label") || el.textContent || el.value || "").trim().slice(0, 30)}»`;
  for (const el of document.querySelectorAll("#app *")) {
    if (!vis(el) || inScroller(el)) continue;
    const r = el.getBoundingClientRect();
    if (r.right > W + 1 || r.left < -1) out.overflow.push(`${label(el)} [${Math.round(r.left)}…${Math.round(r.right)}]`);
  }
  const ctl = [...document.querySelectorAll("#app button, #app a[href], #app input:not([type=hidden]), #app select, #app textarea, #app .choice span")].filter(vis);
  for (const el of ctl) {
    if (el.matches(".choice input")) continue;
    const r = el.getBoundingClientRect();
    const inline = el.tagName === "A" && getComputedStyle(el).display === "inline" && el.closest("p");
    if (!inline && (r.height < 36 || r.width < 36) && !el.closest(".mini-week")) out.small.push(`${label(el)} ${Math.round(r.width)}×${Math.round(r.height)}`);
  }
  // Дээд/доод цэс (fixed, sticky) нь гүйлгэдэг агуулгын дээгүүр байх нь хэвийн тул тэдгээрийг тусад нь шалгана
  const pinned = (el) => { for (let p = el; p && p !== document.body; p = p.parentElement) { const ps = getComputedStyle(p).position; if (ps === "fixed" || ps === "sticky") return true; } return false; };
  const boxes = ctl.filter((el) => !el.matches(".choice input") && !el.closest(".choice") && !el.closest(".pw-wrap") && !pinned(el)).map((el) => [el, el.getBoundingClientRect()]);
  // Хуудасны хамгийн доод хэсэг доод цэсний ард нуугдахгүй байх ёстой
  const nav = document.querySelector(".bottom-nav");
  if (nav && getComputedStyle(nav).display !== "none") {
    window.scrollTo(0, document.documentElement.scrollHeight);
    const last = [...document.querySelectorAll("#main *")].filter((el) => vis(el) && !pinned(el)).reduce((m, el) => Math.max(m, el.getBoundingClientRect().bottom), 0);
    if (last > nav.getBoundingClientRect().top + 1) out.hidden = `доод хэсэг цэсний ард ${Math.round(last - nav.getBoundingClientRect().top)}px нуугдсан`;
    window.scrollTo(0, 0);
  }
  for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) {
    const [a, ra] = boxes[i], [b, rb] = boxes[j];
    if (a.contains(b) || b.contains(a)) continue;
    const ix = Math.min(ra.right, rb.right) - Math.max(ra.left, rb.left), iy = Math.min(ra.bottom, rb.bottom) - Math.max(ra.top, rb.top);
    if (ix > 2 && iy > 2) out.overlap.push(`${label(a)} ⨯ ${label(b)}`);
  }
  const brand = document.querySelector(".topbar .brand"), role = document.querySelector(".topbar-role");
  if (brand && role && vis(brand) && vis(role) && getComputedStyle(role).visibility !== "hidden") {
    const a = brand.getBoundingClientRect(), b = role.getBoundingClientRect();
    if (a.right > b.left + 1) out.overlap.push("дээд цэс: нэр ⨯ role");
  }
  // Текст хэт нарийн баганад шахагдсан (нэг мөрөнд хэдхэн үсэг) эсэх
  for (const el of document.querySelectorAll("#app p, #app h1, #app h2, #app h3, #app .grow > span")) {
    if (!vis(el) || inScroller(el) || el.closest(".mini-week")) continue;
    const txt = el.textContent.trim(), r = el.getBoundingClientRect();
    if (txt.length > 12 && r.width < 90) out.overlap.push(`шахагдсан текст ${label(el)} ${Math.round(r.width)}px`);
  }
  const dlg = document.querySelector(".dialog");
  if (dlg) { const r = dlg.getBoundingClientRect(); if (r.top < 0 || r.bottom > H + 1 || r.left < 0 || r.right > W + 1) out.dialog = `dialog ${Math.round(r.left)},${Math.round(r.top)}–${Math.round(r.right)},${Math.round(r.bottom)} > ${W}×${H}`; }
  return out;
}

const VIEWPORTS = [
  ["iPhone SE", devices["iPhone SE"]],
  ["iPhone 13", devices["iPhone 13"]],
  ["Android (Pixel 5)", devices["Pixel 5"]],
  ["Жижиг Android 320px", { viewport: { width: 320, height: 640 }, deviceScaleFactor: 2, isMobile: true, hasTouch: true }],
  ["Компьютер 1280px", { viewport: { width: 1280, height: 800 } }],
];
const PAGES = [
  ["login", null, "#/login", null],
  ["сурагч: өнөөдөр", "student", "#/s", async (pg) => { for (let i = 0; i < 8; i++) { const b = await pg.$(".group-toggle[aria-expanded=false]"); if (!b) break; await b.click(); await pg.waitForTimeout(40); } }],
  ["сурагч: шагнал + dialog", "student", "#/s/rewards", async (pg) => { await pg.click("[data-action=pick-reward]:not([disabled])"); }],
  ["сурагч: хуваарь", "student", "#/s/schedule", null],
  ["сурагч: түүх", "student", "#/s/history", null],
  ["сурагч: өчигдөр", "student", (ids) => `#/s/day/${ids.yesterday}`, null],
  ["багш: сурагчид", "teacher", "#/t", null],
  ["багш: эцэг эх", "teacher", "#/t/parents", null],
  ["багш: эцэг эх + даалгавар өгөх", "teacher", "#/t/parents", async (pg) => { await pg.click(".parent-block [data-action=edit][data-key^='pt:new']"); }],
  ["багш: эцэг эх + устгах dialog", "teacher", "#/t/parents", async (pg) => { await pg.click("[data-action=ask-delete-ptask]"); }],
  ["багш: тойм", "teacher", (ids) => `#/t/student/${ids.bat}`, null],
  ["багш: даалгавар + засах", "teacher", (ids) => `#/t/student/${ids.bat}?tab=tasks`, async (pg) => { await pg.click("[data-action=edit][data-key^='task:']:not([data-key='task:new'])"); }],
  ["багш: даалгавар + устгах dialog", "teacher", (ids) => `#/t/student/${ids.bat}?tab=tasks`, async (pg) => { await pg.click("[data-action=ask-delete-task]"); }],
  ["багш: хуваарь + засах", "teacher", (ids) => `#/t/student/${ids.bat}?tab=schedule`, async (pg) => { const b = await pg.$("[data-action=sched-edit], [data-action=sched-add]"); if (b) await b.click(); }],
  ["багш: шагнал", "teacher", (ids) => `#/t/student/${ids.bat}?tab=rewards`, null],
  ["багш: тэмдэглэл", "teacher", (ids) => `#/t/student/${ids.bat}?tab=notes`, null],
  ["багш: тохиргоо", "teacher", (ids) => `#/t/student/${ids.bat}?tab=settings`, null],
  ["эцэг эх: өнөөдөр", "guardian", "#/p", null],
  ["эцэг эх: миний даалгавар", "guardian", "#/p/tasks", null],
  ["эцэг эх: долоо хоног", "guardian", "#/p/week", null],
];

let pass = 0, fail = 0;
const ok = (c, m, x = "") => { c ? pass++ : fail++; if (!c) console.log("  ✗", m, x); };
const browser = await chromium.launch();
for (const [vname, dev] of VIEWPORTS) {
  console.log(vname);
  const ctx = await browser.newContext({ ...dev, deviceScaleFactor: SHOTS ? 2 : 1 });
  const errors = [];
  const pg = await ctx.newPage();
  pg.on("pageerror", (e) => errors.push("pageerror: " + e.message));
  pg.on("console", (m) => { if (m.type() === "error") errors.push("console: " + m.text()); });
  let n = 0;
  for (const [name, as, hash, act] of PAGES) {
    await pg.goto(base + "?as=" + (as || "") + "#/");
    await pg.waitForFunction(() => window.__ids && document.querySelector("#app h1"), null, { timeout: 5000 });
    const ids = await pg.evaluate(() => window.__ids);
    const h = typeof hash === "function" ? hash(ids) : hash;
    await pg.evaluate((x) => { location.hash = x; }, h);
    await pg.waitForTimeout(120);
    if (act) { try { await act(pg); } catch (e) { ok(false, `${name}: үйлдэл`, e.message); } await pg.waitForTimeout(120); }
    const r = await pg.evaluate(audit);
    const where = `${vname} · ${name}`;
    ok(!r.page, `${where}: хэвтээ гүйлгэлтгүй`, r.page);
    ok(!r.overflow.length, `${where}: дэлгэцээс халисан элемент`, r.overflow.slice(0, 6).join(" | "));
    ok(!r.overlap.length, `${where}: давхцсан товч`, r.overlap.slice(0, 6).join(" | "));
    ok(!r.dialog, `${where}: dialog дэлгэцэнд багтсан`, r.dialog || "");
    ok(!r.hidden, `${where}: доод хэсэг цэсэнд халхлагдаагүй`, r.hidden || "");
    if (dev.isMobile) ok(!r.small.length, `${where}: товч дарахад хялбар (≥36px)`, r.small.slice(0, 8).join(" | "));
    if (SHOTS) await pg.screenshot({ path: join(SHOTS, `${vname.replace(/\W+/g, "_")}-${String(++n).padStart(2, "0")}.png`), fullPage: true });
  }
  ok(!errors.length, `${vname}: JavaScript / console алдаагүй`, errors.slice(0, 5).join(" | "));
  await ctx.close();
}
await browser.close();
server.close();
console.log(`\n${pass} тэнцсэн, ${fail} унасан`);
process.exit(fail ? 1 : 0);
