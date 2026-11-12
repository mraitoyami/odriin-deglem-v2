-- =====================================================================
-- 00. Урьдчилсан шалгалт (зөвхөн уншина, юу ч өөрчлөхгүй)
-- Хамгийн түрүүнд ажиллуулна. Үр дүнгийн 3 мөрийг харна.
-- =====================================================================
select 'Authentication хэрэглэгч' as item, count(*)::text as value from auth.users
union all
select 'public хүснэгт (одоо)', count(*)::text from information_schema.tables where table_schema = 'public'
union all
select 'public enum төрөл (одоо)', coalesce(string_agg(t.typname, ', '), 'байхгүй')
from pg_type t join pg_namespace n on n.oid = t.typnamespace
where n.nspname = 'public' and t.typtype = 'e';
-- Хүлээгдэх үр дүн (анх удаа): хүснэгт 0, enum «байхгүй». Хэрэглэгчийн тоо таны үүсгэсэн тоо.
