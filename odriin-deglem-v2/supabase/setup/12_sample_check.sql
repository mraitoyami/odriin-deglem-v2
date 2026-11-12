-- =====================================================================
-- 12. ШАЛГАХ, 2-р шат (зөвхөн уншина)
-- Өдрийн дэглэм · 51 дүгээр сургууль
--
-- Энэ файл бол ГАНЦ SELECT. Ямар ч INSERT / UPDATE / DELETE / CREATE / ALTER / DROP,
-- GRANT / REVOKE, функц дуудаж өгөгдөл өөрчлөх үйлдэл агуулаагүй.
-- Зөвхөн системийн metadata (pg_catalog, information_schema) болон хүснэгтийн мөрийг уншина.
-- Хэрэглэгчийн (public schema-гийн) нэг ч функцийг ДУУДАХГҮЙ — функцийн бүтэн текстийг
-- зөвхөн pg_get_functiondef()-ээр уншина. Оноог task_completions, reward_transactions-ээс
-- шууд SELECT-ээр тооцно. Ашигласан бүх функц PostgreSQL-ийн өөрийн (built-in) унших функц.
-- query_to_xml(...) доторх текст нь зөвхөн энгийн SELECT / COUNT бөгөөд байхгүй байж болох
-- хүснэгт (demo_students, auth.identities, auth.audit_log_entries)-ээс болж алдаа гаргахгүйн тулд хэрэглэсэн.
-- demo.bat@students.51.local аккаунтыг зөвхөн уншина; устгахгүй, өөрчлөхгүй.
--
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run.
-- Үр дүн: нэг хүснэгт (№ · хэсэг · зүйл · утга). «Export → CSV»-ээр бүтнээр нь татаж илгээнэ үү.
-- Функцийн definition урт тул нэг нүдэнд олон мөр текст байна — CSV-д бүтнээрээ орно.
-- =====================================================================
with
c as (
  select 'demo.bat@students.51.local'::text as demo_email,
         date '2026-11-08'                  as check_date,
         (now() at time zone 'Asia/Ulaanbaatar')::date as today
),
-- Бодит сурагч: role = student, demo и-мэйл биш
real_student as (
  select p.id
  from public.profiles p
  left join auth.users u on u.id = p.id
  where p.role::text = 'student' and lower(coalesce(u.email, '')) <> (select demo_email from c)
),
demo_user as (
  select u.id from auth.users u where lower(u.email) = (select demo_email from c)
),
-- Шалгах функцуудын нэр
fn(name, grp) as (values
  ('stamp_completion_points', '1'), ('guard_balance', '1'), ('stamp_updated_by', '1'), ('set_updated_at', '1'),
  ('points_raw', '2'), ('points_summary', '2'), ('adjust_points', '2'),
  ('redeem_reward', '3'), ('lock_student_points', '3'),
  ('guard_daily_note', '4'), ('stamp_author', '4'), ('editable_day', '4'), ('today_ub', '4')
),
rows as (

  -- =================================================================
  -- 0. Ерөнхий
  -- =================================================================
  select 0 as ord, '0. Ерөнхий' as section, 'Өнөөдөр (Улаанбаатар)' as item, (select today::text from c) as value
  union all
  select 0, '0. Ерөнхий', 'Сурагчид (role = student)',
    (select string_agg(p.id::text || ' · ' || coalesce(u.email, '?') || ' · ' || coalesce(nullif(p.full_name, ''), '—'), ' | ')
     from public.profiles p left join auth.users u on u.id = p.id where p.role::text = 'student')
  union all
  select 0, '0. Ерөнхий', 'Бодит сурагч гэж үзсэн UID', (select string_agg(id::text, ', ') from real_student)

  -- =================================================================
  -- 1. task_completions: бүх trigger + функцийн бүтэн definition
  -- =================================================================
  union all
  select 10, '1. task_completions trigger', tg.tgname,
    pg_get_triggerdef(tg.oid, true) || case when tg.tgenabled = 'D' then '   [УНТРААЛТТАЙ]' else '' end
  from pg_trigger tg
  where tg.tgrelid = 'public.task_completions'::regclass and not tg.tgisinternal
  union all
  select 11, '1. Функц (task_completions)', p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_proc p join fn on fn.name = p.proname and fn.grp = '1'
  where p.pronamespace = 'public'::regnamespace
  union all
  select 12, '1. Функц (task_completions trigger-ийн бусад)', p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_trigger tg join pg_proc p on p.oid = tg.tgfoid
  where tg.tgrelid = 'public.task_completions'::regclass and not tg.tgisinternal
    and p.proname not in (select name from fn)

  -- =================================================================
  -- 2. Оноо: reward_transactions + points_raw, points_summary, adjust_points
  -- =================================================================
  union all
  select 20, '2. reward_transactions trigger', coalesce(tg.tgname, '—'), coalesce(pg_get_triggerdef(tg.oid, true), 'trigger алга')
  from (select 1) one
  left join pg_trigger tg on tg.tgrelid = 'public.reward_transactions'::regclass and not tg.tgisinternal
  union all
  select 21, '2. reward_transactions constraint', co.conname || ' (' || co.contype::text || ')', pg_get_constraintdef(co.oid)
  from pg_constraint co where co.conrelid = 'public.reward_transactions'::regclass
  union all
  select 22, '2. Функц (оноо)', p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_proc p join fn on fn.name = p.proname and fn.grp = '2'
  where p.pronamespace = 'public'::regnamespace
  union all
  select 23, '2. reward_transactions/task_completions-д хандсан бусад функц', p.oid::regprocedure::text,
    'security definer: ' || p.prosecdef || ' · volatility: ' || p.provolatile::text
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and (p.prosrc ilike '%reward_transactions%' or p.prosrc ilike '%task_completions%')
    and p.proname not in (select name from fn)
  union all
  select 24, '2. Оноо тооцох view', v.table_name, v.view_definition
  from information_schema.views v
  where v.table_schema = 'public' and (v.view_definition ilike '%reward_transactions%' or v.view_definition ilike '%task_completions%')

  -- =================================================================
  -- 3. redeem_reward, lock_student_points
  -- =================================================================
  union all
  select 30, '3. Функц (шагнал, түгжээ)', p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_proc p join fn on fn.name = p.proname and fn.grp = '3'
  where p.pronamespace = 'public'::regnamespace
  union all
  select 31, '3. Функцийн EXECUTE эрх', p.oid::regprocedure::text,
    'anon: ' || has_function_privilege('anon', p.oid, 'execute')
    || ' · authenticated: ' || has_function_privilege('authenticated', p.oid, 'execute')
    || ' · security definer: ' || p.prosecdef
  from pg_proc p join fn on fn.name = p.proname
  where p.pronamespace = 'public'::regnamespace

  -- =================================================================
  -- 4. daily_logs, day_goals, teacher_notes: trigger + функц
  -- =================================================================
  union all
  select 40, '4. Trigger', tg.tgrelid::regclass::text || ' · ' || tg.tgname,
    pg_get_triggerdef(tg.oid, true) || case when tg.tgenabled = 'D' then '   [УНТРААЛТТАЙ]' else '' end
  from pg_trigger tg
  where tg.tgrelid in ('public.daily_logs'::regclass, 'public.day_goals'::regclass, 'public.teacher_notes'::regclass)
    and not tg.tgisinternal
  union all
  select 41, '4. Функц (бүртгэл, зорилго, тэмдэглэл)', p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and (p.proname in (select name from fn where grp = '4')
         or p.oid in (select tg.tgfoid from pg_trigger tg
                      where tg.tgrelid in ('public.daily_logs'::regclass, 'public.day_goals'::regclass, 'public.teacher_notes'::regclass)
                        and not tg.tgisinternal))
    and p.proname not in (select name from fn where grp in ('1', '2', '3'))
  union all
  select 42, '4. Constraint', co.conrelid::regclass::text || ' · ' || co.conname || ' (' || co.contype::text || ')', pg_get_constraintdef(co.oid)
  from pg_constraint co
  where co.conrelid in ('public.daily_logs'::regclass, 'public.day_goals'::regclass, 'public.teacher_notes'::regclass)
  union all
  select 43, '4. Баганын анхдагч утга', cl.table_name || '.' || cl.column_name, cl.column_default
  from information_schema.columns cl
  where cl.table_schema = 'public' and cl.table_name in ('daily_logs', 'day_goals', 'teacher_notes', 'task_completions', 'reward_transactions')
    and cl.column_default is not null

  -- =================================================================
  -- 5. task_completions: бүх constraint, index, policy, баганын эрх
  -- =================================================================
  union all
  select 50, '5. task_completions constraint', co.conname || ' (' ||
    case co.contype when 'p' then 'primary key' when 'f' then 'foreign key' when 'u' then 'unique' when 'c' then 'check' else co.contype::text end || ')',
    pg_get_constraintdef(co.oid)
    || case when co.contype = 'f' then ' · on delete: ' || co.confdeltype::text || ' · on update: ' || co.confupdtype::text else '' end
  from pg_constraint co where co.conrelid = 'public.task_completions'::regclass
  union all
  select 51, '5. task_completions-ийг заасан FK', co.conrelid::regclass::text || ' · ' || co.conname, pg_get_constraintdef(co.oid)
  from pg_constraint co where co.confrelid = 'public.task_completions'::regclass
  union all
  select 52, '5. task_completions index', i.indexname, i.indexdef
  from pg_indexes i where i.schemaname = 'public' and i.tablename = 'task_completions'
  union all
  select 53, '5. task_completions policy', pol.policyname || ' (' || pol.cmd || ')',
    'using: ' || coalesce(pol.qual, '—') || ' · with check: ' || coalesce(pol.with_check, '—')
  from pg_policies pol where pol.schemaname = 'public' and pol.tablename = 'task_completions'
  union all
  select 54, '5. task_completions баганын эрх (authenticated)', cp.privilege_type, string_agg(cp.column_name, ', ' order by cp.column_name)
  from information_schema.column_privileges cp
  where cp.table_schema = 'public' and cp.table_name = 'task_completions' and cp.grantee = 'authenticated'
  group by cp.privilege_type

  -- =================================================================
  -- 6. 2026-11-08-ны биелэлт: одоогийн төлөв (хөндөгдөхгүйг дараа нь тулгах суурь)
  -- =================================================================
  union all
  select 60, '6. 2026-11-08 · тоо, оноо', s.id::text,
    count(tc.*) || ' мөр · done ' || count(*) filter (where tc.status::text = 'done')
    || ' · partial ' || count(*) filter (where tc.status::text = 'partial')
    || ' · help ' || count(*) filter (where tc.status::text = 'help')
    || ' · онооны нийлбэр ' || coalesce(sum(tc.points), 0)
  from real_student s
  left join public.task_completions tc on tc.student_id = s.id and tc.log_date = (select check_date from c)
  group by s.id
  union all
  select 61, '6. 2026-11-08 · хурууны хээ (md5)', s.id::text,
    coalesce(md5(string_agg(to_jsonb(tc)::text, '|' order by tc.task_id)), 'мөр алга')
  from real_student s
  left join public.task_completions tc on tc.student_id = s.id and tc.log_date = (select check_date from c)
  group by s.id
  union all
  select 62, '6. 2026-11-08 · мөр бүр', t.category::text || '/' || t.sort || ' ' || t.title,
    tc.status::text || ' · ' || tc.points || ' оноо · task_id ' || tc.task_id
    || ' · үүссэн ' || to_char(tc.created_at at time zone 'Asia/Ulaanbaatar', 'HH24:MI:SS')
    || ' · шинэчилсэн ' || to_char(tc.updated_at at time zone 'Asia/Ulaanbaatar', 'HH24:MI:SS')
    || ' · updated_by ' || coalesce(tc.updated_by::text, '—')
  from real_student s
  join public.task_completions tc on tc.student_id = s.id and tc.log_date = (select check_date from c)
  join public.tasks t on t.id = tc.task_id
  union all
  -- Жишээ өгөгдлийг ЗӨВХӨН 2026-11-01 … 2026-11-07-д оруулна. Тэр өдрүүдэд бодит мөр байгаа эсэх:
  select 63, '6. Жишээ оруулах өдрүүд (11-01…11-07)', s.id::text,
    'биелэлт ' || (select count(*) from public.task_completions x where x.student_id = s.id and x.log_date between date '2026-11-01' and date '2026-11-07')
    || ' · бүртгэл ' || (select count(*) from public.daily_logs x where x.student_id = s.id and x.log_date between date '2026-11-01' and date '2026-11-07')
    || ' · зорилго ' || (select count(*) from public.day_goals x where x.student_id = s.id and x.log_date between date '2026-11-01' and date '2026-11-07')
    || ' · багшийн тэмдэглэл ' || (select count(*) from public.teacher_notes x where x.student_id = s.id and x.log_date between date '2026-11-01' and date '2026-11-07')
    || ' · 11-08-аас хойшх биелэлт ' || (select count(*) from public.task_completions x where x.student_id = s.id and x.log_date >= date '2026-11-08')
  from real_student s
  union all
  -- Давхцах боломжгүйг баталгаажуулах: PK нь (task_id, log_date) тул 11-01…11-07-ийн мөр 11-08-ын мөртэй хэзээ ч давхцахгүй
  select 64, '6. Давхцал', 'task_completions primary key',
    (select string_agg(pg_get_constraintdef(co.oid), ', ') from pg_constraint co
     where co.conrelid = 'public.task_completions'::regclass and co.contype = 'p')
  union all
  select 65, '6. Оноо (зөвхөн хүснэгтээс SELECT)', s.id::text,
    'биелэлтийн нийлбэр: ' || (select coalesce(sum(x.points), 0) from public.task_completions x where x.student_id = s.id)
    || ' · гүйлгээний нийлбэр: ' || (select coalesce(sum(x.points), 0) from public.reward_transactions x where x.student_id = s.id)
    || ' · үлдэгдэл (нийлбэр): ' || ((select coalesce(sum(x.points), 0) from public.task_completions x where x.student_id = s.id)
                                     + (select coalesce(sum(x.points), 0) from public.reward_transactions x where x.student_id = s.id))
  from real_student s
  union all
  -- points_raw-ийг ДУУДАХГҮЙ: зөвхөн definition-ийг уншина (дээрх нийлбэрийг энэ томьёотой тулгахад)
  select 66, '6. points_raw definition (дуудахгүй)', p.oid::regprocedure::text, pg_get_functiondef(p.oid)
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.proname = 'points_raw'

  -- =================================================================
  -- 7. demo.bat@students.51.local — зөвхөн уншина, устгахгүй
  -- =================================================================
  union all
  select 70, '7. demo.bat · auth.users', coalesce((select id::text from demo_user), 'АККАУНТ АЛГА'),
    (select 'үүссэн: ' || coalesce(to_char((j ->> 'created_at')::timestamptz at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI'), '—')
            || ' · баталгаажсан: ' || coalesce(to_char((j ->> 'email_confirmed_at')::timestamptz at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI'), '—')
            || ' · урилга: ' || coalesce(to_char((j ->> 'invited_at')::timestamptz at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI'), '—')
            || ' · сүүлд нэвтэрсэн: ' || coalesce(to_char((j ->> 'last_sign_in_at')::timestamptz at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI'), 'хэзээ ч')
            || ' · provider: ' || coalesce(j -> 'raw_app_meta_data' ->> 'provider', '—')
            || ' · user metadata: ' || coalesce((j -> 'raw_user_meta_data')::text, '—')
     from (select to_jsonb(u) j from auth.users u where u.id = (select id from demo_user)) x)
  union all
  select 71, '7. demo.bat · profiles', coalesce((select id::text from demo_user), '—'),
    coalesce((select 'role: ' || coalesce(p.role::text, '(хоосон)') || ' · нэр: ' || coalesce(nullif(p.full_name, ''), '—')
                     || ' · profile үүссэн: ' || to_char(p.created_at at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI')
                     || ' · шинэчилсэн: ' || to_char(p.updated_at at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI')
              from public.profiles p where p.id = (select id from demo_user)), 'profile мөр алга')
  union all
  select 72, '7. demo.bat · demo_students', coalesce((select id::text from demo_user), '—'),
    case when to_regclass('public.demo_students') is null then 'demo_students хүснэгт алга (08 ажиллаагүй)'
         when not exists (select 1 from demo_user) then '—'
         else coalesce((xpath('//v/text()', query_to_xml(format(
                'select coalesce(string_agg(''тэмдэглэгдсэн: '' || created_at::text, '', ''), ''тэмдэглэгдээгүй'') as v from public.demo_students where student_id = %L::uuid',
                (select id from demo_user)), false, true, '')))[1]::text, '?') end
  union all
  -- public schema-гийн БҮХ хүснэгтийн БҮХ uuid баганаас demo.bat-ийн UID-г хайна
  select 73, '7. demo.bat · холбогдсон мөр', col.table_name || '.' || col.column_name,
    (xpath('//v/text()', query_to_xml(format('select count(*) as v from public.%I where %I = %L::uuid',
       col.table_name, col.column_name, (select id from demo_user)), false, true, '')))[1]::text || ' мөр'
  from information_schema.columns col
  join information_schema.tables t on t.table_schema = col.table_schema and t.table_name = col.table_name and t.table_type = 'BASE TABLE'
  where col.table_schema = 'public' and col.data_type = 'uuid' and exists (select 1 from demo_user)
  union all
  select 74, '7. demo.bat · auth.identities', coalesce((select id::text from demo_user), '—'),
    case when to_regclass('auth.identities') is null or not exists (select 1 from demo_user) then '—'
         else coalesce((xpath('//v/text()', query_to_xml(format(
                'select string_agg(provider || '' · үүссэн '' || created_at::text, '' | '') as v from auth.identities where user_id = %L::uuid',
                (select id from demo_user)), false, true, '')))[1]::text, 'identity алга') end
  union all
  -- Хэрхэн үүссэн: Supabase-ийн audit log (байвал). Нууц мэдээлэл биш — зөвхөн үйлдэл, огноо, хэн хийсэн.
  select 75, '7. demo.bat · audit log', 'auth.audit_log_entries',
    case when to_regclass('auth.audit_log_entries') is null then 'audit log хүснэгт алга'
         else coalesce((xpath('//v/text()', query_to_xml(format(
                'select string_agg(to_char(created_at at time zone ''Asia/Ulaanbaatar'', ''YYYY-MM-DD HH24:MI'') || '' · '' || coalesce(payload ->> ''action'', ''?'')
                         || '' · хийсэн: '' || coalesce(payload ->> ''actor_username'', payload ->> ''actor_id'', ''?''), '' | '' order by created_at) as v
                 from auth.audit_log_entries where payload::text ilike %L', '%' || (select demo_email from c) || '%'), false, true, '')))[1]::text,
                'бичлэг алга') end
)
select ord as "№", section as "хэсэг", item as "зүйл", value as "утга"
from rows
order by ord, item;
