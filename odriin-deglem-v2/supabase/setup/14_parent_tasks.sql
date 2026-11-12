-- =====================================================================
-- 14. Эцэг эхийн даалгавар, багшид эцэг эхийн жагсаалт, ашиглагдаагүй даалгаврыг устгах
-- Өдрийн дэглэм · 51 дүгээр сургууль
--
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run. 01–07-ийн дараа ажиллуулна.
-- Дахин ажиллуулахад аюулгүй (бүх зүйл «байхгүй бол үүсгэнэ»).
--
-- ЗӨВХӨН НЭМНЭ. Одоо байгаа хүснэгт, багана, мөр, хэрэглэгч, policy-д хүрэхгүй:
--   ШИНЭ хүснэгт  public.parent_tasks           — багшаас эцэг эхэд өгсөн даалгавар
--   ШИНЭ хүснэгт  public.parent_task_responses  — эцэг эхийн биелэлт, тайлбар
--   ШИНЭ функц    public.parent_linked(uuid, uuid)  — эцэг эх ↔ сурагч холбоотой эсэх (RLS-д)
--   ШИНЭ функц    public.teacher_parents()          — багшийн сурагчдын эцэг эхийн нэр, и-мэйл
--   ШИНЭ функц    public.parent_task_done(uuid)      — даалгавар биелсэн эсэх (RLS-д)
--   ШИНЭ функц    public.stamp_parent_task(), public.stamp_parent_response() — trigger
--   ШИНЭ эрх      tasks хүснэгтэд DELETE эрх + tasks_delete policy:
--                 багш ЗӨВХӨН нэг ч удаа тэмдэглэгдээгүй даалгаврыг устгана.
--                 Түүхтэй даалгаврыг устгах боломжгүй (оноо, түүх хадгалагдана) — түр зогсооно.
--
-- Сурагчийн даалгавар (tasks / task_completions) ба эцэг эхийн даалгавар тусдаа хүснэгтэд
-- хадгалагдана — хоорондоо холилдохгүй, эцэг эхийн даалгавар оноо өгөхгүй.
--
-- Бүх файл нэг transaction: алдаа гарвал юу ч өөрчлөгдөхгүй.
-- =====================================================================
begin;

-- ---------- 0. Одоогийн бүтцийг шалгах ----------
do $$
declare v_missing text[] := '{}'; v_item text;
begin
  foreach v_item in array array['profiles', 'tasks', 'task_completions', 'student_teacher_assignments', 'parent_student_assignments'] loop
    if to_regclass('public.' || v_item) is null then v_missing := v_missing || v_item; end if;
  end loop;
  foreach v_item in array array['public.is_teacher_of(uuid)', 'public.is_parent_of(uuid)', 'public.is_admin()', 'public.set_updated_at()'] loop
    if to_regprocedure(v_item) is null then v_missing := v_missing || v_item; end if;
  end loop;
  if cardinality(v_missing) > 0 then
    raise exception 'Database-д дараах зүйл алга: %. Эхлээд 01–04 setup файлуудыг ажиллуулна уу. Юу ч өөрчлөгдөөгүй.', array_to_string(v_missing, ', ');
  end if;
  if to_regclass('public.parent_tasks') is not null and not exists (
       select 1 from information_schema.columns where table_schema = 'public' and table_name = 'parent_tasks' and column_name = 'parent_id') then
    raise exception 'public.parent_tasks нэртэй өөр бүтэцтэй хүснэгт аль хэдийн байна. Юу ч өөрчлөгдөөгүй.';
  end if;
end $$;

-- ---------- 1. Хүснэгтүүд ----------
create table if not exists public.parent_tasks (
  id          uuid primary key default gen_random_uuid(),
  student_id  uuid not null references public.profiles (id) on delete cascade,
  parent_id   uuid not null references public.profiles (id) on delete cascade,
  title       text not null check (char_length(title) between 1 and 120),
  description text not null default '' check (char_length(description) <= 500),
  due_date    date,
  active      boolean not null default true,          -- false = архивласан (эцэг эхэд харагдахгүй)
  created_by  uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists parent_tasks_parent_idx on public.parent_tasks (parent_id);
create index if not exists parent_tasks_student_idx on public.parent_tasks (student_id);

-- Нэг даалгаварт нэг хариу (давхар мөр үүсэхгүй)
create table if not exists public.parent_task_responses (
  task_id    uuid primary key references public.parent_tasks (id) on delete cascade,
  parent_id  uuid not null references public.profiles (id) on delete cascade,
  done       boolean not null default false,
  comment    text not null default '' check (char_length(comment) <= 500),
  done_at    timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- 2. Функцууд ----------
-- Эцэг эх тухайн сурагчтай холбоотой эсэх (parent_student_assignments-ийн RLS-ээс үл хамааран шалгана)
create or replace function public.parent_linked(pid uuid, sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.parent_student_assignments a join public.profiles p on p.id = a.parent_id
    where a.parent_id = pid and a.student_id = sid and p.role = 'guardian')
$$;

-- Багш өөрийн хариуцсан сурагчдын эцэг эхийг харна (нэр, и-мэйл, аль сурагч)
create or replace function public.teacher_parents()
returns table (parent_id uuid, full_name text, email text, student_id uuid)
language sql stable security definer set search_path = public as $$
  select a.parent_id, coalesce(nullif(p.full_name, ''), 'Нэргүй'), u.email::text, a.student_id
  from public.parent_student_assignments a
  join public.profiles p on p.id = a.parent_id and p.role = 'guardian'
  join auth.users u on u.id = a.parent_id
  where public.is_teacher_of(a.student_id) or public.is_admin()
  order by 2, 1, 4
$$;

-- Даалгаврыг эцэг эх биелүүлсэн эсэх (RLS policy хооронд давтагдахаас сэргийлж тусдаа функц)
create or replace function public.parent_task_done(tid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.parent_task_responses r where r.task_id = tid and r.done)
$$;

-- Даалгаврыг хэн үүсгэснийг сервер тогтооно
create or replace function public.stamp_parent_task() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    new.created_by := coalesce(auth.uid(), new.created_by);
  end if;
  return new;
end $$;

-- Хариуг өгсөн эцэг эх, биелүүлсэн цагийг сервер тогтооно
create or replace function public.stamp_parent_response() returns trigger
language plpgsql set search_path = public as $$
begin
  if auth.uid() is not null then new.parent_id := auth.uid(); end if;
  if new.done then
    new.done_at := case when tg_op = 'UPDATE' and old.done then old.done_at else now() end;
  else
    new.done_at := null;
  end if;
  return new;
end $$;

-- ---------- 3. Trigger-ууд ----------
create or replace trigger stamp_parent_task before insert on public.parent_tasks
  for each row execute function public.stamp_parent_task();
create or replace trigger set_updated_at before update on public.parent_tasks
  for each row execute function public.set_updated_at();
create or replace trigger stamp_parent_response before insert or update on public.parent_task_responses
  for each row execute function public.stamp_parent_response();
create or replace trigger set_updated_at before update on public.parent_task_responses
  for each row execute function public.set_updated_at();

-- ---------- 4. Эрх (Supabase шинэ хүснэгтэд автоматаар өгдөг өргөн эрхийг эхлээд хасна) ----------
revoke all on public.parent_tasks, public.parent_task_responses from public, anon, authenticated;
grant select on public.parent_tasks, public.parent_task_responses to authenticated;
grant insert (student_id, parent_id, title, description, due_date) on public.parent_tasks to authenticated;
grant update (title, description, due_date, active) on public.parent_tasks to authenticated;   -- сурагч, эцэг эхийг солихгүй
grant delete on public.parent_tasks to authenticated;
grant insert (task_id, done, comment) on public.parent_task_responses to authenticated;
grant update (done, comment) on public.parent_task_responses to authenticated;
-- tasks: ашиглагдаагүй даалгаврыг устгах эрх (мөрийг policy хязгаарлана)
grant delete on public.tasks to authenticated;

revoke execute on function public.parent_linked(uuid, uuid), public.teacher_parents(), public.parent_task_done(uuid),
  public.stamp_parent_task(), public.stamp_parent_response() from public, anon;
grant execute on function public.parent_linked(uuid, uuid), public.teacher_parents(), public.parent_task_done(uuid) to authenticated;

-- ---------- 5. Row Level Security ----------
alter table public.parent_tasks enable row level security;
alter table public.parent_task_responses enable row level security;

do $$ begin
  -- parent_tasks: хариуцсан багш, тухайн эцэг эх (хүүхэдтэйгээ холбоотой бол) уншина
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_tasks' and policyname = 'pt_read') then
    create policy pt_read on public.parent_tasks for select to authenticated
      using (public.is_teacher_of(student_id) or public.is_admin()
             or (parent_id = auth.uid() and public.is_parent_of(student_id)));
  end if;
  -- Зөвхөн хариуцсан сурагчийн, тэр сурагчтай холбоотой эцэг эхэд
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_tasks' and policyname = 'pt_insert') then
    create policy pt_insert on public.parent_tasks for insert to authenticated
      with check (public.is_teacher_of(student_id) and public.parent_linked(parent_id, student_id));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_tasks' and policyname = 'pt_update') then
    create policy pt_update on public.parent_tasks for update to authenticated
      using (public.is_teacher_of(student_id)) with check (public.is_teacher_of(student_id));
  end if;
  -- Биелүүлсэн хариутай даалгаврыг устгахгүй (архивлана)
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_tasks' and policyname = 'pt_delete') then
    create policy pt_delete on public.parent_tasks for delete to authenticated
      using (public.is_teacher_of(student_id) and not public.parent_task_done(id));
  end if;

  -- parent_task_responses: даалгаврыг харж чадах хүн хариуг нь харна
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_task_responses' and policyname = 'ptr_read') then
    create policy ptr_read on public.parent_task_responses for select to authenticated
      using (exists (select 1 from public.parent_tasks t where t.id = task_id));
  end if;
  -- Зөвхөн өөрт нь өгсөн, идэвхтэй даалгаварт тухайн эцэг эх хариулна
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_task_responses' and policyname = 'ptr_insert') then
    create policy ptr_insert on public.parent_task_responses for insert to authenticated
      with check (parent_id = auth.uid() and exists (
        select 1 from public.parent_tasks t
        where t.id = task_id and t.parent_id = auth.uid() and t.active and public.is_parent_of(t.student_id)));
  end if;
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'parent_task_responses' and policyname = 'ptr_update') then
    create policy ptr_update on public.parent_task_responses for update to authenticated
      using (parent_id = auth.uid())
      with check (parent_id = auth.uid() and exists (
        select 1 from public.parent_tasks t
        where t.id = task_id and t.parent_id = auth.uid() and t.active and public.is_parent_of(t.student_id)));
  end if;

  -- tasks: нэг ч удаа тэмдэглэгдээгүй даалгаврыг л хариуцсан багш устгана
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tasks' and policyname = 'tasks_delete') then
    create policy tasks_delete on public.tasks for delete to authenticated
      using (public.is_teacher_of(student_id)
             and not exists (select 1 from public.task_completions c where c.task_id = tasks.id));
  end if;
end $$;

-- ---------- 6. Шалгалт: аль нэг нь буруу бол бүгдийг буцаана ----------
do $$ begin
  if exists (select 1 from pg_class where oid in ('public.parent_tasks'::regclass, 'public.parent_task_responses'::regclass) and not relrowsecurity) then
    raise exception 'Шинэ хүснэгтэд RLS асаагүй. Бүгдийг буцаалаа.';
  end if;
  if has_table_privilege('anon', 'public.parent_tasks', 'select') or has_table_privilege('anon', 'public.parent_task_responses', 'select')
     or has_table_privilege('authenticated', 'public.parent_task_responses', 'delete')
     or has_column_privilege('authenticated', 'public.parent_tasks', 'parent_id', 'update')
     or has_column_privilege('authenticated', 'public.parent_tasks', 'created_by', 'insert')
     or has_column_privilege('authenticated', 'public.parent_task_responses', 'parent_id', 'insert') then
    raise exception 'Шинэ хүснэгтийн эрх хэт өргөн байна. Бүгдийг буцаалаа.';
  end if;
  if has_function_privilege('anon', 'public.teacher_parents()', 'execute') then
    raise exception 'teacher_parents() anon-д нээлттэй байна. Бүгдийг буцаалаа.';
  end if;
  if (select count(*) from pg_policies where schemaname = 'public' and tablename in ('parent_tasks', 'parent_task_responses')) <> 7
     or not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tasks' and policyname = 'tasks_delete') then
    raise exception 'Policy дутуу үүссэн. Бүгдийг буцаалаа.';
  end if;
end $$;

commit;

-- ---------- 7. Тайлан (зөвхөн уншина) ----------
select 'parent_tasks' as "зүйл", (select relrowsecurity from pg_class where oid = 'public.parent_tasks'::regclass)::text as "RLS / тоо"
union all select 'parent_task_responses', (select relrowsecurity from pg_class where oid = 'public.parent_task_responses'::regclass)::text
union all select 'Шинэ policy', (select count(*)::text from pg_policies where schemaname = 'public'
                                 and (tablename in ('parent_tasks', 'parent_task_responses') or policyname = 'tasks_delete'))
union all select 'teacher_parents() — нэвтэрсэн хэрэглэгчид', has_function_privilege('authenticated', 'public.teacher_parents()', 'execute')::text
union all select 'teacher_parents() — anon (false байх ёстой)', has_function_privilege('anon', 'public.teacher_parents()', 'execute')::text;
