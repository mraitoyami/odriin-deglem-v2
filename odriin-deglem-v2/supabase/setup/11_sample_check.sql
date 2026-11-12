-- =====================================================================
-- 11. ШАЛГАХ (зөвхөн уншина) — одоогийн сурагчид 7 хоногийн жишээ өгөгдөл оруулахын өмнө
-- Өдрийн дэглэм · 51 дүгээр сургууль
--
-- Энэ файл ЮУ Ч ӨӨРЧЛӨХГҮЙ: insert / update / delete / create / alter / drop агуулаагүй.
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run.
-- Үр дүн нь нэг хүснэгт (хэсэг · зүйл · утга). Бүх мөрийг хуулж (эсвэл CSV татаж) илгээнэ үү.
--
-- Нэмэлт объект (demo_students, sample_rows, kind, demo_mode, функцууд) байхгүй бол «БАЙХГҮЙ» гэж харуулна.
-- Үндсэн хүснэгт (profiles, tasks г.м.) огт байхгүй бол алдаа гарна — энэ нь өөрөө шалгалтын хариу.
-- =====================================================================
with
req(tbl) as (values
  ('profiles'), ('student_profiles'), ('student_teacher_assignments'), ('parent_student_assignments'),
  ('tasks'), ('task_completions'), ('daily_logs'), ('schedule_items'), ('day_goals'),
  ('teacher_notes'), ('rewards'), ('reward_transactions'), ('user_settings')),
d as (select (now() at time zone 'Asia/Ulaanbaatar')::date as today),
stu as (select p.id from public.profiles p where p.role::text = 'student'),
-- Хүснэгт байгаа эсэхээс үл хамааран аюулгүй тоолох/жагсаах туслах:
-- query_to_xml нь SQL-ийг текстээр авч ажиллуулдаг тул байхгүй хүснэгт энд parse алдаа үүсгэхгүй.
rows as (

  -- ---------- A. Database ----------
  select 10 as ord, 'A. Database' as section, 'PostgreSQL хувилбар' as item, current_setting('server_version') as value
  union all
  select 11, 'A. Database', 'Өнөөдөр (Улаанбаатар)', (select today::text from d)
  union all
  select 12, 'A. Database', 'today_ub() функц', case when to_regprocedure('public.today_ub()') is null then 'БАЙХГҮЙ' else 'байна' end

  -- ---------- B. Хүснэгт, RLS, баганууд ----------
  union all
  select 20, 'B. Хүснэгт', r.tbl,
    case when to_regclass('public.' || r.tbl) is null then 'БАЙХГҮЙ'
         else 'байна · RLS ' || (select case when c.relrowsecurity then 'асаалттай' else 'УНТРААЛТТАЙ' end from pg_class c where c.oid = ('public.' || r.tbl)::regclass)
              || ' · policy ' || (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = r.tbl)
    end
  from req r
  union all
  select 21, 'B. Багана', c.table_name,
    string_agg(c.column_name || ':' || case when c.data_type = 'USER-DEFINED' then c.udt_name else c.data_type end
               || case when c.is_nullable = 'NO' then '!' else '' end, ', ' order by c.ordinal_position)
  from information_schema.columns c
  where c.table_schema = 'public' and c.table_name in (select tbl from req)
  group by c.table_name
  union all
  select 22, 'B. Бусад хүснэгт', string_agg(t.table_name, ', ' order by t.table_name), 'public schema-д байгаа, жагсаалтаас гадуурх'
  from information_schema.tables t
  where t.table_schema = 'public' and t.table_type = 'BASE TABLE' and t.table_name not in (select tbl from req)
  having count(*) > 0

  -- ---------- C. Төрөл (enum), constraint ----------
  union all
  select 30, 'C. Enum', t.typname, string_agg(e.enumlabel, ', ' order by e.enumsortorder)
  from pg_type t join pg_enum e on e.enumtypid = t.oid join pg_namespace n on n.oid = t.typnamespace
  where n.nspname = 'public'
  group by t.typname
  union all
  select 31, 'C. Check', cl.relname || '.' || co.conname, pg_get_constraintdef(co.oid)
  from pg_constraint co join pg_class cl on cl.oid = co.conrelid
  where cl.relnamespace = 'public'::regnamespace and co.contype = 'c'
    and cl.relname in ('daily_logs', 'teacher_notes', 'rewards', 'reward_transactions', 'tasks', 'student_profiles')
  union all
  select 32, 'C. Primary/unique key', cl.relname, string_agg(pg_get_constraintdef(co.oid), ' ; ')
  from pg_constraint co join pg_class cl on cl.oid = co.conrelid
  where cl.relnamespace = 'public'::regnamespace and co.contype in ('p', 'u')
    and cl.relname in ('task_completions', 'daily_logs', 'day_goals', 'teacher_notes', 'reward_transactions')
  group by cl.relname

  -- ---------- D. Функц, trigger ----------
  union all
  select 40, 'D. Функц', p.proname, string_agg(pg_get_function_identity_arguments(p.oid) || ' → ' || pg_get_function_result(p.oid), ' ; ')
  from pg_proc p
  where p.pronamespace = 'public'::regnamespace
    and p.proname in ('today_ub', 'editable_day', 'points_raw', 'points_summary', 'redeem_reward', 'adjust_points',
                      'seed_student_plan', 'stamp_completion_points', 'guard_balance', 'lock_student_points',
                      'stamp_updated_by', 'stamp_author', 'guard_daily_note', 'is_teacher_of', 'can_read_student')
  group by p.proname
  union all
  select 41, 'D. Trigger', tg.tgrelid::regclass::text, string_agg(tg.tgname || '→' || tg.tgfoid::regproc::text, ', ' order by tg.tgname)
  from pg_trigger tg
  where not tg.tgisinternal and tg.tgrelid in (
    select oid from pg_class where relnamespace = 'public'::regnamespace
      and relname in ('task_completions', 'daily_logs', 'day_goals', 'teacher_notes', 'reward_transactions', 'rewards', 'tasks'))
  group by tg.tgrelid

  -- ---------- E. Өмнөх demo-гийн үлдэгдэл (ашиглахгүй, зөвхөн мэдээлэл) ----------
  union all
  select 50, 'E. Өмнөх demo', 'demo_students хүснэгт', case when to_regclass('public.demo_students') is null then 'байхгүй' else 'байна' end
  union all
  select 51, 'E. Өмнөх demo', 'teacher_notes.kind багана',
    case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'teacher_notes' and column_name = 'kind')
         then 'байна' else 'байхгүй' end
  union all
  select 52, 'E. Өмнөх demo', 'user_settings.demo_mode багана',
    case when exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'user_settings' and column_name = 'demo_mode')
         then 'байна' else 'байхгүй' end
  union all
  select 53, 'E. Жишээ мөрийн бүртгэл', 'sample_rows хүснэгт', case when to_regclass('public.sample_rows') is null then 'байхгүй (хэвийн)' else 'АЛЬ ХЭДИЙН БАЙНА' end

  -- ---------- F. Аккаунт ----------
  union all
  select 60, 'F. Аккаунт', 'role тус бүрийн тоо',
    (select string_agg(coalesce(role::text, '(хоосон)') || ': ' || n, ', ') from (select role, count(*) n from public.profiles group by role) x)
  union all
  select 61, 'F. Аккаунт', coalesce(p.role::text, '(хоосон)') || ' · ' || p.id::text,
    coalesce(u.email, '?') || ' · нэр: ' || coalesce(nullif(p.full_name, ''), '—')
    || ' · username: ' || coalesce((to_jsonb(p) ->> 'username'), '—')
    || ' · үүссэн: ' || to_char(u.created_at at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI')
    || ' · сүүлд нэвтэрсэн: ' || coalesce(to_char((to_jsonb(u) ->> 'last_sign_in_at')::timestamptz at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD HH24:MI'), '—')
  from public.profiles p left join auth.users u on u.id = p.id
  union all
  select 62, 'F. Багш ↔ сурагч', a.student_id::text, 'багш: ' || a.teacher_id::text || ' · ' || to_char(a.created_at at time zone 'Asia/Ulaanbaatar', 'YYYY-MM-DD')
  from public.student_teacher_assignments a
  union all
  select 63, 'F. Эцэг эх ↔ сурагч', 'тоо', count(*)::text from public.parent_student_assignments

  -- ---------- G. Сурагчийн одоогийн өгөгдөл ----------
  union all
  select 70, 'G. Сурагч', s.id::text || ' · student_profiles',
    coalesce((select 'анги: ' || coalesce(sp.class_name, '—') || ' · зорилго ' || sp.goal_pct || '% · дэлгэцийн хязгаар ' || sp.screen_limit_min || ' мин'
              from public.student_profiles sp where sp.student_id = s.id), 'МӨР АЛГА')
  from stu s
  union all
  select 71, 'G. Сурагч', s.id::text || ' · даалгавар',
    (select count(*) filter (where t.active) || ' идэвхтэй / ' || count(*) || ' нийт · '
            || coalesce(string_agg(distinct t.category::text, ', '), '—') from public.tasks t where t.student_id = s.id)
  from stu s
  union all
  select 72, 'G. Сурагч', s.id::text || ' · даалгаврын жагсаалт',
    (select string_agg(t.category || '/' || t.sort || ' ' || t.title || ' (' || t.points || ' оноо' || case when t.active then '' else ', зогссон' end || ')',
                       ' | ' order by t.category, t.sort) from public.tasks t where t.student_id = s.id)
  from stu s
  union all
  select 73, 'G. Сурагч', s.id::text || ' · шагнал',
    (select coalesce(string_agg(r.title || ' · ' || r.cost || ' оноо · ' || r.icon || case when r.active then '' else ' · идэвхгүй' end, ' | ' order by r.sort), 'АЛГА')
     from public.rewards r where r.student_id = s.id)
  from stu s
  union all
  select 74, 'G. Сурагч', s.id::text || ' · хуваарь', (select count(*)::text || ' мөр' from public.schedule_items i where i.student_id = s.id)
  from stu s
  union all
  select 75, 'G. Сурагч', s.id::text || ' · одоогийн оноо',
    case when to_regprocedure('public.points_raw(uuid)') is null then 'points_raw функц БАЙХГҮЙ'
         else (xpath('//v/text()', query_to_xml(format('select public.points_raw(%L::uuid) as v', s.id), false, true, '')))[1]::text end
  from stu s
  union all
  select 76, 'G. Сурагч', s.id::text || ' · нийт мөр',
    'биелэлт ' || (select count(*) from public.task_completions c where c.student_id = s.id)
    || ' · өдрийн бүртгэл ' || (select count(*) from public.daily_logs l where l.student_id = s.id)
    || ' · зорилго ' || (select count(*) from public.day_goals g where g.student_id = s.id)
    || ' · багшийн тэмдэглэл ' || (select count(*) from public.teacher_notes n where n.student_id = s.id)
    || ' · онооны гүйлгээ ' || (select count(*) from public.reward_transactions x where x.student_id = s.id)
  from stu s

  -- ---------- H. Сүүлийн 8 өдөр (өнөөдрийг оруулаад): аль өдөр аль хэдийн бодит мөртэй вэ ----------
  union all
  select 80, 'H. Өдөр', s.id::text || ' · ' || dd::date::text,
    'биелэлт ' || (select count(*) from public.task_completions c where c.student_id = s.id and c.log_date = dd::date)
    || ' · бүртгэл ' || (select count(*) from public.daily_logs l where l.student_id = s.id and l.log_date = dd::date)
    || ' · зорилго ' || (select count(*) from public.day_goals g where g.student_id = s.id and g.log_date = dd::date)
    || ' · багшийн тэмдэглэл ' || (select count(*) from public.teacher_notes n where n.student_id = s.id and n.log_date = dd::date)
    || ' · гүйлгээ ' || (select count(*) from public.reward_transactions x where x.student_id = s.id
                           and (x.created_at at time zone 'Asia/Ulaanbaatar')::date = dd::date)
  from stu s cross join d cross join generate_series(d.today - 7, d.today, interval '1 day') dd
  union all
  select 81, 'H. Онооны гүйлгээ', s.id::text,
    (select coalesce(string_agg(to_char(x.created_at at time zone 'Asia/Ulaanbaatar', 'MM-DD HH24:MI') || ' ' || x.kind || ' ' || x.points
                                || ' ' || x.title, ' | ' order by x.created_at), 'АЛГА')
     from public.reward_transactions x where x.student_id = s.id)
  from stu s

  -- ---------- I. Эрх (өөрчлөхгүй, зөвхөн харах) ----------
  union all
  select 90, 'I. Эрх', 'authenticated: ' || t.tbl,
    case when to_regclass('public.' || t.tbl) is null then '—' else
      'select ' || has_table_privilege('authenticated', 'public.' || t.tbl, 'select')
      || ' · insert ' || has_any_column_privilege('authenticated', 'public.' || t.tbl, 'insert')
      || ' · update ' || has_any_column_privilege('authenticated', 'public.' || t.tbl, 'update')
      || ' · delete ' || has_table_privilege('authenticated', 'public.' || t.tbl, 'delete') end
  from (values ('task_completions'), ('daily_logs'), ('day_goals'), ('teacher_notes'), ('reward_transactions')) t(tbl)
  union all
  select 91, 'I. Эрх', 'anon-д нээлттэй хүснэгт', coalesce(string_agg(t.table_name, ', '), 'байхгүй')
  from information_schema.tables t
  where t.table_schema = 'public' and t.table_type = 'BASE TABLE' and has_table_privilege('anon', format('public.%I', t.table_name), 'select')
)
select section as "хэсэг", item as "зүйл", value as "утга"
from rows
order by ord, item;
