-- =====================================================================
-- 03. Эрх (grant), Row Level Security, policy
-- Өдрийн дэглэм · 51 дүгээр сургууль
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run.
-- Дахин ажиллуулахад аюулгүй. Хэрэглэгч, өгөгдөл, хүснэгт устгахгүй.
-- (revoke ба drop policy if exists нь зөвхөн эрх, policy-г дахин тохируулна.)
-- 02-ын дараа ажиллуулна.
-- =====================================================================

-- =====================================================================
-- Эрх (grant) ба Row Level Security
-- =====================================================================

revoke all on all tables in schema public from anon, authenticated;
grant usage on schema public to authenticated;
grant select on all tables in schema public to authenticated;

grant update (class_name, goal_pct, screen_limit_min) on public.student_profiles to authenticated;
grant insert on public.tasks to authenticated;
grant update (category, title, description, minutes, slot, points, sort, active) on public.tasks to authenticated;
-- task_completions: клиент зөвхөн эдгээр баганыг бичнэ. points (02-ын stamp_completion_points),
-- updated_by (stamp_updated_by), created_at (default), updated_at (set_updated_at)-г сервер тогтооно.
-- UPDATE-д task_id, student_id, log_date орсон нь app.js-ийн upsert (PostgREST ON CONFLICT DO UPDATE)
-- payload-ийн бүх баганыг SET-д оруулдагтай холбоотой. Тэдгээрийн утгыг RLS ба FK хамгаална.
grant insert (task_id, student_id, log_date, status) on public.task_completions to authenticated;
grant update (task_id, student_id, log_date, status) on public.task_completions to authenticated;
grant delete on public.task_completions to authenticated;
grant insert, update on public.daily_logs to authenticated;
grant insert, update, delete on public.schedule_items, public.day_goals, public.teacher_notes to authenticated;
grant insert on public.rewards to authenticated;
grant update (title, description, icon, cost, active, sort) on public.rewards to authenticated;
grant insert, update on public.user_settings to authenticated;
-- profiles, assignments, reward_transactions-д хэрэглэгч шууд бичих эрхгүй.

do $$
declare t text;
begin
  foreach t in array array['profiles','student_profiles','student_teacher_assignments','parent_student_assignments',
    'tasks','task_completions','daily_logs','schedule_items','day_goals','teacher_notes','rewards',
    'reward_transactions','user_settings'] loop
    execute format('alter table public.%I enable row level security', t);
  end loop;
end $$;

-- profiles: өөрийгөө, эсвэл унших эрхтэй сурагчаа
drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select to authenticated
  using (id = auth.uid() or public.can_read_student(id) or public.is_admin());

drop policy if exists sp_read on public.student_profiles;
create policy sp_read on public.student_profiles for select to authenticated using (public.can_read_student(student_id));
drop policy if exists sp_teacher_update on public.student_profiles;
create policy sp_teacher_update on public.student_profiles for update to authenticated
  using (public.is_teacher_of(student_id)) with check (public.is_teacher_of(student_id));

drop policy if exists sta_read on public.student_teacher_assignments;
create policy sta_read on public.student_teacher_assignments for select to authenticated
  using (teacher_id = auth.uid() or public.is_self(student_id) or public.is_admin());
drop policy if exists psa_read on public.parent_student_assignments;
create policy psa_read on public.parent_student_assignments for select to authenticated
  using (parent_id = auth.uid() or public.is_admin());

-- tasks: уншина бүгд, нэмэх/засах зөвхөн хариуцсан багш
drop policy if exists tasks_read on public.tasks;
create policy tasks_read on public.tasks for select to authenticated using (public.can_read_student(student_id));
drop policy if exists tasks_insert on public.tasks;
create policy tasks_insert on public.tasks for insert to authenticated with check (public.is_teacher_of(student_id));
drop policy if exists tasks_update on public.tasks;
create policy tasks_update on public.tasks for update to authenticated
  using (public.is_teacher_of(student_id)) with check (public.is_teacher_of(student_id));

-- task_completions: зөвхөн сурагч өөрөө, сүүлийн 7 хоногт, өөрийн ИДЭВХТЭЙ даалгавраар.
-- task_id нь student_id-д харьяалагдахыг 01-ийн FK (task_id, student_id) → tasks (id, student_id)
-- service role-д ч хамаарах байдлаар баталгаажуулна; доорх RLS нэмэлтээр даалгавар идэвхтэй
-- (багш түр зогсоогоогүй) байхыг шаардана. DELETE (буцаах)-д идэвхтэй эсэх шаардлагагүй.
drop policy if exists tc_read on public.task_completions;
create policy tc_read on public.task_completions for select to authenticated using (public.can_read_student(student_id));
drop policy if exists tc_insert on public.task_completions;
create policy tc_insert on public.task_completions for insert to authenticated
  with check (
    public.is_self(student_id) and public.editable_day(log_date)
    and exists (select 1 from public.tasks t
                where t.id = task_completions.task_id and t.student_id = task_completions.student_id and t.active));
drop policy if exists tc_update on public.task_completions;
create policy tc_update on public.task_completions for update to authenticated
  using (public.is_self(student_id) and public.editable_day(log_date))
  with check (
    public.is_self(student_id) and public.editable_day(log_date)
    and exists (select 1 from public.tasks t
                where t.id = task_completions.task_id and t.student_id = task_completions.student_id and t.active));
drop policy if exists tc_delete on public.task_completions;
create policy tc_delete on public.task_completions for delete to authenticated
  using (public.is_self(student_id) and public.editable_day(log_date));

-- daily_logs: сурагч болон эцэг эх бөглөнө (сүүлийн 7 хоног), багш уншина
drop policy if exists dl_read on public.daily_logs;
create policy dl_read on public.daily_logs for select to authenticated using (public.can_read_student(student_id));
drop policy if exists dl_insert on public.daily_logs;
create policy dl_insert on public.daily_logs for insert to authenticated
  with check ((public.is_self(student_id) or public.is_parent_of(student_id)) and public.editable_day(log_date));
drop policy if exists dl_update on public.daily_logs;
create policy dl_update on public.daily_logs for update to authenticated
  using ((public.is_self(student_id) or public.is_parent_of(student_id)) and public.editable_day(log_date))
  with check ((public.is_self(student_id) or public.is_parent_of(student_id)) and public.editable_day(log_date));

-- schedule, day_goals: багш
drop policy if exists sch_read on public.schedule_items;
create policy sch_read on public.schedule_items for select to authenticated using (public.can_read_student(student_id));
drop policy if exists sch_insert on public.schedule_items;
create policy sch_insert on public.schedule_items for insert to authenticated with check (public.is_teacher_of(student_id));
drop policy if exists sch_update on public.schedule_items;
create policy sch_update on public.schedule_items for update to authenticated
  using (public.is_teacher_of(student_id)) with check (public.is_teacher_of(student_id));
drop policy if exists sch_delete on public.schedule_items;
create policy sch_delete on public.schedule_items for delete to authenticated using (public.is_teacher_of(student_id));

drop policy if exists goals_read on public.day_goals;
create policy goals_read on public.day_goals for select to authenticated using (public.can_read_student(student_id));
drop policy if exists goals_insert on public.day_goals;
create policy goals_insert on public.day_goals for insert to authenticated with check (public.is_teacher_of(student_id));
drop policy if exists goals_update on public.day_goals;
create policy goals_update on public.day_goals for update to authenticated
  using (public.is_teacher_of(student_id)) with check (public.is_teacher_of(student_id));
drop policy if exists goals_delete on public.day_goals;
create policy goals_delete on public.day_goals for delete to authenticated using (public.is_teacher_of(student_id));

-- teacher_notes: багш бичнэ; эцэг эх хуваалцсаныг уншина; сурагч харахгүй
drop policy if exists tn_read on public.teacher_notes;
create policy tn_read on public.teacher_notes for select to authenticated
  using (public.is_teacher_of(student_id) or public.is_admin() or (share_with_parent and public.is_parent_of(student_id)));
drop policy if exists tn_insert on public.teacher_notes;
create policy tn_insert on public.teacher_notes for insert to authenticated
  with check (public.is_teacher_of(student_id) and author_id = auth.uid());
drop policy if exists tn_update on public.teacher_notes;
create policy tn_update on public.teacher_notes for update to authenticated
  using (author_id = auth.uid() and public.is_teacher_of(student_id))
  with check (author_id = auth.uid() and public.is_teacher_of(student_id));
drop policy if exists tn_delete on public.teacher_notes;
create policy tn_delete on public.teacher_notes for delete to authenticated
  using (author_id = auth.uid() and public.is_teacher_of(student_id));

-- rewards: багш удирдана
drop policy if exists rw_read on public.rewards;
create policy rw_read on public.rewards for select to authenticated using (public.can_read_student(student_id));
drop policy if exists rw_insert on public.rewards;
create policy rw_insert on public.rewards for insert to authenticated with check (public.is_teacher_of(student_id));
drop policy if exists rw_update on public.rewards;
create policy rw_update on public.rewards for update to authenticated
  using (public.is_teacher_of(student_id)) with check (public.is_teacher_of(student_id));

-- reward_transactions: зөвхөн уншина; бичих нь redeem_reward / adjust_points функцээр
drop policy if exists rt_read on public.reward_transactions;
create policy rt_read on public.reward_transactions for select to authenticated using (public.can_read_student(student_id));

-- user_settings: зөвхөн өөрийнх
drop policy if exists us_read on public.user_settings;
create policy us_read on public.user_settings for select to authenticated using (user_id = auth.uid());
drop policy if exists us_insert on public.user_settings;
create policy us_insert on public.user_settings for insert to authenticated with check (user_id = auth.uid());
drop policy if exists us_update on public.user_settings;
create policy us_update on public.user_settings for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- =====================================================================
-- RLS policy-д хэрэглэгдэх функцийн EXECUTE эрх
-- Зөвхөн authenticated. anon (нэвтрээгүй) болон PUBLIC-д хаалттай.
-- 04 мөн ижил эрхийг тохируулдаг; энд давхар тохируулснаар 03-ыг дангаар нь
-- дахин ажиллуулсан ч, Supabase-ийн анхдагч эрх (anon-д автоматаар өгдөг) үлдэхгүй.
-- =====================================================================
revoke execute on function
  public.today_ub(), public.is_admin(), public.is_self(uuid), public.is_teacher_of(uuid),
  public.is_parent_of(uuid), public.can_read_student(uuid), public.editable_day(date)
from public, anon;
grant execute on function
  public.today_ub(), public.is_admin(), public.is_self(uuid), public.is_teacher_of(uuid),
  public.is_parent_of(uuid), public.can_read_student(uuid), public.editable_day(date)
to authenticated;
