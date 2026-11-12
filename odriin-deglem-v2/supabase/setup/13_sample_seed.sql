-- =====================================================================
-- 13. ЖИШЭЭ (ТЕСТИЙН) ӨГӨГДӨЛ: 2026-11-01 … 2026-11-07
-- Өдрийн дэглэм · 51 дүгээр сургууль
--
-- ЗӨВХӨН:  aikoxth@gmail.com  ·  UID 2861914b-a63c-4a8e-9c96-2f705fe6952a
-- Хүснэгт: task_completions, daily_logs, day_goals, teacher_notes (+ бүртгэлийн шинэ хүснэгт sample_data_rows)
-- Онооны горим: ADD — жишээ «done» мөрийн оноо одоогийн 65 дээр нэмэгдэнэ (trigger тооцно).
--
-- ┌─ 1-р ХЭСЭГ: ШАЛГАХ (зөвхөн SELECT) ────────────────────────────────┐
-- │ Зөвхөн энэ хэсгийг сонгож (highlight) Run дарна. Юу ч өөрчлөхгүй.    │
-- │ «ok» багана бүгд true байх ёстой. Мөн юу оруулахыг өдөр бүрээр,       │
-- │ даалгавар бүрийн дүрмээр урьдчилан харуулна.                          │
-- ├─ 2-р ХЭСЭГ: ОРУУЛАХ (нэг DO блок = нэг transaction) ────────────────┤
-- │ 1-р хэсгийг шалгасны дараа ажиллуулна. Бүх шалгалтыг дахин хийнэ;     │
-- │ аль нэг нь унавал ЮУ Ч оруулахгүй, юу ч үүсгэхгүй.                    │
-- └────────────────────────────────────────────────────────────────────┘
--
-- Хамгаалалт:
--  * Зөвхөн SELECT, INSERT (+ 2-р хэсэгт шинэ sample_data_rows хүснэгт, байхгүй бол).
--    Одоо байгаа хүснэгт, багана, мөр, policy, эрхийг өөрчлөх, устгах үйлдэл огт байхгүй.
--  * Бодит мөртэй давхцвал АЛГАСНА (on conflict do nothing) — дарж бичихгүй.
--  * Давхар ажиллуулахад: batch аль хэдийн бүртгэгдсэн бол юу ч хийхгүй.
--    Зэрэг ажиллуулахад: advisory lock — хоёр дахь нь хүлээгээд «аль хэдийн» гэж гарна.
--  * Төгсгөлд: 2026-11-08-ны 13 мөрийн md5, оноо = 65 + жишээ оноо, жишээ мөрөөс бусад
--    БҮХ хүснэгтийн БҮХ мөрийн md5 — аль нэг нь зөрвөл бүгд буцна.
--
-- Тестийн өгөгдлийг таних (DB дээр):
--  * sample_data_rows: мөр бүрийн primary key + created_at, batch = 'ЖИШЭЭ-ТЕСТ-2026-11-01-07'.
--    RLS асаалттай, policy-гүй, anon/authenticated эрхгүй → сайтаас харагдахгүй.
--    Сурагч мөрийг сайтаас өөрчилсөн ч түлхүүрээр нь танигдана.
--  * daily_logs.note, daily_logs.sleep_note, day_goals.goal, teacher_notes.body нь
--    «ЖИШЭЭ ӨГӨГДӨЛ (тест) · »-ээр эхэлнэ — сайт дээр ч харагдана.
-- =====================================================================


-- #####################################################################
-- 1-р ХЭСЭГ: ШАЛГАХ — зөвхөн SELECT
-- #####################################################################
with
-- Өдөр бүрийн өгөгдөл (бүх тоо хоорондоо уялдаатай; дэлгэцийн хязгаар 90 минут)
--   school   : хичээлийн өдөр эсэх (11-01 ням, 11-07 бямба → false; slot='school' даалгавар тэр өдөр хийгдэхгүй)
--   reading  : «Монгол хэл…» даалгаврын төлөв
--   base     : бусад (дүрэмгүй) даалгавруудын төлөв, category→sort дарааллаар: d=done p=partial h=help -=тэмдэглээгүй
days(dt, school, screen, move, offs, chore, hm, he, hr, bed, wake, mood, reading, base, note, sleep, goal) as (values
  (date '2026-11-01', false, 110, 50, array['ball', 'draw']::text[], 'Өрөөгөө цэвэрлэсэн',   true, true,  false, time '21:45', time '08:00', 'great', 'partial', '--ddddddddd-',
     'Аавтайгаа 50 минут хөлбөмбөг тоглосон. Орой хүүхэлдэйн кино удаан үзсэн.', 'Амралтын өдөр, 08:00-д сэрсэн.', 'Гадаа 30-аас дээш минут хөдлөх'),
  (date '2026-11-02', true,   60, 35, array['draw']::text[],         'Аяга угаасан',         true, true,  false, time '21:15', time '07:00', 'great', 'done',    'dddddddddddd',
     'Бүх даалгавраа хийлээ. Бөмбөгтэй дасгал хамгийн хөгжилтэй байсан.', 'Эрт унтаад сэргэг сэрсэн.', 'Бүх даалгавраа дуусгах'),
  (date '2026-11-03', true,  140, 10, array[]::text[],               '',                     true, false, true,  time '22:40', time '07:20', 'tired', 'help',    'ddhd-pdddp--',
     'Монгол хэлний даалгавар хэцүү байсан, урт үг уншихад тусламж хэрэгтэй. Орой утсаар тоглоод оройтож унтсан.', 'Оройтож унтсан, өглөө ядарсан.', 'Монгол хэлний 10 минутын уншлага хийх'),
  (date '2026-11-04', true,   85, 25, array['clay']::text[],         'Хувцсаа эвхсэн',       true, true,  true,  time '21:40', time '07:00', 'ok',    'partial', 'ddpdd-ddddd-',
     'Уншлагын эхний хэсгийг өөрөө, үлдсэнийг ээжтэйгээ уншсан. Шавраар жижиг бөмбөг хийсэн.', 'Унтахын өмнө ном уншсан.', 'Уншлагыг 5 минутаар хоёр хувааж хийх'),
  (date '2026-11-05', true,   75, 30, array['draw', 'geo']::text[],  'Ширээ зассан',         true, true,  false, time '21:30', time '07:00', 'ok',    'done',    'dddddddddddp',
     'Монгол хэлний уншлагаа хоёр хувааж бие даан дуусгалаа. Газрын зургаас Ховд аймгийг олсон.', 'Хэвийн унтсан.', 'Уншлагаа бие даан дуусгах'),
  (date '2026-11-06', true,   70, 45, array['ball', 'geo']::text[],  'Гэр цэвэрлэхэд тусалсан', true, true, false, time '21:50', time '06:55', 'great', 'done',    'dddddddddddd',
     'Хаалгачийн дасгал 45 минут хийсэн. Дэлгэц хязгаартаа багтсан.', 'Сайн унтсан.', 'Дэлгэцийг 90 минутаас хэтрүүлэхгүй'),
  (date '2026-11-07', false, 100, 60, array['ball', 'clay']::text[], 'Цүнхээ бэлдсэн',       true, true,  false, time '22:00', time '08:30', 'great', 'done',    '--dddddddpdd',
     'Ангийн найзтайгаа 60 минут бөмбөг тоглосон. Шавраар бөмбөг хийсэн.', 'Амралтын өдөр, 08:30-д сэрсэн.', 'Шавраар нэг бүтээл хийх')
),
-- Сурагчийн идэвхтэй даалгавар бүрийг гарчгаар нь дүрэмд хамааруулна (даалгаврыг өөрчлөхгүй, зөвхөн уншина).
-- Үгийн эхний үсгийг орхисон (том/жижиг үсгээс хамаарахгүй).
tk as (
  select t.id, t.category, t.sort, t.title, t.slot,
    row_number() over (order by t.category, t.sort, t.id) as rn,
    case when t.title like '%элгэцгүй%'                                                   then 'offscreen'
         when t.title like '%элгэц%'                                                      then 'screen'
         when t.title like '%асгал%' or t.title like '%лхалт%' or t.title like '%өдөлгөөн%' then 'move'
         when t.title like '%онгол хэл%'                                                  then 'reading'
         when t.title like '%ройн ариун%'                                                 then 'evening'
         else 'base' end as rule
  from public.tasks t
  where t.student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and t.active
),
tkb as (
  select tk.*, case when tk.rule = 'base'
                    then row_number() over (partition by tk.rule = 'base' order by tk.category, tk.sort, tk.id) end as bn
  from tk
),
plan as (
  select d.dt, b.id as task_id, b.rn, b.title, b.rule,
    case
      when b.slot = 'school' and not d.school then null                              -- амралтын өдөр хичээлгүй
      when b.rule = 'offscreen' then case when cardinality(d.offs) > 0 then 'done' end
      when b.rule = 'screen'    then case when d.screen <= 90 then 'done' when d.screen <= 120 then 'partial' else 'help' end
      when b.rule = 'move'      then case when d.move >= 20 then 'done' when d.move > 0 then 'partial' end
      when b.rule = 'reading'   then d.reading
      when b.rule = 'evening'   then case when d.he then 'done' else 'partial' end
      else case substr(d.base, b.bn::int, 1) when 'p' then 'partial' when 'h' then 'help' when '-' then null else 'done' end
    end as status
  from days d cross join tkb b
),
req(tbl, col, typ) as (values
  ('task_completions', 'task_id', 'uuid'), ('task_completions', 'student_id', 'uuid'), ('task_completions', 'log_date', 'date'),
  ('task_completions', 'status', 'task_status'), ('task_completions', 'points', 'int4'),
  ('task_completions', 'created_at', 'timestamptz'), ('task_completions', 'updated_at', 'timestamptz'),
  ('daily_logs', 'student_id', 'uuid'), ('daily_logs', 'log_date', 'date'), ('daily_logs', 'note', 'text'),
  ('daily_logs', 'screen_minutes', 'int4'), ('daily_logs', 'movement_minutes', 'int4'), ('daily_logs', 'offscreen', '_text'),
  ('daily_logs', 'chore', 'text'), ('daily_logs', 'hygiene_morning', 'bool'), ('daily_logs', 'hygiene_evening', 'bool'),
  ('daily_logs', 'hygiene_reminded', 'bool'), ('daily_logs', 'bed_time', 'time'), ('daily_logs', 'wake_time', 'time'),
  ('daily_logs', 'mood', 'text'), ('daily_logs', 'sleep_note', 'text'), ('daily_logs', 'created_at', 'timestamptz'),
  ('day_goals', 'student_id', 'uuid'), ('day_goals', 'log_date', 'date'), ('day_goals', 'goal', 'text'), ('day_goals', 'created_at', 'timestamptz'),
  ('teacher_notes', 'id', 'uuid'), ('teacher_notes', 'student_id', 'uuid'), ('teacher_notes', 'author_id', 'uuid'),
  ('teacher_notes', 'log_date', 'date'), ('teacher_notes', 'body', 'text'), ('teacher_notes', 'share_with_parent', 'bool'),
  ('teacher_notes', 'created_at', 'timestamptz'),
  ('tasks', 'id', 'uuid'), ('tasks', 'student_id', 'uuid'), ('tasks', 'category', 'task_category'), ('tasks', 'sort', 'int4'),
  ('tasks', 'title', 'text'), ('tasks', 'slot', 'text'), ('tasks', 'points', 'int4'), ('tasks', 'active', 'bool'),
  ('student_profiles', 'student_id', 'uuid'), ('student_profiles', 'screen_limit_min', 'int4'),
  ('student_teacher_assignments', 'student_id', 'uuid'), ('student_teacher_assignments', 'teacher_id', 'uuid'),
  ('reward_transactions', 'student_id', 'uuid'), ('reward_transactions', 'points', 'int4')
),
ins_trg as (   -- INSERT үед ажилладаг trigger-үүд
  select tg.tgrelid::regclass::text as tbl, p.proname, tg.tgtype, tg.tgenabled
  from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
  where not tg.tgisinternal and (tg.tgtype & 4) <> 0
    and tg.tgrelid in ('public.task_completions'::regclass, 'public.daily_logs'::regclass,
                       'public.day_goals'::regclass, 'public.teacher_notes'::regclass)
),
chk(ord, item, value, ok) as (
  select 1, 'Сурагч (и-мэйл, UID, role = student)',
    coalesce((select u.email || ' · ' || p.role::text from auth.users u join public.profiles p on p.id = u.id
              where u.id = '2861914b-a63c-4a8e-9c96-2f705fe6952a'), 'ОЛДСОНГҮЙ'),
    exists (select 1 from auth.users u join public.profiles p on p.id = u.id
            where u.id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and lower(u.email) = 'aikoxth@gmail.com' and p.role::text = 'student')
  union all
  select 2, 'Холбоотой багш (яг 1)',
    (select count(*)::text from public.student_teacher_assignments a join public.profiles p on p.id = a.teacher_id
     where a.student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and p.role::text = 'teacher'),
    (select count(*) = 1 from public.student_teacher_assignments a join public.profiles p on p.id = a.teacher_id
     where a.student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and p.role::text = 'teacher')
  union all
  select 3, '2026-11-08 биелэлт (13 мөр)',
    (select count(*)::text || ' мөр · ' || coalesce(sum(points), 0) || ' оноо' from public.task_completions
     where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and log_date = date '2026-11-08'),
    (select count(*) = 13 from public.task_completions where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and log_date = date '2026-11-08')
  union all
  select 4, 'Онооны үлдэгдэл (65)',
    ((select coalesce(sum(points), 0) from public.task_completions where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a')
     + (select coalesce(sum(points), 0) from public.reward_transactions where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a'))::text,
    ((select coalesce(sum(points), 0) from public.task_completions where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a')
     + (select coalesce(sum(points), 0) from public.reward_transactions where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a')) = 65
  union all
  select 5, 'Дэлгэцийн хязгаар (тексттэй уялдахын тулд 90)',
    coalesce((select screen_limit_min::text from public.student_profiles where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a'), 'мөр алга'),
    coalesce((select screen_limit_min = 90 from public.student_profiles where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a'), false)
  union all
  select 6, 'Идэвхтэй даалгавар (5+)', (select count(*)::text from tk), (select count(*) >= 5 from tk)
  union all
  select 7, 'Багана, төрөл (' || (select count(*) from req) || ')',
    coalesce((select string_agg(r.tbl || '.' || r.col || ':' || r.typ, ', ') from req r
              where not exists (select 1 from information_schema.columns c where c.table_schema = 'public'
                                  and c.table_name = r.tbl and c.column_name = r.col and c.udt_name = r.typ)), 'бүгд таарсан'),
    not exists (select 1 from req r where not exists (select 1 from information_schema.columns c where c.table_schema = 'public'
                  and c.table_name = r.tbl and c.column_name = r.col and c.udt_name = r.typ))
  union all
  select 8, 'Enum task_status (done, partial, help)',
    (select string_agg(enumlabel::text, ', ' order by enumsortorder) from pg_enum where enumtypid = to_regtype('public.task_status')),
    array['done', 'partial', 'help'] <@ coalesce((select array_agg(enumlabel::text) from pg_enum where enumtypid = to_regtype('public.task_status')), '{}')
  union all
  select 9, 'CHECK daily_logs.mood (great, ok, tired, upset)',
    coalesce((select string_agg(pg_get_constraintdef(oid), ' ; ') from pg_constraint where conrelid = 'public.daily_logs'::regclass
              and contype = 'c' and pg_get_constraintdef(oid) like '%mood%'), 'алга'),
    exists (select 1 from pg_constraint where conrelid = 'public.daily_logs'::regclass and contype = 'c'
              and pg_get_constraintdef(oid) ilike '%mood%great%ok%tired%upset%')
  union all
  select 10, 'Primary key (давхардлаас хамгаална)',
    (select string_agg(conrelid::regclass::text || ' ' || pg_get_constraintdef(oid), ' ; ') from pg_constraint
     where contype = 'p' and conrelid in ('public.task_completions'::regclass, 'public.daily_logs'::regclass, 'public.day_goals'::regclass, 'public.teacher_notes'::regclass)),
    (select count(*) = 4 from pg_constraint where contype = 'p' and (
       (conrelid = 'public.task_completions'::regclass and pg_get_constraintdef(oid) = 'PRIMARY KEY (task_id, log_date)')
       or (conrelid = 'public.daily_logs'::regclass and pg_get_constraintdef(oid) = 'PRIMARY KEY (student_id, log_date)')
       or (conrelid = 'public.day_goals'::regclass and pg_get_constraintdef(oid) = 'PRIMARY KEY (student_id, log_date)')
       or (conrelid = 'public.teacher_notes'::regclass and pg_get_constraintdef(oid) = 'PRIMARY KEY (id)')))
  union all
  select 11, 'stamp_completion_points: BEFORE INSERT FOR EACH ROW, асаалттай',
    coalesce((select string_agg(pg_get_triggerdef(tg.oid, true), ' ; ') from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
              where tg.tgrelid = 'public.task_completions'::regclass and p.proname = 'stamp_completion_points'), 'алга'),
    exists (select 1 from ins_trg where tbl = 'task_completions' and proname = 'stamp_completion_points'
              and (tgtype & 1) <> 0 and (tgtype & 2) <> 0 and tgenabled <> 'D')
  union all
  select 12, 'guard_balance: байгаа, INSERT үед АЖИЛЛАХГҮЙ',
    coalesce((select string_agg(pg_get_triggerdef(tg.oid, true), ' ; ') from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
              where tg.tgrelid = 'public.task_completions'::regclass and p.proname = 'guard_balance'), 'алга'),
    exists (select 1 from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
            where tg.tgrelid = 'public.task_completions'::regclass and p.proname = 'guard_balance' and not tg.tgisinternal)
    and not exists (select 1 from ins_trg where tbl = 'task_completions' and proname = 'guard_balance')
  union all
  select 13, 'INSERT trigger-үүд (зөвхөн шалгагдсан функц)',
    coalesce((select string_agg(tbl || '→' || proname, ', ' order by tbl, proname) from ins_trg), 'алга'),
    not exists (select 1 from ins_trg where not (
         (tbl = 'task_completions' and proname in ('stamp_completion_points', 'stamp_updated_by'))
      or (tbl = 'daily_logs' and proname in ('guard_daily_note', 'stamp_updated_by'))
      or (tbl = 'day_goals' and proname = 'stamp_updated_by')
      or (tbl = 'teacher_notes' and proname = 'stamp_author')))
  union all
  select 14, 'teacher_notes.kind (байвал text, 4 утга зөвшөөрнө)',
    coalesce((select c.udt_name || ' · ' || coalesce((select string_agg(pg_get_constraintdef(co.oid), ' ; ') from pg_constraint co
               where co.conrelid = 'public.teacher_notes'::regclass and co.contype = 'c' and pg_get_constraintdef(co.oid) like '%kind%'), 'check алга')
              from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'teacher_notes' and c.column_name = 'kind'),
             'багана алга — төрлийг зөвхөн текстэнд бичнэ'),
    not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'teacher_notes' and column_name = 'kind')
    or (exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'teacher_notes' and column_name = 'kind' and udt_name = 'text')
        and exists (select 1 from pg_constraint where conrelid = 'public.teacher_notes'::regclass and contype = 'c'
                      and pg_get_constraintdef(oid) ilike '%kind%observation%progress%support%recommendation%'))
  union all
  select 15, 'sample_data_rows (бүртгэлийн хүснэгт)',
    case when to_regclass('public.sample_data_rows') is null then 'алга — 2-р хэсэг үүсгэнэ'
         else 'байна · энэ batch: ' || coalesce((xpath('//v/text()', query_to_xml(
                'select count(*) as v from public.sample_data_rows where batch = ''ЖИШЭЭ-ТЕСТ-2026-11-01-07''', false, true, '')))[1]::text, '?')
              || ' мөр (0 биш бол 2-р хэсэг юу ч хийхгүй)' end,
    to_regclass('public.sample_data_rows') is null
    or exists (select 1 from pg_constraint where conrelid = to_regclass('public.sample_data_rows') and contype = 'u'
                 and pg_get_constraintdef(oid) = 'UNIQUE (table_name, row_key)')
  union all
  select 16, '2026-11-01…07 бодит мөр (байвал алгасна)',
    'биелэлт ' || (select count(*) from public.task_completions where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and log_date between date '2026-11-01' and date '2026-11-07')
    || ' · бүртгэл ' || (select count(*) from public.daily_logs where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and log_date between date '2026-11-01' and date '2026-11-07')
    || ' · зорилго ' || (select count(*) from public.day_goals where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and log_date between date '2026-11-01' and date '2026-11-07')
    || ' · багшийн тэмдэглэл ' || (select count(*) from public.teacher_notes where student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and log_date between date '2026-11-01' and date '2026-11-07'),
    true
),
preview_day as (   -- юу оруулахыг өдөр бүрээр (оноог даалгаврын одоогийн онооноос тооцож харуулна)
  select 100 + extract(day from p.dt)::int as ord,
    'Төлөвлөгөө ' || to_char(p.dt, 'MM-DD') || case when d.school then ' (хичээлтэй)' else ' (амралт)' end as item,
    'done ' || count(*) filter (where p.status = 'done') || ' · partial ' || count(*) filter (where p.status = 'partial')
    || ' · help ' || count(*) filter (where p.status = 'help') || ' · тэмдэглээгүй ' || count(*) filter (where p.status is null)
    || ' · биелэлт ' || round(100.0 * count(*) filter (where p.status = 'done') / nullif(count(*), 0)) || '%'
    || ' · оноо +' || coalesce(sum(t.points) filter (where p.status = 'done'), 0)
    || ' │ дэлгэц ' || d.screen || ' мин · хөдөлгөөн ' || d.move || ' мин · ' || to_char(d.bed, 'HH24:MI') || '→' || to_char(d.wake, 'HH24:MI')
    || ' · ' || d.mood as value,
    true as ok
  from plan p join days d on d.dt = p.dt join public.tasks t on t.id = p.task_id
  group by p.dt, d.school, d.screen, d.move, d.bed, d.wake, d.mood
),
preview_rule as (  -- даалгавар бүр ямар дүрмээр төлөвлөгдөх
  select 200 + b.rn::int as ord, 'Дүрэм · ' || b.title as item,
    b.rule || coalesce(' #' || b.bn, '') || ' │ ' ||
    (select string_agg(to_char(p.dt, 'DD') || ':' || coalesce(left(p.status, 1), '-'), ' ' order by p.dt) from plan p where p.task_id = b.id) as value,
    true as ok
  from tkb b
)
select item as "зүйл", value as "утга", ok as "ok"
from (select * from chk union all select * from preview_day union all select * from preview_rule
      union all select 99, 'Нийт: жишээ оноо (add горим)',
        '+' || coalesce((select sum(t.points) from plan p join public.tasks t on t.id = p.task_id where p.status = 'done'), 0)
        || ' → үлдэгдэл 65 + энэ', true) x
order by ord;


-- #####################################################################
-- 2-р ХЭСЭГ: ОРУУЛАХ — нэг transaction. Шалгалт унавал юу ч оруулахгүй.
-- #####################################################################
do $$
declare
  c_student_id    constant uuid := '2861914b-a63c-4a8e-9c96-2f705fe6952a';
  c_student_email constant text := 'aikoxth@gmail.com';
  c_batch         constant text := 'ЖИШЭЭ-ТЕСТ-2026-11-01-07';
  c_from          constant date := date '2026-11-01';
  c_to            constant date := date '2026-11-07';
  c_keep_date     constant date := date '2026-11-08';
  c_keep_rows     constant int  := 13;
  c_balance       constant int  := 65;
  c_tag           constant text := 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · ';

  v_teacher uuid; v_has_kind boolean; v_has_reg boolean;
  v_missing text[] := '{}'; v_item text; v_tbl text; v_col text; v_typ text; v_pred text; v_h text;
  v_keep_md5_before text; v_keep_md5_after text;
  v_fp_before text := ''; v_fp_after text := '';
  v_balance_before bigint; v_balance_after bigint; v_sample_points bigint;
  v_ins_tc int; v_ins_dl int; v_ins_dg int; v_ins_tn int := 0; v_cnt int;
  v_date date; v_kind text; v_share boolean; v_ts timestamptz; r_id uuid; r_created timestamptz;
begin
  -- =================================================================
  -- 0. Зэрэг ажиллуулалт, давхар ажиллуулалт
  -- =================================================================
  perform pg_advisory_xact_lock(hashtextextended('sample_seed:' || c_student_id::text, 0));
  -- pg_class-ийг SQL-ээр уншина (түгжээ хүлээсний дараа өөр сессийн дөнгөж үүсгэсэн хүснэгтийг ч харна)
  v_has_reg := exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                       where n.nspname = 'public' and c.relname = 'sample_data_rows' and c.relkind = 'r');
  if v_has_reg then
    if not exists (select 1 from pg_constraint co join pg_class c on c.oid = co.conrelid join pg_namespace n on n.oid = c.relnamespace
                   where n.nspname = 'public' and c.relname = 'sample_data_rows' and co.contype = 'u'
                     and pg_get_constraintdef(co.oid) = 'UNIQUE (table_name, row_key)') then
      raise exception 'public.sample_data_rows өөр бүтэцтэй байна. Юу ч оруулаагүй.';
    end if;
    execute 'select count(*) from public.sample_data_rows where batch = $1' into v_cnt using c_batch;
    if v_cnt > 0 then
      raise notice 'Тестийн өгөгдөл (%) аль хэдийн оруулсан (% мөр). Шинээр юу ч нэмээгүй.', c_batch, v_cnt;
      return;
    end if;
  end if;

  -- =================================================================
  -- 1. БҮТЭЦ: багана, төрөл, enum, CHECK, primary key
  -- =================================================================
  for v_tbl, v_col, v_typ in select * from (values
      ('task_completions', 'task_id', 'uuid'), ('task_completions', 'student_id', 'uuid'), ('task_completions', 'log_date', 'date'),
      ('task_completions', 'status', 'task_status'), ('task_completions', 'points', 'int4'),
      ('task_completions', 'created_at', 'timestamptz'), ('task_completions', 'updated_at', 'timestamptz'),
      ('daily_logs', 'student_id', 'uuid'), ('daily_logs', 'log_date', 'date'), ('daily_logs', 'note', 'text'),
      ('daily_logs', 'screen_minutes', 'int4'), ('daily_logs', 'movement_minutes', 'int4'), ('daily_logs', 'offscreen', '_text'),
      ('daily_logs', 'chore', 'text'), ('daily_logs', 'hygiene_morning', 'bool'), ('daily_logs', 'hygiene_evening', 'bool'),
      ('daily_logs', 'hygiene_reminded', 'bool'), ('daily_logs', 'bed_time', 'time'), ('daily_logs', 'wake_time', 'time'),
      ('daily_logs', 'mood', 'text'), ('daily_logs', 'sleep_note', 'text'), ('daily_logs', 'created_at', 'timestamptz'),
      ('day_goals', 'student_id', 'uuid'), ('day_goals', 'log_date', 'date'), ('day_goals', 'goal', 'text'), ('day_goals', 'created_at', 'timestamptz'),
      ('teacher_notes', 'id', 'uuid'), ('teacher_notes', 'student_id', 'uuid'), ('teacher_notes', 'author_id', 'uuid'),
      ('teacher_notes', 'log_date', 'date'), ('teacher_notes', 'body', 'text'), ('teacher_notes', 'share_with_parent', 'bool'),
      ('teacher_notes', 'created_at', 'timestamptz'),
      ('tasks', 'id', 'uuid'), ('tasks', 'student_id', 'uuid'), ('tasks', 'category', 'task_category'), ('tasks', 'sort', 'int4'),
      ('tasks', 'title', 'text'), ('tasks', 'slot', 'text'), ('tasks', 'points', 'int4'), ('tasks', 'active', 'bool'),
      ('student_profiles', 'student_id', 'uuid'), ('student_profiles', 'screen_limit_min', 'int4'),
      ('student_teacher_assignments', 'student_id', 'uuid'), ('student_teacher_assignments', 'teacher_id', 'uuid'),
      ('reward_transactions', 'student_id', 'uuid'), ('reward_transactions', 'points', 'int4')) x(t, c, ty)
  loop
    if not exists (select 1 from information_schema.columns
                   where table_schema = 'public' and table_name = v_tbl and column_name = v_col and udt_name = v_typ) then
      v_missing := v_missing || format('%s.%s:%s', v_tbl, v_col, v_typ);
    end if;
  end loop;
  if not (array['done', 'partial', 'help'] <@ coalesce((select array_agg(enumlabel::text) from pg_enum where enumtypid = to_regtype('public.task_status')), '{}')) then
    v_missing := v_missing || 'enum task_status (done, partial, help)'::text;
  end if;
  if not exists (select 1 from pg_constraint where conrelid = 'public.daily_logs'::regclass and contype = 'c'
                   and pg_get_constraintdef(oid) ilike '%mood%great%ok%tired%upset%') then
    v_missing := v_missing || 'CHECK daily_logs.mood'::text;
  end if;
  foreach v_item in array array[
      'task_completions=PRIMARY KEY (task_id, log_date)', 'daily_logs=PRIMARY KEY (student_id, log_date)',
      'day_goals=PRIMARY KEY (student_id, log_date)', 'teacher_notes=PRIMARY KEY (id)'] loop
    if not exists (select 1 from pg_constraint where conrelid = ('public.' || split_part(v_item, '=', 1))::regclass
                     and contype = 'p' and pg_get_constraintdef(oid) = split_part(v_item, '=', 2)) then
      v_missing := v_missing || v_item;
    end if;
  end loop;
  v_has_kind := exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'teacher_notes' and column_name = 'kind');
  if v_has_kind and not (
       exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'teacher_notes' and column_name = 'kind' and udt_name = 'text')
       and exists (select 1 from pg_constraint where conrelid = 'public.teacher_notes'::regclass and contype = 'c'
                     and pg_get_constraintdef(oid) ilike '%kind%observation%progress%support%recommendation%')) then
    v_missing := v_missing || 'teacher_notes.kind (text + observation/progress/support/recommendation)'::text;
  end if;

  -- =================================================================
  -- 2. TRIGGER: INSERT үеийн үйлдлийг баталгаажуулах
  -- =================================================================
  for v_tbl, v_item in
    select tg.tgrelid::regclass::text, p.proname from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
    where not tg.tgisinternal and (tg.tgtype & 4) <> 0
      and tg.tgrelid in ('public.task_completions'::regclass, 'public.daily_logs'::regclass, 'public.day_goals'::regclass, 'public.teacher_notes'::regclass)
  loop
    if not ((v_tbl = 'task_completions' and v_item in ('stamp_completion_points', 'stamp_updated_by'))
         or (v_tbl = 'daily_logs' and v_item in ('guard_daily_note', 'stamp_updated_by'))
         or (v_tbl = 'day_goals' and v_item = 'stamp_updated_by')
         or (v_tbl = 'teacher_notes' and v_item = 'stamp_author')) then
      v_missing := v_missing || format('шалгагдаагүй INSERT trigger %s→%s()', v_tbl, v_item);
    end if;
  end loop;
  if not exists (select 1 from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
                 where tg.tgrelid = 'public.task_completions'::regclass and not tg.tgisinternal and tg.tgenabled <> 'D'
                   and p.proname = 'stamp_completion_points' and (tg.tgtype & 1) <> 0 and (tg.tgtype & 2) <> 0 and (tg.tgtype & 4) <> 0) then
    v_missing := v_missing || 'stamp_completion_points BEFORE INSERT FOR EACH ROW (асаалттай)'::text;
  end if;
  if not exists (select 1 from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
                 where tg.tgrelid = 'public.task_completions'::regclass and not tg.tgisinternal and p.proname = 'guard_balance')
     or exists (select 1 from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
                where tg.tgrelid = 'public.task_completions'::regclass and not tg.tgisinternal and p.proname = 'guard_balance' and (tg.tgtype & 4) <> 0) then
    v_missing := v_missing || 'guard_balance (байх ёстой, INSERT үед ажиллахгүй)'::text;
  end if;
  if cardinality(v_missing) > 0 then
    raise exception 'Database хүлээгдэж буйгаас өөр: %. Юу ч оруулаагүй.', array_to_string(v_missing, ' | ');
  end if;

  -- =================================================================
  -- 3. АККАУНТ, ОДООГИЙН ТӨЛӨВ (зөвхөн уншина)
  -- =================================================================
  if not exists (select 1 from auth.users u join public.profiles p on p.id = u.id
                 where u.id = c_student_id and lower(u.email) = c_student_email and p.role::text = 'student') then
    raise exception 'Сурагч олдсонгүй (% / %, role = student). Юу ч оруулаагүй.', c_student_email, c_student_id;
  end if;
  if (select count(*) from public.student_teacher_assignments a join public.profiles p on p.id = a.teacher_id
      where a.student_id = c_student_id and p.role::text = 'teacher') <> 1 then
    raise exception 'Сурагч яг 1 багштай холбоотой байх ёстой. Юу ч оруулаагүй.';
  end if;
  select a.teacher_id into v_teacher from public.student_teacher_assignments a join public.profiles p on p.id = a.teacher_id
  where a.student_id = c_student_id and p.role::text = 'teacher';
  if coalesce((select screen_limit_min from public.student_profiles where student_id = c_student_id), -1) <> 90 then
    raise exception 'Дэлгэцийн хязгаар 90 биш (өгөгдлийн текст 90-д тулгуурласан). Юу ч оруулаагүй.';
  end if;
  if (select count(*) from public.tasks where student_id = c_student_id and active) < 5 then
    raise exception 'Идэвхтэй даалгавар 5-аас цөөн. Юу ч оруулаагүй.';
  end if;

  select count(*), md5(coalesce(string_agg(to_jsonb(tc)::text, '|' order by tc.task_id), ''))
    into v_cnt, v_keep_md5_before
  from public.task_completions tc where tc.student_id = c_student_id and tc.log_date = c_keep_date;
  if v_cnt <> c_keep_rows then
    raise exception '2026-11-08-нд % мөр (хүлээгдэж буй %). Юу ч оруулаагүй.', v_cnt, c_keep_rows;
  end if;
  select (select coalesce(sum(points), 0) from public.task_completions where student_id = c_student_id)
       + (select coalesce(sum(points), 0) from public.reward_transactions where student_id = c_student_id)
    into v_balance_before;
  if v_balance_before <> c_balance then
    raise exception 'Онооны үлдэгдэл % (хүлээгдэж буй %). Юу ч оруулаагүй.', v_balance_before, c_balance;
  end if;

  -- =================================================================
  -- 4. ХУРУУНЫ ХЭЭ (өмнө): бүх хүснэгтийн бүх мөр
  -- =================================================================
  for v_tbl in select table_name from information_schema.tables
               where table_schema = 'public' and table_type = 'BASE TABLE' and table_name <> 'sample_data_rows' order by 1 loop
    execute format('select coalesce(md5(string_agg(to_jsonb(x)::text, ''|'' order by to_jsonb(x)::text)), ''-'') from public.%I x', v_tbl) into v_h;
    v_fp_before := v_fp_before || v_tbl || ':' || v_h || ';';
  end loop;
  v_fp_before := v_fp_before || 'auth.users:' || (select md5(coalesce(string_agg(id::text || lower(coalesce(email, '')), '|' order by id), '')) from auth.users);

  -- =================================================================
  -- 5. Бүртгэлийн хүснэгт (байхгүй бол ШИНЭЭР үүснэ; одоо байгаа зүйлд хүрэхгүй)
  --    Энэ блок унавал хүснэгт ч үүсэхгүй (transaction).
  -- =================================================================
  if not v_has_reg then
    create table public.sample_data_rows (
      id             bigint generated always as identity primary key,
      batch          text        not null check (char_length(batch) between 1 and 80),
      student_id     uuid        not null,   -- FK тавихгүй: сурагчийн аккаунтын амьдралын мөчлөгт нөлөөлөхгүй
      table_name     text        not null check (table_name in ('task_completions', 'daily_logs', 'day_goals', 'teacher_notes')),
      row_key        jsonb       not null,
      row_created_at timestamptz not null,
      inserted_at    timestamptz not null default now(),
      unique (table_name, row_key)
    );
    alter table public.sample_data_rows enable row level security;          -- policy-гүй → клиентэд хаалттай
    revoke all on public.sample_data_rows from public, anon, authenticated; -- Supabase-ийн анхдагч эрхийг хасна
    comment on table public.sample_data_rows is 'ЖИШЭЭ / ТЕСТИЙН өгөгдлийн бүртгэл. Бодит хэрэглээний түүх биш.';
  end if;

  -- =================================================================
  -- 6. task_completions + daily_logs + day_goals — нэг statement, бүртгэлтэй хамт
  --    points-ийг бичихгүй (stamp_completion_points тавина). Бодит мөртэй давхцвал алгасна.
  -- =================================================================
  with
  -- Өдөр бүрийн өгөгдөл (бүх тоо хоорондоо уялдаатай; дэлгэцийн хязгаар 90 минут)
  --   school   : хичээлийн өдөр эсэх (11-01 ням, 11-07 бямба → false; slot='school' даалгавар тэр өдөр хийгдэхгүй)
  --   reading  : «Монгол хэл…» даалгаврын төлөв
  --   base     : бусад (дүрэмгүй) даалгавруудын төлөв, category→sort дарааллаар: d=done p=partial h=help -=тэмдэглээгүй
  days(dt, school, screen, move, offs, chore, hm, he, hr, bed, wake, mood, reading, base, note, sleep, goal) as (values
    (date '2026-11-01', false, 110, 50, array['ball', 'draw']::text[], 'Өрөөгөө цэвэрлэсэн',   true, true,  false, time '21:45', time '08:00', 'great', 'partial', '--ddddddddd-',
       'Аавтайгаа 50 минут хөлбөмбөг тоглосон. Орой хүүхэлдэйн кино удаан үзсэн.', 'Амралтын өдөр, 08:00-д сэрсэн.', 'Гадаа 30-аас дээш минут хөдлөх'),
    (date '2026-11-02', true,   60, 35, array['draw']::text[],         'Аяга угаасан',         true, true,  false, time '21:15', time '07:00', 'great', 'done',    'dddddddddddd',
       'Бүх даалгавраа хийлээ. Бөмбөгтэй дасгал хамгийн хөгжилтэй байсан.', 'Эрт унтаад сэргэг сэрсэн.', 'Бүх даалгавраа дуусгах'),
    (date '2026-11-03', true,  140, 10, array[]::text[],               '',                     true, false, true,  time '22:40', time '07:20', 'tired', 'help',    'ddhd-pdddp--',
       'Монгол хэлний даалгавар хэцүү байсан, урт үг уншихад тусламж хэрэгтэй. Орой утсаар тоглоод оройтож унтсан.', 'Оройтож унтсан, өглөө ядарсан.', 'Монгол хэлний 10 минутын уншлага хийх'),
    (date '2026-11-04', true,   85, 25, array['clay']::text[],         'Хувцсаа эвхсэн',       true, true,  true,  time '21:40', time '07:00', 'ok',    'partial', 'ddpdd-ddddd-',
       'Уншлагын эхний хэсгийг өөрөө, үлдсэнийг ээжтэйгээ уншсан. Шавраар жижиг бөмбөг хийсэн.', 'Унтахын өмнө ном уншсан.', 'Уншлагыг 5 минутаар хоёр хувааж хийх'),
    (date '2026-11-05', true,   75, 30, array['draw', 'geo']::text[],  'Ширээ зассан',         true, true,  false, time '21:30', time '07:00', 'ok',    'done',    'dddddddddddp',
       'Монгол хэлний уншлагаа хоёр хувааж бие даан дуусгалаа. Газрын зургаас Ховд аймгийг олсон.', 'Хэвийн унтсан.', 'Уншлагаа бие даан дуусгах'),
    (date '2026-11-06', true,   70, 45, array['ball', 'geo']::text[],  'Гэр цэвэрлэхэд тусалсан', true, true, false, time '21:50', time '06:55', 'great', 'done',    'dddddddddddd',
       'Хаалгачийн дасгал 45 минут хийсэн. Дэлгэц хязгаартаа багтсан.', 'Сайн унтсан.', 'Дэлгэцийг 90 минутаас хэтрүүлэхгүй'),
    (date '2026-11-07', false, 100, 60, array['ball', 'clay']::text[], 'Цүнхээ бэлдсэн',       true, true,  false, time '22:00', time '08:30', 'great', 'done',    '--dddddddpdd',
       'Ангийн найзтайгаа 60 минут бөмбөг тоглосон. Шавраар бөмбөг хийсэн.', 'Амралтын өдөр, 08:30-д сэрсэн.', 'Шавраар нэг бүтээл хийх')
  ),
  -- Сурагчийн идэвхтэй даалгавар бүрийг гарчгаар нь дүрэмд хамааруулна (даалгаврыг өөрчлөхгүй, зөвхөн уншина).
  -- Үгийн эхний үсгийг орхисон (том/жижиг үсгээс хамаарахгүй).
  tk as (
    select t.id, t.category, t.sort, t.title, t.slot,
      row_number() over (order by t.category, t.sort, t.id) as rn,
      case when t.title like '%элгэцгүй%'                                                   then 'offscreen'
           when t.title like '%элгэц%'                                                      then 'screen'
           when t.title like '%асгал%' or t.title like '%лхалт%' or t.title like '%өдөлгөөн%' then 'move'
           when t.title like '%онгол хэл%'                                                  then 'reading'
           when t.title like '%ройн ариун%'                                                 then 'evening'
           else 'base' end as rule
    from public.tasks t
    where t.student_id = '2861914b-a63c-4a8e-9c96-2f705fe6952a' and t.active
  ),
  tkb as (
    select tk.*, case when tk.rule = 'base'
                      then row_number() over (partition by tk.rule = 'base' order by tk.category, tk.sort, tk.id) end as bn
    from tk
  ),
  plan as (
    select d.dt, b.id as task_id, b.rn, b.title, b.rule,
      case
        when b.slot = 'school' and not d.school then null                              -- амралтын өдөр хичээлгүй
        when b.rule = 'offscreen' then case when cardinality(d.offs) > 0 then 'done' end
        when b.rule = 'screen'    then case when d.screen <= 90 then 'done' when d.screen <= 120 then 'partial' else 'help' end
        when b.rule = 'move'      then case when d.move >= 20 then 'done' when d.move > 0 then 'partial' end
        when b.rule = 'reading'   then d.reading
        when b.rule = 'evening'   then case when d.he then 'done' else 'partial' end
        else case substr(d.base, b.bn::int, 1) when 'p' then 'partial' when 'h' then 'help' when '-' then null else 'done' end
      end as status
    from days d cross join tkb b
  ),
  ins_tc as (
    insert into public.task_completions (task_id, student_id, log_date, status, created_at)
    select p.task_id, c_student_id, p.dt, p.status::public.task_status,
           (p.dt + time '18:00' + make_interval(mins => p.rn::int * 3)) at time zone 'Asia/Ulaanbaatar'
    from plan p where p.status is not null
    on conflict (task_id, log_date) do nothing
    returning task_id, log_date, created_at
  ),
  ins_dl as (
    insert into public.daily_logs (student_id, log_date, note, screen_minutes, movement_minutes, offscreen, chore,
      hygiene_morning, hygiene_evening, hygiene_reminded, bed_time, wake_time, mood, sleep_note, created_at)
    select c_student_id, d.dt, c_tag || d.note, d.screen, d.move, d.offs, d.chore, d.hm, d.he, d.hr, d.bed, d.wake, d.mood,
           c_tag || d.sleep, (d.dt + time '20:30') at time zone 'Asia/Ulaanbaatar'
    from days d
    on conflict (student_id, log_date) do nothing
    returning student_id, log_date, created_at
  ),
  ins_dg as (
    insert into public.day_goals (student_id, log_date, goal, created_at)
    select c_student_id, d.dt, c_tag || d.goal, (d.dt + time '07:30') at time zone 'Asia/Ulaanbaatar'
    from days d
    on conflict (student_id, log_date) do nothing
    returning student_id, log_date, created_at
  )
  insert into public.sample_data_rows (batch, student_id, table_name, row_key, row_created_at)
  select c_batch, c_student_id, 'task_completions', jsonb_build_object('task_id', task_id, 'log_date', log_date), created_at from ins_tc
  union all
  select c_batch, c_student_id, 'daily_logs', jsonb_build_object('student_id', student_id, 'log_date', log_date), created_at from ins_dl
  union all
  select c_batch, c_student_id, 'day_goals', jsonb_build_object('student_id', student_id, 'log_date', log_date), created_at from ins_dg;

  select count(*) filter (where table_name = 'task_completions'), count(*) filter (where table_name = 'daily_logs'),
         count(*) filter (where table_name = 'day_goals')
    into v_ins_tc, v_ins_dl, v_ins_dg
  from public.sample_data_rows where batch = c_batch;

  -- =================================================================
  -- 7. teacher_notes — зөвхөн хичээлийн өдрүүдэд (11-02 … 11-06), багшийн нэрээр
  -- =================================================================
  for v_date, v_kind, v_share, v_item in select * from (values
    (date '2026-11-02', 'progress',       true,  'Ахиц: Бүх даалгавраа биелүүлсэн. Хөдөлгөөн 35 минут, дэлгэц 60 минут — хязгаартаа багтсан.'),
    (date '2026-11-03', 'support',        true,  'Анхаарах: Монгол хэлний уншлагад тусламж хэрэгтэй байлаа. Дэлгэц 140 минут (хязгаар 90), 22:40-д унтсан.'),
    (date '2026-11-03', 'observation',    false, 'Ажиглалт: Анги дээр ядарсан харагдсан. Нойрны цагийг эцэг эхтэй ярилцах.'),
    (date '2026-11-03', 'recommendation', true,  'Зөвлөмж (маргааш): Уншлагыг 5 минутаар хоёр хувааж хийх. Унтахаас 1 цагийн өмнө дэлгэцээ унтраах.'),
    (date '2026-11-04', 'observation',    true,  'Ажиглалт: Өчигдрөөс сайжирсан. Уншлагыг хэсэгчлэн хийсэн, дэлгэц 85 минут — хязгаартаа.'),
    (date '2026-11-05', 'progress',       true,  'Ахиц: Уншлагаа хоёр хувааж бие даан дуусгасан. Өчигдрийн зөвлөмжийг сайн хэрэгжүүлсэн.'),
    (date '2026-11-06', 'progress',       true,  'Ахиц: 7 хоногийн хамгийн сайн өдөр — бүх даалгавар, хөдөлгөөн 45 минут.'),
    (date '2026-11-06', 'recommendation', true,  'Зөвлөмж (амралтын өдөр): Дэлгэцийг 90 минутаас хэтрүүлэхгүй, гадаа 30-аас дээш минут хөдлөх.')
  ) n(dt, kind, share, body)
  loop
    v_ts := (v_date + time '15:30' + make_interval(mins => v_ins_tn)) at time zone 'Asia/Ulaanbaatar';
    if v_has_kind then
      execute 'insert into public.teacher_notes (student_id, author_id, log_date, body, share_with_parent, kind, created_at)
               values ($1, $2, $3, $4, $5, $6, $7) returning id, created_at'
        into r_id, r_created using c_student_id, v_teacher, v_date, c_tag || v_item, v_share, v_kind, v_ts;
    else
      insert into public.teacher_notes (student_id, author_id, log_date, body, share_with_parent, created_at)
      values (c_student_id, v_teacher, v_date, c_tag || v_item, v_share, v_ts)
      returning id, created_at into r_id, r_created;
    end if;
    insert into public.sample_data_rows (batch, student_id, table_name, row_key, row_created_at)
    values (c_batch, c_student_id, 'teacher_notes', jsonb_build_object('id', r_id), r_created);
    v_ins_tn := v_ins_tn + 1;
  end loop;

  -- =================================================================
  -- 8. БАТАЛГААЖУУЛАЛТ — аль нэг нь зөрвөл БҮГДИЙГ буцаана
  -- =================================================================
  -- 8а. 2026-11-08-ны 13 мөр яг хэвээр
  select md5(coalesce(string_agg(to_jsonb(tc)::text, '|' order by tc.task_id), '')) into v_keep_md5_after
  from public.task_completions tc where tc.student_id = c_student_id and tc.log_date = c_keep_date;
  if v_keep_md5_after <> v_keep_md5_before then raise exception '2026-11-08-ны мөр өөрчлөгдөх гэж байсан. Бүгдийг буцаалаа.'; end if;

  -- 8б. stamp_completion_points INSERT үед: done → даалгаврын оноо, бусад → 0
  if exists (select 1 from public.task_completions tc
             join public.sample_data_rows r on r.batch = c_batch and r.table_name = 'task_completions'
              and r.row_key = jsonb_build_object('task_id', tc.task_id, 'log_date', tc.log_date)
             join public.tasks t on t.id = tc.task_id
             where tc.points <> case when tc.status::text = 'done' then t.points else 0 end) then
    raise exception 'Жишээ мөрийн оноо trigger-ийн дүрэмтэй таарахгүй. Бүгдийг буцаалаа.';
  end if;

  -- 8в. Бусад INSERT trigger утгыг өөрчлөөгүй (guard_daily_note, stamp_author)
  if exists (select 1 from public.daily_logs l join public.sample_data_rows r on r.batch = c_batch and r.table_name = 'daily_logs'
               and r.row_key = jsonb_build_object('student_id', l.student_id, 'log_date', l.log_date)
             where l.note not like 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · %')
     or exists (select 1 from public.teacher_notes n join public.sample_data_rows r on r.batch = c_batch and r.table_name = 'teacher_notes'
               and r.row_key = jsonb_build_object('id', n.id)
             where n.author_id <> v_teacher or n.body not like 'ЖИШЭЭ ӨГӨГДӨЛ (тест) · %') then
    raise exception 'Trigger жишээ мөрийн утгыг өөрчилсөн. Бүгдийг буцаалаа.';
  end if;

  -- 8г. Онооны үлдэгдэл = 65 + жишээ оноо (ADD горим)
  select coalesce(sum(tc.points), 0) into v_sample_points
  from public.task_completions tc join public.sample_data_rows r on r.batch = c_batch and r.table_name = 'task_completions'
   and r.row_key = jsonb_build_object('task_id', tc.task_id, 'log_date', tc.log_date);
  select (select coalesce(sum(points), 0) from public.task_completions where student_id = c_student_id)
       + (select coalesce(sum(points), 0) from public.reward_transactions where student_id = c_student_id)
    into v_balance_after;
  if v_balance_after <> c_balance + v_sample_points then
    raise exception 'Онооны үлдэгдэл % ≠ 65 + %. Бүгдийг буцаалаа.', v_balance_after, v_sample_points;
  end if;

  -- 8д. Жишээ мөрөөс бусад бүх мөр яг хэвээр (багш, сурагч, demo.bat, даалгавар, шагнал, хуваарь, тохиргоо…)
  for v_tbl in select table_name from information_schema.tables
               where table_schema = 'public' and table_type = 'BASE TABLE' and table_name <> 'sample_data_rows' order by 1 loop
    v_pred := case v_tbl
      when 'task_completions' then 'jsonb_build_object(''task_id'', x.task_id, ''log_date'', x.log_date)'
      when 'daily_logs'       then 'jsonb_build_object(''student_id'', x.student_id, ''log_date'', x.log_date)'
      when 'day_goals'        then 'jsonb_build_object(''student_id'', x.student_id, ''log_date'', x.log_date)'
      when 'teacher_notes'    then 'jsonb_build_object(''id'', x.id)'
      else null end;
    if v_pred is null then
      execute format('select coalesce(md5(string_agg(to_jsonb(x)::text, ''|'' order by to_jsonb(x)::text)), ''-'') from public.%I x', v_tbl) into v_h;
    else
      execute format('select coalesce(md5(string_agg(to_jsonb(x)::text, ''|'' order by to_jsonb(x)::text)), ''-'') from public.%I x
                      where not exists (select 1 from public.sample_data_rows r where r.batch = $1 and r.table_name = %L and r.row_key = %s)',
                     v_tbl, v_tbl, v_pred) using c_batch into v_h;
    end if;
    v_fp_after := v_fp_after || v_tbl || ':' || v_h || ';';
  end loop;
  v_fp_after := v_fp_after || 'auth.users:' || (select md5(coalesce(string_agg(id::text || lower(coalesce(email, '')), '|' order by id), '')) from auth.users);
  if v_fp_after <> v_fp_before then
    raise exception 'Жишээ мөрөөс бусад өгөгдөл өөрчлөгдөх гэж байсан. Бүгдийг буцаалаа.';
  end if;

  raise notice 'ЖИШЭЭ ӨГӨГДӨЛ (тест) %: биелэлт %, бүртгэл %, зорилго %, багшийн тэмдэглэл %. Оноо % → % (+%). 2026-11-08-ны 13 мөр хэвээр.',
    c_batch, v_ins_tc, v_ins_dl, v_ins_dg, v_ins_tn, v_balance_before, v_balance_after, v_sample_points;
end $$;
