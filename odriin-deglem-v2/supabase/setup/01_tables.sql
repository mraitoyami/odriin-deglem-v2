-- =====================================================================
-- 01. Төрөл (enum), хүснэгт, index
-- Өдрийн дэглэм · 51 дүгээр сургууль
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run.
-- Дахин ажиллуулахад аюулгүй. Хэрэглэгч, өгөгдөл устгахгүй.
-- Дараалал: 01 → 02 → 03 → 04 → 05 → 06 → 07
-- =====================================================================

do $$ begin
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typname = 'app_role') then
    create type public.app_role as enum ('student', 'teacher', 'guardian', 'admin'); end if;
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typname = 'task_status') then
    create type public.task_status as enum ('done', 'partial', 'help'); end if;
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typname = 'task_category') then
    create type public.task_category as enum ('study', 'home', 'health', 'rest', 'interest'); end if;
  if not exists (select 1 from pg_type t join pg_namespace n on n.oid = t.typnamespace where n.nspname = 'public' and t.typname = 'tx_kind') then
    create type public.tx_kind as enum ('redeem', 'adjust'); end if;
end $$;

-- Улаанбаатарын цагаар өнөөдрийн огноо
create or replace function public.today_ub() returns date
language sql stable set search_path = public as $$
  select (now() at time zone 'Asia/Ulaanbaatar')::date
$$;

create or replace function public.set_updated_at() returns trigger
language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;

-- =====================================================================
-- Хүснэгтүүд
-- =====================================================================

-- Хэрэглэгч бүрийн профайл. role = null бол эрх олгогдоогүй (нэвтэрч чадахгүй).
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role public.app_role,
  full_name text not null default '' check (char_length(full_name) <= 80),
  username text unique check (username ~ '^[a-z0-9._-]{2,40}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Сурагчийн нэмэлт мэдээлэл ба тохиргоо (багш засна)
create table if not exists public.student_profiles (
  student_id uuid primary key references public.profiles (id) on delete cascade,
  class_name text check (char_length(class_name) <= 40),
  goal_pct int not null default 80 check (goal_pct between 10 and 100),
  screen_limit_min int not null default 90 check (screen_limit_min between 0 and 600),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.student_teacher_assignments (
  student_id uuid not null references public.profiles (id) on delete cascade,
  teacher_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (student_id, teacher_id)
);

create table if not exists public.parent_student_assignments (
  parent_id uuid not null references public.profiles (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (parent_id, student_id)
);

create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles (id) on delete cascade,
  category public.task_category not null,
  title text not null check (char_length(title) between 1 and 80),
  description text not null default '' check (char_length(description) <= 200),
  minutes int not null default 0 check (minutes between 0 and 180),
  slot text not null default 'after' check (slot in ('morning', 'school', 'after', 'evening')),
  points int not null default 5 check (points between 0 and 100),   -- «хийсэн» үед өгөх оноо
  sort int not null default 0,
  active boolean not null default true,                              -- устгахгүй, түр зогсооно
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, student_id)
);

-- Даалгаврын өдөр тутмын төлөв. (даалгавар, өдөр) бүрт ганц мөр → давхар оноо гарахгүй.
create table if not exists public.task_completions (
  task_id uuid not null,
  student_id uuid not null,
  log_date date not null,
  status public.task_status not null,
  points int not null default 0,              -- trigger тогтооно: done бол даалгаврын оноо, бусад үед 0
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null,
  primary key (task_id, log_date),
  foreign key (task_id, student_id) references public.tasks (id, student_id) on delete cascade
);

-- Өдрийн бүртгэл: өдөр бүр тусдаа мөр (нэг өдөр нөгөөгөө дарахгүй)
create table if not exists public.daily_logs (
  student_id uuid not null references public.profiles (id) on delete cascade,
  log_date date not null,
  note text not null default '' check (char_length(note) <= 500),           -- зөвхөн сурагч өөрөө бичнэ
  screen_minutes int check (screen_minutes between 0 and 960),             -- гараар оруулна
  movement_minutes int check (movement_minutes between 0 and 600),
  offscreen text[] not null default '{}',
  chore text not null default '' check (char_length(chore) <= 160),
  hygiene_morning boolean not null default false,
  hygiene_evening boolean not null default false,
  hygiene_reminded boolean not null default false,
  bed_time time,
  wake_time time,
  mood text check (mood in ('great', 'ok', 'tired', 'upset')),
  sleep_note text not null default '' check (char_length(sleep_note) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null,
  primary key (student_id, log_date)
);

create table if not exists public.schedule_items (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles (id) on delete cascade,
  start_time time,
  period text not null default '' check (char_length(period) <= 80),
  activity text not null check (char_length(activity) between 1 and 160),
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.day_goals (
  student_id uuid not null references public.profiles (id) on delete cascade,
  log_date date not null,
  goal text not null check (char_length(goal) between 1 and 140),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null,
  primary key (student_id, log_date)
);

create table if not exists public.teacher_notes (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles (id) on delete cascade,
  author_id uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  log_date date not null default public.today_ub(),
  body text not null check (char_length(body) between 1 and 1000),
  share_with_parent boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Шагнал: бодит худалдан авалт биш, эцэг эх/багштай тохиролцох урамшуулал
create table if not exists public.rewards (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles (id) on delete cascade,
  title text not null check (char_length(title) between 1 and 60),
  description text not null default '' check (char_length(description) <= 160),
  icon text not null default 'gift' check (icon in ('glove', 'ball', 'socks', 'timer', 'palette', 'gift', 'star')),
  cost int not null check (cost between 1 and 10000),
  active boolean not null default true,
  sort int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Онооны гүйлгээ: шагнал авсан (сөрөг) эсвэл багшийн тохируулга (±). Засагдахгүй, зөвхөн нэмэгдэнэ.
create table if not exists public.reward_transactions (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles (id) on delete cascade,
  kind public.tx_kind not null,
  points int not null check (points <> 0),
  reward_id uuid references public.rewards (id) on delete set null,
  title text not null default '',
  icon text not null default 'gift',
  note text not null default '' check (char_length(note) <= 160),
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  check ((kind = 'redeem' and points < 0) or kind = 'adjust')
);

-- Хэрэглэгчийн тохиргоо (одоогоор өдөр/шөнийн горим)
create table if not exists public.user_settings (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  theme text not null default 'light' check (theme in ('light', 'dark')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists student_teacher_assignments_teacher_id_idx on public.student_teacher_assignments (teacher_id);
create index if not exists parent_student_assignments_student_id_idx on public.parent_student_assignments (student_id);
create index if not exists tasks_student_id_idx on public.tasks (student_id);
create index if not exists task_completions_student_id_log_date_idx on public.task_completions (student_id, log_date);
create index if not exists schedule_items_student_id_idx on public.schedule_items (student_id);
create index if not exists teacher_notes_student_id_created_at_idx on public.teacher_notes (student_id, created_at);
create index if not exists rewards_student_id_idx on public.rewards (student_id);
create index if not exists reward_transactions_student_id_idx on public.reward_transactions (student_id);

-- updated_at автоматаар
do $$
declare t text;
begin
  foreach t in array array['profiles','student_profiles','tasks','task_completions','daily_logs','schedule_items',
                           'day_goals','teacher_notes','rewards','user_settings'] loop
    execute format('drop trigger if exists set_updated_at on public.%I', t);
    execute format('create trigger set_updated_at before update on public.%I for each row execute function public.set_updated_at()', t);
  end loop;
end $$;

