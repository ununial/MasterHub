-- Run once, after restore_old_db.sql
-- 1) posts_feed ignored the privacy rules of the posts table
alter view public.posts_feed set (security_invoker = true);

-- 2) no function is callable without logging in (except the username check at sign-up)
do $$
declare f record;
begin
  for f in select oid, oid::regprocedure as sig, proname from pg_proc
           where pronamespace = 'public'::regnamespace and prokind = 'f' loop
    if has_function_privilege('authenticated', f.oid, 'execute') then
      execute format('grant execute on function %s to authenticated', f.sig);
    end if;
    execute format('revoke execute on function %s from public, anon', f.sig);
    -- internal helpers: only other database functions may call them
    if f.proname like '\_%' or f.proname in ('b2b_po_create', 'b2b_notify') then
      execute format('revoke execute on function %s from authenticated', f.sig);
    end if;
  end loop;
end $$;
grant execute on function public.username_available to anon;

-- 3) upload limits (storage and egress)
update storage.buckets set file_size_limit = 3145728, allowed_mime_types = array['image/jpeg','image/png','image/webp','image/gif']
  where id in ('avatars', 'post-images', 'shop-images');
update storage.buckets set file_size_limit = 26214400 where id in ('reels-videos', 'post-videos');
update storage.buckets set file_size_limit = 10485760 where id = 'chat-files';
