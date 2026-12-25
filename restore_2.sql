set check_function_bodies = off;
CREATE OR REPLACE FUNCTION public.group_assist_list(p_group uuid)
 RETURNS TABLE(rule_id uuid, kind text, value text, action text, enabled boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 2);
  return query
    select a.id, a.kind, a.value, a.action, a.enabled
    from public.group_assist_rules a where a.group_id = p_group order by a.created_at;
end $function$;
CREATE OR REPLACE FUNCTION public.group_assist_save(p_group uuid, p_kind text, p_value text, p_action text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text := trim(coalesce(p_value, '')); n int; rid uuid;
begin
  perform public._greq(p_group, 2);
  if (select count(*) from public.group_assist_rules where group_id = p_group) >= 20 then
    raise exception 'စည်းမျဉ်း ၂၀ ခုထက် မထည့်နိုင်ပါ';
  end if;
  if p_kind = 'keyword' then
    if length(v) < 2 or length(v) > 200 then raise exception 'စကားလုံး ၂ လုံးမှ ၂၀၀ အတွင်းထည့်ပါ (comma ခြား)'; end if;
    if p_action not in ('hold','block') then raise exception 'action မမှန်ပါ'; end if;
  elsif p_kind = 'link' then
    v := null;
    if p_action not in ('hold','block') then raise exception 'action မမှန်ပါ'; end if;
  elsif p_kind in ('new_account','request_new_account') then
    if v !~ '^[0-9]+$' then raise exception 'ရက်အရေအတွက်ကို ဂဏန်းနဲ့ထည့်ပါ'; end if;
    n := v::int;
    if n < 1 or n > 90 then raise exception 'ရက် ၁ မှ ၉၀ အတွင်းထည့်ပါ'; end if;
    if p_kind = 'new_account' and p_action not in ('hold','block') then raise exception 'action မမှန်ပါ'; end if;
    if p_kind = 'request_new_account' and p_action <> 'decline' then raise exception 'action မမှန်ပါ'; end if;
  elsif p_kind = 'report_threshold' then
    if v !~ '^[0-9]+$' then raise exception 'Report အရေအတွက်ကို ဂဏန်းနဲ့ထည့်ပါ'; end if;
    n := v::int;
    if n < 2 or n > 50 then raise exception 'Report ၂ မှ ၅၀ အတွင်းထည့်ပါ'; end if;
    if p_action <> 'hold' then raise exception 'action မမှန်ပါ'; end if;
  else
    raise exception 'စည်းမျဉ်းအမျိုးအစား မမှန်ပါ';
  end if;
  insert into public.group_assist_rules (group_id, kind, value, action, created_by)
  values (p_group, p_kind, v, p_action, auth.uid()) returning id into rid;
  perform public._glog(p_group, 'assist_changed', null, null, null, 'added');
  return rid;
end $function$;
CREATE OR REPLACE FUNCTION public.group_assist_toggle(p_rule uuid, p_enabled boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare gid uuid;
begin
  select group_id into gid from public.group_assist_rules where id = p_rule;
  if gid is null then raise exception 'စည်းမျဉ်း မတွေ့ပါ'; end if;
  perform public._greq(gid, 2);
  update public.group_assist_rules set enabled = coalesce(p_enabled, false) where id = p_rule;
  perform public._glog(gid, 'assist_changed', null, null, null, case when p_enabled then 'on' else 'off' end);
end $function$;
CREATE OR REPLACE FUNCTION public.group_can_view(p_group uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.groups g
    where g.id = p_group
      and (not coalesce(g.is_private, false)
           or exists (select 1 from public.group_members m
                      where m.group_id = p_group and m.user_id = auth.uid() and m.status = 'active'))
  );
$function$;
CREATE OR REPLACE FUNCTION public.group_decide_request(p_group uuid, p_user uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare tname text;
begin
  perform public._greq(p_group, 1);
  select pp.display_name into tname from public.public_profiles pp where pp.id = p_user;
  if p_approve then
    update public.group_members set status = 'active' where group_id = p_group and user_id = p_user and status = 'pending';
    perform public._glog(p_group, 'request_approved', p_user, tname, null, null);
  else
    delete from public.group_members where group_id = p_group and user_id = p_user and status = 'pending';
    perform public._glog(p_group, 'request_declined', p_user, tname, null, null);
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.group_event_create(p_group uuid, p_title text, p_details text, p_location text, p_starts timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare nid uuid;
begin
  if not public.group_is_member(p_group) then raise exception 'အဖွဲ့ဝင်မှ Event တင်လို့ရပါမယ်'; end if;
  insert into public.group_events (group_id, user_id, title, details, location, starts_at)
  values (p_group, auth.uid(), trim(p_title), nullif(trim(coalesce(p_details, '')), ''), nullif(trim(coalesce(p_location, '')), ''), p_starts)
  returning id into nid;
  return nid;
end $function$;
CREATE OR REPLACE FUNCTION public.group_event_delete(p_event uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare ev public.group_events;
begin
  select * into ev from public.group_events where id = p_event;
  if not found then return; end if;
  if ev.user_id <> auth.uid() and not exists (
       select 1 from public.group_members m
       where m.group_id = ev.group_id and m.user_id = auth.uid() and m.status = 'active' and m.role <> 'member'
     ) then
    raise exception 'ဖျက်ခွင့်မရှိပါ';
  end if;
  delete from public.group_events where id = p_event;
end $function$;
CREATE OR REPLACE FUNCTION public.group_events_list(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.group_can_view(p_group) then raise exception 'Group ကို ကြည့်ခွင့်မရှိပါ'; end if;
  return coalesce((
    select jsonb_agg(t order by t.past, case when t.past then null else t.starts_at end asc, t.starts_at desc) from (
      select e.id, e.user_id as uid, pp.display_name as name, pp.avatar_url as avatar,
             e.title, e.details, e.location, e.starts_at, e.created_at,
             (e.starts_at < now() - interval '3 hours') as past,
             (e.user_id = auth.uid()) as mine
      from public.group_events e
      left join public.public_profiles pp on pp.id = e.user_id
      where e.group_id = p_group
      order by e.starts_at desc
      limit 100
    ) t), '[]'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.group_insights(p_group uuid, p_days integer DEFAULT 28)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  d int := case when p_days in (7, 28, 90) then p_days else 28 end;
  t0 timestamptz := now() - make_interval(days => (case when p_days in (7, 28, 90) then p_days else 28 end));
  t1 timestamptz := now() - make_interval(days => 2 * (case when p_days in (7, 28, 90) then p_days else 28 end));
  d0 timestamptz := date_trunc('day', now()) - make_interval(days => (case when p_days in (7, 28, 90) then p_days else 28 end) - 1);
  ft text;
begin
  perform public._greq(p_group, 2);
  select g.feed_type into ft from public.groups g where g.id = p_group;

  return (
    with
      gp as (select p.id, p.user_id, p.created_at, p.body, p.author_name
               from public.posts p where p.group_id = p_group and not p.group_pending),
      gc as (select c.user_id, p.id as post_id, coalesce((to_jsonb(c)->>'created_at')::timestamptz, now()) as ts
               from public.comments c join gp p on p.id = c.post_id),
      gr as (select r.user_id, p.id as post_id, coalesce((to_jsonb(r)->>'created_at')::timestamptz, now()) as ts
               from public.reactions r join gp p on p.id = r.post_id),
      gm as (select m.user_id, m.created_at as ts
               from public.group_members m where m.group_id = p_group and m.status = 'active'),
      dp as (select date_trunc('day', created_at) as day, count(*) as c from gp where created_at >= d0 group by 1),
      dc as (select date_trunc('day', ts) as day, count(*) as c from gc where ts >= d0 group by 1),
      dr as (select date_trunc('day', ts) as day, count(*) as c from gr where ts >= d0 group by 1),
      dm as (select date_trunc('day', ts) as day, count(*) as c from gm where ts >= d0 group by 1)
    select jsonb_build_object(
      'days', d,
      'feed_type', coalesce(ft, 'main'),
      'members_total', (select count(*) from gm),
      'posts', jsonb_build_object(
         'now', (select count(*) from gp where created_at >= t0),
         'prev', (select count(*) from gp where created_at >= t1 and created_at < t0)),
      'comments', jsonb_build_object(
         'now', (select count(*) from gc where ts >= t0),
         'prev', (select count(*) from gc where ts >= t1 and ts < t0)),
      'reactions', jsonb_build_object(
         'now', (select count(*) from gr where ts >= t0),
         'prev', (select count(*) from gr where ts >= t1 and ts < t0)),
      'new_members', jsonb_build_object(
         'now', (select count(*) from gm where ts >= t0),
         'prev', (select count(*) from gm where ts >= t1 and ts < t0)),
      'active', jsonb_build_object(
         'now', (select count(distinct u) from (
                   select user_id as u from gp where created_at >= t0
                   union all select user_id from gc where ts >= t0
                   union all select user_id from gr where ts >= t0) x),
         'prev', (select count(distinct u) from (
                   select user_id as u from gp where created_at >= t1 and created_at < t0
                   union all select user_id from gc where ts >= t1 and ts < t0
                   union all select user_id from gr where ts >= t1 and ts < t0) y)),
      'daily', (select jsonb_agg(jsonb_build_object(
                   'd', to_char(s.day, 'MM-DD'),
                   'posts', coalesce(dp.c, 0), 'comments', coalesce(dc.c, 0),
                   'reactions', coalesce(dr.c, 0), 'members', coalesce(dm.c, 0)) order by s.day)
                from generate_series(d0, date_trunc('day', now()), interval '1 day') as s(day)
                left join dp on dp.day = s.day left join dc on dc.day = s.day
                left join dr on dr.day = s.day left join dm on dm.day = s.day),
      'top_posts', coalesce((select jsonb_agg(jsonb_build_object(
                     'id', t.id, 'body', left(coalesce(t.body, ''), 140), 'author', t.author_name,
                     'reactions', t.rc, 'comments', t.cc) order by t.rc + t.cc desc, t.created_at desc)
                   from (select p.id, p.body, p.author_name, p.created_at,
                                (select count(*) from gr where gr.post_id = p.id) as rc,
                                (select count(*) from gc where gc.post_id = p.id) as cc
                           from gp p where p.created_at >= t0
                          order by (select count(*) from gr where gr.post_id = p.id) + (select count(*) from gc where gc.post_id = p.id) desc,
                                   p.created_at desc
                          limit 5) t), '[]'::jsonb),
      'top_people', coalesce((select jsonb_agg(jsonb_build_object(
                     'name', coalesce(pp.display_name, 'Oyez! user'), 'avatar', pp.avatar_url, 'count', z.n) order by z.n desc)
                   from (select u, sum(n) as n from (
                            select user_id as u, count(*) as n from gp where created_at >= t0 group by user_id
                            union all
                            select user_id as u, count(*) as n from gc where ts >= t0 group by user_id) q
                          group by u order by sum(n) desc limit 5) z
                   left join public.public_profiles pp on pp.id = z.u), '[]'::jsonb)
    )
  );
end $function$;
CREATE OR REPLACE FUNCTION public.group_is_member(p_group uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.group_members m
                 where m.group_id = p_group and m.user_id = auth.uid() and m.status = 'active');
$function$;
CREATE OR REPLACE FUNCTION public.group_manage_summary(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  g record;
  since timestamptz := now() - interval '28 days';
  since2 timestamptz := now() - interval '56 days';
begin
  perform public._greq(p_group, 1);
  select * into g from public.groups where id = p_group;
  return jsonb_build_object(
    'role', (select m.role from public.group_members m where m.group_id = p_group and m.user_id = auth.uid()),
    'name', g.name, 'description', g.description, 'feed_type', g.feed_type, 'is_private', g.is_private,
    'paused', g.paused, 'post_approval', g.post_approval,
    'features', coalesce(g.features, '{}'::jsonb), 'announcement', coalesce(g.announcement, ''), 'rules', coalesce(g.rules, ''),
    'reported', (select count(distinct x.post_id) from public.post_reports x join public.posts p on p.id = x.post_id
                 where p.group_id = p_group
                   and not exists (select 1 from public.group_report_actions a where a.group_id = p_group and a.post_id = x.post_id)),
    'pending_posts', (select count(*) from public.posts p where p.group_id = p_group and p.group_pending
                      and not exists (select 1 from public.group_spam_flags f where f.group_id = p_group and f.post_id = p.id)),
    'spam', (select count(*) from public.posts p join public.group_spam_flags f on f.post_id = p.id and f.group_id = p_group
             where p.group_id = p_group and p.group_pending),
    'alerts', (select count(*) from public.group_alerts a where a.group_id = p_group and not a.handled),
    'assist_rules', (select count(*) from public.group_assist_rules a where a.group_id = p_group and a.enabled),
    'scheduled', (select count(*) from public.group_scheduled_posts s where s.group_id = p_group and s.status = 'scheduled'),
    'requests', (select count(*) from public.group_members m where m.group_id = p_group and m.status = 'pending'),
    'posts', (select count(*) from public.posts p where p.group_id = p_group and not p.group_pending and p.created_at >= since),
    'posts_prev', (select count(*) from public.posts p where p.group_id = p_group and not p.group_pending and p.created_at >= since2 and p.created_at < since),
    'comments', (select count(*) from public.comments c join public.posts p on p.id = c.post_id
                 where p.group_id = p_group and coalesce((to_jsonb(c)->>'created_at')::timestamptz, now()) >= since),
    'comments_prev', (select count(*) from public.comments c join public.posts p on p.id = c.post_id
                 where p.group_id = p_group and coalesce((to_jsonb(c)->>'created_at')::timestamptz, now()) >= since2
                   and coalesce((to_jsonb(c)->>'created_at')::timestamptz, now()) < since),
    'reactions', (select count(*) from public.reactions r join public.posts p on p.id = r.post_id
                 where p.group_id = p_group and coalesce((to_jsonb(r)->>'created_at')::timestamptz, now()) >= since),
    'reactions_prev', (select count(*) from public.reactions r join public.posts p on p.id = r.post_id
                 where p.group_id = p_group and coalesce((to_jsonb(r)->>'created_at')::timestamptz, now()) >= since2
                   and coalesce((to_jsonb(r)->>'created_at')::timestamptz, now()) < since)
  );
end $function$;
CREATE OR REPLACE FUNCTION public.group_member_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if exists (select 1 from public.group_members m
             where m.group_id = new.group_id and m.user_id = new.user_id and m.status = 'banned') then
    raise exception 'ဒီ Group မှာ ပိတ်ပင်ခံထားရလို့ Join မရပါ';
  end if;
  if new.role = 'member' and exists (select 1 from public.groups g where g.id = new.group_id and g.paused) then
    raise exception 'ဒီ Group ကို ခေတ္တရပ်ထားလို့ Join မရပါ';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.group_member_status()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.role = 'member' then
    new.status := case
      when exists (select 1 from public.groups g where g.id = new.group_id and g.is_private)
        then 'pending' else 'active' end;
  else
    new.status := 'active';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.group_members_list(p_group uuid, p_filter text DEFAULT 'all'::text)
 RETURNS TABLE(uid uuid, display_name text, username text, avatar_url text, role text, status text, joined_at timestamp with time zone, badge text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select m.user_id, pp.display_name, pp.username, pp.avatar_url, m.role, m.status, m.created_at, m.badge
    from public.group_members m left join public.public_profiles pp on pp.id = m.user_id
    where m.group_id = p_group
      and case p_filter
            when 'banned' then m.status = 'banned'
            when 'staff'  then m.status = 'active' and m.role <> 'member'
            else m.status = 'active' end
    order by case m.role when 'owner' then 0 when 'admin' then 1 when 'moderator' then 2 else 3 end, m.created_at
    limit 300;
end $function$;
CREATE OR REPLACE FUNCTION public.group_members_notify_del()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or old.user_id = auth.uid() then return old; end if;   -- self-leave / system: no notice
  if old.status = 'pending' then
    perform public._gnotify(old.group_id, old.user_id, 'request_declined', 'ဝင်ခွင့်တောင်းဆိုမှုကို ငြင်းလိုက်ပါတယ်');
  elsif old.status = 'banned' then
    perform public._gnotify(old.group_id, old.user_id, 'member_unbanned', 'ပိတ်ပင်မှုကို ဖြုတ်ပေးလိုက်ပါပြီ၊ ပြန် Join လုပ်နိုင်ပါပြီ');
  else
    perform public._gnotify(old.group_id, old.user_id, 'member_removed', 'Group ကနေ ဖယ်ရှားလိုက်ပါတယ်');
  end if;
  return old;
end $function$;
CREATE OR REPLACE FUNCTION public.group_members_notify_ins()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if exists (select 1 from public.group_members m where m.group_id = new.group_id and m.user_id = new.user_id and m.status = 'pending') then
    perform public._gnotify_staff(new.group_id, 'staff_request', 'ဝင်ခွင့်တောင်းသူ အသစ် ရှိပါတယ်');
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.group_members_notify_upd()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.role is distinct from old.role and new.status = 'active' then
    perform public._gnotify(new.group_id, new.user_id, 'role_changed',
      case new.role when 'admin' then 'သင့်ကို Admin အဖြစ် ခန့်အပ်လိုက်ပါတယ်'
                    when 'moderator' then 'သင့်ကို Moderator အဖြစ် ခန့်အပ်လိုက်ပါတယ်'
                    else 'သင့် role ကို Member အဖြစ် ပြောင်းလိုက်ပါတယ်' end);
  end if;
  if old.status = 'pending' and new.status = 'active' then
    perform public._gnotify(new.group_id, new.user_id, 'request_approved', 'ဝင်ခွင့်တောင်းဆိုမှုကို လက်ခံလိုက်ပါပြီ');
  end if;
  if old.status <> 'banned' and new.status = 'banned' then
    perform public._gnotify(new.group_id, new.user_id, 'member_banned', 'Group ကနေ ပိတ်ပင်လိုက်ပါတယ်');
  end if;
  if new.badge is distinct from old.badge and new.badge is not null then
    perform public._gnotify(new.group_id, new.user_id, 'badge_changed', 'Badge ရရှိပါတယ်: ' || new.badge);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.group_members_view(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me uuid := auth.uid();
  priv boolean;
  ok boolean;
begin
  select coalesce(g.is_private, false) into priv from public.groups g where g.id = p_group;
  if not found then raise exception 'Group မတွေ့ပါ'; end if;
  ok := exists (select 1 from public.group_members m
                where m.group_id = p_group and m.user_id = me and m.status = 'active');
  if priv and not ok then raise exception 'Private group ပါ - အဖွဲ့ဝင်မှ ကြည့်ရမယ်'; end if;

  return coalesce((
    select jsonb_agg(t order by t.rk, t.joined)
    from (
      select m.user_id as uid, pp.display_name as name, pp.username as username, pp.avatar_url as avatar,
             m.role as role,
             case m.role when 'owner' then 0 when 'admin' then 1 when 'moderator' then 2 else 3 end as rk,
             m.created_at as joined,
             s.id as shop_id, s.name as shop_name, s.avatar_url as shop_avatar, c.label as shop_category
      from public.group_members m
      left join public.public_profiles pp on pp.id = m.user_id
      left join public.shops s on s.owner_id = m.user_id and s.verified
      left join public.shop_categories c on c.id = s.category_id
      where m.group_id = p_group and m.status = 'active'
      order by 6, m.created_at
      limit 500
    ) t
  ), '[]'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.group_my_post_count(p_group uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select count(*)::int from public.posts p
  where p.group_id = p_group and p.user_id = auth.uid() and not coalesce(p.group_pending, false);
$function$;
CREATE OR REPLACE FUNCTION public.group_my_state(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare g record; r text;
begin
  select gg.paused, gg.post_approval, gg.feed_type, gg.features, gg.announcement, gg.rules, gg.cover_url
    into g from public.groups gg where gg.id = p_group;
  select m.role into r from public.group_members m
   where m.group_id = p_group and m.user_id = auth.uid() and m.status = 'active';
  return jsonb_build_object(
    'role', coalesce(r, ''),
    'paused', coalesce(g.paused, false),
    'post_approval', coalesce(g.post_approval, false),
    'feed_type', coalesce(g.feed_type, 'main'),
    'my_pending', (select count(*) from public.posts p where p.group_id = p_group and p.user_id = auth.uid() and p.group_pending),
    'announcement', case when coalesce((g.features->>'announcements')::boolean, false) then coalesce(g.announcement, '') else '' end,
    'rules', case when coalesce((g.features->>'rules')::boolean, false) then coalesce(g.rules, '') else '' end,
    'cover_url', coalesce(g.cover_url, '')
  );
end $function$;
CREATE OR REPLACE FUNCTION public.group_pending_posts(p_group uuid)
 RETURNS TABLE(post_id uuid, uid uuid, author_name text, author_avatar text, body text, image_url text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select p.id, p.user_id, p.author_name, p.author_avatar, p.body, p.image_url, p.created_at
    from public.posts p
    where p.group_id = p_group and p.group_pending
      and not exists (select 1 from public.group_spam_flags f where f.group_id = p_group and f.post_id = p.id)
    order by p.created_at asc limit 100;
end $function$;
CREATE OR REPLACE FUNCTION public.group_photos(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.group_can_view(p_group) then raise exception 'Group ကို ကြည့်ခွင့်မရှိပါ'; end if;
  return coalesce((
    select jsonb_agg(t) from (
      select p.id as post_id, p.image_url as image_url, p.images as images, p.created_at as created_at
      from public.posts p
      where p.group_id = p_group and not coalesce(p.group_pending, false)
        and (coalesce(p.image_url, '') <> '' or coalesce(jsonb_array_length(p.images), 0) > 0)
      order by p.created_at desc
      limit 150
    ) t), '[]'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.group_publish_due(p_group uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; n int := 0;
begin
  for r in select * from public.group_scheduled_posts s
            where s.status = 'scheduled' and s.scheduled_at <= now() and (p_group is null or s.group_id = p_group)
            order by s.scheduled_at for update skip locked limit 50 loop
    begin
      insert into public.posts (user_id, body, author_name, author_avatar, group_id, feed_type, audience)
      values (r.user_id, r.body, r.author_name, r.author_avatar, r.group_id,
              (select g.feed_type from public.groups g where g.id = r.group_id), 'public');
      update public.group_scheduled_posts set status = 'published', published_at = now() where id = r.id;
      insert into public.group_activity_log (group_id, actor_id, actor_name, action)
        values (r.group_id, r.user_id, r.author_name, 'scheduled_published');
      n := n + 1;
    exception when others then
      update public.group_scheduled_posts set status = 'failed', error = left(sqlerrm, 200) where id = r.id;
    end;
  end loop;
  return n;
end $function$;
CREATE OR REPLACE FUNCTION public.group_remove_member(p_group uuid, p_user uuid, p_ban boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare my int := public._grank(p_group); tr int := public._grank(p_group, p_user); tname text; st text;
begin
  perform public._greq(p_group, 1);
  if p_user = auth.uid() then raise exception 'ကိုယ့်ကိုယ်ကို မဖယ်ရပါ'; end if;
  select m.status into st from public.group_members m where m.group_id = p_group and m.user_id = p_user;
  if st is null then raise exception 'အဖွဲ့ဝင် မဟုတ်ပါ'; end if;
  if tr >= my then raise exception 'ဒီသူကို မဖယ်နိုင်ပါ (role တူ သို့ ပိုမြင့်နေတယ်)'; end if;
  select pp.display_name into tname from public.public_profiles pp where pp.id = p_user;
  if p_ban then
    update public.group_members set status = 'banned', role = 'member' where group_id = p_group and user_id = p_user;
    perform public._glog(p_group, 'member_banned', p_user, tname, null, null);
  else
    delete from public.group_members where group_id = p_group and user_id = p_user;
    perform public._glog(p_group, 'member_removed', p_user, tname, null, null);
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.group_reported_posts(p_group uuid)
 RETURNS TABLE(post_id uuid, uid uuid, author_name text, author_avatar text, body text, image_url text, created_at timestamp with time zone, reports bigint, reasons text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select p.id, p.user_id, p.author_name, p.author_avatar, p.body, p.image_url, p.created_at,
           count(*)::bigint, string_agg(distinct x.reason, ' | ')
    from public.posts p join public.post_reports x on x.post_id = p.id
    where p.group_id = p_group
      and not exists (select 1 from public.group_report_actions a where a.group_id = p_group and a.post_id = p.id)
    group by p.id
    order by count(*) desc, p.created_at desc limit 100;
end $function$;
CREATE OR REPLACE FUNCTION public.group_request_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; acct timestamptz; days int; uname text;
begin
  if new.status <> 'pending' then return new; end if;
  select u.created_at into acct from auth.users u where u.id = new.user_id;
  for r in select * from public.group_assist_rules a
            where a.group_id = new.group_id and a.enabled and a.kind = 'request_new_account' loop
    days := case when r.value ~ '^[0-9]+$' then r.value::int else 7 end;
    if acct is not null and acct > now() - make_interval(days => days) then
      select pp.display_name into uname from public.public_profiles pp where pp.id = new.user_id;
      delete from public.group_members where group_id = new.group_id and user_id = new.user_id;
      perform public._galert(new.group_id, 'auto_declined', null, new.user_id, uname, 'အကောင့်အသစ်ဖြစ်လို့ ဝင်ခွင့်ကို အလိုအလျောက် ငြင်းခဲ့တယ်');
      exit;
    end if;
  end loop;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.group_requests_list(p_group uuid)
 RETURNS TABLE(uid uuid, display_name text, username text, avatar_url text, joined_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select m.user_id, pp.display_name, pp.username, pp.avatar_url, m.created_at
    from public.group_members m left join public.public_profiles pp on pp.id = m.user_id
    where m.group_id = p_group and m.status = 'pending'
    order by m.created_at limit 200;
end $function$;
CREATE OR REPLACE FUNCTION public.group_review_post(p_post uuid, p_action text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p record;
begin
  select pp.id, pp.group_id, pp.user_id, pp.author_name into p from public.posts pp where pp.id = p_post;
  if p.id is null or p.group_id is null then raise exception 'Post မတွေ့ပါ'; end if;
  perform public._greq(p.group_id, 1);
  if p_action = 'approve' then
    update public.posts set group_pending = false, audience = 'public' where id = p_post and group_pending;
    delete from public.group_spam_flags where post_id = p_post;
    perform public._glog(p.group_id, 'post_approved', p.user_id, p.author_name, p_post, null);
  elsif p_action = 'reject' then
    delete from public.group_spam_flags where post_id = p_post;
    delete from public.posts where id = p_post and group_pending;
    perform public._glog(p.group_id, 'post_rejected', p.user_id, p.author_name, p_post, null);
  elsif p_action = 'remove' then
    insert into public.group_report_actions (group_id, post_id, action, actor_id) values (p.group_id, p_post, 'removed', auth.uid())
      on conflict (group_id, post_id) do update set action = 'removed', actor_id = auth.uid(), created_at = now();
    delete from public.group_spam_flags where post_id = p_post;
    delete from public.posts where id = p_post;
    perform public._glog(p.group_id, 'post_removed', p.user_id, p.author_name, p_post, null);
  elsif p_action = 'keep' then
    insert into public.group_report_actions (group_id, post_id, action, actor_id) values (p.group_id, p_post, 'kept', auth.uid())
      on conflict (group_id, post_id) do update set action = 'kept', actor_id = auth.uid(), created_at = now();
    perform public._glog(p.group_id, 'report_dismissed', p.user_id, p.author_name, p_post, null);
  else
    raise exception 'action မမှန်ပါ';
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.group_review_post_detail(p_post uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p record;
begin
  select * into p from public.posts where id = p_post;
  if p.id is null or p.group_id is null then raise exception 'Post မတွေ့ပါ'; end if;
  perform public._greq(p.group_id, 1);
  return jsonb_build_object(
    'id', p.id, 'group_id', p.group_id, 'user_id', p.user_id,
    'author_name', p.author_name, 'author_avatar', p.author_avatar,
    'body', p.body, 'image_url', p.image_url, 'images', p.images, 'video_url', p.video_url,
    'link_url', p.link_url, 'link_cta', p.link_cta,
    'location', p.location, 'feeling', p.feeling, 'tags', p.tags, 'shop_products', p.shop_products,
    'created_at', p.created_at, 'audience', p.audience, 'pending', p.group_pending,
    'spam_reason', (select f.reason from public.group_spam_flags f where f.post_id = p.id limit 1),
    'reports', coalesce((select jsonb_agg(x.reason) from public.post_reports x where x.post_id = p.id), '[]'::jsonb),
    'reaction_count', (select count(*) from public.reactions r where r.post_id = p.id),
    'comment_count', (select count(*) from public.comments c where c.post_id = p.id)
  );
end $function$;
CREATE OR REPLACE FUNCTION public.group_schedule_cancel(p_sched uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record;
begin
  select * into s from public.group_scheduled_posts where id = p_sched;
  if s.id is null then raise exception 'မတွေ့ပါ'; end if;
  perform public._greq(s.group_id, 1);
  if s.user_id <> auth.uid() and public._grank(s.group_id) < 2 then raise exception 'တခြားသူ schedule ကို Admin ပဲ ဖျက်နိုင်ပါတယ်'; end if;
  update public.group_scheduled_posts set status = 'cancelled' where id = p_sched and status in ('scheduled','failed');
  perform public._glog(s.group_id, 'schedule_cancelled', null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_schedule_post(p_group uuid, p_body text, p_at timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b text := trim(coalesce(p_body, '')); sid uuid; nm text; av text;
begin
  perform public._greq(p_group, 1);
  if length(b) < 1 or length(b) > 5000 then raise exception 'စာသား ၁ မှ ၅၀၀၀ လုံးအတွင်း ထည့်ပါ'; end if;
  if p_at is null or p_at < now() + interval '1 minute' then raise exception 'အချိန်ကို အနာဂတ်မှာ ရွေးပါ'; end if;
  if p_at > now() + interval '365 days' then raise exception 'တစ်နှစ်အတွင်းပဲ ရွေးနိုင်ပါတယ်'; end if;
  select pp.display_name, pp.avatar_url into nm, av from public.public_profiles pp where pp.id = auth.uid();
  insert into public.group_scheduled_posts (group_id, user_id, author_name, author_avatar, body, scheduled_at)
  values (p_group, auth.uid(), coalesce(nm, 'Oyez! user'), av, b, p_at) returning id into sid;
  perform public._glog(p_group, 'post_scheduled', null, null, null, null);
  return sid;
end $function$;
CREATE OR REPLACE FUNCTION public.group_scheduled_list(p_group uuid)
 RETURNS TABLE(sched_id uuid, uid uuid, author_name text, body text, scheduled_at timestamp with time zone, status text, error text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select s.id, s.user_id, s.author_name, s.body, s.scheduled_at, s.status, s.error
    from public.group_scheduled_posts s
    where s.group_id = p_group and s.status in ('scheduled','failed')
    order by s.scheduled_at asc limit 100;
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_announcement(p_group uuid, p_text text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t text := nullif(trim(coalesce(p_text, '')), '');
begin
  perform public._greq(p_group, 2);
  if not coalesce((select (features->>'announcements')::boolean from public.groups where id = p_group), false) then
    raise exception 'Add features မှာ Announcements ကို အရင်ဖွင့်ပါ';
  end if;
  if t is not null and length(t) > 1000 then raise exception 'စာလုံး ၁၀၀၀ ထက် မကျော်ရပါ'; end if;
  update public.groups set announcement = t, announcement_at = case when t is null then null else now() end where id = p_group;
  perform public._glog(p_group, 'announcement_changed', null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_badge(p_group uuid, p_user uuid, p_badge text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b text := nullif(trim(coalesce(p_badge, '')), ''); tname text;
begin
  perform public._greq(p_group, 2);
  if not coalesce((select (features->>'badges')::boolean from public.groups where id = p_group), false) then
    raise exception 'Add features မှာ Member badges ကို အရင်ဖွင့်ပါ';
  end if;
  if b is not null and length(b) > 30 then raise exception 'Badge စာလုံး ၃၀ ထက် မကျော်ရပါ'; end if;
  update public.group_members set badge = b where group_id = p_group and user_id = p_user and status = 'active';
  select pp.display_name into tname from public.public_profiles pp where pp.id = p_user;
  perform public._glog(p_group, 'badge_changed', p_user, tname, null, b);
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_cover(p_group uuid, p_url text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u text := nullif(trim(coalesce(p_url, '')), '');
begin
  perform public._greq(p_group, 2);
  if u is not null and (u !~ '^https://' or length(u) > 500) then raise exception 'ပုံ link မမှန်ပါ'; end if;
  update public.groups set cover_url = u where id = p_group;
  perform public._glog(p_group, 'cover_changed', null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_features(p_group uuid, p_features jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public._greq(p_group, 2);
  update public.groups set features = jsonb_build_object(
    'announcements', coalesce((p_features->>'announcements')::boolean, false),
    'rules', coalesce((p_features->>'rules')::boolean, false),
    'badges', coalesce((p_features->>'badges')::boolean, false)
  ) where id = p_group;
  perform public._glog(p_group, 'features_changed', null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_paused(p_group uuid, p_paused boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public._greq(p_group, 3);
  update public.groups set paused = coalesce(p_paused, false) where id = p_group;
  perform public._glog(p_group, case when p_paused then 'group_paused' else 'group_resumed' end, null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_role(p_group uuid, p_user uuid, p_role text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare my int := public._grank(p_group); tr int := public._grank(p_group, p_user); tname text;
begin
  perform public._greq(p_group, 2);
  if p_role not in ('admin','moderator','member') then raise exception 'role မမှန်ပါ'; end if;
  if p_role = 'admin' and my < 3 then raise exception 'Admin ခန့်ခွင့် Owner သာရှိပါတယ်'; end if;
  if not exists (select 1 from public.group_members m where m.group_id = p_group and m.user_id = p_user and m.status = 'active') then
    raise exception 'အဖွဲ့ဝင် မဟုတ်ပါ';
  end if;
  if tr >= my then raise exception 'ဒီသူ့ role ကို မပြောင်းနိုင်ပါ'; end if;
  update public.group_members set role = p_role where group_id = p_group and user_id = p_user;
  select pp.display_name into tname from public.public_profiles pp where pp.id = p_user;
  perform public._glog(p_group, 'role_changed', p_user, tname, null, p_role);
end $function$;
CREATE OR REPLACE FUNCTION public.group_set_rules(p_group uuid, p_text text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t text := nullif(trim(coalesce(p_text, '')), '');
begin
  perform public._greq(p_group, 2);
  if not coalesce((select (features->>'rules')::boolean from public.groups where id = p_group), false) then
    raise exception 'Add features မှာ Group rules ကို အရင်ဖွင့်ပါ';
  end if;
  if t is not null and length(t) > 3000 then raise exception 'စာလုံး ၃၀၀၀ ထက် မကျော်ရပါ'; end if;
  update public.groups set rules = t where id = p_group;
  perform public._glog(p_group, 'rules_changed', null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_spam_posts(p_group uuid)
 RETURNS TABLE(post_id uuid, uid uuid, author_name text, author_avatar text, body text, image_url text, created_at timestamp with time zone, reports bigint, reasons text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select p.id, p.user_id, p.author_name, p.author_avatar, p.body, p.image_url, p.created_at, 0::bigint, f.reason
    from public.posts p join public.group_spam_flags f on f.post_id = p.id and f.group_id = p_group
    where p.group_id = p_group and p.group_pending
    order by p.created_at asc limit 100;
end $function$;
CREATE OR REPLACE FUNCTION public.group_unban(p_group uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare tname text;
begin
  perform public._greq(p_group, 2);
  delete from public.group_members where group_id = p_group and user_id = p_user and status = 'banned';
  select pp.display_name into tname from public.public_profiles pp where pp.id = p_user;
  perform public._glog(p_group, 'member_unbanned', p_user, tname, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.group_update_settings(p_group uuid, p_name text, p_description text, p_post_approval boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n text := trim(coalesce(p_name, ''));
begin
  perform public._greq(p_group, 2);
  if length(n) < 2 or length(n) > 60 then raise exception 'Group နာမည် စာလုံး ၂ မှ ၆၀ အတွင်းထည့်ပါ'; end if;
  update public.groups
     set name = n, description = nullif(trim(coalesce(p_description, '')), ''), post_approval = coalesce(p_post_approval, false)
   where id = p_group;
  perform public._glog(p_group, 'settings_changed', null, null, null, null);
end $function$;
CREATE OR REPLACE FUNCTION public.groups_lock_feed_type()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.feed_type is distinct from old.feed_type or new.shop_id is distinct from old.shop_id then
    raise exception 'feed_type / shop_id ပြောင်းလို့မရပါ';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.groups_notify_upd()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.announcement is distinct from old.announcement and new.announcement is not null then
    perform public._gnotify_members(new.id, 'announcement', 'Announcement အသစ်: ' || left(new.announcement, 80));
  end if;
  if new.paused is distinct from old.paused then
    perform public._gnotify_members(new.id, case when new.paused then 'paused' else 'resumed' end,
      case when new.paused then 'Group ကို ခေတ္တရပ်ထားပါတယ်' else 'Group ကို ပြန်ဖွင့်ပါပြီ' end);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  u text := nullif(lower(coalesce(new.raw_user_meta_data->>'username', '')), '');
  n text := coalesce(new.raw_user_meta_data->>'display_name', '');
begin
  begin
    insert into public.profiles (id, username, display_name) values (new.id, u, n);
  exception when unique_violation or check_violation then
    insert into public.profiles (id, display_name) values (new.id, n)
    on conflict (id) do nothing;
  end;
  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION public.hide_user(p_user uuid)
 RETURNS void
 LANGUAGE sql
AS $function$
  insert into public.relationship_log (user_id, other_id, kind) values (auth.uid(), p_user, 'hidden')
  on conflict (user_id, other_id, kind) do nothing
$function$;
CREATE OR REPLACE FUNCTION public.is_blocked(other uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.blocks
    where (blocker_id = auth.uid() and blocked_id = other)
       or (blocker_id = other and blocked_id = auth.uid())
  )
$function$;
CREATE OR REPLACE FUNCTION public.is_friend(a uuid, b uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.friendships
    where status = 'accepted'
      and ((requester_id = a and addressee_id = b) or (requester_id = b and addressee_id = a))
  )
$function$;
CREATE OR REPLACE FUNCTION public.is_member(gid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.group_members
    where group_id = gid and user_id = auth.uid() and status = 'active'
  )
$function$;
CREATE OR REPLACE FUNCTION public.is_notif_muted(actor uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.relationship_log
    where user_id = auth.uid() and other_id = actor and kind = 'notif_off'
  )
$function$;
CREATE OR REPLACE FUNCTION public.is_safe_link(p text)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
declare rest text; auth text; host text;
begin
  if p is null or length(p) = 0 or length(p) > 300 then return false; end if;
  if p ~ '[[:space:][:cntrl:]\\]' then return false; end if;
  if p ~* '^mailto:[A-Za-z0-9._%+-]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,}$' then return true; end if;
  if p ~ '^tg://resolve\?domain=[A-Za-z0-9_]{3,32}$' then return true; end if;
  if p !~* '^https://' then return false; end if;
  rest := regexp_replace(p, '^https://', '', 'i');
  auth := split_part(split_part(split_part(rest, '/', 1), '?', 1), '#', 1);
  if auth like '%@%' then return false; end if;
  host := lower(auth);
  if host like '%:%' then
    if host !~ ':443$' then return false; end if;
    host := regexp_replace(host, ':443$', '');
  end if;
  if host ~ '^[0-9]+(\.[0-9]+){3}$' then return false; end if;
  if host ~ '(^|\.)xn--' then return false; end if;
  if host !~ '^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$' then return false; end if;
  if exists (select 1 from unnest(array['bit.ly','tinyurl.com','t.co','rebrand.ly','cutt.ly','is.gd','v.gd','goo.gl','ow.ly',
        'shorturl.at','shorturl.asia','tiny.cc','buff.ly','rb.gy','s.id','adf.ly','bl.ink','t.ly','clck.ru']) s
      where host = s or host like '%.' || s) then
    return false;
  end if;
  return true;
end $function$;
CREATE OR REPLACE FUNCTION public.is_shop_notif(p_type text, p_post uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p_type like 'order\_%' or p_type like 'oscard\_%'
      or p_type = 'group_agora'
      or (p_post is not null and exists (
            select 1 from public.posts p where p.id = p_post and p.feed_type = 'shops'))
$function$;
CREATE OR REPLACE FUNCTION public.is_user_restricted(p_user uuid, p_kinds text[])
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from user_restrictions
    where user_id = p_user and active and kind = any (p_kinds) and (until is null or until > now())
  );
$function$;
CREATE OR REPLACE FUNCTION public.log_block()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' then
    insert into public.relationship_log (user_id, other_id, kind)
    values (new.blocker_id, new.blocked_id, 'blocked') on conflict do nothing;
    return new;
  else
    delete from public.relationship_log
     where user_id = old.blocker_id and other_id = old.blocked_id and kind = 'blocked';
    return old;
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.log_unfollow()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is not null and old.follower_id = auth.uid() then
    insert into public.relationship_log (user_id, other_id, kind)
    values (old.follower_id, old.followee_id, 'unfollowed') on conflict do nothing;
  end if;
  return old;
end $function$;
CREATE OR REPLACE FUNCTION public.log_unfriend()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare other uuid;
begin
  if old.status = 'accepted' and auth.uid() is not null
     and auth.uid() in (old.requester_id, old.addressee_id) then
    other := case when old.requester_id = auth.uid() then old.addressee_id else old.requester_id end;
    insert into public.relationship_log (user_id, other_id, kind)
    values (auth.uid(), other, 'unfriended') on conflict do nothing;
  end if;
  return old;
end $function$;
CREATE OR REPLACE FUNCTION public.mark_interested(p_post uuid)
 RETURNS text[]
 LANGUAGE plpgsql
AS $function$
declare tps text[];
begin
  select topics into tps from public.posts where id = p_post;
  insert into public.post_feedback (user_id, post_id, kind) values (auth.uid(), p_post, 'interested')
    on conflict (user_id, post_id) do update set kind = 'interested', created_at = now();
  if tps is not null and array_length(tps, 1) > 0 then
    insert into public.user_interests (user_id, topic)
      select auth.uid(), t from unnest(tps) as t
      on conflict do nothing;
  end if;
  return coalesce(tps, '{}');
end $function$;
CREATE OR REPLACE FUNCTION public.mark_not_interested(p_post uuid)
 RETURNS text[]
 LANGUAGE plpgsql
AS $function$
declare
  tps text[];
  removed text[];
begin
  select topics into tps from public.posts where id = p_post;
  insert into public.post_feedback (user_id, post_id, kind) values (auth.uid(), p_post, 'not_interested')
    on conflict (user_id, post_id) do update set kind = 'not_interested', created_at = now();

  with d as (
    delete from public.user_interests
    where user_id = auth.uid() and topic = any (coalesce(tps, '{}'::text[]))
    returning topic
  )
  select coalesce(array_agg(topic), '{}'::text[]) into removed from d;

  return removed;
end $function$;
CREATE OR REPLACE FUNCTION public.mark_notifications_read()
 RETURNS void
 LANGUAGE sql
AS $function$
  update public.notifications set read = true where user_id = auth.uid() and read = false
$function$;
CREATE OR REPLACE FUNCTION public.mark_notifications_read_scoped(p_shops boolean)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.notifications n set read = true
  where n.user_id = auth.uid() and n.read = false
    and public.is_shop_notif(n.type, n.post_id) = coalesce(p_shops, false)
$function$;
CREATE OR REPLACE FUNCTION public.market_is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from app_admins where user_id = auth.uid());
$function$;
CREATE OR REPLACE FUNCTION public.market_item_delete(p_key text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not market_is_admin() then raise exception 'admin only'; end if;
  delete from market_items where key = p_key;
end $function$;
CREATE OR REPLACE FUNCTION public.market_item_upsert(p_key text, p_label text, p_value text, p_note text, p_sort integer DEFAULT 100)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not market_is_admin() then raise exception 'admin only'; end if;
  if p_key is null or length(trim(p_key)) = 0 or p_label is null or p_value is null then
    raise exception 'bad request';
  end if;
  insert into market_items (key, label, value, note, sort, updated_at)
  values (p_key, p_label, p_value, nullif(p_note, ''), coalesce(p_sort, 100), now())
  on conflict (key) do update
    set label = excluded.label, value = excluded.value, note = excluded.note,
        sort = excluded.sort, updated_at = now();
end $function$;
CREATE OR REPLACE FUNCTION public.mute_user_notifications(p_user uuid)
 RETURNS void
 LANGUAGE sql
AS $function$
  insert into public.relationship_log (user_id, other_id, kind) values (auth.uid(), p_user, 'notif_off')
  on conflict (user_id, other_id, kind) do nothing
$function$;
CREATE OR REPLACE FUNCTION public.my_restrictions()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'restrictions', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'reason', reason, 'until', until))
                               from user_restrictions
                               where user_id = auth.uid() and active and (until is null or until > now())), '[]'::jsonb),
    'warnings', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'message', message, 'created_at', created_at))
                           from user_warnings where user_id = auth.uid() and seen_at is null), '[]'::jsonb)
  );
$function$;
CREATE OR REPLACE FUNCTION public.my_tag_requests()
 RETURNS TABLE(post_id uuid, author_id uuid, author_name text, author_avatar text, body text, created_at timestamp with time zone)
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select pt.post_id, p.user_id, p.author_name, p.author_avatar, left(coalesce(p.body, ''), 140), pt.created_at
    from public.post_tags pt join public.posts p on p.id = pt.post_id
   where pt.user_id = auth.uid() and pt.status = 'pending'
   order by pt.created_at desc limit 100;
$function$;
CREATE OR REPLACE FUNCTION public.my_tag_status(p_post uuid)
 RETURNS text
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select status from public.post_tags where post_id = p_post and user_id = auth.uid();
$function$;
CREATE OR REPLACE FUNCTION public.notif_enabled(t text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when t in ('post_react', 'comment_react')
      then coalesce((select notify_react from public.user_settings where user_id = auth.uid()), true)
    when t in ('post_comment', 'comment_reply')
      then coalesce((select notify_comment from public.user_settings where user_id = auth.uid()), true)
    when t = 'follow'
      then coalesce((select notify_follow from public.user_settings where user_id = auth.uid()), true)
    when t in ('friend_request', 'friend_accept')
      then coalesce((select notify_friend from public.user_settings where user_id = auth.uid()), true)
    else true
  end
$function$;
CREATE OR REPLACE FUNCTION public.notif_push_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  u text;
  s text;
begin
  select value into u from push_config where key = 'fn_url';
  select value into s from push_config where key = 'secret';
  if u is null or s is null then
    return new;
  end if;
  perform net.http_post(
    url := u,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', s),
    body := jsonb_build_object('table', 'notifications', 'record', to_jsonb(new))
  );
  return new;
exception when others then
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notifications_scoped(p_shops boolean, p_limit integer DEFAULT 60)
 RETURNS SETOF notifications
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select n.* from public.notifications n
  where n.user_id = auth.uid()
    and public.is_shop_notif(n.type, n.post_id) = coalesce(p_shops, false)
    and (n.type like 'order\_%' or n.type like 'oscard\_%' or n.type like 'group\_%'
         or (public.notif_enabled(n.type) and not public.is_notif_muted(n.actor_id)))
  order by n.created_at desc
  limit greatest(least(coalesce(p_limit, 60), 200), 1)
$function$;
CREATE OR REPLACE FUNCTION public.notifications_unread_scoped(p_shops boolean)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select count(*)::int from public.notifications n
  where n.user_id = auth.uid() and n.read = false
    and public.is_shop_notif(n.type, n.post_id) = coalesce(p_shops, false)
    and (n.type like 'order\_%' or n.type like 'oscard\_%' or n.type like 'group\_%'
         or (public.notif_enabled(n.type) and not public.is_notif_muted(n.actor_id)))
$function$;
CREATE OR REPLACE FUNCTION public.notify_comment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare owner uuid; parent_author uuid; a record;
begin
  select user_id into owner from public.posts where id = new.post_id;
  select * into a from public._actor(new.user_id);

  if new.parent_id is not null then
    select user_id into parent_author from public.comments where id = new.parent_id;
    if parent_author is not null and parent_author <> new.user_id then
      insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, comment_id, body, dedupe_key)
      values (parent_author, new.user_id, a.nm, a.av, 'comment_reply', new.post_id, new.id, left(new.body, 80),
              'comment_reply:' || new.id)
      on conflict (dedupe_key) do nothing;
    end if;
  end if;

  -- post ပိုင်ရှင်ကိုလည်း အသိပေး (ကိုယ်တိုင် မဟုတ်ရင်၊ reply လက်ခံသူနဲ့ မတူရင်)
  if owner is not null and owner <> new.user_id and owner is distinct from parent_author then
    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, comment_id, body, dedupe_key)
    values (owner, new.user_id, a.nm, a.av, 'post_comment', new.post_id, new.id, left(new.body, 80),
            'post_comment:' || new.id)
    on conflict (dedupe_key) do nothing;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_comment_react()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare author uuid; pid uuid; a record;
begin
  if tg_op = 'DELETE' then
    delete from public.notifications where dedupe_key = 'comment_react:' || old.user_id || ':' || old.comment_id;
    return old;
  end if;
  select user_id, post_id into author, pid from public.comments where id = new.comment_id;
  if author is null or author = new.user_id then return new; end if;
  select * into a from public._actor(new.user_id);
  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, comment_id, kind, dedupe_key)
  values (author, new.user_id, a.nm, a.av, 'comment_react', pid, new.comment_id, new.kind,
          'comment_react:' || new.user_id || ':' || new.comment_id)
  on conflict (dedupe_key) do update set kind = excluded.kind, read = false, created_at = now();
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_favorite_post()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record;
begin
  if new.feed_type <> 'main' or new.group_id is not null or new.audience = 'only_me' then
    return new;
  end if;
  if new.wall_user_id is not null and new.wall_user_id <> new.user_id then
    return new;
  end if;

  select * into a from public._actor(new.user_id);

  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, body, dedupe_key)
  select f.user_id, new.user_id, a.nm, a.av, 'fav_post', new.id,
         left(coalesce(new.body, ''), 80),
         'fav_post:' || new.id || ':' || f.user_id
    from public.favorites f
   where f.other_id = new.user_id
     and f.user_id <> new.user_id
     and coalesce((select s.notify_favorite from public.user_settings s where s.user_id = f.user_id), true)
     and (public.is_friend(new.user_id, f.user_id)
          or (new.audience = 'public' and exists (
                select 1 from public.follows x
                 where x.follower_id = f.user_id and x.followee_id = new.user_id)))
  on conflict (dedupe_key) do nothing;

  return new;
exception when others then
  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION public.notify_follow()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record;
begin
  if tg_op = 'DELETE' then
    delete from public.notifications where dedupe_key = 'follow:' || old.follower_id || ':' || old.followee_id;
    return old;
  end if;
  select * into a from public._actor(new.follower_id);
  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, dedupe_key)
  values (new.followee_id, new.follower_id, a.nm, a.av, 'follow',
          'follow:' || new.follower_id || ':' || new.followee_id)
  on conflict (dedupe_key) do update set read = false, created_at = now();
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_friend()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record;
begin
  if tg_op = 'DELETE' then
    delete from public.notifications
    where dedupe_key in (
      'friend_request:' || old.requester_id || ':' || old.addressee_id,
      'friend_accept:' || old.addressee_id || ':' || old.requester_id
    );
    return old;
  end if;

  if tg_op = 'INSERT' then
    select * into a from public._actor(new.requester_id);
    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, dedupe_key)
    values (new.addressee_id, new.requester_id, a.nm, a.av, 'friend_request',
            'friend_request:' || new.requester_id || ':' || new.addressee_id)
    on conflict (dedupe_key) do update set read = false, created_at = now();
  elsif new.status = 'accepted' and old.status <> 'accepted' then
    select * into a from public._actor(new.addressee_id);
    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, dedupe_key)
    values (new.requester_id, new.addressee_id, a.nm, a.av, 'friend_accept',
            'friend_accept:' || new.addressee_id || ':' || new.requester_id)
    on conflict (dedupe_key) do update set read = false, created_at = now();
    delete from public.notifications
    where dedupe_key = 'friend_request:' || new.requester_id || ':' || new.addressee_id;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_post_react()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare owner uuid; a record;
begin
  if tg_op = 'DELETE' then
    delete from public.notifications where dedupe_key = 'post_react:' || old.user_id || ':' || old.post_id;
    return old;
  end if;
  select user_id into owner from public.posts where id = new.post_id;
  if owner is null or owner = new.user_id then return new; end if;
  select * into a from public._actor(new.user_id);
  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, dedupe_key)
  values (owner, new.user_id, a.nm, a.av, 'post_react', new.post_id, new.kind,
          'post_react:' || new.user_id || ':' || new.post_id)
  on conflict (dedupe_key) do update set kind = excluded.kind, read = false, created_at = now();
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_post_subscribers()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; s record;
begin
  select * into a from public._actor(new.user_id);
  for s in
    select user_id from public.post_subscriptions
    where post_id = new.post_id and user_id <> new.user_id
  loop
    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, comment_id, body, dedupe_key)
    values (s.user_id, new.user_id, a.nm, a.av, 'post_update', new.post_id, new.id, left(new.body, 80),
            'post_update:' || new.id || ':' || s.user_id)
    on conflict (dedupe_key) do nothing;
  end loop;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_post_tag()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  a record;
  t jsonb;
  uid uuid;
begin
  if new.audience = 'only_me' then return new; end if;
  if new.tags is null or jsonb_typeof(new.tags) <> 'array' or jsonb_array_length(new.tags) = 0 then
    return new;
  end if;

  select * into a from public._actor(new.user_id);

  for t in select * from jsonb_array_elements(new.tags) loop
    uid := null;
    begin
      uid := (t ->> 'id')::uuid;
    exception when others then
      uid := null;
    end;
    if uid is null or uid = new.user_id then continue; end if;
    if not public.is_friend(new.user_id, uid) then continue; end if;

    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, body, dedupe_key)
    values (uid, new.user_id, a.nm, a.av, 'post_tag', new.id, left(coalesce(new.body, ''), 80),
            'post_tag:' || new.id || ':' || uid)
    on conflict (dedupe_key) do nothing;
  end loop;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.notify_shop_subscribers()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_name text; v_avatar text; v_owner uuid;
begin
  begin
    select s.name, s.avatar_url, s.owner_id into v_name, v_avatar, v_owner
      from public.shops s where s.id = new.shop_id;
    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, body, dedupe_key)
    select sp.user_id, v_owner, v_name, v_avatar, 'shop_post', new.id, '',
           left(coalesce(new.body, ''), 80), 'shop_post:' || new.id || ':' || sp.user_id
      from public.shop_prefs sp
     where sp.shop_id = new.shop_id and sp.notif and sp.user_id <> v_owner
    on conflict do nothing;
  exception when others then
    null;
  end;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.order_items_effective_price()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pr public.products;
begin
  if new.product_id is not null then
    select * into pr from public.products where id = new.product_id;
    if found then new.unit_price := public.product_effective_price(pr, new.qty); end if;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.orders_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record;
begin
  select id, owner_id, name, avatar_url into s from public.shops where id = new.shop_id;
  if not found then return new; end if;

  if tg_op = 'INSERT' then
    insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, body, dedupe_key)
    values (s.owner_id, new.buyer_id, new.buyer_name, null, 'order_new', new.post_id, new.source, new.order_no,
            'order_new:' || new.id::text)
    on conflict (dedupe_key) do nothing;
    return new;
  end if;

  if new.status is distinct from old.status then
    if new.status = 'cancelled' and auth.uid() = new.buyer_id then
      insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, body, dedupe_key)
      values (s.owner_id, new.buyer_id, new.buyer_name, null, 'order_update', new.post_id, 'buyer_cancelled', new.order_no,
              'order_update:' || new.id::text || ':buyer_cancelled')
      on conflict (dedupe_key) do nothing;
    elsif new.status <> 'pending' then
      insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, body, dedupe_key)
      values (new.buyer_id, s.owner_id, s.name, s.avatar_url, 'order_update', new.post_id, new.status, new.order_no,
              'order_update:' || new.id::text || ':' || new.status)
      on conflict (dedupe_key) do nothing;
    end if;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.orders_recalc()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare oid uuid;
begin
  oid := coalesce(new.order_id, old.order_id);
  update public.orders o
    set subtotal = coalesce((select sum(i.line_total) from public.order_items i where i.order_id = oid), 0)
    where o.id = oid;
  return null;
end $function$;
CREATE OR REPLACE FUNCTION public.orders_set_no()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.order_no is null or new.order_no = '' then
    new.order_no := 'OZ-' || to_char(now() at time zone 'Asia/Yangon', 'YYMMDD') || '-' ||
                    lpad(nextval('public.order_seq')::text, 4, '0');
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.orders_total()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.total := greatest(new.subtotal + new.delivery_fee - new.discount, 0);
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.oscard_archive()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_hist uuid;
  v_viewers uuid[] := '{}';
  v_shop record;
  v_action text;
  u uuid;
begin
  if old.feed_type is distinct from 'shops' then
    if tg_op = 'DELETE' then return old; else return new; end if;
  end if;
  if tg_op = 'UPDATE' and old.body is not distinct from new.body
     and old.shop_products is not distinct from new.shop_products then
    return new;
  end if;
  v_action := case tg_op when 'DELETE' then 'deleted' else 'edited' end;

  begin
    select coalesce(array_agg(distinct x.u), '{}') into v_viewers
    from (
      select user_id as u from public.reactions where post_id = old.id
      union select user_id from public.comments where post_id = old.id
      union select buyer_id from public.orders where post_id = old.id
    ) x
    where x.u is not null and x.u <> old.user_id;
  exception when others then
    v_viewers := '{}';
  end;

  begin
    insert into public.post_history (post_id, owner_id, shop_id, action, snapshot, viewers)
    values (old.id, old.user_id, old.shop_id, v_action,
            jsonb_build_object('body', old.body, 'image_url', old.image_url,
                               'shop_products', old.shop_products,
                               'author_name', old.author_name, 'author_avatar', old.author_avatar,
                               'post_created_at', old.created_at),
            v_viewers)
    returning id into v_hist;

    select name, avatar_url into v_shop from public.shops where id = old.shop_id;
    foreach u in array v_viewers loop
      insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, body, dedupe_key)
      values (u, old.user_id, coalesce(v_shop.name, old.author_name), v_shop.avatar_url,
              'oscard_' || v_action, null, v_hist::text, left(coalesce(old.body, ''), 80),
              'oscard_' || v_action || ':' || v_hist::text || ':' || u::text)
      on conflict (dedupe_key) do nothing;
    end loop;
  exception when others then
    null;
  end;

  if tg_op = 'DELETE' then return old; else return new; end if;
end $function$;
CREATE OR REPLACE FUNCTION public.oscard_is_standard(p_products jsonb)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select not exists (
    select 1 from jsonb_array_elements(coalesce(p_products, '[]'::jsonb)) e
    where coalesce(e ->> 'id', '') = ''
  )
$function$;
CREATE OR REPLACE FUNCTION public.oscard_update(p_post uuid, p_body text, p_products jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_shop uuid;
  v_std jsonb;
  v_std_n int;
  v_oth jsonb;
  v_oth_n int;
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  select shop_id into v_shop from public.posts
    where id = p_post and user_id = auth.uid() and feed_type = 'shops';
  if not found then raise exception 'ဒီ OScard ကို မတွေ့ပါ (သို့) ကိုယ့် OScard မဟုတ်ပါ'; end if;
  if p_products is null or jsonb_typeof(p_products) <> 'array' or jsonb_array_length(p_products) = 0 then
    raise exception 'ရောင်းမယ့်ပစ္စည်း အနည်းဆုံး ၁ ခု ရှိရမယ်';
  end if;

  select jsonb_agg(jsonb_build_object('id', pr.id, 'name', pr.name, 'price', pr.price,
                                      'image', coalesce(e.value ->> 'image', ''))),
         count(*)
    into v_std, v_std_n
    from jsonb_array_elements(p_products) e(value)
    join public.products pr on pr.id = (e.value ->> 'id')::uuid and pr.shop_id = v_shop
    where coalesce(e.value ->> 'id', '') <> '';

  select jsonb_agg(jsonb_build_object('id', '', 'name', left(trim(e.value ->> 'name'), 60),
                                      'price', greatest(coalesce((e.value ->> 'price')::int, 0), 0),
                                      'image', '', 'other', true)),
         count(*)
    into v_oth, v_oth_n
    from jsonb_array_elements(p_products) e(value)
    where coalesce(e.value ->> 'id', '') = '' and length(trim(coalesce(e.value ->> 'name', ''))) > 0;

  if coalesce(v_std_n, 0) + coalesce(v_oth_n, 0) <> jsonb_array_length(p_products) then
    raise exception 'ပစ္စည်း တစ်ခု မတွေ့ပါ၊ ကိုယ့်ဆိုင်ရဲ့ ပစ္စည်း မဟုတ်ပါ (သို့) Others မှာ နာမည် မပါပါ';
  end if;

  update public.posts
     set body = coalesce(p_body, ''),
         shop_products = coalesce(v_std, '[]'::jsonb) || coalesce(v_oth, '[]'::jsonb)
   where id = p_post;
end $function$;
CREATE OR REPLACE FUNCTION public.owner_confirm_order(p_order uuid, p_fee integer, p_discount integer, p_items jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  o record;
  it jsonb;
  pr record;
  q int;
  up int;
  nm text;
  n int;
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  perform set_config('oyez.reason', 'order', true);   -- stock ပြောင်းရင် history မှာ အကြောင်းရင်း မှတ်ဖို့

  select ord.* into o
    from public.orders ord
    join public.shops s on s.id = ord.shop_id
    where ord.id = p_order and s.owner_id = auth.uid()
    for update of ord;
  if not found then raise exception 'ဒီ Order ကို မတွေ့ပါ (သို့) ကိုယ့်ဆိုင်ရဲ့ Order မဟုတ်ပါ'; end if;
  if o.status <> 'pending' then raise exception 'ဒီ Order ကို အတည်ပြုပြီးသား (သို့) ပယ်ဖျက်ပြီးသားပါ'; end if;
  if coalesce(p_fee, 0) < 0 or coalesce(p_discount, 0) < 0 then
    raise exception 'ပို့ခ/လျှော့ဈေး က ၀ နဲ့အထက် ဖြစ်ရမယ်';
  end if;

  select count(*) into n from public.order_items where order_id = o.id;
  if n = 0 then
    if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
      raise exception 'ပစ္စည်း အနည်းဆုံး ၁ ခု ထည့်ပါ';
    end if;
    for it in select * from jsonb_array_elements(p_items) loop
      q := (it ->> 'qty')::int;
      if q is null or q < 1 or q > 999 then raise exception 'အရေအတွက် မမှန်ပါ'; end if;
      if coalesce(it ->> 'product_id', '') <> '' then
        select * into pr from public.products
          where id = (it ->> 'product_id')::uuid and shop_id = o.shop_id;
        if not found then raise exception 'ပစ္စည်း တစ်ခု မတွေ့ပါ'; end if;
        insert into public.order_items (order_id, product_id, name, unit_price, qty)
        values (o.id, pr.id, pr.name, pr.price, q);
      else
        -- Others: Products စာရင်းမှာ မပါတဲ့ ပစ္စည်း (stock မလျော့)
        nm := left(trim(coalesce(it ->> 'name', '')), 60);
        up := (it ->> 'unit_price')::int;
        if nm = '' then raise exception 'Others ပစ္စည်းရဲ့ နာမည် ထည့်ပါ'; end if;
        if up is null or up < 0 or up > 100000000 then raise exception 'Others ပစ္စည်းရဲ့ ဈေး မမှန်ပါ'; end if;
        insert into public.order_items (order_id, product_id, name, unit_price, qty)
        values (o.id, null, nm, up, q);
      end if;
    end loop;
  end if;

  -- stock စစ်ပြီး လျှော့ (product_id ရှိတဲ့ ပစ္စည်းတွေပဲ၊ stock မသတ်မှတ်ထားတာ မထိ)
  for pr in
    select p.id, p.name, p.stock, sum(i.qty)::int as need
    from public.order_items i
    join public.products p on p.id = i.product_id
    where i.order_id = o.id and p.stock is not null
    group by p.id, p.name, p.stock
  loop
    if pr.need > pr.stock then
      raise exception '% က လက်ကျန် % ခုပဲ ကျန်ပါတော့တယ်', pr.name, pr.stock;
    end if;
    update public.products set stock = stock - pr.need where id = pr.id;
  end loop;

  update public.orders
    set delivery_fee = coalesce(p_fee, 0),
        discount = coalesce(p_discount, 0),
        status = 'confirmed',
        confirmed_at = now()
    where id = o.id;
end $function$;
CREATE OR REPLACE FUNCTION public.owner_set_order_paid(p_order uuid, p_paid boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  update public.orders ord set paid = coalesce(p_paid, false)
    where ord.id = p_order
      and ord.status <> 'cancelled'
      and exists (select 1 from public.shops s where s.id = ord.shop_id and s.owner_id = auth.uid());
  if not found then raise exception 'Order ကို မတွေ့ပါ (သို့) ပယ်ဖျက်ပြီးသားပါ'; end if;
end $function$;
CREATE OR REPLACE FUNCTION public.owner_set_order_status(p_order uuid, p_status text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  o record;
  old_rank int;
  new_rank int;
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  perform set_config('oyez.reason', 'order_cancel', true);   -- stock ပြောင်းရင် history မှာ အကြောင်းရင်း မှတ်ဖို့

  select ord.* into o
    from public.orders ord
    join public.shops s on s.id = ord.shop_id
    where ord.id = p_order and s.owner_id = auth.uid()
    for update of ord;
  if not found then raise exception 'ဒီ Order ကို မတွေ့ပါ (သို့) ကိုယ့်ဆိုင်ရဲ့ Order မဟုတ်ပါ'; end if;

  if p_status = 'cancelled' then
    if o.status in ('done', 'cancelled') then
      raise exception 'ပြီးစီး / ပယ်ဖျက်ပြီးသား Order ကို ပယ်လို့မရပါ';
    end if;
    if o.status in ('confirmed', 'packed', 'shipping') then
      update public.products p
        set stock = p.stock + x.q
        from (
          select product_id, sum(qty)::int as q
          from public.order_items
          where order_id = o.id and product_id is not null
          group by product_id
        ) x
        where p.id = x.product_id and p.stock is not null;
    end if;
    update public.orders set status = 'cancelled' where id = o.id;
    return;
  end if;

  if p_status not in ('packed', 'shipping', 'done') then raise exception 'အခြေအနေ မမှန်ပါ'; end if;
  if o.status = 'pending' then raise exception 'အရင် အတည်ပြုပါ (ပို့ခ သတ်မှတ်ပြီး)'; end if;
  if o.status = 'cancelled' then raise exception 'ပယ်ဖျက်ပြီးသား Order ပါ'; end if;

  old_rank := case o.status when 'confirmed' then 1 when 'packed' then 2 when 'shipping' then 3 else 4 end;
  new_rank := case p_status when 'packed' then 2 when 'shipping' then 3 else 4 end;
  if new_rank <= old_rank then raise exception 'ရှေ့အခြေအနေကို ပြန်မသွားနိုင်ပါ'; end if;

  update public.orders set status = p_status where id = o.id;
end $function$;
CREATE OR REPLACE FUNCTION public.place_order(p_shop uuid, p_post uuid, p_items jsonb, p_name text, p_phone text, p_method text, p_address text, p_payment text, p_note text, p_source text, p_device text DEFAULT NULL::text, p_geo text DEFAULT NULL::text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s record;
  pr record;
  it jsonb;
  q int;
  v_id uuid;
  v_no text;
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;

  select * into s from public.shops where id = p_shop and verified;
  if not found then raise exception 'ဒီဆိုင်ကို မတွေ့ပါ (သို့) အတည်မပြုရသေးပါ'; end if;
  if s.owner_id = auth.uid() then raise exception 'ကိုယ့်ဆိုင်ကို ကိုယ်တိုင် မှာလို့မရပါ'; end if;

  if p_source = 'form' and (p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0) then
    raise exception 'မှာမယ့်ပစ္စည်း အနည်းဆုံး ၁ ခု ရွေးပါ';
  end if;
  if p_source = 'comment' and (p_note is null or length(trim(p_note)) = 0) then
    raise exception 'မှာချင်တဲ့အကြောင်းကို ရေးပါ';
  end if;
  if p_method = 'delivery' and (p_address is null or length(trim(p_address)) < 3) then
    raise exception 'ပို့ပေးရမယ့် လိပ်စာကို ဖြည့်ပါ';
  end if;

  insert into public.orders (shop_id, buyer_id, post_id, source, buyer_name, buyer_phone,
                             delivery_method, address, payment_method, note, device_id, device_geo)
  values (p_shop, auth.uid(), p_post, p_source, trim(p_name), trim(p_phone),
          p_method, nullif(trim(coalesce(p_address, '')), ''), p_payment, nullif(trim(coalesce(p_note, '')), ''),
          nullif(left(trim(coalesce(p_device, '')), 80), ''), nullif(left(trim(coalesce(p_geo, '')), 40), ''))
  returning id, order_no into v_id, v_no;

  for it in select * from jsonb_array_elements(coalesce(p_items, '[]'::jsonb)) loop
    q := (it ->> 'qty')::int;
    select * into pr from public.products
      where id = (it ->> 'product_id')::uuid and shop_id = p_shop and active;
    if not found then
      raise exception 'ပစ္စည်း တစ်ခု မရှိတော့ပါ (သို့) ဖျောက်ထားပါတယ် - Cart ကို ပြန်စစ်ပါ';
    end if;
    if q is null or q < 1 or q > 999 then raise exception 'အရေအတွက် မမှန်ပါ'; end if;
    if pr.stock is not null and q > pr.stock then
      raise exception '% က လက်ကျန် % ခုပဲ ကျန်ပါတော့တယ်', pr.name, pr.stock;
    end if;
    insert into public.order_items (order_id, product_id, name, unit_price, qty)
    values (v_id, pr.id, pr.name, pr.price, q);
  end loop;

  return v_no;
end $function$;
CREATE OR REPLACE FUNCTION public.post_edit(p_post uuid, p_body text, p_style jsonb, p_blocks jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update public.posts
     set body   = coalesce(p_body, ''),
         style  = case when p_style is null or p_style = '{}'::jsonb then null else p_style end,
         blocks = case when p_blocks is null or p_blocks = '{}'::jsonb then null else p_blocks end
   where id = p_post
     and user_id = auth.uid()
     and feed_type <> 'shops'
     and (length(trim(coalesce(p_body, ''))) > 0
          or image_url is not null
          or (video_url is not null and length(trim(video_url)) > 0));
  if not found then
    raise exception 'not allowed';
  end if;
end;
$function$;
CREATE OR REPLACE FUNCTION public.post_image_react(p_post uuid, p_idx integer, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare cur text;
begin
  if p_kind not in ('calm', 'happy', 'sad') then raise exception 'bad kind'; end if;
  if not exists (select 1 from public.posts p
                  where p.id = p_post and p.images is not null and jsonb_array_length(p.images) > p_idx) then
    raise exception 'no such image';
  end if;
  select kind into cur from public.post_image_reactions where post_id = p_post and idx = p_idx and user_id = auth.uid();
  if cur = p_kind then
    delete from public.post_image_reactions where post_id = p_post and idx = p_idx and user_id = auth.uid();
  else
    insert into public.post_image_reactions (post_id, idx, user_id, kind) values (p_post, p_idx, auth.uid(), p_kind)
    on conflict (post_id, idx, user_id) do update set kind = excluded.kind, created_at = now();
  end if;
end;
$function$;
CREATE OR REPLACE FUNCTION public.post_image_reaction_people(p_post uuid, p_idx integer)
 RETURNS TABLE(user_id uuid, kind text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c text;
begin
  select column_name into c from information_schema.columns
   where table_schema = 'public' and table_name = 'post_image_reactions'
     and column_name in ('idx', 'image_idx', 'media_idx') limit 1;
  if c is null then raise exception 'post_image_reactions ထဲမှာ ပုံနံပါတ် column မတွေ့ပါ'; end if;
  return query execute format(
    'select r.user_id::uuid, r.kind::text from public.post_image_reactions r where r.post_id = $1 and r.%I = $2', c)
    using p_post, p_idx;
end $function$;
CREATE OR REPLACE FUNCTION public.post_image_reactions(p_post uuid)
 RETURNS TABLE(idx integer, calm integer, happy integer, sad integer, mine text)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select r.idx,
         (count(*) filter (where r.kind = 'calm'))::int,
         (count(*) filter (where r.kind = 'happy'))::int,
         (count(*) filter (where r.kind = 'sad'))::int,
         max(r.kind) filter (where r.user_id = auth.uid())
    from public.post_image_reactions r
   where r.post_id = p_post
   group by r.idx
$function$;
CREATE OR REPLACE FUNCTION public.post_media_react(p_post uuid, p_idx integer, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
    v_uid uuid := auth.uid();
    v_old text;
begin
    if v_uid is null then raise exception 'Authentication required'; end if;
    if p_idx < 0 then raise exception 'Invalid image index'; end if;
    if p_kind not in ('calm', 'happy', 'sad') then raise exception 'Invalid reaction kind'; end if;
    select kind into v_old from public.post_media_reactions
      where post_id = p_post and image_idx = p_idx and user_id = v_uid;
    if v_old = p_kind then
        delete from public.post_media_reactions
          where post_id = p_post and image_idx = p_idx and user_id = v_uid;
    else
        insert into public.post_media_reactions(post_id, image_idx, user_id, kind, updated_at)
        values (p_post, p_idx, v_uid, p_kind, now())
        on conflict (post_id, image_idx, user_id)
        do update set kind = excluded.kind, updated_at = now();
    end if;
end;
$function$;
CREATE OR REPLACE FUNCTION public.post_report_to_admin()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into content_reports (reporter_id, target_type, target_id, reason, created_at)
  values (new.user_id, 'post', new.post_id::text,
          case when length(coalesce(new.reason, '')) < 2 then 'Other' else left(new.reason, 80) end,
          coalesce(new.created_at, now()));
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.post_reports_group_alert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p record; n int; cnt int; rr record; th int;
begin
  begin
    select pp.id, pp.group_id, pp.user_id, pp.author_name, pp.group_pending into p from public.posts pp where pp.id = new.post_id;
    if p.id is null or p.group_id is null then return new; end if;
    select count(*) into n from public.post_reports x where x.post_id = new.post_id;
    if n = 3 then
      perform public._galert(p.group_id, 'reported_often', p.id, p.user_id, p.author_name, 'ဒီ post ကို အကြိမ် ၃ ခါ Report လုပ်ထားတယ်');
    end if;
    if n = 1 then
      select count(distinct x.post_id) into cnt from public.post_reports x join public.posts q on q.id = x.post_id
       where q.group_id = p.group_id and q.user_id = p.user_id;
      if cnt = 3 then
        perform public._galert(p.group_id, 'repeat_reported', null, p.user_id, p.author_name, 'ဒီအဖွဲ့ဝင်ရဲ့ post ၃ ခု Report ခံထားရတယ်');
      end if;
    end if;
    for rr in select * from public.group_assist_rules a
               where a.group_id = p.group_id and a.enabled and a.kind = 'report_threshold' loop
      th := case when rr.value ~ '^[0-9]+$' then rr.value::int else 3 end;
      if n >= th and not p.group_pending then
        update public.posts set group_pending = true, audience = 'only_me' where id = p.id;
        perform public._galert(p.group_id, 'rule_hold', p.id, p.user_id, p.author_name, 'Report ' || th || ' ကြိမ်ပြည့်လို့ ခေတ္တဖျောက်ထားတယ်');
        exit;
      end if;
    end loop;
  exception when others then
    null;
  end;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_filter_tags()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  if new.tags is not null and jsonb_typeof(new.tags::jsonb) = 'array' then
    select coalesce(jsonb_agg(e), '[]'::jsonb) into v
      from jsonb_array_elements(new.tags::jsonb) e
      where (e->>'id') is not null and public.tag_allowed(new.user_id, (e->>'id')::uuid);
    new.tags := v;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_group_feed_type()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.group_id is not null then
    select g.feed_type into new.feed_type from public.groups g where g.id = new.group_id;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_group_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  g record; rk int; r record; hit text; hold boolean := false; reason text;
  days int; spam text; nlinks int; acct timestamptz;
begin
  if new.group_id is null then return new; end if;
  select gg.paused, gg.post_approval into g from public.groups gg where gg.id = new.group_id;
  if g.paused then
    raise exception 'ဒီ Group ကို ခေတ္တရပ်ထားလို့ Post မတင်နိုင်ပါ';
  end if;
  rk := public._grank(new.group_id, new.user_id);
  if rk >= 1 then return new; end if;          -- staff posts are never held

  select u.created_at into acct from auth.users u where u.id = new.user_id;

  for r in select * from public.group_assist_rules a
            where a.group_id = new.group_id and a.enabled and a.kind in ('keyword','link','new_account') loop
    hit := null;
    if r.kind = 'keyword' then
      if exists (select 1 from unnest(string_to_array(lower(coalesce(r.value, '')), ',')) k
                 where length(trim(k)) > 0 and position(trim(k) in lower(coalesce(new.body, ''))) > 0) then
        hit := 'တားထားတဲ့ စကားလုံး ပါနေတယ်';
      end if;
    elsif r.kind = 'link' then
      if coalesce(new.body, '') ~* '(https?://|www\.)' or new.link_url is not null then
        hit := 'Link ပါနေတယ်';
      end if;
    elsif r.kind = 'new_account' then
      days := case when r.value ~ '^[0-9]+$' then r.value::int else 7 end;
      if acct is not null and acct > now() - make_interval(days => days) then
        hit := 'အကောင့်အသစ်က တင်တာ';
      end if;
    end if;
    if hit is not null then
      if r.action = 'block' then
        raise exception 'Group စည်းမျဉ်းကြောင့် ဒီ post ကို တင်လို့မရပါ (%)', hit;
      else
        hold := true; reason := hit;
      end if;
    end if;
  end loop;

  -- spam heuristics
  spam := null;
  if (select count(*) from public.posts p
       where p.group_id = new.group_id and p.user_id = new.user_id and p.created_at > now() - interval '10 minutes') >= 4 then
    spam := 'အချိန်တိုအတွင်း post ၅ ခုကျော် တင်နေတယ်';
  elsif length(coalesce(new.body, '')) >= 20 and exists (
        select 1 from public.posts p
         where p.group_id = new.group_id and p.user_id = new.user_id and p.body = new.body
           and p.created_at > now() - interval '24 hours') then
    spam := 'တူညီတဲ့ post ကို ထပ်တင်ထားတယ်';
  else
    select count(*) into nlinks from regexp_matches(coalesce(new.body, ''), '(https?://|www\.)', 'gi');
    if nlinks >= 3 then spam := 'Link များစွာ ပါနေတယ်'; end if;
  end if;

  if spam is not null then
    new.group_pending := true;
    new.audience := 'only_me';
    insert into public.group_spam_flags (group_id, post_id, reason) values (new.group_id, new.id, spam)
      on conflict do nothing;
  elsif hold or g.post_approval then
    new.group_pending := true;
    new.audience := 'only_me';
    if hold then
      perform public._galert(new.group_id, 'rule_hold', new.id, new.user_id, new.author_name, reason);
    end if;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_group_notify_del()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or old.user_id = auth.uid() then return old; end if;   -- author deleted it / system
  if old.group_pending then
    perform public._gnotify(old.group_id, old.user_id, 'post_rejected', 'သင့် post ကို ပယ်လိုက်ပါတယ်');
  else
    perform public._gnotify(old.group_id, old.user_id, 'post_removed', 'သင့် post ကို Group staff က ဖျက်လိုက်ပါတယ်');
  end if;
  return old;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_group_notify_ins()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if exists (select 1 from public.group_spam_flags f where f.post_id = new.id) then
    perform public._gnotify_staff(new.group_id, 'staff_spam', 'Spam ဖြစ်နိုင်တဲ့ post အသစ် စစ်ဆေးရန် ရှိပါတယ်');
  else
    perform public._gnotify_staff(new.group_id, 'staff_pending', 'အတည်ပြုရန် Pending post အသစ် ရှိပါတယ်');
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_group_notify_upd()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if old.group_pending and not new.group_pending then
    perform public._gnotify(new.group_id, new.user_id, 'post_approved', 'သင့် post ကို အတည်ပြုလိုက်ပါပြီ', new.id);
  elsif not old.group_pending and new.group_pending then
    perform public._gnotify_staff(new.group_id, 'staff_pending', 'Report များလို့ ခေတ္တထိန်းထားတဲ့ post ရှိပါတယ်');
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_register_tags()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.tags is not null and jsonb_typeof(new.tags::jsonb) = 'array' then
    insert into public.post_tags (post_id, user_id)
      select new.id, (e->>'id')::uuid from jsonb_array_elements(new.tags::jsonb) e
      where (e->>'id') is not null
    on conflict do nothing;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_restrict_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if is_user_restricted(new.user_id, array['no_post', 'chat_only', 'search_only', 'search_chat_only', 'suspended', 'banned']) then
    raise exception 'ဒီအကောင့်ကို ကန့်သတ်ထားပါတယ်';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.posts_validate_shop()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.feed_type = 'shops' then
    if new.shop_id is null
       or not exists (select 1 from public.shops s where s.id = new.shop_id and s.owner_id = new.user_id) then
      raise exception 'ကိုယ့် Shops page နဲ့မှ Shops post တင်လို့ရပါတယ်';
    end if;
    if not exists (select 1 from public.shops s where s.id = new.shop_id and s.verified) then
      raise exception 'ဆိုင်ကို Email နဲ့ အတည်ပြုပြီးမှ Shops post တင်လို့ရပါမယ်';
    end if;
    if jsonb_typeof(new.shop_products) <> 'array' or jsonb_array_length(new.shop_products) = 0 then
      raise exception 'Shops post မှာ ရောင်းမယ့်ပစ္စည်း (Products) အနည်းဆုံး ၁ ခု ရွေးထားရမယ်';
    end if;
    new.audience := 'public';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.presence_get(p_users uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me_show boolean;
begin
  select coalesce((select show_active from public.user_presence where user_id = auth.uid()), true) into me_show;
  if not me_show then return '{}'::jsonb; end if;
  return coalesce((
    select jsonb_object_agg(u.user_id::text,
             jsonb_build_object('on', u.last_active_at > now() - interval '150 seconds', 'at', u.last_active_at))
    from public.user_presence u
    where u.user_id = any (p_users[1:60])
      and u.show_active and u.last_active_at is not null
      and public.presence_visible(u.user_id)
  ), '{}'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.presence_mine()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select show_active from public.user_presence where user_id = auth.uid()), true);
$function$;
CREATE OR REPLACE FUNCTION public.presence_ping()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return; end if;
  insert into public.user_presence (user_id, last_active_at) values (auth.uid(), now())
  on conflict (user_id) do update
    set last_active_at = case when public.user_presence.show_active then now() else null end;
end $function$;
CREATE OR REPLACE FUNCTION public.presence_set(p_show boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.user_presence (user_id, show_active, last_active_at)
  values (auth.uid(), p_show, case when p_show then now() else null end)
  on conflict (user_id) do update
    set show_active = p_show, last_active_at = case when p_show then now() else null end;
end $function$;
CREATE OR REPLACE FUNCTION public.presence_visible(p_other uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p_other = auth.uid()
    or exists (select 1 from public.friend_list f where f.user_id = p_other and f.relation = 'friends')
    or exists (select 1 from public.shops s where s.owner_id = p_other and coalesce(s.verified, false))
    or exists (select 1 from public.b2b_companies c where c.owner_id = p_other and coalesce(c.active, true) and coalesce(c.verified, false))
    or exists (select 1 from public.chat_messages a
               where a.sender_id = auth.uid()
                 and exists (select 1 from public.chat_messages b where b.conv_id = a.conv_id and b.sender_id = p_other));
$function$;
CREATE OR REPLACE FUNCTION public.product_archive(p_product uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  perform set_config('oyez.reason', coalesce(nullif(left(trim(p_reason), 60), ''), 'archive'), true);
  update public.products p set active = false, archived_at = now()
    where p.id = p_product and p.archived_at is null
      and exists (select 1 from public.shops s where s.id = p.shop_id and s.owner_id = auth.uid());
  if not found then raise exception 'ပစ္စည်းကို မတွေ့ပါ၊ Archive ထဲရောက်ပြီးသား (သို့) ကိုယ့်ပစ္စည်း မဟုတ်ပါ'; end if;
end $function$;
CREATE OR REPLACE FUNCTION public.product_effective_price(p products, q integer)
 RETURNS integer
 LANGUAGE sql
 STABLE
AS $function$
  select least(
    case when p.sale_price is not null and p.sale_price < p.price then p.sale_price else p.price end,
    coalesce((select min((t ->> 'price')::int) from jsonb_array_elements(p.wholesale) t
              where q >= (t ->> 'min_qty')::int), 2147483647)
  )
$function$;
CREATE OR REPLACE FUNCTION public.product_mark_info(p_product uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'marked', exists (select 1 from public.product_marks where product_id = p_product and user_id = auth.uid()),
    'count', (select count(*) from public.product_marks where product_id = p_product))
$function$;
CREATE OR REPLACE FUNCTION public.product_mark_toggle(p_product uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if exists (select 1 from public.product_marks where product_id = p_product and user_id = auth.uid()) then
    delete from public.product_marks where product_id = p_product and user_id = auth.uid();
    return false;
  end if;
  if not exists (select 1 from public.products p join public.shops s on s.id = p.shop_id
                 where p.id = p_product and p.active and s.verified) then
    raise exception 'ဒီပစ္စည်းကို Mark မလုပ်နိုင်ပါ';
  end if;
  insert into public.product_marks (product_id) values (p_product) on conflict do nothing;
  return true;
end $function$;
CREATE OR REPLACE FUNCTION public.product_restore(p_product uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  perform set_config('oyez.reason', 'restore', true);
  update public.products p set active = true, archived_at = null
    where p.id = p_product and p.archived_at is not null
      and exists (select 1 from public.shops s where s.id = p.shop_id and s.owner_id = auth.uid());
  if not found then raise exception 'ပစ္စည်းကို မတွေ့ပါ (သို့) Archive ထဲမှာ မရှိပါ'; end if;
end $function$;
CREATE OR REPLACE FUNCTION public.product_set_extras(p_product uuid, p_sale integer, p_variations jsonb, p_wholesale jsonb, p_item text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pr public.products; t jsonb; v jsonb;
begin
  select p.* into pr from public.products p join public.shops s on s.id = p.shop_id
    where p.id = p_product and s.owner_id = auth.uid();
  if not found then raise exception 'ဒီပစ္စည်းက သင့်ဆိုင်ရဲ့ မဟုတ်ပါ'; end if;
  if p_sale is not null and (p_sale < 0 or p_sale >= pr.price) then
    raise exception 'Sale ဈေးက ပုံမှန်ဈေးထက် နည်းရမယ်'; end if;
  p_variations := coalesce(p_variations, '[]'::jsonb);
  p_wholesale := coalesce(p_wholesale, '[]'::jsonb);
  if jsonb_typeof(p_variations) <> 'array' or jsonb_array_length(p_variations) > 5 then
    raise exception 'Variation အုပ်စု ၅ ခုထက် မပိုရပါ'; end if;
  for v in select * from jsonb_array_elements(p_variations) loop
    if jsonb_typeof(v -> 'options') <> 'array' or jsonb_array_length(v -> 'options') > 12 then
      raise exception 'Variation တစ်ခုမှာ ရွေးစရာ ၁၂ ခုထက် မပိုရပါ'; end if;
  end loop;
  if jsonb_typeof(p_wholesale) <> 'array' or jsonb_array_length(p_wholesale) > 5 then
    raise exception 'Wholesale အဆင့် ၅ ခုထက် မပိုရပါ'; end if;
  for t in select * from jsonb_array_elements(p_wholesale) loop
    if (t ->> 'min_qty')::int < 2 or (t ->> 'price')::int < 0 or (t ->> 'price')::int >= pr.price then
      raise exception 'Wholesale: အရေအတွက် ၂ ခုနဲ့အထက်၊ ဈေးက ပုံမှန်ဈေးထက် နည်းရမယ်'; end if;
  end loop;
  update public.products set sale_price = p_sale, variations = p_variations, wholesale = p_wholesale,
    item = nullif(trim(coalesce(p_item, '')), '')
    where id = p_product;
end $function$;
CREATE OR REPLACE FUNCTION public.product_set_price(p_product uuid, p_price integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  if p_price is null or p_price < 0 or p_price > 100000000 then raise exception 'ဈေးနှုန်း မမှန်ပါ (၀ မှ ၁၀၀,၀၀၀,၀၀၀ ကြား)'; end if;
  perform set_config('oyez.reason', 'price_update', true);
  update public.products p set price = p_price
    where p.id = p_product and exists (select 1 from public.shops s where s.id = p.shop_id and s.owner_id = auth.uid());
  if not found then raise exception 'ပစ္စည်းကို မတွေ့ပါ (သို့) ကိုယ့်ဆိုင်ရဲ့ ပစ္စည်း မဟုတ်ပါ'; end if;
end $function$;
CREATE OR REPLACE FUNCTION public.products_log_changes()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_reason text := coalesce(nullif(current_setting('oyez.reason', true), ''), 'edit');
  v_actor uuid := auth.uid();
begin
  if tg_op = 'INSERT' then
    insert into public.shop_change_log (shop_id, product_id, product_name, actor_id, kind, new_value, reason)
    values (new.shop_id, new.id, new.name, v_actor, 'product_add', new.price::text, 'add');
    return new;
  end if;

  if new.price is distinct from old.price then
    insert into public.shop_change_log (shop_id, product_id, product_name, actor_id, kind, old_value, new_value, reason)
    values (new.shop_id, new.id, new.name, v_actor, 'price', old.price::text, new.price::text, v_reason);
  end if;
  if new.stock is distinct from old.stock then
    insert into public.shop_change_log (shop_id, product_id, product_name, actor_id, kind, old_value, new_value, qty_delta, reason)
    values (new.shop_id, new.id, new.name, v_actor, 'stock', old.stock::text, new.stock::text,
            case when old.stock is not null and new.stock is not null then new.stock - old.stock end, v_reason);
  end if;
  if new.archived_at is distinct from old.archived_at then
    insert into public.shop_change_log (shop_id, product_id, product_name, actor_id, kind, reason)
    values (new.shop_id, new.id, new.name, v_actor, case when new.archived_at is null then 'restore' else 'archive' end, v_reason);
  elsif new.active is distinct from old.active then
    insert into public.shop_change_log (shop_id, product_id, product_name, actor_id, kind, old_value, new_value, reason)
    values (new.shop_id, new.id, new.name, v_actor, 'visibility', old.active::text, new.active::text, v_reason);
  end if;
  if new.name is distinct from old.name then
    insert into public.shop_change_log (shop_id, product_id, product_name, actor_id, kind, old_value, new_value, reason)
    values (new.shop_id, new.id, new.name, v_actor, 'product_edit', old.name, new.name, v_reason);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.products_log_price()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' or new.price is distinct from old.price or new.sale_price is distinct from old.sale_price then
    insert into public.product_price_history (product_id, price, sale_price) values (new.id, new.price, new.sale_price);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.push_register_token(p_token text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or p_token is null or length(p_token) < 20 then
    raise exception 'bad request';
  end if;
  insert into device_tokens (token, user_id, updated_at) values (p_token, auth.uid(), now())
  on conflict (token) do update set user_id = auth.uid(), updated_at = now();
end $function$;
CREATE OR REPLACE FUNCTION public.remove_friend(p_user uuid)
 RETURNS void
 LANGUAGE sql
AS $function$
  delete from public.friendships
  where (requester_id = auth.uid() and addressee_id = p_user)
     or (requester_id = p_user and addressee_id = auth.uid())
$function$;
CREATE OR REPLACE FUNCTION public.respond_post_tag(p_post uuid, p_accept boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); t text;
begin
  if me is null then raise exception 'login မဝင်ရသေးပါ'; end if;
  if not exists (select 1 from public.post_tags where post_id = p_post and user_id = me) then
    raise exception 'Tag မတွေ့ပါ';
  end if;
  update public.post_tags set status = case when p_accept then 'accepted' else 'rejected' end
    where post_id = p_post and user_id = me;
  if not p_accept then
    select data_type into t from information_schema.columns
      where table_schema = 'public' and table_name = 'posts' and column_name = 'tags';
    execute format(
      'update public.posts set tags = (coalesce((select jsonb_agg(e) from jsonb_array_elements(tags::jsonb) e where e->>''id'' <> %L), ''[]''::jsonb))::text::%s where id = %L',
      me::text, coalesce(t, 'jsonb'), p_post);
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.restore_relationship(p_user uuid, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
  if p_kind in ('hidden', 'snoozed', 'notif_off') then
    delete from public.relationship_log where user_id = auth.uid() and other_id = p_user and kind = p_kind;
  elsif p_kind = 'unfollowed' then
    insert into public.follows (followee_id) values (p_user) on conflict do nothing;
    delete from public.relationship_log where user_id = auth.uid() and other_id = p_user and kind = 'unfollowed';
  elsif p_kind = 'unfriended' then
    perform public.send_friend_request(p_user);
    delete from public.relationship_log where user_id = auth.uid() and other_id = p_user and kind = 'unfriended';
  elsif p_kind = 'blocked' then
    delete from public.blocks where blocker_id = auth.uid() and blocked_id = p_user;
    delete from public.relationship_log where user_id = auth.uid() and other_id = p_user and kind = 'blocked';
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.send_friend_request(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
  if p_user = auth.uid() then return; end if;
  if exists (select 1 from public.friendships where requester_id = p_user and addressee_id = auth.uid()) then
    update public.friendships set status = 'accepted'
    where requester_id = p_user and addressee_id = auth.uid();
  else
    insert into public.friendships (requester_id, addressee_id) values (auth.uid(), p_user)
    on conflict do nothing;
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.set_interests(p_topics text[])
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
  delete from public.user_interests where user_id = auth.uid();
  insert into public.user_interests (user_id, topic)
    select auth.uid(), t from unnest(coalesce(p_topics, '{}')) as t
    on conflict do nothing;
end $function$;
CREATE OR REPLACE FUNCTION public.set_post_topics()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if coalesce(array_length(new.topics, 1), 0) = 0 then
    new.topics := public.classify_topics(new.body);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.set_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION public.shop_change_log_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  raise exception 'ပြောင်းလဲမှတ်တမ်းကို ပြင် / ဖျက်လို့ မရပါ';
end $function$;
CREATE OR REPLACE FUNCTION public.shop_dashboard(p_shop uuid, p_since timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from public.shops where id = p_shop and owner_id = auth.uid()) then
    raise exception 'ကိုယ့်ဆိုင်ရဲ့ Dashboard မဟုတ်ပါ';
  end if;
  return jsonb_build_object(
    'today_sales', coalesce((select sum(o.total) from public.orders o
        where o.shop_id = p_shop and o.status in ('confirmed', 'packed', 'shipping', 'done') and o.created_at >= p_since), 0),
    'pending', (select count(*) from public.orders o where o.shop_id = p_shop and o.status = 'pending'),
    'unpaid', (select count(*) from public.orders o
        where o.shop_id = p_shop and o.status in ('confirmed', 'packed', 'shipping', 'done') and not o.paid),
    'low_stock', (select count(*) from public.products p
        where p.shop_id = p_shop and p.archived_at is null and p.active and p.stock is not null and p.stock <= 5),
    'products', (select count(*) from public.products p where p.shop_id = p_shop and p.archived_at is null),
    'archived', (select count(*) from public.products p where p.shop_id = p_shop and p.archived_at is not null)
  );
end $function$;
CREATE OR REPLACE FUNCTION public.shop_links_save(p_links jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_shop uuid;
begin
  select id into v_shop from public.shops where owner_id = auth.uid();
  if v_shop is null then raise exception 'ဆိုင် မရှိသေးပါ'; end if;
  p_links := coalesce(p_links, '[]'::jsonb);
  if jsonb_typeof(p_links) <> 'array' or jsonb_array_length(p_links) > 8 then
    raise exception 'Contact နေရာ ၈ ခုထက် မပိုရပါ'; end if;
  -- link စစ်ဆေးမှုကို trigger (shopcards_links_guard) က လုပ်
  insert into public.shopcards (shop_id, contact_links, updated_at) values (v_shop, p_links, now())
  on conflict (shop_id) do update set contact_links = excluded.contact_links, updated_at = now();
end $function$;
CREATE OR REPLACE FUNCTION public.shop_set_design(p_shop uuid, p_design jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (select 1 from shops where id = p_shop and owner_id = auth.uid()) then
    raise exception 'not your shop';
  end if;
  if jsonb_typeof(p_design) <> 'object' or length(p_design::text) > 2000 then
    raise exception 'bad design';
  end if;
  update shops set design = p_design where id = p_shop;
end $function$;
CREATE OR REPLACE FUNCTION public.shop_set_follow(p_shop uuid, p_on boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if p_on then
    if not exists (select 1 from public.shops s where s.id = p_shop and s.verified) then
      raise exception 'ဒီဆိုင်ကို Follow မလုပ်နိုင်ပါ';
    end if;
    if exists (select 1 from public.shops s where s.id = p_shop and s.owner_id = auth.uid()) then
      raise exception 'ကိုယ့်ဆိုင်ကို Follow မလုပ်နိုင်ပါ';
    end if;
    insert into public.shop_follows (shop_id, user_id) values (p_shop, auth.uid())
      on conflict do nothing;
  else
    delete from public.shop_follows where shop_id = p_shop and user_id = auth.uid();
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.shop_set_pref(p_shop uuid, p_kind text, p_on boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if p_kind not in ('saved', 'notif') then raise exception 'kind မှားနေပါတယ်'; end if;
  if not exists (select 1 from public.shops s where s.id = p_shop and s.verified) then
    raise exception 'ဒီဆိုင်ကို မလုပ်နိုင်ပါ';
  end if;
  insert into public.shop_prefs (shop_id, user_id, saved, notif)
  values (p_shop, auth.uid(), p_kind = 'saved' and p_on, p_kind = 'notif' and p_on)
  on conflict (shop_id, user_id) do update set
    saved = case when p_kind = 'saved' then p_on else public.shop_prefs.saved end,
    notif = case when p_kind = 'notif' then p_on else public.shop_prefs.notif end;
end $function$;
CREATE OR REPLACE FUNCTION public.shop_stats(p_shop uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_owner uuid; v_created timestamptz;
  v_total int; v_cancel int;
begin
  select owner_id, created_at into v_owner, v_created from public.shops
   where id = p_shop and (verified or owner_id = auth.uid());
  if v_owner is null then return null; end if;
  select count(*), count(*) filter (where status = 'cancelled') into v_total, v_cancel
    from public.orders where shop_id = p_shop;
  return jsonb_build_object(
    'followers', (select count(*) from public.shop_follows where shop_id = p_shop),
    'following', (select count(*) from public.shop_follows where user_id = v_owner),
    'is_following', exists (select 1 from public.shop_follows where shop_id = p_shop and user_id = auth.uid()),
    'orders_total', v_total,
    'orders_cancelled', v_cancel,
    'joined', v_created,
    'popup_posts', (select count(*) from public.posts where shop_id = p_shop and feed_type = 'shops')
  );
end $function$;
CREATE OR REPLACE FUNCTION public.shopcard_cards(p_shops uuid[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_out jsonb := '[]'::jsonb;
  v_shop uuid;
  v_sc public.shopcards;
  v_prods jsonb;
  v_cnt record;
begin
  foreach v_shop in array coalesce(p_shops, '{}') loop
    if not exists (select 1 from public.shops s where s.id = v_shop and (s.verified or s.owner_id = auth.uid())) then
      continue;
    end if;
    select * into v_sc from public.shopcards where shop_id = v_shop;
    if found and (cardinality(v_sc.product_ids) > 0 or cardinality(v_sc.images) > 0 or v_sc.headline is not null or v_sc.body is not null) then
      select coalesce(jsonb_agg(t order by t.ord), '[]'::jsonb) into v_prods from (
        select p.id, p.name, p.price, p.sale_price, p.images, x.ord
        from unnest(v_sc.product_ids) with ordinality as x(pid, ord)
        join public.products p on p.id = x.pid and p.active and p.archived_at is null
      ) t;
    else
      select coalesce(jsonb_agg(t), '[]'::jsonb) into v_prods from (
        select p.id, p.name, p.price, p.sale_price, p.images
        from public.products p
        where p.shop_id = v_shop and p.active and p.archived_at is null
        order by p.created_at desc limit 3
      ) t;
    end if;
    select count(*) filter (where kind = 'calm') as calm,
           count(*) filter (where kind = 'happy') as happy,
           count(*) filter (where kind = 'sad') as sad
      into v_cnt from public.shopcard_reactions where shop_id = v_shop;
    v_out := v_out || jsonb_build_object(
      'shop_id', v_shop,
      'headline', coalesce(v_sc.headline, ''),
      'body', coalesce(v_sc.body, ''),
      'images', to_jsonb(coalesce(v_sc.images, '{}'::text[])),
      'products', v_prods,
      'calm', v_cnt.calm, 'happy', v_cnt.happy, 'sad', v_cnt.sad,
      'mine', coalesce((select kind from public.shopcard_reactions where shop_id = v_shop and user_id = auth.uid()), ''),
      'saved', coalesce((select saved from public.shop_prefs where shop_id = v_shop and user_id = auth.uid()), false),
      'notif', coalesce((select notif from public.shop_prefs where shop_id = v_shop and user_id = auth.uid()), false),
      'links', coalesce(v_sc.contact_links, '[]'::jsonb)
    );
  end loop;
  return v_out;
end $function$;
CREATE OR REPLACE FUNCTION public.shopcard_react(p_shop uuid, p_kind text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if coalesce(p_kind, '') = '' then
    delete from public.shopcard_reactions where shop_id = p_shop and user_id = auth.uid();
    return;
  end if;
  if not exists (select 1 from public.shops s where s.id = p_shop and s.verified) then
    raise exception 'ဒီဆိုင်ကို react မလုပ်နိုင်ပါ';
  end if;
  insert into public.shopcard_reactions (shop_id, user_id, kind) values (p_shop, auth.uid(), p_kind)
  on conflict (shop_id, user_id) do update set kind = excluded.kind;
end $function$;
CREATE OR REPLACE FUNCTION public.shopcard_save(p_products uuid[], p_images text[], p_headline text, p_body text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_shop uuid;
begin
  select id into v_shop from public.shops where owner_id = auth.uid();
  if v_shop is null then raise exception 'ဆိုင် မရှိသေးပါ'; end if;
  p_products := coalesce(p_products, '{}');
  p_images := coalesce(p_images, '{}');
  if cardinality(p_products) > 3 then raise exception 'ပစ္စည်း ၃ မျိုးထက် မပိုရပါ'; end if;
  if cardinality(p_images) > 8 then raise exception 'ပုံ ၈ ပုံထက် မပိုရပါ'; end if;
  if exists (select 1 from unnest(p_products) x where not exists
      (select 1 from public.products p where p.id = x and p.shop_id = v_shop)) then
    raise exception 'ဒီပစ္စည်းက သင့်ဆိုင်ရဲ့ မဟုတ်ပါ';
  end if;
  insert into public.shopcards (shop_id, product_ids, images, headline, body, updated_at)
  values (v_shop, p_products, p_images, nullif(trim(coalesce(p_headline, '')), ''), nullif(trim(coalesce(p_body, '')), ''), now())
  on conflict (shop_id) do update set product_ids = excluded.product_ids, images = excluded.images,
    headline = excluded.headline, body = excluded.body, updated_at = now();
end $function$;
CREATE OR REPLACE FUNCTION public.shopcards_links_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare l jsonb;
begin
  if new.contact_links is null then return new; end if;
  if jsonb_typeof(new.contact_links) <> 'array' or jsonb_array_length(new.contact_links) > 8 then
    raise exception 'Contact နေရာ ၈ ခုထက် မပိုရပါ';
  end if;
  for l in select * from jsonb_array_elements(new.contact_links) loop
    if not public.is_safe_link(l ->> 'url') then
      raise exception 'Contact link မမှန်ပါ (https:// ပုံစံသာ၊ IP/link တို/@ မရပါ)';
    end if;
    if length(coalesce(l ->> 'label', '')) > 30 or coalesce(l ->> 'label', '') ~ '[[:cntrl:]]' then
      raise exception 'Contact နာမည် မမှန်ပါ';
    end if;
  end loop;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.shops_sync_status()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if new.verified and not coalesce(old.verified, false) then
    new.verification_status := 'approved';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.snooze_user(p_user uuid, p_days integer DEFAULT 30)
 RETURNS void
 LANGUAGE sql
AS $function$
  insert into public.relationship_log (user_id, other_id, kind, until)
  values (auth.uid(), p_user, 'snoozed', now() + make_interval(days => p_days))
  on conflict (user_id, other_id, kind) do update set until = excluded.until, created_at = now()
$function$;
CREATE OR REPLACE FUNCTION public.stock_adjust(p_product uuid, p_delta integer, p_reason text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  pr record;
  v_new int;
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  if p_reason not in ('restock', 'damaged', 'personal', 'gift', 'correction', 'other') then raise exception 'အကြောင်းပြချက် မမှန်ပါ'; end if;
  if p_delta is null or p_delta = 0 or abs(p_delta) > 100000 then raise exception 'အရေအတွက် မမှန်ပါ'; end if;
  select p.* into pr from public.products p
    join public.shops s on s.id = p.shop_id
    where p.id = p_product and s.owner_id = auth.uid()
    for update of p;
  if not found then raise exception 'ပစ္စည်းကို မတွေ့ပါ (သို့) ကိုယ့်ဆိုင်ရဲ့ ပစ္စည်း မဟုတ်ပါ'; end if;
  if pr.stock is null then raise exception 'ဒီပစ္စည်းမှာ stock မသတ်မှတ်ရသေးပါ၊ "ရေတွက်ပြီး ညှိ" နဲ့ အရင်သတ်မှတ်ပါ'; end if;
  v_new := pr.stock + p_delta;
  if v_new < 0 then raise exception 'လက်ကျန် % ခုပဲ ရှိလို့ ထုတ်လို့မရပါ', pr.stock; end if;
  perform set_config('oyez.reason', p_reason, true);
  update public.products set stock = v_new where id = p_product;
  return v_new;
end $function$;
