-- =====================================================================
-- 07. Эцсийн шалгалт (зөвхөн уншина)
-- Бүх мөрөнд ok = true байх ёстой.
-- =====================================================================
with expected(tbl) as (values
  ('profiles'), ('student_profiles'), ('student_teacher_assignments'), ('parent_student_assignments'),
  ('tasks'), ('task_completions'), ('daily_logs'), ('schedule_items'), ('day_goals'),
  ('teacher_notes'), ('rewards'), ('reward_transactions'), ('user_settings'))
select 'Хүснэгт (13)' as check_name, count(c.relname)::text || ' / 13' as value, count(c.relname) = 13 as ok
from expected e left join pg_class c on c.relname = e.tbl and c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
union all
select 'RLS-гүй хүснэгт', count(*)::text, count(*) = 0
from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r' and not relrowsecurity
union all
select 'Policy (08 ажиллуулсан бол 35)', count(*)::text, count(*) >= 34 from pg_policies where schemaname = 'public'
union all
select 'Серверийн функц (RPC)', count(*)::text || ' / 4', count(*) = 4
from pg_proc where pronamespace = 'public'::regnamespace
  and proname in ('verify_login_role', 'points_summary', 'redeem_reward', 'adjust_points')
union all
select 'Анхны төлөвлөгөөний функц', count(*)::text, count(*) = 1
from pg_proc where pronamespace = 'public'::regnamespace and proname = 'seed_student_plan'
union all
select 'Шинэ хэрэглэгчийн trigger', count(*)::text, count(*) = 1
from pg_trigger where tgname = 'on_auth_user_created' and tgrelid = 'auth.users'::regclass
union all
select 'Профайлгүй хэрэглэгч', count(*)::text, count(*) = 0
from auth.users u where not exists (select 1 from public.profiles p where p.id = u.id)
union all
select 'Багш', count(*)::text, count(*) >= 1 from public.profiles where role = 'teacher'
union all
select 'Нэвтрэх боломжгүй (role хоосон)', count(*)::text || ' (мэдээллийн хувьд)', true
from public.profiles where role is null;
