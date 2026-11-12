-- =====================================================================
-- 04. Серверийн функц (RPC): нэвтрэлт, оноо, шагнал, анхны төлөвлөгөө
-- Өдрийн дэглэм · 51 дүгээр сургууль
-- Supabase → SQL Editor → New query → бүтнээр нь буулгаад Run.
-- Дахин ажиллуулахад аюулгүй. Хэрэглэгч, өгөгдөл устгахгүй.
-- 03-ын дараа ажиллуулна.
-- =====================================================================

-- =====================================================================
-- Серверийн функцууд (RPC)
-- =====================================================================

-- Нэвтрэх үед сонгосон төрөл бодит эрхтэй таарч буйг шалгана
create or replace function public.verify_login_role(requested public.app_role) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = requested)
$$;

create or replace function public.points_summary(sid uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare e int; r int; a int;
begin
  if not public.can_read_student(sid) then raise exception 'Энэ үйлдлийг хийх эрх танд алга.' using errcode = '42501'; end if;
  select coalesce(sum(points), 0) into e from public.task_completions where student_id = sid;
  select coalesce(-sum(points), 0) into r from public.reward_transactions where student_id = sid and kind = 'redeem';
  select coalesce(sum(points), 0) into a from public.reward_transactions where student_id = sid and kind = 'adjust';
  return jsonb_build_object('earned', e, 'spent', r, 'adjusted', a, 'balance', e - r + a);
end $$;

-- Шагнал авах: зөвхөн сурагч өөрөө, шагнал идэвхтэй, оноо хүрэлцэх үед.
-- Түгжээний дараалал (бүх функцэд ижил тул deadlock үүсэхгүй): rewards мөр → profiles мөр.
--  1. Эрх: шагнал байгаа, тухайн сурагчийнх эсэхийг түгжээгүйгээр шалгана.
--     (student_id-г хэн ч өөрчлөх эрхгүй тул түгжихээс өмнө шалгахад аюулгүй;
--      бусдын шагналын мөрийг хэн ч түгжиж чадахгүй.)
--  2. rewards мөрийг FOR UPDATE-ээр түгжинэ. Багшийн зэрэг хийж буй үнэ өөрчлөх,
--     нуух үйлдэл дуустал хүлээж, хамгийн сүүлийн хувилбарыг уншина.
--     Түгжээ commit хүртэл хадгалагдах тул гүйлгээ дуустал үнэ, төлөв өөрчлөгдөхгүй.
--  3. Түгжсэн мөрөөр шагнал идэвхтэй эсэхийг дахин шалгана.
--  4. Сурагчийн profiles мөрийг lock_student_points()-оор (02) түгжинэ. guard_balance()
--     ба өөр redeem_reward()-тай ээлжилнэ.
--  5. Түгжээний дараа points_raw()-оор (volatile, шинэ snapshot) үлдэгдлийг шалгана.
--  6. Түгжсэн мөрийн үнэ, нэрээр гүйлгээ бүртгэнэ.
create or replace function public.redeem_reward(rid uuid) returns public.reward_transactions
language plpgsql security definer set search_path = public as $$
declare
  v_student uuid;
  rw public.rewards;
  out_row public.reward_transactions;
begin
  -- 1. Байгаа эсэх, эзэмшигч
  select r.student_id into v_student from public.rewards r where r.id = rid;
  if v_student is null then
    raise exception 'Шагнал олдсонгүй.' using errcode = 'P0001';
  end if;
  if not public.is_self(v_student) then
    raise exception 'Энэ үйлдлийг хийх эрх танд алга.' using errcode = '42501';
  end if;

  -- 2. Шагналын мөрийг түгжиж, хамгийн сүүлийн утгыг уншина
  select * into rw from public.rewards r
  where r.id = rid and r.student_id = v_student
  for update;
  if not found then
    raise exception 'Шагнал олдсонгүй.' using errcode = 'P0001';
  end if;

  -- 3. Идэвхтэй эсэх (түгжсэн хувилбараар)
  if not rw.active then
    raise exception 'Энэ шагнал одоогоор идэвхгүй байна.' using errcode = 'P0001';
  end if;

  -- 4. Сурагчийн онооны түгжээ (02: lock_student_points)
  perform public.lock_student_points(v_student);

  -- 5. Үлдэгдэл (02: points_raw, түгжээний дараах шинэ snapshot)
  if public.points_raw(v_student) < rw.cost then
    raise exception 'Оноо хүрэлцэхгүй байна.' using errcode = 'P0001';
  end if;

  -- 6. Гүйлгээ
  insert into public.reward_transactions (student_id, kind, points, reward_id, title, icon, created_by)
  values (v_student, 'redeem', -rw.cost, rw.id, rw.title, rw.icon, auth.uid())
  returning * into out_row;
  return out_row;
end $$;

-- Багшийн онооны тохируулга (жишээ нь алдаа засах). Оноо сөрөг болохгүй.
create or replace function public.adjust_points(sid uuid, delta int, reason text) returns public.reward_transactions
language plpgsql security definer set search_path = public as $$
declare out_row public.reward_transactions;
begin
  if not public.is_teacher_of(sid) then raise exception 'Энэ үйлдлийг хийх эрх танд алга.' using errcode = '42501'; end if;
  if delta = 0 or delta not between -1000 and 1000 then raise exception 'Тохируулга −1000…1000 хооронд, 0-ээс өөр байна.' using errcode = 'P0001'; end if;
  if coalesce(trim(reason), '') = '' then raise exception 'Шалтгаанаа бичнэ үү.' using errcode = 'P0001'; end if;
  perform 1 from public.profiles where id = sid for update;
  if public.points_raw(sid) + delta < 0 then raise exception 'Оноо сөрөг болох тул хасах боломжгүй.' using errcode = 'P0001'; end if;
  insert into public.reward_transactions (student_id, kind, points, title, note, created_by)
  values (sid, 'adjust', delta, 'Багшийн тохируулга', left(trim(reason), 160), auth.uid()) returning * into out_row;
  return out_row;
end $$;

-- 51 дүгээр сургуулийн төлөвлөгөөний анхны даалгавар, хуваарь, шагналыг ачаална (хоосон үед л)
create or replace function public.seed_student_plan(sid uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n_tasks int := 0; n_sched int := 0; n_rw int := 0;
begin
  if auth.uid() is not null and not (public.is_teacher_of(sid) or public.is_admin()) then
    raise exception 'Энэ үйлдлийг хийх эрх танд алга.' using errcode = '42501';
  end if;
  if not exists (select 1 from public.profiles where id = sid and role = 'student') then
    raise exception 'Сурагч олдсонгүй.' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.tasks where student_id = sid) then
    insert into public.tasks (student_id, category, title, description, minutes, slot, points, sort) values
      (sid,'study','Цүнх, хэрэгслээ шалгах','Сургууль явахын өмнө жагсаалтаараа шалга.',5,'morning',5,10),
      (sid,'study','Хичээлдээ оролцох','Багшийн зааврыг сонсоод идэвхтэй оролц.',0,'school',10,20),
      (sid,'study','Монгол хэлний унших-бичих ажил','10–15 минут. Хэцүү бол 5 минутаар хоёр хуваана.',15,'after',10,30),
      (sid,'study','Уншсанаа ойлгох','Уншсан зүйлээсээ 2–3 асуултад хариул.',5,'after',5,40),
      (sid,'home','Эд зүйлсээ байранд нь хураах','Харандаа, зураг, тоглоомоо хайрцагт нь хий.',5,'evening',5,10),
      (sid,'home','Маргаашийн цүнхээ бэлдэх','Ном, дэвтэр, харандаагаа цүнхэндээ хий.',5,'evening',5,20),
      (sid,'home','Гэр бүлдээ туслах','Аяга угаах, ширээ засах зэрэг нэг жижиг ажил.',10,'evening',5,30),
      (sid,'health','Нүүр, гараа угаах','Өглөө сэрээд.',3,'morning',5,10),
      (sid,'health','Шүдээ угаах','Өглөө ба орой.',3,'morning',5,20),
      (sid,'health','Өглөөний цайгаа уух','',15,'morning',5,30),
      (sid,'health','Хангалттай ус уух','Сургууль дээр ч, гэртээ ч.',0,'school',5,40),
      (sid,'health','Оройн ариун цэвэр','Гараа угааж, шүдээ угаана.',5,'evening',5,50),
      (sid,'health','Унтахын өмнө дэлгэцээ унтраах','Унтахаас 45–60 минутын өмнө.',0,'evening',5,60),
      (sid,'rest','Бөмбөгтэй дасгал эсвэл алхалт','15–20 минут хөдөлгөөн.',20,'after',5,10),
      (sid,'rest','Дэлгэцгүй бүтээл','Зураг зурах эсвэл шавраар бүтээл хийх.',25,'after',5,20),
      (sid,'rest','Дэлгэцийн цагаа хянах','Тохирсон цаг дуусахад өөрөө унтраа.',0,'after',5,30),
      (sid,'interest','Хөлбөмбөгийн сэдвээр өгүүлбэр бичих','«Хаалгач бөмбөг барив» гэх мэт 2 өгүүлбэр.',10,'after',5,10),
      (sid,'interest','Газрын зургаас нэр унших','Нэг газрын нэр уншаад чиглэлийг нь хэл.',10,'after',5,20);
    get diagnostics n_tasks = row_count;
  end if;
  if not exists (select 1 from public.schedule_items where student_id = sid) then
    insert into public.schedule_items (student_id, start_time, period, activity, sort) values
      (sid,'07:00','Өглөө сэрснээс сургууль явах хүртэл','Ариун цэвэр, өглөөний цай, хувцаслах, цүнх шалгах',10),
      (sid,'08:00','Сургуулийн цаг','Хичээл, завсарлага, ус уух, хөдөлгөөн',20),
      (sid,'13:30','Сургуулиас ирээд 20–30 минут','Амрах, тайвшрах, ус уух',30),
      (sid,'14:00','15–20 минут','Бөмбөгтэй дасгал, алхалт эсвэл хөдөлгөөнт тоглоом',40),
      (sid,'14:20','10–15 минут','Монгол хэлний унших-бичих богино ажил',50),
      (sid,'14:40','20–30 минут','Зураг зурах, шавар урлал, бүтээл хийх',60),
      (sid,'15:10','5–10 минут','Эд зүйлсээ хураах, маргаашийн цүнх бэлдэх',70),
      (sid,'19:00','Орой','Гэр бүлийн хоол, ярилцах, ариун цэвэр',80),
      (sid,'20:30','Унтахаас 45–60 минутын өмнө','Дэлгэцээ унтраах, тайван амрах, унтах бэлтгэл',90);
    get diagnostics n_sched = row_count;
  end if;
  if not exists (select 1 from public.rewards where student_id = sid) then
    insert into public.rewards (student_id, title, description, icon, cost, sort) values
      (sid,'Хаалгачийн бээлий','Гол шагнал. Эцэг эх/багштай тохиролцож авна.','glove',600,10),
      (sid,'Хөлбөмбөгийн бөмбөг','Эцэг эх/багштай тохиролцож авна.','ball',350,20),
      (sid,'Хөлбөмбөгийн оймс','Эцэг эх/багштай тохиролцож авна.','socks',200,30),
      (sid,'Дасгалын нэмэлт 15 минут','Хөлбөмбөгийн дасгалд нэмэлт цаг. Эцэг эх/багштай тохиролцоно.','timer',80,40),
      (sid,'Бүтээлч ажлаа өөрөө сонгох','Зураг, шавар эсвэл газрын зураг. Эцэг эх/багштай тохиролцоно.','palette',120,50);
    get diagnostics n_rw = row_count;
  end if;
  insert into public.student_profiles (student_id) values (sid) on conflict do nothing;
  return jsonb_build_object('tasks', n_tasks, 'schedule', n_sched, 'rewards', n_rw);
end $$;

-- Функцуудыг anon/public-ээс хааж, нэвтэрсэн хэрэглэгчид л өгнө
revoke execute on all functions in schema public from public, anon;
grant execute on function
  public.today_ub(), public.my_role(), public.is_admin(), public.is_self(uuid), public.is_teacher_of(uuid),
  public.is_parent_of(uuid), public.can_read_student(uuid), public.editable_day(date),
  public.verify_login_role(public.app_role), public.points_summary(uuid), public.redeem_reward(uuid),
  public.adjust_points(uuid, int, text), public.seed_student_plan(uuid)
to authenticated;
