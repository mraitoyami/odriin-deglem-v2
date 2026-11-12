-- =====================================================================
-- 05. Одоо байгаа Authentication хэрэглэгчдэд профайл үүсгэх
-- Migration-аас ӨМНӨ үүссэн хэрэглэгчдэд trigger ажиллаагүй тул profiles мөр байхгүй.
-- Энэ нь зөвхөн дутуу мөрийг нэмнэ (role хоосон). Байгаа мөр, хэрэглэгчийг өөрчлөхгүй.
-- 04-ийн дараа ажиллуулна. Дахин ажиллуулахад аюулгүй.
-- =====================================================================
insert into public.profiles (id, full_name)
select u.id, coalesce(left(u.raw_user_meta_data ->> 'full_name', 80), '')
from auth.users u
on conflict (id) do nothing;

select u.email, p.role, p.full_name
from auth.users u join public.profiles p on p.id = u.id
order by u.created_at;
