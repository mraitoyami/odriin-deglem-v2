-- =====================================================================
-- 02. Эрх шалгах функц, trigger
-- Өдрийн дэглэм · 51 дүгээр сургууль
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run.
-- Дахин ажиллуулахад аюулгүй. Хэрэглэгч, өгөгдөл, хүснэгт устгахгүй.
-- (drop trigger if exists нь зөвхөн trigger-ийг дахин үүсгэхэд хэрэглэгдэнэ.)
-- 01-ийн дараа ажиллуулна.
-- =====================================================================

-- =====================================================================
-- Эрх шалгах функцууд (RLS-д ашиглана). Бүгд auth.uid()-д тулгуурлана.
-- =====================================================================

create or replace function public.my_role() returns public.app_role
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid()
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin')
$$;

create or replace function public.is_self(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = sid and id = auth.uid() and role = 'student')
$$;

create or replace function public.is_teacher_of(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.student_teacher_assignments a join public.profiles p on p.id = a.teacher_id
    where a.student_id = sid and a.teacher_id = auth.uid() and p.role = 'teacher')
$$;

create or replace function public.is_parent_of(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.parent_student_assignments a join public.profiles p on p.id = a.parent_id
    where a.student_id = sid and a.parent_id = auth.uid() and p.role = 'guardian')
$$;

create or replace function public.can_read_student(sid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_self(sid) or public.is_teacher_of(sid) or public.is_parent_of(sid) or public.is_admin()
$$;

-- Сүүлийн 7 хоногийн бүртгэлийг л засна
create or replace function public.editable_day(d date) returns boolean
language sql stable set search_path = public as $$
  select d between public.today_ub() - 7 and public.today_ub()
$$;

-- =====================================================================
-- Trigger-ууд
-- =====================================================================

-- Шинэ auth хэрэглэгчид профайл үүсгэнэ. Role-ийг metadata-аас АВАХГҮЙ (хэрэглэгч өөрөө бичиж чадна).
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(left(new.raw_user_meta_data ->> 'full_name', 80), ''))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Хэн өөрчилснийг сервер тогтооно
create or replace function public.stamp_updated_by() returns trigger
language plpgsql set search_path = public as $$
begin new.updated_by := coalesce(auth.uid(), new.updated_by); return new; end $$;
drop trigger if exists stamp_by on public.task_completions;
create trigger stamp_by before insert or update on public.task_completions for each row execute function public.stamp_updated_by();
drop trigger if exists stamp_by on public.daily_logs;
create trigger stamp_by before insert or update on public.daily_logs for each row execute function public.stamp_updated_by();
drop trigger if exists stamp_by on public.day_goals;
create trigger stamp_by before insert or update on public.day_goals for each row execute function public.stamp_updated_by();

-- Багшийн тэмдэглэлийн зохиогчийг хуурамчаар бичихээс сэргийлнэ
create or replace function public.stamp_author() returns trigger
language plpgsql set search_path = public as $$
begin if auth.uid() is not null then new.author_id := auth.uid(); end if; return new; end $$;
drop trigger if exists stamp_author on public.teacher_notes;
create trigger stamp_author before insert or update on public.teacher_notes for each row execute function public.stamp_author();

-- Өдрийн тэмдэглэлийг (note) зөвхөн сурагч өөрөө бичнэ; эцэг эх бусад талбарыг бөглөнө
create or replace function public.guard_daily_note() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_self(new.student_id) then
    new.note := case when tg_op = 'UPDATE' then old.note else '' end;
  end if;
  return new;
end $$;
drop trigger if exists guard_note on public.daily_logs;
create trigger guard_note before insert or update on public.daily_logs for each row execute function public.guard_daily_note();

-- =====================================================================
-- Оноо
-- =====================================================================

-- Даалгаврын оноог сервер тогтооно. Клиентээс ирсэн points утгыг хэзээ ч хүлээж авахгүй.
--  INSERT: status = 'done' бол тухайн даалгаврын одоогийн оноо, бусад үед 0.
--          (INSERT-ийн салбар OLD-д огт хандахгүй.)
--  UPDATE: status эсвэл task_id өөрчлөгдсөн бол дахин тооцно.
--          Өөрчлөгдөөгүй бол өмнөх оноог хадгална (багш дараа нь даалгаврын оноог
--          өөрчилсөн ч түүх хэвээр; «points = 999» гэж бичих оролдлого үр дүнгүй).
create or replace function public.stamp_completion_points() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    if new.status = 'done' then
      new.points := coalesce((select t.points from public.tasks t where t.id = new.task_id), 0);
    else
      new.points := 0;
    end if;

  elsif tg_op = 'UPDATE' then
    if new.status is distinct from old.status
       or new.task_id is distinct from old.task_id then
      if new.status = 'done' then
        new.points := coalesce((select t.points from public.tasks t where t.id = new.task_id), 0);
      else
        new.points := 0;
      end if;
    else
      new.points := old.points;
    end if;
  end if;

  return new;
end $$;
drop trigger if exists stamp_points on public.task_completions;
create trigger stamp_points before insert or update on public.task_completions
  for each row execute function public.stamp_completion_points();

-- Нэг сурагчийн онооны өөрчлөлтийг дараалуулах түгжээ (profiles мөр дээр).
-- FOR NO KEY UPDATE нь өөр хоорондоо болон redeem_reward() / adjust_points()-ийн (04)
-- FOR UPDATE түгжээтэй зөрчилддөг тул шагнал авах, оноо тохируулах, даалгавар буцаах
-- үйлдлүүд нэг сурагч дээр ээлжилж явагдана. Харин foreign key шалгалтын KEY SHARE
-- түгжээг хаадаггүй тул тэр хооронд шинэ даалгавар тэмдэглэх, өдрийн бүртгэл бичих саатахгүй.
-- Клиент шууд дуудах эрхгүй (файлын төгсгөлийн revoke); зөвхөн trigger-ээс дуудагдана.
create or replace function public.lock_student_points(sid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform 1 from public.profiles where id = sid for no key update;
end $$;

-- Оноо = даалгаврын оноо + гүйлгээ (шагнал −, тохируулга ±).
-- VOLATILE: дуудах бүрт шинэ snapshot авна. Түгжээ авсны дараа дуудахад
-- өөр гүйлгээний дөнгөж commit хийсэн өөрчлөлтийг заавал харна.
create or replace function public.points_raw(sid uuid) returns int
language sql volatile security definer set search_path = public as $$
  select (select coalesce(sum(points), 0) from public.task_completions where student_id = sid)::int
       + (select coalesce(sum(points), 0) from public.reward_transactions where student_id = sid)::int
$$;

-- Шагналд зарцуулсан оноотой даалгаврыг буцаахыг хориглоно (оноо сөрөг болохгүй).
--  1. Оноо буурахгүй өөрчлөлт (жишээ нь хэсэгчлэн → дэмжлэг хэрэгтэй, 0 → 0) шалгалтгүй өнгөрнө.
--  2. Оноо буурах үед эхлээд сурагчийн түгжээг авна. Зэрэг явж буй шагнал авах,
--     оноо тохируулах, өөр даалгавар буцаах үйлдэл дуустал хүлээнэ.
--  3. Түгжээ авсны дараа шинэ snapshot-оор үлдэгдлийг тооцож, сөрөг бол бүх өөрчлөлтийг буцаана.
create or replace function public.guard_balance() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.student_id = old.student_id and new.points >= old.points then
    return null;
  end if;
  if tg_op = 'DELETE' and old.points <= 0 then
    return null;
  end if;
  perform public.lock_student_points(old.student_id);
  if public.points_raw(old.student_id) < 0 then
    raise exception 'Энэ даалгаврын оноог шагналд зарцуулсан тул буцаах боломжгүй.' using errcode = 'P0001';
  end if;
  return null;
end $$;
drop trigger if exists guard_balance on public.task_completions;
create trigger guard_balance after update or delete on public.task_completions
  for each row execute function public.guard_balance();

-- Дотоод функцуудыг клиент шууд дуудахаас хаана (энэ файлыг дангаар нь дахин ажиллуулсан ч).
-- Trigger болон security definer функцууд эзэмшигчийн эрхээр ажилладаг тул эдгээрт нөлөөлөхгүй.
revoke execute on function public.lock_student_points(uuid) from public, anon, authenticated;
revoke execute on function public.points_raw(uuid) from public, anon, authenticated;
