-- =====================================================================
-- 06. Эхний багшийн эрх олгох
-- ЗӨВХӨН доорх v_email ба v_name мөрийн хашилтан доторх утгыг солино.
-- Authentication → Users хэсэгт тэр и-мэйл аль хэдийн байх ёстой (Auto Confirm User тэмдэглэсэн).
-- 05-ын дараа ажиллуулна. Дахин ажиллуулахад аюулгүй.
-- =====================================================================
do $$
declare
  v_email text := lower(trim('TEACHER_EMAIL'));   -- жишээ: 'tany.ner@gmail.com'
  v_name  text := trim('TEACHER_NAME');            -- жишээ: 'Сараа багш'
  v_id uuid;
begin
  if v_email = 'teacher_email' or v_email not like '%@%' then
    raise exception 'TEACHER_EMAIL-ийг өөрийн и-мэйлээр солиод дахин ажиллуулна уу.';
  end if;
  select id into v_id from auth.users where lower(email) = v_email;
  if v_id is null then
    raise exception 'Authentication → Users хэсэгт % хэрэглэгч олдсонгүй. Эхлээд Add user хийнэ үү.', v_email;
  end if;
  insert into public.profiles (id, role, full_name)
  values (v_id, 'teacher', case when lower(v_name) in ('teacher_name', '') then '' else v_name end)
  on conflict (id) do update
    set role = 'teacher',
        full_name = coalesce(nullif(excluded.full_name, ''), public.profiles.full_name);
  raise notice 'Багшийн эрх олгогдлоо: %', v_email;
end $$;

-- Шалгах: role = teacher, confirmed = true байх ёстой
select u.email, p.role, p.full_name, u.email_confirmed_at is not null as confirmed
from auth.users u join public.profiles p on p.id = u.id
where p.role = 'teacher';
