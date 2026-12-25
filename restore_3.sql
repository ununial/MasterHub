set check_function_bodies = off;
CREATE OR REPLACE FUNCTION public.stock_set(p_product uuid, p_qty integer)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'Login မဝင်ရသေးပါ'; end if;
  if p_qty is null or p_qty < 0 or p_qty > 1000000 then raise exception 'အရေအတွက် မမှန်ပါ'; end if;
  perform set_config('oyez.reason', 'correction', true);
  update public.products p set stock = p_qty
    where p.id = p_product and exists (select 1 from public.shops s where s.id = p.shop_id and s.owner_id = auth.uid());
  if not found then raise exception 'ပစ္စည်းကို မတွေ့ပါ (သို့) ကိုယ့်ဆိုင်ရဲ့ ပစ္စည်း မဟုတ်ပါ'; end if;
  return p_qty;
end $function$;
CREATE OR REPLACE FUNCTION public.submit_report(p_type text, p_target text, p_reason text, p_details text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  if exists (select 1 from content_reports where reporter_id = auth.uid() and target_type = p_type
             and target_id = p_target and created_at > now() - interval '24 hours') then
    return;
  end if;
  insert into content_reports (reporter_id, target_type, target_id, reason, details)
  values (auth.uid(), p_type, p_target, p_reason, nullif(p_details, ''));
end $function$;
CREATE OR REPLACE FUNCTION public.sync_author_info()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.display_name is distinct from old.display_name
     or new.avatar_url is distinct from old.avatar_url then
    update public.posts
      set author_name = coalesce(nullif(new.display_name, ''), author_name),
          author_avatar = new.avatar_url
      where user_id = new.id and feed_type <> 'shops';
    update public.posts
      set wall_user_name = coalesce(nullif(new.display_name, ''), wall_user_name)
      where wall_user_id = new.id;
    update public.comments
      set author_name = coalesce(nullif(new.display_name, ''), author_name),
          author_avatar = new.avatar_url
      where user_id = new.id;
    update public.stories
      set author_name = coalesce(nullif(new.display_name, ''), author_name),
          author_avatar = new.avatar_url
      where user_id = new.id;
    update public.notifications
      set actor_name = coalesce(nullif(new.display_name, ''), actor_name),
          actor_avatar = new.avatar_url
      where actor_id = new.id;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.sync_shop_posts()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.name is distinct from old.name or new.avatar_url is distinct from old.avatar_url then
    update public.posts
      set author_name = new.name, author_avatar = new.avatar_url
      where shop_id = new.id and feed_type = 'shops';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.tag_allowed(p_tagger uuid, p_target uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m text; a uuid[];
begin
  if p_tagger is null or p_target is null or p_tagger = p_target then return false; end if;
  select mode, allowed into m, a from public.tag_permissions where user_id = p_target;
  if m is null or m = 'everyone' then return true; end if;
  if m = 'nobody' then return false; end if;
  if m = 'selected' then return p_tagger = any(a); end if;
  -- friends: friend_list က ကိုယ်(auth.uid)နဲ့ ဆက်ဆံရေးကို ပြတာမို့ target က tagger ရဲ့ friend ဖြစ်မဖြစ်စစ်
  return exists (select 1 from public.friend_list f where f.user_id = p_target and f.relation = 'friends');
end $function$;
CREATE OR REPLACE FUNCTION public.toggle_post_subscription(p_post uuid)
 RETURNS boolean
 LANGUAGE plpgsql
AS $function$
begin
  if exists (select 1 from public.post_subscriptions where user_id = auth.uid() and post_id = p_post) then
    delete from public.post_subscriptions where user_id = auth.uid() and post_id = p_post;
    return false;
  end if;
  insert into public.post_subscriptions (user_id, post_id) values (auth.uid(), p_post)
    on conflict do nothing;
  return true;
end $function$;
CREATE OR REPLACE FUNCTION public.trg_b2b_decline_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  select buyer_id, title into r from public.b2b_rfqs where id = new.rfq_id;
  perform public.b2b_notify(r.buyer_id, public.b2b_owner(new.company_id), 'declined', new.rfq_id,
    'Supplier က RFQ ကို ငြင်းပယ်ပါပြီ: ' || coalesce(r.title, ''), 'b2b:declined:' || new.rfq_id || ':' || new.company_id);
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.trg_b2b_po_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_owner uuid := public.b2b_owner(new.supplier_company_id);
begin
  if tg_op = 'INSERT' then
    perform public.b2b_notify(v_owner, new.buyer_id, 'po_new', new.id, 'Purchase Order အသစ် ' || new.po_number || ': ' || coalesce(new.item_title, ''), 'b2b:po_new:' || new.id);
    return new;
  end if;
  if new.status is distinct from old.status then
    if new.status = 'in_progress' then
      perform public.b2b_notify(new.buyer_id, v_owner, 'po_accepted', new.id, new.po_number || ' ကို Supplier လက်ခံပါပြီ', 'b2b:po_accepted:' || new.id);
    elsif new.status = 'delivered' then
      perform public.b2b_notify(new.buyer_id, v_owner, 'po_delivered', new.id, new.po_number || ' ပစ္စည်းပို့ပြီးပါပြီ - လက်ခံအတည်ပြုပါ', 'b2b:po_delivered:' || new.id);
    elsif new.status = 'completed' then
      perform public.b2b_notify(v_owner, new.buyer_id, 'po_completed', new.id, new.po_number || ' ပြီးဆုံးပါပြီ', 'b2b:po_completed:' || new.id);
    end if;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.trg_b2b_qa_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  select buyer_id, title into r from public.b2b_rfqs where id = new.rfq_id;
  if tg_op = 'INSERT' then
    perform public.b2b_notify(r.buyer_id, new.asker_id, 'qa_q', new.rfq_id, 'မေးခွန်းအသစ်: ' || left(new.question, 80), 'b2b:qa_q:' || new.id);
  elsif new.answer is not null and old.answer is null then
    perform public.b2b_notify(new.asker_id, r.buyer_id, 'qa_a', new.rfq_id, 'ဖြေကြားချက်: ' || left(new.answer, 80), 'b2b:qa_a:' || new.id);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.trg_b2b_reply_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  select buyer_id, title into r from public.b2b_rfqs where id = new.rfq_id;
  if new.side = 'buyer' then
    perform public.b2b_notify(public.b2b_owner(new.company_id), coalesce(new.sender_id, r.buyer_id), 'counter', new.rfq_id,
      'Counter-offer (Version ' || new.version || '): ' || coalesce(r.title, ''), 'b2b:counter:' || new.id);
  else
    perform public.b2b_notify(r.buyer_id, coalesce(new.sender_id, public.b2b_owner(new.company_id)), 'quote', new.rfq_id,
      case when new.version > 1 then 'Quotation ပြင်ဆင်ချက် (Version ' || new.version || '): ' else 'Quotation ရောက်ပါပြီ: ' end || coalesce(r.title, ''),
      'b2b:quote:' || new.id);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.trg_b2b_rfq_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare x record;
begin
  if tg_op = 'INSERT' then
    if new.company_id is not null then
      perform public.b2b_notify(public.b2b_owner(new.company_id), new.buyer_id, 'rfq', new.id, 'RFQ အသစ်: ' || coalesce(new.title, ''), 'b2b:rfq:' || new.id || ':' || new.company_id);
    end if;
    return new;
  end if;
  if new.company_id is distinct from old.company_id and new.company_id is not null then
    perform public.b2b_notify(public.b2b_owner(new.company_id), new.buyer_id, 'rfq', new.id, 'RFQ အသစ် (ထပ်ဆင့်ပို့): ' || coalesce(new.title, ''), 'b2b:rfq:' || new.id || ':' || new.company_id);
  end if;
  if new.status is distinct from old.status then
    if new.status = 'awarded' then
      perform public.b2b_notify(public.b2b_owner(new.awarded_company_id), new.buyer_id, 'awarded', new.id, 'သင့် Quotation ကို ရွေးချယ်ပါပြီ: ' || coalesce(new.title, ''), 'b2b:awarded:' || new.id);
      for x in select distinct company_id from public.b2b_rfq_replies where rfq_id = new.id and company_id is distinct from new.awarded_company_id loop
        perform public.b2b_notify(public.b2b_owner(x.company_id), new.buyer_id, 'notselected', new.id, 'ဒီတစ်ခါ ရွေးချယ်မခံရပါ: ' || coalesce(new.title, ''), 'b2b:notselected:' || new.id || ':' || x.company_id);
      end loop;
    elsif new.status = 'withdrawn' then
      for x in select distinct company_id from public.b2b_rfq_replies where rfq_id = new.id loop
        perform public.b2b_notify(public.b2b_owner(x.company_id), new.buyer_id, 'withdrawn', new.id, 'RFQ ကို ရုတ်သိမ်းလိုက်ပါပြီ: ' || coalesce(new.title, ''), 'b2b:withdrawn:' || new.id || ':' || x.company_id);
      end loop;
    elsif new.status = 'expired' then
      perform public.b2b_notify(new.buyer_id, new.buyer_id, 'expired', new.id, 'RFQ သက်တမ်း ကုန်သွားပါပြီ: ' || coalesce(new.title, ''), 'b2b:expired:' || new.id);
    end if;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.unfollow_user(p_user uuid)
 RETURNS void
 LANGUAGE sql
AS $function$
  delete from public.follows where follower_id = auth.uid() and followee_id = p_user
$function$;
CREATE OR REPLACE FUNCTION public.unsave_post(p_post uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
begin
  delete from public.bookmarks where user_id = auth.uid() and post_id = p_post;
  delete from public.collection_items
   where post_id = p_post
     and collection_id in (select id from public.collections where user_id = auth.uid());
end $function$;
CREATE OR REPLACE FUNCTION public.update_my_shop(p_name text, p_category text, p_address text, p_phone text, p_avatar text, p_description text)
 RETURNS void
 LANGUAGE sql
AS $function$
  update public.shops
  set name = p_name,
      category_id = p_category,
      address = p_address,
      phone = p_phone,
      avatar_url = p_avatar,
      description = p_description
  where owner_id = auth.uid()
$function$;
CREATE OR REPLACE FUNCTION public.user_action_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  k text := tg_argv[0];
  kinds text[];
begin
  kinds := case k
    when 'comment' then array['no_comment', 'chat_only', 'search_only', 'search_chat_only', 'suspended', 'banned']
    when 'react'   then array['no_react',   'chat_only', 'search_only', 'search_chat_only', 'suspended', 'banned']
    else array['suspended', 'banned'] end;
  if is_user_restricted(new.user_id, kinds) then
    raise exception 'ဒီအကောင့်ကို ကန့်သတ်ထားပါတယ်';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.username_available(u text)
 RETURNS boolean
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select not exists (select 1 from public.profiles where username = lower(u));
$function$;
CREATE OR REPLACE FUNCTION public.wall_allows(uid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select wall_policy from public.user_settings where user_id = uid), 'friends') <> 'nobody'
$function$;
alter table public.app_admin_log add constraint app_admin_log_pkey PRIMARY KEY (id);
alter table public.app_admins add constraint app_admins_pkey PRIMARY KEY (user_id);
alter table public.app_theme_override add constraint app_theme_override_id_check CHECK ((id = 1));
alter table public.app_theme_override add constraint app_theme_override_pkey PRIMARY KEY (id);
alter table public.app_versions add constraint app_versions_pkey PRIMARY KEY (id);
alter table public.b2b_companies add constraint b2b_companies_about_check CHECK (((about IS NULL) OR (length(about) <= 2000)));
alter table public.b2b_companies add constraint b2b_companies_name_check CHECK (((length(TRIM(BOTH FROM name)) >= 2) AND (length(TRIM(BOTH FROM name)) <= 80)));
alter table public.b2b_companies add constraint b2b_companies_owner_id_key UNIQUE (owner_id);
alter table public.b2b_companies add constraint b2b_companies_pkey PRIMARY KEY (id);
alter table public.b2b_companies add constraint b2b_companies_tagline_check CHECK (((tagline IS NULL) OR (length(tagline) <= 120)));
alter table public.b2b_companies add constraint b2b_companies_year_established_check CHECK (((year_established IS NULL) OR ((year_established >= 1900) AND (year_established <= 2100))));
alter table public.b2b_products add constraint b2b_products_description_check CHECK (((description IS NULL) OR (length(description) <= 3000)));
alter table public.b2b_products add constraint b2b_products_name_check CHECK (((length(TRIM(BOTH FROM name)) >= 2) AND (length(TRIM(BOTH FROM name)) <= 120)));
alter table public.b2b_products add constraint b2b_products_pkey PRIMARY KEY (id);
alter table public.b2b_purchase_orders add constraint b2b_purchase_orders_pkey PRIMARY KEY (id);
alter table public.b2b_purchase_orders add constraint b2b_purchase_orders_po_number_key UNIQUE (po_number);
alter table public.b2b_purchase_orders add constraint b2b_purchase_orders_rfq_id_key UNIQUE (rfq_id);
alter table public.b2b_purchase_orders add constraint b2b_purchase_orders_status_check CHECK ((status = ANY (ARRAY['pending_acceptance'::text, 'in_progress'::text, 'delivered'::text, 'completed'::text, 'cancelled'::text])));
alter table public.b2b_rfq_declines add constraint b2b_rfq_declines_pkey PRIMARY KEY (rfq_id, company_id);
alter table public.b2b_rfq_questions add constraint b2b_rfq_questions_answer_check CHECK (((answer IS NULL) OR (char_length(answer) <= 1000)));
alter table public.b2b_rfq_questions add constraint b2b_rfq_questions_pkey PRIMARY KEY (id);
alter table public.b2b_rfq_questions add constraint b2b_rfq_questions_question_check CHECK (((char_length(question) >= 3) AND (char_length(question) <= 600)));
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_message_check CHECK (((message IS NULL) OR (length(message) <= 2000)));
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_pkey PRIMARY KEY (id);
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_side_check CHECK ((side = ANY (ARRAY['supplier'::text, 'buyer'::text])));
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_status_check CHECK ((status = ANY (ARRAY['sent'::text, 'accepted'::text, 'not_selected'::text])));
alter table public.b2b_rfqs add constraint b2b_rfqs_description_check CHECK (((description IS NULL) OR (length(description) <= 3000)));
alter table public.b2b_rfqs add constraint b2b_rfqs_pkey PRIMARY KEY (id);
alter table public.b2b_rfqs add constraint b2b_rfqs_title_check CHECK (((length(TRIM(BOTH FROM title)) >= 3) AND (length(TRIM(BOTH FROM title)) <= 120)));
alter table public.blocks add constraint blocks_check CHECK ((blocker_id <> blocked_id));
alter table public.blocks add constraint blocks_pkey PRIMARY KEY (blocker_id, blocked_id);
alter table public.bookmarks add constraint bookmarks_pkey PRIMARY KEY (user_id, post_id);
alter table public.call_sessions add constraint call_sessions_pkey PRIMARY KEY (id);
alter table public.call_sessions add constraint call_sessions_status_check CHECK ((status = ANY (ARRAY['ringing'::text, 'active'::text, 'ended'::text, 'declined'::text, 'missed'::text])));
alter table public.call_signals add constraint call_signals_kind_check CHECK ((kind = ANY (ARRAY['offer'::text, 'answer'::text, 'ice'::text, 'bye'::text, 'decline'::text])));
alter table public.call_signals add constraint call_signals_payload_check CHECK (((payload IS NULL) OR (length(payload) <= 16000)));
alter table public.call_signals add constraint call_signals_pkey PRIMARY KEY (id);
alter table public.chat_blocks add constraint chat_blocks_pkey PRIMARY KEY (blocker, blocked);
alter table public.chat_conversations add constraint chat_conversations_pkey PRIMARY KEY (id);
alter table public.chat_conversations add constraint chat_conversations_scope_check CHECK ((scope = ANY (ARRAY['main'::text, 'agora'::text])));
alter table public.chat_join_requests add constraint chat_join_requests_pkey PRIMARY KEY (conv_id, user_id);
alter table public.chat_members add constraint chat_members_pkey PRIMARY KEY (conv_id, user_id);
alter table public.chat_messages add constraint chat_messages_body_check CHECK (((body IS NULL) OR (length(body) <= 4000)));
alter table public.chat_messages add constraint chat_messages_pkey PRIMARY KEY (id);
alter table public.chat_typing add constraint chat_typing_pkey PRIMARY KEY (conv_id, user_id);
alter table public.collection_items add constraint collection_items_pkey PRIMARY KEY (collection_id, post_id);
alter table public.collections add constraint collections_name_check CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 40)));
alter table public.collections add constraint collections_pkey PRIMARY KEY (id);
alter table public.comment_reactions add constraint comment_reactions_kind_check CHECK ((kind = ANY (ARRAY['calm'::text, 'happy'::text, 'sad'::text])));
alter table public.comment_reactions add constraint comment_reactions_pkey PRIMARY KEY (comment_id, user_id);
alter table public.comments add constraint comments_body_check CHECK (((length(TRIM(BOTH FROM body)) > 0) AND (length(body) <= 1000)));
alter table public.comments add constraint comments_pkey PRIMARY KEY (id);
alter table public.content_reports add constraint content_reports_details_check CHECK (((details IS NULL) OR (length(details) <= 1000)));
alter table public.content_reports add constraint content_reports_pkey PRIMARY KEY (id);
alter table public.content_reports add constraint content_reports_reason_check CHECK (((length(reason) >= 2) AND (length(reason) <= 80)));
alter table public.content_reports add constraint content_reports_status_check CHECK ((status = ANY (ARRAY['open'::text, 'reviewing'::text, 'resolved'::text, 'dismissed'::text])));
alter table public.content_reports add constraint content_reports_target_type_check CHECK ((target_type = ANY (ARRAY['post'::text, 'reel'::text, 'popup'::text, 'shopcard'::text, 'product'::text, 'b2b_company'::text, 'b2b_product'::text, 'profile'::text, 'comment'::text, 'chat'::text])));
alter table public.device_tokens add constraint device_tokens_pkey PRIMARY KEY (token);
alter table public.favorites add constraint favorites_check CHECK ((user_id <> other_id));
alter table public.favorites add constraint favorites_pkey PRIMARY KEY (user_id, other_id);
alter table public.follows add constraint follows_check CHECK ((follower_id <> followee_id));
alter table public.follows add constraint follows_pkey PRIMARY KEY (follower_id, followee_id);
alter table public.friendships add constraint friendships_check CHECK ((requester_id <> addressee_id));
alter table public.friendships add constraint friendships_pkey PRIMARY KEY (requester_id, addressee_id);
alter table public.friendships add constraint friendships_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text])));
alter table public.group_activity_log add constraint group_activity_log_pkey PRIMARY KEY (id);
alter table public.group_alerts add constraint group_alerts_pkey PRIMARY KEY (id);
alter table public.group_assist_rules add constraint group_assist_rules_action_check CHECK ((action = ANY (ARRAY['hold'::text, 'block'::text, 'decline'::text])));
alter table public.group_assist_rules add constraint group_assist_rules_kind_check CHECK ((kind = ANY (ARRAY['keyword'::text, 'link'::text, 'new_account'::text, 'report_threshold'::text, 'request_new_account'::text])));
alter table public.group_assist_rules add constraint group_assist_rules_pkey PRIMARY KEY (id);
alter table public.group_events add constraint group_events_details_check CHECK (((details IS NULL) OR (length(details) <= 500)));
alter table public.group_events add constraint group_events_location_check CHECK (((location IS NULL) OR (length(location) <= 100)));
alter table public.group_events add constraint group_events_pkey PRIMARY KEY (id);
alter table public.group_events add constraint group_events_title_check CHECK (((length(TRIM(BOTH FROM title)) >= 2) AND (length(TRIM(BOTH FROM title)) <= 100)));
alter table public.group_members add constraint group_members_pkey PRIMARY KEY (group_id, user_id);
alter table public.group_members add constraint group_members_role_check CHECK ((role = ANY (ARRAY['owner'::text, 'admin'::text, 'moderator'::text, 'member'::text])));
alter table public.group_members add constraint group_members_status_check CHECK ((status = ANY (ARRAY['active'::text, 'pending'::text, 'banned'::text])));
alter table public.group_report_actions add constraint group_report_actions_pkey PRIMARY KEY (group_id, post_id);
alter table public.group_scheduled_posts add constraint group_scheduled_posts_pkey PRIMARY KEY (id);
alter table public.group_scheduled_posts add constraint group_scheduled_posts_status_check CHECK ((status = ANY (ARRAY['scheduled'::text, 'published'::text, 'cancelled'::text, 'failed'::text])));
alter table public.group_spam_flags add constraint group_spam_flags_pkey PRIMARY KEY (group_id, post_id);
alter table public.groups add constraint groups_agora_rules CHECK (((feed_type = 'main'::text) OR ((is_private = false) AND (shop_id IS NOT NULL))));
alter table public.groups add constraint groups_feed_type_check CHECK ((feed_type = ANY (ARRAY['main'::text, 'shops'::text])));
alter table public.groups add constraint groups_name_check CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 60)));
alter table public.groups add constraint groups_pkey PRIMARY KEY (id);
alter table public.market_items add constraint market_items_pkey PRIMARY KEY (key);
alter table public.notifications add constraint notifications_dedupe_key_key UNIQUE (dedupe_key);
alter table public.notifications add constraint notifications_pkey PRIMARY KEY (id);
alter table public.notifications add constraint notifications_type_check CHECK ((type = ANY (ARRAY['post_react'::text, 'post_comment'::text, 'comment_reply'::text, 'comment_react'::text, 'follow'::text, 'friend_request'::text, 'friend_accept'::text, 'post_tag'::text, 'post_update'::text, 'order_new'::text, 'order_update'::text, 'oscard_edited'::text, 'oscard_deleted'::text, 'shop_post'::text, 'post_follow_comment'::text, 'fav_post'::text, 'group_event'::text, 'group_agora'::text, 'group_chat'::text])));
alter table public.order_items add constraint order_items_pkey PRIMARY KEY (id);
alter table public.order_items add constraint order_items_qty_check CHECK (((qty >= 1) AND (qty <= 999)));
alter table public.order_items add constraint order_items_unit_price_check CHECK ((unit_price >= 0));
alter table public.orders add constraint orders_buyer_name_check CHECK (((length(TRIM(BOTH FROM buyer_name)) >= 1) AND (length(TRIM(BOTH FROM buyer_name)) <= 80)));
alter table public.orders add constraint orders_buyer_phone_check CHECK ((buyer_phone ~ '^[0-9+() -]{6,20}$'::text));
alter table public.orders add constraint orders_delivery_fee_check CHECK ((delivery_fee >= 0));
alter table public.orders add constraint orders_delivery_method_check CHECK ((delivery_method = ANY (ARRAY['pickup'::text, 'delivery'::text])));
alter table public.orders add constraint orders_device_geo_check CHECK (((device_geo IS NULL) OR (length(device_geo) <= 40)));
alter table public.orders add constraint orders_device_id_check CHECK (((device_id IS NULL) OR (length(device_id) <= 80)));
alter table public.orders add constraint orders_discount_check CHECK ((discount >= 0));
alter table public.orders add constraint orders_note_check CHECK (((note IS NULL) OR (length(note) <= 1000)));
alter table public.orders add constraint orders_order_no_key UNIQUE (order_no);
alter table public.orders add constraint orders_payment_method_check CHECK ((payment_method = ANY (ARRAY['cod'::text, 'bank'::text, 'wallet'::text])));
alter table public.orders add constraint orders_pkey PRIMARY KEY (id);
alter table public.orders add constraint orders_source_check CHECK ((source = ANY (ARRAY['form'::text, 'comment'::text])));
alter table public.orders add constraint orders_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'confirmed'::text, 'packed'::text, 'shipping'::text, 'done'::text, 'cancelled'::text])));
alter table public.post_feedback add constraint post_feedback_kind_check CHECK ((kind = ANY (ARRAY['interested'::text, 'not_interested'::text])));
alter table public.post_feedback add constraint post_feedback_pkey PRIMARY KEY (user_id, post_id);
alter table public.post_history add constraint post_history_action_check CHECK ((action = ANY (ARRAY['edited'::text, 'deleted'::text])));
alter table public.post_history add constraint post_history_pkey PRIMARY KEY (id);
alter table public.post_image_comment_reactions add constraint post_image_comment_reactions_kind_check CHECK ((kind = ANY (ARRAY['calm'::text, 'happy'::text, 'sad'::text])));
alter table public.post_image_comment_reactions add constraint post_image_comment_reactions_pkey PRIMARY KEY (comment_id, user_id);
alter table public.post_image_comments add constraint post_image_comments_body_check CHECK (((length(TRIM(BOTH FROM body)) >= 1) AND (length(TRIM(BOTH FROM body)) <= 5000)));
alter table public.post_image_comments add constraint post_image_comments_image_idx_check CHECK ((image_idx >= 0));
alter table public.post_image_comments add constraint post_image_comments_pkey PRIMARY KEY (id);
alter table public.post_image_reactions add constraint post_image_reactions_idx_check CHECK (((idx >= 0) AND (idx < 31)));
alter table public.post_image_reactions add constraint post_image_reactions_kind_check CHECK ((kind = ANY (ARRAY['calm'::text, 'happy'::text, 'sad'::text])));
alter table public.post_image_reactions add constraint post_image_reactions_pkey PRIMARY KEY (post_id, idx, user_id);
alter table public.post_image_saves add constraint post_image_saves_image_idx_check CHECK ((image_idx >= 0));
alter table public.post_image_saves add constraint post_image_saves_pkey PRIMARY KEY (id);
alter table public.post_image_saves add constraint post_image_saves_unique UNIQUE (post_id, image_idx, user_id);
alter table public.post_image_shares add constraint post_image_shares_image_idx_check CHECK ((image_idx >= 0));
alter table public.post_image_shares add constraint post_image_shares_pkey PRIMARY KEY (id);
alter table public.post_media_reactions add constraint post_media_reactions_image_idx_check CHECK ((image_idx >= 0));
alter table public.post_media_reactions add constraint post_media_reactions_kind_check CHECK ((kind = ANY (ARRAY['calm'::text, 'happy'::text, 'sad'::text])));
alter table public.post_media_reactions add constraint post_media_reactions_pkey PRIMARY KEY (id);
alter table public.post_media_reactions add constraint post_media_reactions_unique UNIQUE (post_id, image_idx, user_id);
alter table public.post_reports add constraint post_reports_pkey PRIMARY KEY (user_id, post_id);
alter table public.post_reports add constraint post_reports_reason_check CHECK (((length(reason) >= 2) AND (length(reason) <= 60)));
alter table public.post_subscriptions add constraint post_subscriptions_pkey PRIMARY KEY (user_id, post_id);
alter table public.post_tags add constraint post_tags_pkey PRIMARY KEY (post_id, user_id);
alter table public.post_tags add constraint post_tags_status_check CHECK ((status = ANY (ARRAY['pending'::text, 'accepted'::text, 'rejected'::text])));
alter table public.posts add constraint posts_audience_check CHECK ((audience = ANY (ARRAY['public'::text, 'friends'::text, 'only_me'::text])));
alter table public.posts add constraint posts_blocks_small CHECK (((blocks IS NULL) OR (length((blocks)::text) <= 60000)));
alter table public.posts add constraint posts_feed_type_check CHECK ((feed_type = ANY (ARRAY['main'::text, 'shops'::text, 'reels'::text])));
alter table public.posts add constraint posts_images_ok CHECK (((images IS NULL) OR ((jsonb_typeof(images) = 'array'::text) AND (jsonb_array_length(images) <= 31) AND (length((images)::text) <= 40000))));
alter table public.posts add constraint posts_link_cta_ok CHECK (((link_cta IS NULL) OR (link_cta = ANY (ARRAY['shop_now'::text, 'watch_now'::text, 'learn_more'::text]))));
alter table public.posts add constraint posts_link_url_safe CHECK (((link_url IS NULL) OR ((length(link_url) <= 300) AND is_safe_link(link_url)))) NOT VALID;
alter table public.posts add constraint posts_media_category_ok CHECK (((media_category IS NULL) OR (media_category = ANY (ARRAY['movie'::text, 'music'::text, 'other'::text]))));
alter table public.posts add constraint posts_pkey PRIMARY KEY (id);
alter table public.posts add constraint posts_style_small CHECK (((style IS NULL) OR (length((style)::text) <= 120)));
alter table public.product_marks add constraint product_marks_pkey PRIMARY KEY (product_id, user_id);
alter table public.product_price_history add constraint product_price_history_pkey PRIMARY KEY (id);
alter table public.products add constraint products_description_check CHECK (((description IS NULL) OR (length(description) <= 1000)));
alter table public.products add constraint products_images_check CHECK ((cardinality(images) <= 8));
alter table public.products add constraint products_item_check CHECK (((item IS NULL) OR (length(item) <= 80)));
alter table public.products add constraint products_name_check CHECK (((length(TRIM(BOTH FROM name)) >= 1) AND (length(TRIM(BOTH FROM name)) <= 80)));
alter table public.products add constraint products_pkey PRIMARY KEY (id);
alter table public.products add constraint products_price_check CHECK ((price >= 0));
alter table public.products add constraint products_sale_price_check CHECK (((sale_price IS NULL) OR (sale_price >= 0)));
alter table public.products add constraint products_stock_check CHECK (((stock IS NULL) OR (stock >= 0)));
alter table public.profiles add constraint profiles_pkey PRIMARY KEY (id);
alter table public.profiles add constraint profiles_username_format CHECK (((username IS NULL) OR (username ~ '^[a-z0-9_]{3,20}$'::text)));
alter table public.profiles add constraint profiles_username_key UNIQUE (username);
alter table public.push_config add constraint push_config_pkey PRIMARY KEY (key);
alter table public.reactions add constraint reactions_kind_check CHECK ((kind = ANY (ARRAY['calm'::text, 'happy'::text, 'sad'::text])));
alter table public.reactions add constraint reactions_pkey PRIMARY KEY (post_id, user_id);
alter table public.reel_comments add constraint reel_comments_body_check CHECK ((length(TRIM(BOTH FROM body)) > 0));
alter table public.reel_comments add constraint reel_comments_pkey PRIMARY KEY (id);
alter table public.reel_reactions add constraint reel_reactions_kind_check CHECK ((kind = ANY (ARRAY['like'::text, 'love'::text, 'haha'::text, 'wow'::text, 'sad'::text, 'angry'::text])));
alter table public.reel_reactions add constraint reel_reactions_pkey PRIMARY KEY (id);
alter table public.reel_reactions add constraint reel_reactions_reel_id_user_id_key UNIQUE (reel_id, user_id);
alter table public.reel_saves add constraint reel_saves_pkey PRIMARY KEY (id);
alter table public.reel_saves add constraint reel_saves_reel_id_user_id_key UNIQUE (reel_id, user_id);
alter table public.reels add constraint reels_link_cta_ok CHECK (((link_cta IS NULL) OR (link_cta = ANY (ARRAY['shop_now'::text, 'watch_now'::text, 'learn_more'::text]))));
alter table public.reels add constraint reels_link_url_safe CHECK (((link_url IS NULL) OR ((length(link_url) <= 300) AND is_safe_link(link_url)))) NOT VALID;
alter table public.reels add constraint reels_media_category_ok CHECK (((media_category IS NULL) OR (media_category = ANY (ARRAY['movie'::text, 'music'::text, 'other'::text]))));
alter table public.reels add constraint reels_pkey PRIMARY KEY (id);
alter table public.reels add constraint reels_storage_path_key UNIQUE (storage_path);
alter table public.relationship_log add constraint relationship_log_kind_check CHECK ((kind = ANY (ARRAY['hidden'::text, 'snoozed'::text, 'notif_off'::text, 'unfollowed'::text, 'unfriended'::text, 'blocked'::text])));
alter table public.relationship_log add constraint relationship_log_pkey PRIMARY KEY (user_id, other_id, kind);
alter table public.shop_categories add constraint shop_categories_kind_check CHECK ((kind = ANY (ARRAY['fda'::text, 'other'::text, 'nice'::text])));
alter table public.shop_categories add constraint shop_categories_pkey PRIMARY KEY (id);
alter table public.shop_change_log add constraint shop_change_log_kind_check CHECK ((kind = ANY (ARRAY['price'::text, 'stock'::text, 'archive'::text, 'restore'::text, 'product_add'::text, 'product_edit'::text, 'visibility'::text])));
alter table public.shop_change_log add constraint shop_change_log_pkey PRIMARY KEY (id);
alter table public.shop_follows add constraint shop_follows_pkey PRIMARY KEY (shop_id, user_id);
alter table public.shop_prefs add constraint shop_prefs_pkey PRIMARY KEY (shop_id, user_id);
alter table public.shop_reviews add constraint shop_reviews_body_check CHECK (((body IS NULL) OR (length(body) <= 1000)));
alter table public.shop_reviews add constraint shop_reviews_pkey PRIMARY KEY (id);
alter table public.shop_reviews add constraint shop_reviews_rating_check CHECK (((rating >= 1) AND (rating <= 5)));
alter table public.shop_reviews add constraint shop_reviews_shop_id_user_id_key UNIQUE (shop_id, user_id);
alter table public.shopcard_reactions add constraint shopcard_reactions_kind_check CHECK ((kind = ANY (ARRAY['calm'::text, 'happy'::text, 'sad'::text])));
alter table public.shopcard_reactions add constraint shopcard_reactions_pkey PRIMARY KEY (shop_id, user_id);
alter table public.shopcards add constraint shopcards_body_check CHECK (((body IS NULL) OR (length(body) <= 5000)));
alter table public.shopcards add constraint shopcards_headline_check CHECK (((headline IS NULL) OR (length(headline) <= 80)));
alter table public.shopcards add constraint shopcards_images_check CHECK ((cardinality(images) <= 8));
alter table public.shopcards add constraint shopcards_pkey PRIMARY KEY (shop_id);
alter table public.shopcards add constraint shopcards_product_ids_check CHECK ((cardinality(product_ids) <= 3));
alter table public.shops add constraint shops_address_check CHECK (((length(TRIM(BOTH FROM address)) >= 3) AND (length(TRIM(BOTH FROM address)) <= 200)));
alter table public.shops add constraint shops_description_check CHECK (((description IS NULL) OR (length(description) <= 500)));
alter table public.shops add constraint shops_name_check CHECK (((length(TRIM(BOTH FROM name)) >= 2) AND (length(TRIM(BOTH FROM name)) <= 60)));
alter table public.shops add constraint shops_owner_id_key UNIQUE (owner_id);
alter table public.shops add constraint shops_phone_check CHECK ((phone ~ '^[0-9+() -]{6,20}$'::text));
alter table public.shops add constraint shops_pkey PRIMARY KEY (id);
alter table public.stories add constraint stories_pkey PRIMARY KEY (id);
alter table public.story_views add constraint story_views_pkey PRIMARY KEY (story_id, viewer_id);
alter table public.support_tickets add constraint support_tickets_category_check CHECK ((category = ANY (ARRAY['bug'::text, 'account'::text, 'abuse'::text, 'idea'::text, 'other'::text])));
alter table public.support_tickets add constraint support_tickets_message_check CHECK (((length(TRIM(BOTH FROM message)) >= 5) AND (length(TRIM(BOTH FROM message)) <= 2000)));
alter table public.support_tickets add constraint support_tickets_pkey PRIMARY KEY (id);
alter table public.tag_permissions add constraint tag_permissions_mode_check CHECK ((mode = ANY (ARRAY['everyone'::text, 'friends'::text, 'selected'::text, 'nobody'::text])));
alter table public.tag_permissions add constraint tag_permissions_pkey PRIMARY KEY (user_id);
alter table public.user_interests add constraint user_interests_pkey PRIMARY KEY (user_id, topic);
alter table public.user_presence add constraint user_presence_pkey PRIMARY KEY (user_id);
alter table public.user_restrictions add constraint user_restrictions_kind_check CHECK ((kind = ANY (ARRAY['no_post'::text, 'no_react'::text, 'no_comment'::text, 'chat_only'::text, 'search_only'::text, 'search_chat_only'::text, 'suspended'::text, 'banned'::text])));
alter table public.user_restrictions add constraint user_restrictions_pkey PRIMARY KEY (id);
alter table public.user_settings add constraint user_settings_pkey PRIMARY KEY (user_id);
alter table public.user_settings add constraint user_settings_wall_check CHECK ((wall_policy = ANY (ARRAY['friends'::text, 'nobody'::text])));
alter table public.user_warnings add constraint user_warnings_message_check CHECK (((length(message) >= 2) AND (length(message) <= 500)));
alter table public.user_warnings add constraint user_warnings_pkey PRIMARY KEY (id);
CREATE INDEX b2b_companies_active_idx ON public.b2b_companies USING btree (active, verified DESC, updated_at DESC);
CREATE INDEX b2b_po_buyer_idx ON public.b2b_purchase_orders USING btree (buyer_id, created_at DESC);
CREATE INDEX b2b_po_supplier_idx ON public.b2b_purchase_orders USING btree (supplier_company_id, created_at DESC);
CREATE INDEX b2b_products_company_idx ON public.b2b_products USING btree (company_id, active, sort);
CREATE INDEX b2b_rfq_questions_rfq_idx ON public.b2b_rfq_questions USING btree (rfq_id, created_at);
CREATE INDEX b2b_rfq_replies_rfq_idx ON public.b2b_rfq_replies USING btree (rfq_id, created_at);
CREATE INDEX b2b_rfq_replies_thread_idx ON public.b2b_rfq_replies USING btree (rfq_id, company_id, version);
CREATE INDEX b2b_rfqs_buyer_idx ON public.b2b_rfqs USING btree (buyer_id, created_at DESC);
CREATE INDEX b2b_rfqs_company_idx ON public.b2b_rfqs USING btree (company_id, created_at DESC);
CREATE INDEX call_sessions_callee_idx ON public.call_sessions USING btree (callee, status, created_at DESC);
CREATE INDEX call_sessions_caller_idx ON public.call_sessions USING btree (caller, status, created_at DESC);
CREATE INDEX call_signals_to_idx ON public.call_signals USING btree (session_id, to_user, id);
CREATE INDEX chat_conversations_company_idx ON public.chat_conversations USING btree (company_id);
CREATE INDEX chat_members_user_idx ON public.chat_members USING btree (user_id);
CREATE INDEX chat_messages_changed_idx ON public.chat_messages USING btree (conv_id, updated_at) WHERE (edited OR deleted);
CREATE INDEX chat_messages_conv_idx ON public.chat_messages USING btree (conv_id, created_at);
CREATE INDEX chat_messages_sender_conv_idx ON public.chat_messages USING btree (sender_id, conv_id);
CREATE INDEX comments_parent_idx ON public.comments USING btree (parent_id);
CREATE INDEX comments_post_idx ON public.comments USING btree (post_id, created_at);
CREATE INDEX content_reports_status_idx ON public.content_reports USING btree (status, created_at DESC);
CREATE INDEX content_reports_target_idx ON public.content_reports USING btree (target_type, target_id);
CREATE INDEX device_tokens_user_idx ON public.device_tokens USING btree (user_id);
CREATE UNIQUE INDEX friendships_pair_idx ON public.friendships USING btree (LEAST(requester_id, addressee_id), GREATEST(requester_id, addressee_id));
CREATE INDEX group_activity_log_idx ON public.group_activity_log USING btree (group_id, created_at DESC);
CREATE INDEX group_alerts_idx ON public.group_alerts USING btree (group_id, handled, created_at DESC);
CREATE INDEX group_assist_rules_idx ON public.group_assist_rules USING btree (group_id);
CREATE INDEX group_events_group_idx ON public.group_events USING btree (group_id, starts_at);
CREATE INDEX group_scheduled_idx ON public.group_scheduled_posts USING btree (status, scheduled_at);
CREATE INDEX groups_feed_type_idx ON public.groups USING btree (feed_type, created_at DESC);
CREATE INDEX notifications_user_idx ON public.notifications USING btree (user_id, created_at DESC);
CREATE INDEX order_items_order_idx ON public.order_items USING btree (order_id);
CREATE INDEX orders_buyer_idx ON public.orders USING btree (buyer_id, created_at DESC);
CREATE INDEX orders_shop_idx ON public.orders USING btree (shop_id, created_at DESC);
CREATE INDEX orders_shop_status_idx ON public.orders USING btree (shop_id, status, created_at DESC);
CREATE INDEX post_history_owner_idx ON public.post_history USING btree (owner_id, created_at DESC);
CREATE INDEX post_history_post_idx ON public.post_history USING btree (post_id, created_at DESC);
CREATE INDEX post_image_comments_parent_idx ON public.post_image_comments USING btree (parent_id);
CREATE INDEX post_image_comments_post_image_created_idx ON public.post_image_comments USING btree (post_id, image_idx, created_at);
CREATE INDEX post_image_saves_user_idx ON public.post_image_saves USING btree (user_id, created_at DESC);
CREATE INDEX post_image_shares_post_image_idx ON public.post_image_shares USING btree (post_id, image_idx);
CREATE INDEX post_media_reactions_post_image_idx ON public.post_media_reactions USING btree (post_id, image_idx);
CREATE INDEX post_tags_user_idx ON public.post_tags USING btree (user_id, status);
CREATE INDEX posts_group_idx ON public.posts USING btree (group_id, created_at DESC);
CREATE INDEX posts_group_pending_idx ON public.posts USING btree (group_id) WHERE group_pending;
CREATE INDEX posts_media_category_idx ON public.posts USING btree (media_category, created_at DESC) WHERE (media_category IS NOT NULL);
CREATE INDEX posts_shop_idx ON public.posts USING btree (shop_id);
CREATE INDEX posts_wall_idx ON public.posts USING btree (wall_user_id, created_at DESC);
CREATE INDEX pph_product_idx ON public.product_price_history USING btree (product_id, changed_at DESC);
CREATE INDEX product_marks_user_idx ON public.product_marks USING btree (user_id);
CREATE INDEX products_shop_archived_idx ON public.products USING btree (shop_id, archived_at);
CREATE INDEX products_shop_idx ON public.products USING btree (shop_id, created_at DESC);
CREATE UNIQUE INDEX profiles_username_unique ON public.profiles USING btree (lower(username)) WHERE ((username IS NOT NULL) AND (username <> ''::text));
CREATE INDEX reel_comments_reel_created_idx ON public.reel_comments USING btree (reel_id, created_at);
CREATE INDEX reel_reactions_reel_id_idx ON public.reel_reactions USING btree (reel_id);
CREATE INDEX reel_saves_user_id_idx ON public.reel_saves USING btree (user_id);
CREATE INDEX reels_created_at_idx ON public.reels USING btree (created_at DESC);
CREATE INDEX reels_user_created_idx ON public.reels USING btree (user_id, created_at DESC);
CREATE INDEX shop_change_log_product_idx ON public.shop_change_log USING btree (product_id, created_at DESC);
CREATE INDEX shop_change_log_shop_idx ON public.shop_change_log USING btree (shop_id, created_at DESC);
CREATE INDEX shop_follows_user_idx ON public.shop_follows USING btree (user_id);
CREATE UNIQUE INDEX shops_name_unique ON public.shops USING btree (lower(name));
CREATE INDEX stories_created_idx ON public.stories USING btree (created_at);
CREATE INDEX stories_user_idx ON public.stories USING btree (user_id, created_at);
CREATE INDEX user_restrictions_user_idx ON public.user_restrictions USING btree (user_id, active);
CREATE INDEX user_warnings_user_idx ON public.user_warnings USING btree (user_id, seen_at);
alter table public.b2b_companies add constraint b2b_companies_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.b2b_companies add constraint b2b_companies_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE SET NULL;
alter table public.b2b_products add constraint b2b_products_company_id_fkey FOREIGN KEY (company_id) REFERENCES b2b_companies(id) ON DELETE CASCADE;
alter table public.b2b_purchase_orders add constraint b2b_purchase_orders_rfq_id_fkey FOREIGN KEY (rfq_id) REFERENCES b2b_rfqs(id) ON DELETE RESTRICT;
alter table public.b2b_purchase_orders add constraint b2b_purchase_orders_supplier_company_id_fkey FOREIGN KEY (supplier_company_id) REFERENCES b2b_companies(id) ON DELETE RESTRICT;
alter table public.b2b_rfq_declines add constraint b2b_rfq_declines_company_id_fkey FOREIGN KEY (company_id) REFERENCES b2b_companies(id) ON DELETE CASCADE;
alter table public.b2b_rfq_declines add constraint b2b_rfq_declines_rfq_id_fkey FOREIGN KEY (rfq_id) REFERENCES b2b_rfqs(id) ON DELETE CASCADE;
alter table public.b2b_rfq_questions add constraint b2b_rfq_questions_asker_company_id_fkey FOREIGN KEY (asker_company_id) REFERENCES b2b_companies(id) ON DELETE SET NULL;
alter table public.b2b_rfq_questions add constraint b2b_rfq_questions_rfq_id_fkey FOREIGN KEY (rfq_id) REFERENCES b2b_rfqs(id) ON DELETE CASCADE;
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_company_id_fkey FOREIGN KEY (company_id) REFERENCES b2b_companies(id) ON DELETE CASCADE;
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_rfq_id_fkey FOREIGN KEY (rfq_id) REFERENCES b2b_rfqs(id) ON DELETE CASCADE;
alter table public.b2b_rfq_replies add constraint b2b_rfq_replies_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.b2b_rfqs add constraint b2b_rfqs_awarded_company_id_fkey FOREIGN KEY (awarded_company_id) REFERENCES b2b_companies(id) ON DELETE SET NULL;
alter table public.b2b_rfqs add constraint b2b_rfqs_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.b2b_rfqs add constraint b2b_rfqs_company_id_fkey FOREIGN KEY (company_id) REFERENCES b2b_companies(id) ON DELETE CASCADE;
alter table public.b2b_rfqs add constraint b2b_rfqs_product_id_fkey FOREIGN KEY (product_id) REFERENCES b2b_products(id) ON DELETE SET NULL;
alter table public.blocks add constraint blocks_blocked_id_fkey FOREIGN KEY (blocked_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.blocks add constraint blocks_blocker_id_fkey FOREIGN KEY (blocker_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.bookmarks add constraint bookmarks_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.bookmarks add constraint bookmarks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.call_sessions add constraint call_sessions_callee_fkey FOREIGN KEY (callee) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.call_sessions add constraint call_sessions_caller_fkey FOREIGN KEY (caller) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.call_signals add constraint call_signals_session_id_fkey FOREIGN KEY (session_id) REFERENCES call_sessions(id) ON DELETE CASCADE;
alter table public.chat_conversations add constraint chat_conversations_company_id_fkey FOREIGN KEY (company_id) REFERENCES b2b_companies(id) ON DELETE CASCADE;
alter table public.chat_conversations add constraint chat_conversations_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.chat_join_requests add constraint chat_join_requests_conv_id_fkey FOREIGN KEY (conv_id) REFERENCES chat_conversations(id) ON DELETE CASCADE;
alter table public.chat_members add constraint chat_members_conv_id_fkey FOREIGN KEY (conv_id) REFERENCES chat_conversations(id) ON DELETE CASCADE;
alter table public.chat_members add constraint chat_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.chat_messages add constraint chat_messages_as_shop_fkey FOREIGN KEY (as_shop) REFERENCES shops(id) ON DELETE SET NULL;
alter table public.chat_messages add constraint chat_messages_conv_id_fkey FOREIGN KEY (conv_id) REFERENCES chat_conversations(id) ON DELETE CASCADE;
alter table public.chat_messages add constraint chat_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.collection_items add constraint collection_items_collection_id_fkey FOREIGN KEY (collection_id) REFERENCES collections(id) ON DELETE CASCADE;
alter table public.collection_items add constraint collection_items_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.collections add constraint collections_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.comment_reactions add constraint comment_reactions_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES comments(id) ON DELETE CASCADE;
alter table public.comment_reactions add constraint comment_reactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.comments add constraint comments_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES comments(id) ON DELETE CASCADE;
alter table public.comments add constraint comments_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.comments add constraint comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.favorites add constraint favorites_other_id_fkey FOREIGN KEY (other_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.favorites add constraint favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.follows add constraint follows_followee_id_fkey FOREIGN KEY (followee_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.follows add constraint follows_follower_id_fkey FOREIGN KEY (follower_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.friendships add constraint friendships_addressee_id_fkey FOREIGN KEY (addressee_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.friendships add constraint friendships_requester_id_fkey FOREIGN KEY (requester_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.group_activity_log add constraint group_activity_log_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_alerts add constraint group_alerts_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_assist_rules add constraint group_assist_rules_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_events add constraint group_events_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_events add constraint group_events_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.group_members add constraint group_members_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_members add constraint group_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.group_report_actions add constraint group_report_actions_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_scheduled_posts add constraint group_scheduled_posts_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.group_spam_flags add constraint group_spam_flags_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.groups add constraint groups_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.groups add constraint groups_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.notifications add constraint notifications_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.notifications add constraint notifications_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES comments(id) ON DELETE CASCADE;
alter table public.notifications add constraint notifications_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.notifications add constraint notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.order_items add constraint order_items_order_id_fkey FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
alter table public.orders add constraint orders_buyer_id_fkey FOREIGN KEY (buyer_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.orders add constraint orders_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE SET NULL;
alter table public.orders add constraint orders_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.post_feedback add constraint post_feedback_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_feedback add constraint post_feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_image_comment_reactions add constraint post_image_comment_reactions_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES post_image_comments(id) ON DELETE CASCADE;
alter table public.post_image_comments add constraint post_image_comments_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES post_image_comments(id) ON DELETE CASCADE;
alter table public.post_image_comments add constraint post_image_comments_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_image_comments add constraint post_image_comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_image_reactions add constraint post_image_reactions_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_image_saves add constraint post_image_saves_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_image_saves add constraint post_image_saves_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_image_shares add constraint post_image_shares_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_image_shares add constraint post_image_shares_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_media_reactions add constraint post_media_reactions_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_media_reactions add constraint post_media_reactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_reports add constraint post_reports_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_reports add constraint post_reports_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_subscriptions add constraint post_subscriptions_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.post_subscriptions add constraint post_subscriptions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.post_tags add constraint post_tags_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.posts add constraint posts_group_id_fkey FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE;
alter table public.posts add constraint posts_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.posts add constraint posts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.posts add constraint posts_wall_user_id_fkey FOREIGN KEY (wall_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.product_marks add constraint product_marks_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public.product_marks add constraint product_marks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.product_price_history add constraint product_price_history_product_id_fkey FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE;
alter table public.products add constraint products_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.profiles add constraint profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.reactions add constraint reactions_post_id_fkey FOREIGN KEY (post_id) REFERENCES posts(id) ON DELETE CASCADE;
alter table public.reactions add constraint reactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.reel_comments add constraint reel_comments_reel_id_fkey FOREIGN KEY (reel_id) REFERENCES reels(id) ON DELETE CASCADE;
alter table public.reel_comments add constraint reel_comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.reel_reactions add constraint reel_reactions_reel_id_fkey FOREIGN KEY (reel_id) REFERENCES reels(id) ON DELETE CASCADE;
alter table public.reel_reactions add constraint reel_reactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.reel_saves add constraint reel_saves_reel_id_fkey FOREIGN KEY (reel_id) REFERENCES reels(id) ON DELETE CASCADE;
alter table public.reel_saves add constraint reel_saves_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.reels add constraint reels_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.relationship_log add constraint relationship_log_other_id_fkey FOREIGN KEY (other_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.relationship_log add constraint relationship_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.shop_follows add constraint shop_follows_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.shop_follows add constraint shop_follows_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.shop_prefs add constraint shop_prefs_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.shop_prefs add constraint shop_prefs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.shop_reviews add constraint shop_reviews_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.shop_reviews add constraint shop_reviews_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.shopcard_reactions add constraint shopcard_reactions_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.shopcard_reactions add constraint shopcard_reactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.shopcards add constraint shopcards_shop_id_fkey FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
alter table public.shops add constraint shops_category_id_fkey FOREIGN KEY (category_id) REFERENCES shop_categories(id);
alter table public.shops add constraint shops_owner_id_fkey FOREIGN KEY (owner_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.stories add constraint stories_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.story_views add constraint story_views_story_id_fkey FOREIGN KEY (story_id) REFERENCES stories(id) ON DELETE CASCADE;
alter table public.story_views add constraint story_views_viewer_id_fkey FOREIGN KEY (viewer_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.support_tickets add constraint support_tickets_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.user_interests add constraint user_interests_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.user_presence add constraint user_presence_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
alter table public.user_settings add constraint user_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;
create view public.agora_groups_feed with (security_invoker=true) as
 SELECT g.id,
    g.name,
    g.description,
    g.owner_id,
    g.created_at,
    g.shop_id,
    s.name AS shop_name,
    s.avatar_url AS shop_avatar,
    ( SELECT count(*) AS count
           FROM group_members m
          WHERE ((m.group_id = g.id) AND (m.status = 'active'::text))) AS members,
    (EXISTS ( SELECT 1
           FROM group_members m
          WHERE ((m.group_id = g.id) AND (m.user_id = auth.uid()) AND (m.status = 'active'::text)))) AS i_member,
    (g.owner_id = auth.uid()) AS is_owner,
    g.cover_url
   FROM (groups g
     LEFT JOIN shops s ON ((s.id = g.shop_id)))
  WHERE (g.feed_type = 'shops'::text);
create view public.comments_feed with (security_invoker=true) as
 SELECT c.id,
    c.post_id,
    c.parent_id,
    c.user_id,
    c.author_name,
    c.author_avatar,
    c.body,
    c.created_at,
    count(*) FILTER (WHERE (r.kind = 'calm'::text)) AS calm,
    count(*) FILTER (WHERE (r.kind = 'happy'::text)) AS happy,
    count(*) FILTER (WHERE (r.kind = 'sad'::text)) AS sad,
    max(r.kind) FILTER (WHERE (r.user_id = auth.uid())) AS mine
   FROM (comments c
     LEFT JOIN comment_reactions r ON ((r.comment_id = c.id)))
  GROUP BY c.id;
create view public.groups_feed with (security_invoker=true) as
 SELECT id,
    name,
    description,
    owner_id,
    created_at,
    ( SELECT count(*) AS count
           FROM group_members m
          WHERE ((m.group_id = g.id) AND (m.status = 'active'::text))) AS members,
    (EXISTS ( SELECT 1
           FROM group_members m
          WHERE ((m.group_id = g.id) AND (m.user_id = auth.uid()) AND (m.status = 'active'::text)))) AS i_member,
    is_private,
    ( SELECT m.status
           FROM group_members m
          WHERE ((m.group_id = g.id) AND (m.user_id = auth.uid()))) AS my_status,
    ( SELECT count(*) AS count
           FROM group_members m
          WHERE ((m.group_id = g.id) AND (m.status = 'pending'::text))) AS pending,
    cover_url
   FROM groups g
  WHERE (feed_type = 'main'::text);
create view public.orders_feed with (security_invoker=true) as
 SELECT o.id,
    o.order_no,
    o.shop_id,
    o.buyer_id,
    o.post_id,
    o.source,
    o.status,
    o.buyer_name,
    o.buyer_phone,
    o.delivery_method,
    o.address,
    o.payment_method,
    o.note,
    o.subtotal,
    o.delivery_fee,
    o.discount,
    o.total,
    o.paid,
    o.created_at,
    o.confirmed_at,
    o.device_id,
    o.device_geo,
    s.name AS shop_name,
    s.avatar_url AS shop_avatar,
    COALESCE(( SELECT jsonb_agg(jsonb_build_object('name', i.name, 'qty', i.qty, 'price', i.unit_price, 'line', i.line_total) ORDER BY i.name) AS jsonb_agg
           FROM order_items i
          WHERE (i.order_id = o.id)), '[]'::jsonb) AS items
   FROM (orders o
     JOIN shops s ON ((s.id = o.shop_id)));
create view public.posts_feed as
 SELECT p.id,
    p.user_id,
    p.author_name,
    p.author_avatar,
    p.body,
    p.image_url,
    p.created_at,
    count(*) FILTER (WHERE (r.kind = 'calm'::text)) AS calm,
    count(*) FILTER (WHERE (r.kind = 'happy'::text)) AS happy,
    count(*) FILTER (WHERE (r.kind = 'sad'::text)) AS sad,
    max(r.kind) FILTER (WHERE (r.user_id = auth.uid())) AS mine,
    ( SELECT count(*) AS count
           FROM comments c
          WHERE (c.post_id = p.id)) AS comments,
    p.wall_user_id,
    p.wall_user_name,
    p.group_id,
    ( SELECT g.name
           FROM groups g
          WHERE (g.id = p.group_id)) AS group_name,
    (EXISTS ( SELECT 1
           FROM bookmarks b
          WHERE ((b.post_id = p.id) AND (b.user_id = auth.uid())))) AS saved,
    p.audience,
    p.location,
    p.feeling,
    p.tags,
    p.topics,
    (EXISTS ( SELECT 1
           FROM post_subscriptions s
          WHERE ((s.post_id = p.id) AND (s.user_id = auth.uid())))) AS subscribed,
    is_friend(auth.uid(), p.user_id) AS rel_friend,
    (EXISTS ( SELECT 1
           FROM follows x
          WHERE ((x.follower_id = auth.uid()) AND (x.followee_id = p.user_id)))) AS rel_follow,
    (EXISTS ( SELECT 1
           FROM relationship_log l
          WHERE ((l.user_id = auth.uid()) AND (l.other_id = p.user_id) AND ((l.kind <> 'snoozed'::text) OR (l.until > now()))))) AS rel_retouch,
    (EXISTS ( SELECT 1
           FROM relationship_log l
          WHERE ((l.user_id = auth.uid()) AND (l.other_id = p.user_id) AND ((l.kind = 'hidden'::text) OR ((l.kind = 'snoozed'::text) AND (l.until > now())))))) AS author_muted,
    (p.topics && COALESCE(( SELECT array_agg(i.topic) AS array_agg
           FROM user_interests i
          WHERE (i.user_id = auth.uid())), '{}'::text[])) AS is_interest,
    (p.user_id = auth.uid()) AS is_me,
    (EXISTS ( SELECT 1
           FROM post_feedback f
          WHERE ((f.post_id = p.id) AND (f.user_id = auth.uid()) AND (f.kind = 'not_interested'::text)))) AS not_interested
   FROM (posts p
     LEFT JOIN reactions r ON ((r.post_id = p.id)))
  WHERE (((p.mod_status = 'visible'::text) OR ((p.mod_status = 'snoozed'::text) AND (p.mod_until <= now()))) AND ((NOT p.group_pending) OR (p.user_id = auth.uid())))
  GROUP BY p.id;
create view public.profile_stats as
 SELECT id,
    ( SELECT count(*) AS count
           FROM posts x
          WHERE (x.user_id = p.id)) AS posts,
    ( SELECT count(*) AS count
           FROM follows f
          WHERE (f.followee_id = p.id)) AS followers,
    ( SELECT count(*) AS count
           FROM follows f
          WHERE (f.follower_id = p.id)) AS following,
    (EXISTS ( SELECT 1
           FROM follows f
          WHERE ((f.follower_id = auth.uid()) AND (f.followee_id = p.id)))) AS i_follow,
    ( SELECT count(*) AS count
           FROM friendships f
          WHERE ((f.status = 'accepted'::text) AND ((f.requester_id = p.id) OR (f.addressee_id = p.id)))) AS friends,
    ( SELECT
                CASE
                    WHEN (f.status = 'accepted'::text) THEN 'friends'::text
                    WHEN (f.requester_id = auth.uid()) THEN 'sent'::text
                    ELSE 'received'::text
                END AS "case"
           FROM friendships f
          WHERE (((f.requester_id = auth.uid()) AND (f.addressee_id = p.id)) OR ((f.requester_id = p.id) AND (f.addressee_id = auth.uid())))
         LIMIT 1) AS friend_status
   FROM profiles p;
create view public.public_profiles as
 SELECT id,
    display_name,
    username,
    avatar_url,
        CASE
            WHEN COALESCE(is_private, false) THEN NULL::text
            ELSE bio
        END AS bio,
        CASE
            WHEN COALESCE(is_private, false) THEN NULL::text
            ELSE city
        END AS city,
    COALESCE(is_private, false) AS is_private
   FROM profiles;
create view public.shops_feed with (security_invoker=true) as
 SELECT s.id,
    s.owner_id,
    s.name,
    s.category_id,
    c.label AS category_label,
    s.address,
    s.phone,
    s.avatar_url,
    s.description,
    s.verified,
    s.created_at,
    COALESCE(( SELECT round(avg(r.rating), 1) AS round
           FROM shop_reviews r
          WHERE (r.shop_id = s.id)), (0)::numeric) AS rating_avg,
    ( SELECT count(*) AS count
           FROM shop_reviews r
          WHERE (r.shop_id = s.id)) AS rating_count,
    ( SELECT count(*) AS count
           FROM products p
          WHERE ((p.shop_id = s.id) AND p.active)) AS product_count,
    COALESCE(( SELECT jsonb_agg(t.*) AS jsonb_agg
           FROM ( SELECT p.id,
                    p.name,
                    p.price,
                    p.images[1] AS image
                   FROM products p
                  WHERE ((p.shop_id = s.id) AND p.active)
                  ORDER BY p.created_at DESC
                 LIMIT 3) t), '[]'::jsonb) AS top_products,
    (s.owner_id = auth.uid()) AS is_mine
   FROM (shops s
     JOIN shop_categories c ON ((c.id = s.category_id)));
create view public.stories_following with (security_invoker=true) as
 SELECT id,
    user_id,
    author_name,
    author_avatar,
    image_url,
    caption,
    created_at,
    expires_at
   FROM stories s
  WHERE ((user_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM follows x
          WHERE ((x.follower_id = auth.uid()) AND (x.followee_id = s.user_id)))) OR is_friend(auth.uid(), user_id));
create view public.blocked_list as
 SELECT b.blocked_id AS user_id,
    pp.display_name,
    pp.username,
    pp.avatar_url,
    b.created_at
   FROM (blocks b
     JOIN public_profiles pp ON ((pp.id = b.blocked_id)))
  WHERE (b.blocker_id = auth.uid());
create view public.collection_feed with (security_invoker=true) as
 SELECT f.id,
    f.user_id,
    f.author_name,
    f.author_avatar,
    f.body,
    f.image_url,
    f.created_at,
    f.calm,
    f.happy,
    f.sad,
    f.mine,
    f.comments,
    f.wall_user_id,
    f.wall_user_name,
    f.group_id,
    f.group_name,
    f.saved,
    f.audience,
    f.location,
    f.feeling,
    f.tags,
    f.topics,
    f.subscribed,
    f.rel_friend,
    f.rel_follow,
    f.rel_retouch,
    f.author_muted,
    f.is_interest,
    f.is_me,
    f.not_interested,
    ci.collection_id
   FROM (posts_feed f
     JOIN collection_items ci ON ((ci.post_id = f.id)));
create view public.favorites_list as
 SELECT f.other_id AS user_id,
    pp.display_name,
    pp.username,
    pp.avatar_url,
    f.created_at
   FROM (favorites f
     JOIN public_profiles pp ON ((pp.id = f.other_id)))
  WHERE (f.user_id = auth.uid());
create view public.followers_list as
 SELECT f.follower_id AS user_id,
    pp.display_name,
    pp.username,
    pp.avatar_url,
    f.created_at
   FROM (follows f
     JOIN public_profiles pp ON ((pp.id = f.follower_id)))
  WHERE (f.followee_id = auth.uid());
create view public.following_list as
 SELECT f.followee_id AS user_id,
    pp.display_name,
    pp.username,
    pp.avatar_url,
    f.created_at
   FROM (follows f
     JOIN public_profiles pp ON ((pp.id = f.followee_id)))
  WHERE (f.follower_id = auth.uid());
create view public.friend_list as
 SELECT
        CASE
            WHEN (f.requester_id = auth.uid()) THEN f.addressee_id
            ELSE f.requester_id
        END AS user_id,
    p.display_name,
    p.username,
    p.avatar_url,
        CASE
            WHEN (f.status = 'accepted'::text) THEN 'friends'::text
            WHEN (f.requester_id = auth.uid()) THEN 'sent'::text
            ELSE 'received'::text
        END AS relation,
    f.created_at
   FROM (friendships f
     JOIN public_profiles p ON ((p.id =
        CASE
            WHEN (f.requester_id = auth.uid()) THEN f.addressee_id
            ELSE f.requester_id
        END)))
  WHERE ((f.requester_id = auth.uid()) OR (f.addressee_id = auth.uid()));
create view public.group_requests as
 SELECT m.group_id,
    m.user_id,
    pp.display_name,
    pp.username,
    pp.avatar_url,
    m.created_at
   FROM ((group_members m
     JOIN groups g ON ((g.id = m.group_id)))
     JOIN public_profiles pp ON ((pp.id = m.user_id)))
  WHERE ((m.status = 'pending'::text) AND (g.owner_id = auth.uid()));
create view public.posts_feed_following with (security_invoker=true) as
 SELECT id,
    user_id,
    author_name,
    author_avatar,
    body,
    image_url,
    created_at,
    calm,
    happy,
    sad,
    mine,
    comments,
    wall_user_id,
    wall_user_name,
    group_id,
    group_name,
    saved,
    audience,
    location,
    feeling,
    tags,
    topics,
    subscribed,
    rel_friend,
    rel_follow,
    rel_retouch,
    author_muted,
    is_interest,
    is_me,
    not_interested
   FROM posts_feed f
  WHERE (((group_id IS NULL) OR is_member(group_id)) AND ((group_id IS NOT NULL) OR (user_id = auth.uid()) OR (wall_user_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM follows x
          WHERE ((x.follower_id = auth.uid()) AND (x.followee_id = f.user_id)))) OR is_friend(auth.uid(), user_id)));
create view public.posts_feed_home with (security_invoker=true) as
 SELECT id,
    user_id,
    author_name,
    author_avatar,
    body,
    image_url,
    created_at,
    calm,
    happy,
    sad,
    mine,
    comments,
    wall_user_id,
    wall_user_name,
    group_id,
    group_name,
    saved,
    audience,
    location,
    feeling,
    tags,
    topics,
    subscribed,
    rel_friend,
    rel_follow,
    rel_retouch,
    author_muted,
    is_interest,
    is_me,
    not_interested
   FROM posts_feed f
  WHERE ((group_id IS NULL) OR is_member(group_id));
create view public.posts_feed_managed with (security_invoker=true) as
 SELECT id,
    user_id,
    author_name,
    author_avatar,
    body,
    image_url,
    created_at,
    calm,
    happy,
    sad,
    mine,
    comments,
    wall_user_id,
    wall_user_name,
    group_id,
    group_name,
    saved,
    audience,
    location,
    feeling,
    tags,
    topics,
    subscribed,
    rel_friend,
    rel_follow,
    rel_retouch,
    author_muted,
    is_interest,
    is_me,
    not_interested
   FROM posts_feed f
  WHERE ((NOT not_interested) AND ((group_id IS NULL) OR is_member(group_id)));
create view public.reels_feed as
 SELECT r.id,
    r.user_id,
    COALESCE(NULLIF(p.display_name, ''::text), 'Oyez! user'::text) AS author_name,
    COALESCE(p.avatar_url, ''::text) AS author_avatar,
    COALESCE(r.caption, ''::text) AS caption,
    r.video_url,
    r.created_at,
    r.link_url,
    r.link_cta,
    r.media_category,
    (( SELECT count(*) AS count
           FROM reel_reactions x
          WHERE (x.reel_id = r.id)))::integer AS reactions,
    (( SELECT count(*) AS count
           FROM reel_comments c
          WHERE (c.reel_id = r.id)))::integer AS comments,
    (EXISTS ( SELECT 1
           FROM reel_saves s
          WHERE ((s.reel_id = r.id) AND (s.user_id = auth.uid())))) AS saved,
    COALESCE(( SELECT x.kind
           FROM reel_reactions x
          WHERE ((x.reel_id = r.id) AND (x.user_id = auth.uid()))
         LIMIT 1), ''::text) AS mine
   FROM (reels r
     LEFT JOIN public_profiles p ON ((p.id = r.user_id)));
create view public.retouch_list as
 SELECT l.other_id AS user_id,
    pp.display_name,
    pp.username,
    pp.avatar_url,
    l.kind,
    l.until,
    l.created_at
   FROM (relationship_log l
     JOIN public_profiles pp ON ((pp.id = l.other_id)))
  WHERE ((l.user_id = auth.uid()) AND ((l.kind <> 'snoozed'::text) OR (l.until > now())));
create view public.saved_feed with (security_invoker=true) as
 SELECT f.id,
    f.user_id,
    f.author_name,
    f.author_avatar,
    f.body,
    f.image_url,
    f.created_at,
    f.calm,
    f.happy,
    f.sad,
    f.mine,
    f.comments,
    f.wall_user_id,
    f.wall_user_name,
    f.group_id,
    f.group_name,
    f.saved,
    f.audience,
    f.location,
    f.feeling,
    f.tags,
    f.topics,
    f.subscribed,
    f.rel_friend,
    f.rel_follow,
    f.rel_retouch,
    f.author_muted,
    f.is_interest,
    f.is_me,
    f.not_interested
   FROM (posts_feed f
     JOIN bookmarks b ON ((b.post_id = f.id)))
  WHERE (b.user_id = auth.uid());
create view public.shop_reviews_feed as
 SELECT r.id,
    r.shop_id,
    r.user_id,
    r.rating,
    r.body,
    r.created_at,
    pp.display_name,
    pp.username,
    pp.avatar_url
   FROM (shop_reviews r
     JOIN public_profiles pp ON ((pp.id = r.user_id)));
create view public.posts_feed_main with (security_invoker=true) as
 SELECT f.id,
    f.user_id,
    f.author_name,
    f.author_avatar,
    f.body,
    f.image_url,
    f.created_at,
    f.calm,
    f.happy,
    f.sad,
    f.mine,
    f.comments,
    f.wall_user_id,
    f.wall_user_name,
    f.group_id,
    f.group_name,
    f.saved,
    f.audience,
    f.location,
    f.feeling,
    f.tags,
    f.topics,
    f.subscribed,
    f.rel_friend,
    f.rel_follow,
    f.rel_retouch,
    f.author_muted,
    f.is_interest,
    f.is_me,
    f.not_interested
   FROM (posts_feed_managed f
     JOIN posts p ON ((p.id = f.id)))
  WHERE (p.feed_type = 'main'::text);
create view public.posts_feed_main_videos with (security_invoker=true) as
 SELECT f.id,
    f.user_id,
    f.author_name,
    f.author_avatar,
    f.body,
    f.image_url,
    f.created_at,
    f.calm,
    f.happy,
    f.sad,
    f.mine,
    f.comments,
    f.wall_user_id,
    f.wall_user_name,
    f.group_id,
    f.group_name,
    f.saved,
    f.audience,
    f.location,
    f.feeling,
    f.tags,
    f.topics,
    f.subscribed,
    f.rel_friend,
    f.rel_follow,
    f.rel_retouch,
    f.author_muted,
    f.is_interest,
    f.is_me,
    f.not_interested,
    p.video_url,
    p.video_mime_type
   FROM (posts_feed_managed f
     JOIN posts p ON ((p.id = f.id)))
  WHERE ((p.feed_type = 'main'::text) AND (p.video_url IS NOT NULL) AND (length(TRIM(BOTH FROM p.video_url)) > 0));
create view public.posts_feed_shops with (security_invoker=true) as
 SELECT f.id,
    f.user_id,
    f.author_name,
    f.author_avatar,
    f.body,
    f.image_url,
    f.created_at,
    f.calm,
    f.happy,
    f.sad,
    f.mine,
    f.comments,
    f.wall_user_id,
    f.wall_user_name,
    f.group_id,
    f.group_name,
    f.saved,
    f.audience,
    f.location,
    f.feeling,
    f.tags,
    f.topics,
    f.subscribed,
    f.rel_friend,
    f.rel_follow,
    f.rel_retouch,
    f.author_muted,
    f.is_interest,
    f.is_me,
    f.not_interested
   FROM (posts_feed_managed f
     JOIN posts p ON ((p.id = f.id)))
  WHERE (p.feed_type = 'shops'::text);
create view public.posts_feed_shops_videos with (security_invoker=true) as
 SELECT f.id,
    f.user_id,
    f.author_name,
    f.author_avatar,
    f.body,
    f.image_url,
    f.created_at,
    f.calm,
    f.happy,
    f.sad,
    f.mine,
    f.comments,
    f.wall_user_id,
    f.wall_user_name,
    f.group_id,
    f.group_name,
    f.saved,
    f.audience,
    f.location,
    f.feeling,
    f.tags,
    f.topics,
    f.subscribed,
    f.rel_friend,
    f.rel_follow,
    f.rel_retouch,
    f.author_muted,
    f.is_interest,
    f.is_me,
    f.not_interested
   FROM (posts_feed_shops f
     JOIN posts p ON ((p.id = f.id)))
  WHERE ((p.video_url IS NOT NULL) AND (p.video_url <> ''::text));
CREATE TRIGGER a_group_member_guard BEFORE INSERT ON public.group_members FOR EACH ROW EXECUTE FUNCTION group_member_guard();
CREATE TRIGGER aa_chat_block_guard BEFORE INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION chat_block_guard();
CREATE TRIGGER ab_chat_restrict_guard BEFORE INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION chat_restrict_guard();
CREATE TRIGGER ab_comment_reactions_guard BEFORE INSERT ON public.comment_reactions FOR EACH ROW EXECUTE FUNCTION user_action_guard('react');
CREATE TRIGGER ab_comments_guard BEFORE INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION user_action_guard('comment');
CREATE TRIGGER ab_posts_restrict_guard BEFORE INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION posts_restrict_guard();
CREATE TRIGGER ab_reactions_guard BEFORE INSERT ON public.reactions FOR EACH ROW EXECUTE FUNCTION user_action_guard('react');
CREATE TRIGGER ab_reel_comments_guard BEFORE INSERT ON public.reel_comments FOR EACH ROW EXECUTE FUNCTION user_action_guard('comment');
CREATE TRIGGER ab_reels_restrict_guard BEFORE INSERT ON public.reels FOR EACH ROW EXECUTE FUNCTION posts_restrict_guard();
CREATE TRIGGER app_admins_limit_trg BEFORE INSERT ON public.app_admins FOR EACH ROW EXECUTE FUNCTION app_admins_limit();
CREATE TRIGGER b2b_companies_guard BEFORE INSERT OR UPDATE ON public.b2b_companies FOR EACH ROW EXECUTE FUNCTION b2b_guard_verified();
CREATE TRIGGER b2b_companies_touch BEFORE UPDATE ON public.b2b_companies FOR EACH ROW EXECUTE FUNCTION b2b_touch();
CREATE TRIGGER b2b_products_touch BEFORE UPDATE ON public.b2b_products FOR EACH ROW EXECUTE FUNCTION b2b_touch();
CREATE TRIGGER chat_members_clear_request AFTER INSERT ON public.chat_members FOR EACH ROW EXECUTE FUNCTION chat_members_clear_request();
CREATE TRIGGER group_alerts_notify AFTER INSERT ON public.group_alerts FOR EACH ROW EXECUTE FUNCTION group_alerts_notify();
CREATE TRIGGER group_members_notify_del AFTER DELETE ON public.group_members FOR EACH ROW EXECUTE FUNCTION group_members_notify_del();
CREATE TRIGGER group_members_notify_upd AFTER UPDATE ON public.group_members FOR EACH ROW EXECUTE FUNCTION group_members_notify_upd();
CREATE TRIGGER group_request_guard AFTER INSERT ON public.group_members FOR EACH ROW EXECUTE FUNCTION group_request_guard();
CREATE TRIGGER groups_lock_feed_type BEFORE UPDATE ON public.groups FOR EACH ROW EXECUTE FUNCTION groups_lock_feed_type();
CREATE TRIGGER groups_notify_upd AFTER UPDATE OF announcement, paused ON public.groups FOR EACH ROW EXECUTE FUNCTION groups_notify_upd();
CREATE TRIGGER on_auth_user_created AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION handle_new_user();
CREATE TRIGGER post_reports_group_alert AFTER INSERT ON public.post_reports FOR EACH ROW EXECUTE FUNCTION post_reports_group_alert();
CREATE TRIGGER post_reports_to_admin AFTER INSERT ON public.post_reports FOR EACH ROW EXECUTE FUNCTION post_report_to_admin();
CREATE TRIGGER posts_group_notify_del AFTER DELETE ON public.posts FOR EACH ROW WHEN ((old.group_id IS NOT NULL)) EXECUTE FUNCTION posts_group_notify_del();
CREATE TRIGGER posts_group_notify_ins AFTER INSERT ON public.posts FOR EACH ROW WHEN (((new.group_id IS NOT NULL) AND new.group_pending)) EXECUTE FUNCTION posts_group_notify_ins();
CREATE TRIGGER posts_group_notify_upd AFTER UPDATE OF group_pending ON public.posts FOR EACH ROW WHEN (((new.group_id IS NOT NULL) AND (old.group_pending IS DISTINCT FROM new.group_pending))) EXECUTE FUNCTION posts_group_notify_upd();
CREATE TRIGGER profiles_set_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER shops_sync_status_trg BEFORE UPDATE ON public.shops FOR EACH ROW EXECUTE FUNCTION shops_sync_status();
CREATE TRIGGER trg_add_group_owner AFTER INSERT ON public.groups FOR EACH ROW EXECUTE FUNCTION add_group_owner();
CREATE TRIGGER trg_b2b_company_website_guard BEFORE INSERT OR UPDATE OF website ON public.b2b_companies FOR EACH ROW EXECUTE FUNCTION b2b_company_website_guard();
CREATE TRIGGER trg_b2b_decline_notify AFTER INSERT ON public.b2b_rfq_declines FOR EACH ROW EXECUTE FUNCTION trg_b2b_decline_notify();
CREATE TRIGGER trg_b2b_po_notify_i AFTER INSERT ON public.b2b_purchase_orders FOR EACH ROW EXECUTE FUNCTION trg_b2b_po_notify();
CREATE TRIGGER trg_b2b_po_notify_u AFTER UPDATE OF status ON public.b2b_purchase_orders FOR EACH ROW EXECUTE FUNCTION trg_b2b_po_notify();
CREATE TRIGGER trg_b2b_qa_notify_i AFTER INSERT ON public.b2b_rfq_questions FOR EACH ROW EXECUTE FUNCTION trg_b2b_qa_notify();
CREATE TRIGGER trg_b2b_qa_notify_u AFTER UPDATE OF answer ON public.b2b_rfq_questions FOR EACH ROW EXECUTE FUNCTION trg_b2b_qa_notify();
CREATE TRIGGER trg_b2b_reply_guard BEFORE INSERT ON public.b2b_rfq_replies FOR EACH ROW EXECUTE FUNCTION b2b_reply_guard();
CREATE TRIGGER trg_b2b_reply_notify AFTER INSERT ON public.b2b_rfq_replies FOR EACH ROW EXECUTE FUNCTION trg_b2b_reply_notify();
CREATE TRIGGER trg_b2b_rfq_notify_i AFTER INSERT ON public.b2b_rfqs FOR EACH ROW EXECUTE FUNCTION trg_b2b_rfq_notify();
CREATE TRIGGER trg_b2b_rfq_notify_u AFTER UPDATE OF status, company_id ON public.b2b_rfqs FOR EACH ROW EXECUTE FUNCTION trg_b2b_rfq_notify();
CREATE TRIGGER trg_chat_auto_order_form AFTER INSERT ON public.chat_messages FOR EACH ROW WHEN ((new.kind = ANY (ARRAY['text'::text, 'image'::text, 'file'::text]))) EXECUTE FUNCTION chat_auto_order_form();
CREATE TRIGGER trg_chat_b2b_auto AFTER INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION chat_b2b_auto();
CREATE TRIGGER trg_chat_messages_guard BEFORE INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION chat_messages_guard();
CREATE TRIGGER trg_clear_unfollow_log AFTER INSERT ON public.follows FOR EACH ROW EXECUTE FUNCTION clear_unfollow_log();
CREATE TRIGGER trg_clear_unfriend_log AFTER INSERT OR UPDATE ON public.friendships FOR EACH ROW EXECUTE FUNCTION clear_unfriend_log();
CREATE TRIGGER trg_group_member_status BEFORE INSERT ON public.group_members FOR EACH ROW EXECUTE FUNCTION group_member_status();
CREATE TRIGGER trg_log_block AFTER INSERT OR DELETE ON public.blocks FOR EACH ROW EXECUTE FUNCTION log_block();
CREATE TRIGGER trg_log_unfollow AFTER DELETE ON public.follows FOR EACH ROW EXECUTE FUNCTION log_unfollow();
CREATE TRIGGER trg_log_unfriend AFTER DELETE ON public.friendships FOR EACH ROW EXECUTE FUNCTION log_unfriend();
CREATE TRIGGER trg_notify_comment AFTER INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION notify_comment();
CREATE TRIGGER trg_notify_comment_react AFTER INSERT OR DELETE OR UPDATE ON public.comment_reactions FOR EACH ROW EXECUTE FUNCTION notify_comment_react();
CREATE TRIGGER trg_notify_favorite_post AFTER INSERT ON public.posts FOR EACH ROW WHEN ((new.feed_type = 'main'::text)) EXECUTE FUNCTION notify_favorite_post();
CREATE TRIGGER trg_notify_follow AFTER INSERT OR DELETE ON public.follows FOR EACH ROW EXECUTE FUNCTION notify_follow();
CREATE TRIGGER trg_notify_friend AFTER INSERT OR DELETE OR UPDATE ON public.friendships FOR EACH ROW EXECUTE FUNCTION notify_friend();
CREATE TRIGGER trg_notify_post_react AFTER INSERT OR DELETE OR UPDATE ON public.reactions FOR EACH ROW EXECUTE FUNCTION notify_post_react();
CREATE TRIGGER trg_notify_post_subscribers AFTER INSERT ON public.comments FOR EACH ROW EXECUTE FUNCTION notify_post_subscribers();
CREATE TRIGGER trg_notify_post_tag AFTER INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION notify_post_tag();
CREATE TRIGGER trg_notify_shop_subscribers AFTER INSERT ON public.posts FOR EACH ROW WHEN (((new.feed_type = 'shops'::text) AND (new.shop_id IS NOT NULL))) EXECUTE FUNCTION notify_shop_subscribers();
CREATE TRIGGER trg_order_items_price BEFORE INSERT ON public.order_items FOR EACH ROW EXECUTE FUNCTION order_items_effective_price();
CREATE TRIGGER trg_orders_notify_ins AFTER INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION orders_notify();
CREATE TRIGGER trg_orders_notify_upd AFTER UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION orders_notify();
CREATE TRIGGER trg_orders_recalc AFTER INSERT OR DELETE OR UPDATE ON public.order_items FOR EACH ROW EXECUTE FUNCTION orders_recalc();
CREATE TRIGGER trg_orders_set_no BEFORE INSERT ON public.orders FOR EACH ROW EXECUTE FUNCTION orders_set_no();
CREATE TRIGGER trg_orders_total BEFORE INSERT OR UPDATE ON public.orders FOR EACH ROW EXECUTE FUNCTION orders_total();
CREATE TRIGGER trg_posts_filter_tags BEFORE INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION posts_filter_tags();
CREATE TRIGGER trg_posts_oscard_del BEFORE DELETE ON public.posts FOR EACH ROW WHEN ((old.feed_type = 'shops'::text)) EXECUTE FUNCTION oscard_archive();
CREATE TRIGGER trg_posts_oscard_upd BEFORE UPDATE OF body, shop_products ON public.posts FOR EACH ROW WHEN ((old.feed_type = 'shops'::text)) EXECUTE FUNCTION oscard_archive();
CREATE TRIGGER trg_posts_register_tags AFTER INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION posts_register_tags();
CREATE TRIGGER trg_posts_validate_shop BEFORE INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION posts_validate_shop();
CREATE TRIGGER trg_products_log_ins AFTER INSERT ON public.products FOR EACH ROW EXECUTE FUNCTION products_log_changes();
CREATE TRIGGER trg_products_log_price AFTER INSERT OR UPDATE OF price, sale_price ON public.products FOR EACH ROW EXECUTE FUNCTION products_log_price();
CREATE TRIGGER trg_products_log_upd AFTER UPDATE ON public.products FOR EACH ROW EXECUTE FUNCTION products_log_changes();
CREATE TRIGGER trg_set_post_topics BEFORE INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION set_post_topics();
CREATE TRIGGER trg_shop_change_log_immutable BEFORE DELETE OR UPDATE ON public.shop_change_log FOR EACH ROW EXECUTE FUNCTION shop_change_log_immutable();
CREATE TRIGGER trg_shopcards_links_guard BEFORE INSERT OR UPDATE OF contact_links ON public.shopcards FOR EACH ROW EXECUTE FUNCTION shopcards_links_guard();
CREATE TRIGGER trg_sync_author_info AFTER UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION sync_author_info();
CREATE TRIGGER trg_sync_shop_posts AFTER UPDATE ON public.shops FOR EACH ROW EXECUTE FUNCTION sync_shop_posts();
CREATE TRIGGER zy_chat_auto_order AFTER INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION chat_auto_order_reply();
CREATE TRIGGER zy_posts_group_guard BEFORE INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION posts_group_guard();
CREATE TRIGGER zz_chat_push AFTER INSERT ON public.chat_messages FOR EACH ROW EXECUTE FUNCTION chat_push_notify();
CREATE TRIGGER zz_group_members_notify_ins AFTER INSERT ON public.group_members FOR EACH ROW WHEN ((new.status = 'pending'::text)) EXECUTE FUNCTION group_members_notify_ins();
CREATE TRIGGER zz_notif_push AFTER INSERT ON public.notifications FOR EACH ROW EXECUTE FUNCTION notif_push_notify();
CREATE TRIGGER zz_posts_group_feed_type BEFORE INSERT ON public.posts FOR EACH ROW EXECUTE FUNCTION posts_group_feed_type();
alter table public.app_admin_log enable row level security;
alter table public.app_admins enable row level security;
alter table public.app_theme_override enable row level security;
alter table public.app_versions enable row level security;
alter table public.b2b_companies enable row level security;
alter table public.b2b_products enable row level security;
alter table public.b2b_purchase_orders enable row level security;
alter table public.b2b_rfq_declines enable row level security;
alter table public.b2b_rfq_questions enable row level security;
alter table public.b2b_rfq_replies enable row level security;
alter table public.b2b_rfqs enable row level security;
alter table public.blocks enable row level security;
alter table public.bookmarks enable row level security;
alter table public.call_sessions enable row level security;
alter table public.call_signals enable row level security;
alter table public.chat_blocks enable row level security;
alter table public.chat_conversations enable row level security;
alter table public.chat_join_requests enable row level security;
alter table public.chat_members enable row level security;
alter table public.chat_messages enable row level security;
alter table public.chat_typing enable row level security;
alter table public.collection_items enable row level security;
alter table public.collections enable row level security;
alter table public.comment_reactions enable row level security;
alter table public.comments enable row level security;
alter table public.content_reports enable row level security;
alter table public.device_tokens enable row level security;
alter table public.favorites enable row level security;
alter table public.follows enable row level security;
alter table public.friendships enable row level security;
alter table public.group_activity_log enable row level security;
alter table public.group_alerts enable row level security;
alter table public.group_assist_rules enable row level security;
alter table public.group_events enable row level security;
alter table public.group_members enable row level security;
alter table public.group_report_actions enable row level security;
alter table public.group_scheduled_posts enable row level security;
alter table public.group_spam_flags enable row level security;
alter table public.groups enable row level security;
alter table public.market_items enable row level security;
alter table public.notifications enable row level security;
alter table public.order_items enable row level security;
alter table public.orders enable row level security;
alter table public.post_feedback enable row level security;
alter table public.post_history enable row level security;
alter table public.post_image_comment_reactions enable row level security;
alter table public.post_image_comments enable row level security;
alter table public.post_image_reactions enable row level security;
alter table public.post_image_saves enable row level security;
alter table public.post_image_shares enable row level security;
alter table public.post_media_reactions enable row level security;
alter table public.post_reports enable row level security;
alter table public.post_subscriptions enable row level security;
alter table public.post_tags enable row level security;
alter table public.posts enable row level security;
alter table public.product_marks enable row level security;
alter table public.product_price_history enable row level security;
alter table public.products enable row level security;
alter table public.profiles enable row level security;
alter table public.push_config enable row level security;
alter table public.reactions enable row level security;
alter table public.reel_comments enable row level security;
alter table public.reel_reactions enable row level security;
alter table public.reel_saves enable row level security;
alter table public.reels enable row level security;
alter table public.relationship_log enable row level security;
alter table public.shop_categories enable row level security;
alter table public.shop_change_log enable row level security;
alter table public.shop_follows enable row level security;
alter table public.shop_prefs enable row level security;
alter table public.shop_reviews enable row level security;
alter table public.shopcard_reactions enable row level security;
alter table public.shopcards enable row level security;
alter table public.shops enable row level security;
alter table public.stories enable row level security;
alter table public.story_views enable row level security;
alter table public.support_tickets enable row level security;
alter table public.tag_permissions enable row level security;
alter table public.user_interests enable row level security;
alter table public.user_presence enable row level security;
alter table public.user_restrictions enable row level security;
alter table public.user_settings enable row level security;
alter table public.user_warnings enable row level security;
create policy "app_versions read" on public.app_versions as PERMISSIVE for SELECT to authenticated using (true);
create policy avatars_delete_own on storage.objects as PERMISSIVE for DELETE to authenticated using (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy avatars_insert_own on storage.objects as PERMISSIVE for INSERT to authenticated with check (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy avatars_public_read on storage.objects as PERMISSIVE for SELECT to public using ((bucket_id = 'avatars'::text));
create policy avatars_update_own on storage.objects as PERMISSIVE for UPDATE to authenticated using (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy "b2b companies delete" on public.b2b_companies as PERMISSIVE for DELETE to authenticated using ((owner_id = auth.uid()));
create policy "b2b companies insert" on public.b2b_companies as PERMISSIVE for INSERT to authenticated with check ((owner_id = auth.uid()));
create policy "b2b companies read" on public.b2b_companies as PERMISSIVE for SELECT to authenticated using ((active OR (owner_id = auth.uid())));
create policy "b2b companies update" on public.b2b_companies as PERMISSIVE for UPDATE to authenticated using ((owner_id = auth.uid())) with check ((owner_id = auth.uid()));
create policy "b2b declines read" on public.b2b_rfq_declines as PERMISSIVE for SELECT to authenticated using (((EXISTS ( SELECT 1
   FROM b2b_rfqs r
  WHERE ((r.id = b2b_rfq_declines.rfq_id) AND (r.buyer_id = auth.uid())))) OR (EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_rfq_declines.company_id) AND (c.owner_id = auth.uid()))))));
create policy "b2b po read" on public.b2b_purchase_orders as PERMISSIVE for SELECT to authenticated using (((buyer_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_purchase_orders.supplier_company_id) AND (c.owner_id = auth.uid()))))));
create policy "b2b products read" on public.b2b_products as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_products.company_id) AND ((c.owner_id = auth.uid()) OR (c.active AND b2b_products.active))))));
create policy "b2b products write" on public.b2b_products as PERMISSIVE for ALL to authenticated using ((EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_products.company_id) AND (c.owner_id = auth.uid()))))) with check ((EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_products.company_id) AND (c.owner_id = auth.uid())))));
create policy "b2b qa read" on public.b2b_rfq_questions as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM b2b_rfqs r
  WHERE ((r.id = b2b_rfq_questions.rfq_id) AND ((r.buyer_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM b2b_companies c
          WHERE ((c.owner_id = auth.uid()) AND ((r.company_id IS NULL) OR (r.company_id = c.id))))))))));
create policy "b2b replies insert" on public.b2b_rfq_replies as PERMISSIVE for INSERT to authenticated with check (((sender_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_rfq_replies.company_id) AND (c.owner_id = auth.uid()))))));
create policy "b2b replies read" on public.b2b_rfq_replies as PERMISSIVE for SELECT to authenticated using (((sender_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM b2b_rfqs r
  WHERE ((r.id = b2b_rfq_replies.rfq_id) AND (r.buyer_id = auth.uid())))) OR (EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.id = b2b_rfq_replies.company_id) AND (c.owner_id = auth.uid()))))));
create policy "b2b rfqs delete" on public.b2b_rfqs as PERMISSIVE for DELETE to authenticated using ((buyer_id = auth.uid()));
create policy "b2b rfqs insert" on public.b2b_rfqs as PERMISSIVE for INSERT to authenticated with check ((buyer_id = auth.uid()));
create policy "b2b rfqs read" on public.b2b_rfqs as PERMISSIVE for SELECT to authenticated using (((buyer_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM b2b_companies c
  WHERE ((c.owner_id = auth.uid()) AND ((b2b_rfqs.company_id IS NULL) OR (c.id = b2b_rfqs.company_id)))))));
create policy "b2b rfqs update" on public.b2b_rfqs as PERMISSIVE for UPDATE to authenticated using ((buyer_id = auth.uid())) with check ((buyer_id = auth.uid()));
create policy "blocks delete own" on public.blocks as PERMISSIVE for DELETE to authenticated using ((blocker_id = auth.uid()));
create policy "blocks insert own" on public.blocks as PERMISSIVE for INSERT to authenticated with check ((blocker_id = auth.uid()));
create policy "blocks read own" on public.blocks as PERMISSIVE for SELECT to authenticated using ((blocker_id = auth.uid()));
create policy "bookmarks delete own" on public.bookmarks as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy "bookmarks insert own" on public.bookmarks as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "bookmarks read own" on public.bookmarks as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy chat_conv_read on public.chat_conversations as PERMISSIVE for SELECT to authenticated using (chat_is_member(id));
create policy chat_files_insert on storage.objects as PERMISSIVE for INSERT to authenticated with check (((bucket_id = 'chat-files'::text) AND chat_path_member(name)));
create policy chat_files_select on storage.objects as PERMISSIVE for SELECT to authenticated using (((bucket_id = 'chat-files'::text) AND chat_path_member(name)));
create policy chat_members_read on public.chat_members as PERMISSIVE for SELECT to authenticated using (chat_is_member(conv_id));
create policy chat_messages_read on public.chat_messages as PERMISSIVE for SELECT to authenticated using (chat_is_member(conv_id));
create policy "collection_items own" on public.collection_items as PERMISSIVE for ALL to authenticated using ((EXISTS ( SELECT 1
   FROM collections c
  WHERE ((c.id = collection_items.collection_id) AND (c.user_id = auth.uid()))))) with check ((EXISTS ( SELECT 1
   FROM collections c
  WHERE ((c.id = collection_items.collection_id) AND (c.user_id = auth.uid())))));
create policy "collections own" on public.collections as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "comment_reactions delete own" on public.comment_reactions as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy "comment_reactions insert own" on public.comment_reactions as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "comment_reactions read" on public.comment_reactions as PERMISSIVE for SELECT to authenticated using (true);
create policy "comment_reactions update own" on public.comment_reactions as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "comments delete own or post owner" on public.comments as PERMISSIVE for DELETE to authenticated using (((user_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM posts p
  WHERE ((p.id = comments.post_id) AND (p.user_id = auth.uid()))))));
create policy "comments insert own" on public.comments as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "comments read" on public.comments as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = comments.post_id))));
create policy "favorites own" on public.favorites as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "feedback own" on public.post_feedback as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "follows delete own" on public.follows as PERMISSIVE for DELETE to authenticated using ((follower_id = auth.uid()));
create policy "follows insert own" on public.follows as PERMISSIVE for INSERT to authenticated with check (((follower_id = auth.uid()) AND (NOT is_blocked(followee_id))));
create policy "follows read" on public.follows as PERMISSIVE for SELECT to authenticated using (true);
create policy "friendships accept" on public.friendships as PERMISSIVE for UPDATE to authenticated using ((addressee_id = auth.uid())) with check (((addressee_id = auth.uid()) AND (status = 'accepted'::text)));
create policy "friendships delete own" on public.friendships as PERMISSIVE for DELETE to authenticated using (((requester_id = auth.uid()) OR (addressee_id = auth.uid())));
create policy "friendships insert own" on public.friendships as PERMISSIVE for INSERT to authenticated with check (((requester_id = auth.uid()) AND (status = 'pending'::text) AND (NOT is_blocked(addressee_id))));
create policy "friendships read own" on public.friendships as PERMISSIVE for SELECT to authenticated using (((requester_id = auth.uid()) OR (addressee_id = auth.uid())));
create policy "group_members delete" on public.group_members as PERMISSIVE for DELETE to authenticated using ((((user_id = auth.uid()) AND (role <> 'owner'::text) AND (status <> 'banned'::text)) OR (EXISTS ( SELECT 1
   FROM groups g
  WHERE ((g.id = group_members.group_id) AND (g.owner_id = auth.uid()) AND (g.owner_id <> group_members.user_id))))));
create policy "group_members join" on public.group_members as PERMISSIVE for INSERT to authenticated with check (((user_id = auth.uid()) AND (role = 'member'::text)));
create policy "group_members read" on public.group_members as PERMISSIVE for SELECT to authenticated using (((status = 'active'::text) OR (user_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM groups g
  WHERE ((g.id = group_members.group_id) AND (g.owner_id = auth.uid()))))));
create policy "groups delete owner" on public.groups as PERMISSIVE for DELETE to authenticated using ((owner_id = auth.uid()));
create policy "groups insert own" on public.groups as PERMISSIVE for INSERT to public with check (((owner_id = auth.uid()) AND (feed_type = 'main'::text) AND (shop_id IS NULL)));
create policy "groups read" on public.groups as PERMISSIVE for SELECT to authenticated using (true);
create policy "groups update owner" on public.groups as PERMISSIVE for UPDATE to authenticated using ((owner_id = auth.uid())) with check ((owner_id = auth.uid()));
create policy "interests own" on public.user_interests as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "market_items read" on public.market_items as PERMISSIVE for SELECT to anon, authenticated using (true);
create policy "marks read own" on public.product_marks as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy "notifications delete own" on public.notifications as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy "notifications read own" on public.notifications as PERMISSIVE for SELECT to authenticated using (((user_id = auth.uid()) AND notif_enabled(type) AND (NOT is_notif_muted(actor_id))));
create policy "notifications update own" on public.notifications as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "order_items read" on public.order_items as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM orders o
  WHERE ((o.id = order_items.order_id) AND ((o.buyer_id = auth.uid()) OR (EXISTS ( SELECT 1
           FROM shops s
          WHERE ((s.id = o.shop_id) AND (s.owner_id = auth.uid())))))))));
create policy "orders read" on public.orders as PERMISSIVE for SELECT to authenticated using (((buyer_id = auth.uid()) OR (EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = orders.shop_id) AND (s.owner_id = auth.uid()))))));
create policy own_video_delete on storage.objects as PERMISSIVE for DELETE to authenticated using (((bucket_id = ANY (ARRAY['reels-videos'::text, 'post-videos'::text])) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy pic_react_delete_own on public.post_image_comment_reactions as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy pic_react_insert_own on public.post_image_comment_reactions as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy pic_react_read on public.post_image_comment_reactions as PERMISSIVE for SELECT to authenticated using (true);
create policy pic_react_update_own on public.post_image_comment_reactions as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy pir_del on public.post_image_reactions as PERMISSIVE for DELETE to public using ((user_id = auth.uid()));
create policy pir_ins on public.post_image_reactions as PERMISSIVE for INSERT to public with check (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = post_image_reactions.post_id)))));
create policy pir_read on public.post_image_reactions as PERMISSIVE for SELECT to public using ((EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = post_image_reactions.post_id))));
create policy pir_upd on public.post_image_reactions as PERMISSIVE for UPDATE to public using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "post-images delete own" on storage.objects as PERMISSIVE for DELETE to authenticated using (((bucket_id = 'post-images'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy "post-images insert own" on storage.objects as PERMISSIVE for INSERT to authenticated with check (((bucket_id = 'post-images'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy "post-images read" on storage.objects as PERMISSIVE for SELECT to public using ((bucket_id = 'post-images'::text));
create policy "post_history read" on public.post_history as PERMISSIVE for SELECT to public using (((owner_id = auth.uid()) OR (auth.uid() = ANY (viewers))));
create policy post_image_comments_delete_own on public.post_image_comments as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy post_image_comments_insert_own on public.post_image_comments as PERMISSIVE for INSERT to authenticated with check (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = post_image_comments.post_id)))));
create policy post_image_comments_read on public.post_image_comments as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = post_image_comments.post_id))));
create policy post_image_saves_delete_own on public.post_image_saves as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy post_image_saves_insert_own on public.post_image_saves as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy post_image_saves_read_own on public.post_image_saves as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy post_image_shares_insert_own on public.post_image_shares as PERMISSIVE for INSERT to authenticated with check (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = post_image_shares.post_id)))));
create policy post_image_shares_read on public.post_image_shares as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM posts p
  WHERE (p.id = post_image_shares.post_id))));
create policy post_media_reactions_delete_own on public.post_media_reactions as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy post_media_reactions_insert_own on public.post_media_reactions as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy post_media_reactions_read on public.post_media_reactions as PERMISSIVE for SELECT to authenticated using (true);
create policy post_media_reactions_update_own on public.post_media_reactions as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy post_tags_read_own on public.post_tags as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy post_videos_owner_delete on storage.objects as PERMISSIVE for DELETE to authenticated using (((bucket_id = 'post-videos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy post_videos_owner_insert on storage.objects as PERMISSIVE for INSERT to authenticated with check (((bucket_id = 'post-videos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy post_videos_public_read on storage.objects as PERMISSIVE for SELECT to public using ((bucket_id = 'post-videos'::text));
create policy "posts delete own" on public.posts as PERMISSIVE for DELETE to authenticated using (((user_id = auth.uid()) OR (wall_user_id = auth.uid()) OR ((group_id IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM groups g
  WHERE ((g.id = posts.group_id) AND (g.owner_id = auth.uid())))))));
create policy "posts hide pending" on public.posts as RESTRICTIVE for SELECT to public using (((NOT group_pending) OR (user_id = auth.uid())));
create policy "posts insert own" on public.posts as PERMISSIVE for INSERT to authenticated with check (((user_id = auth.uid()) AND ((wall_user_id IS NULL) OR (wall_user_id = auth.uid()) OR (is_friend(auth.uid(), wall_user_id) AND wall_allows(wall_user_id))) AND ((group_id IS NULL) OR is_member(group_id))));
create policy "posts read" on public.posts as PERMISSIVE for SELECT to authenticated using (((user_id = auth.uid()) OR ((((group_id IS NOT NULL) AND can_view_group(group_id) AND ((feed_type <> 'shops'::text) OR is_member(group_id))) OR ((group_id IS NULL) AND (can_view(user_id) OR (wall_user_id = auth.uid())))) AND ((audience = 'public'::text) OR ((audience = 'friends'::text) AND (is_friend(auth.uid(), user_id) OR (wall_user_id = auth.uid())))))));
create policy "pph read" on public.product_price_history as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM products p
  WHERE (p.id = product_price_history.product_id))));
create policy "products read" on public.products as PERMISSIVE for SELECT to authenticated using ((EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = products.shop_id) AND ((s.owner_id = auth.uid()) OR (s.verified AND products.active))))));
create policy "products write own" on public.products as PERMISSIVE for ALL to authenticated using ((EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = products.shop_id) AND (s.owner_id = auth.uid()))))) with check ((EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = products.shop_id) AND (s.owner_id = auth.uid())))));
create policy profiles_insert_own on public.profiles as PERMISSIVE for INSERT to authenticated with check ((auth.uid() = id));
create policy profiles_select_authenticated on public.profiles as PERMISSIVE for SELECT to authenticated using (true);
create policy profiles_update_own on public.profiles as PERMISSIVE for UPDATE to authenticated using ((auth.uid() = id)) with check ((auth.uid() = id));
create policy "reactions delete own" on public.reactions as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy "reactions insert own" on public.reactions as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "reactions read" on public.reactions as PERMISSIVE for SELECT to authenticated using (true);
create policy "reactions update own" on public.reactions as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy reel_comments_delete_own on public.reel_comments as PERMISSIVE for DELETE to authenticated using ((auth.uid() = user_id));
create policy reel_comments_insert_own on public.reel_comments as PERMISSIVE for INSERT to authenticated with check ((auth.uid() = user_id));
create policy reel_comments_read_authenticated on public.reel_comments as PERMISSIVE for SELECT to authenticated using (true);
create policy reel_reactions_delete_own on public.reel_reactions as PERMISSIVE for DELETE to authenticated using ((auth.uid() = user_id));
create policy reel_reactions_insert_own on public.reel_reactions as PERMISSIVE for INSERT to authenticated with check ((auth.uid() = user_id));
create policy reel_reactions_read_authenticated on public.reel_reactions as PERMISSIVE for SELECT to authenticated using (true);
create policy reel_reactions_update_own on public.reel_reactions as PERMISSIVE for UPDATE to authenticated using ((auth.uid() = user_id)) with check ((auth.uid() = user_id));
create policy reel_saves_delete_own on public.reel_saves as PERMISSIVE for DELETE to authenticated using ((auth.uid() = user_id));
create policy reel_saves_insert_own on public.reel_saves as PERMISSIVE for INSERT to authenticated with check ((auth.uid() = user_id));
create policy reel_saves_read_own on public.reel_saves as PERMISSIVE for SELECT to authenticated using ((auth.uid() = user_id));
create policy "reels hide moderated" on public.reels as RESTRICTIVE for SELECT to authenticated using (((mod_status = 'visible'::text) OR ((mod_status = 'snoozed'::text) AND (mod_until <= now())) OR (user_id = auth.uid())));
create policy reels_delete_own on public.reels as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy reels_insert_own on public.reels as PERMISSIVE for INSERT to authenticated with check ((auth.uid() = user_id));
create policy reels_select_authenticated on public.reels as PERMISSIVE for SELECT to authenticated using (true);
create policy reels_update_own on public.reels as PERMISSIVE for UPDATE to authenticated using ((auth.uid() = user_id)) with check ((auth.uid() = user_id));
create policy reels_video_delete_own on storage.objects as PERMISSIVE for DELETE to authenticated using (((bucket_id = 'reels-videos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy reels_video_insert_own on storage.objects as PERMISSIVE for INSERT to authenticated with check (((bucket_id = 'reels-videos'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy reels_video_public_read on storage.objects as PERMISSIVE for SELECT to public using ((bucket_id = 'reels-videos'::text));
create policy "relog own" on public.relationship_log as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "reports insert own" on public.content_reports as PERMISSIVE for INSERT to authenticated with check ((reporter_id = auth.uid()));
create policy "reports insert own" on public.post_reports as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "reports read own" on public.content_reports as PERMISSIVE for SELECT to authenticated using ((reporter_id = auth.uid()));
create policy "reports read own" on public.post_reports as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy "reviews delete own" on public.shop_reviews as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy "reviews insert own" on public.shop_reviews as PERMISSIVE for INSERT to authenticated with check (((user_id = auth.uid()) AND (NOT (EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = shop_reviews.shop_id) AND (s.owner_id = auth.uid())))))));
create policy "reviews read" on public.shop_reviews as PERMISSIVE for SELECT to authenticated using (true);
create policy "reviews update own" on public.shop_reviews as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "settings insert own" on public.user_settings as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "settings read own" on public.user_settings as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy "settings update own" on public.user_settings as PERMISSIVE for UPDATE to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "shop-images delete own" on storage.objects as PERMISSIVE for DELETE to authenticated using (((bucket_id = 'shop-images'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy "shop-images insert own" on storage.objects as PERMISSIVE for INSERT to authenticated with check (((bucket_id = 'shop-images'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
create policy "shop-images read" on storage.objects as PERMISSIVE for SELECT to public using ((bucket_id = 'shop-images'::text));
create policy "shop_categories read" on public.shop_categories as PERMISSIVE for SELECT to authenticated using (true);
create policy "shop_change_log owner read" on public.shop_change_log as PERMISSIVE for SELECT to public using ((EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = shop_change_log.shop_id) AND (s.owner_id = auth.uid())))));
create policy "shop_follows read own" on public.shop_follows as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy "shop_prefs read own" on public.shop_prefs as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy "shopcard_reactions read own" on public.shopcard_reactions as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
create policy "shopcards hide moderated" on public.shopcards as RESTRICTIVE for SELECT to authenticated using (((mod_status = 'visible'::text) OR ((mod_status = 'snoozed'::text) AND (mod_until <= now())) OR (EXISTS ( SELECT 1
   FROM shops s
  WHERE ((s.id = shopcards.shop_id) AND (s.owner_id = auth.uid()))))));
create policy "shopcards read" on public.shopcards as PERMISSIVE for SELECT to authenticated using (true);
create policy "shops delete own" on public.shops as PERMISSIVE for DELETE to authenticated using ((owner_id = auth.uid()));
create policy "shops insert own" on public.shops as PERMISSIVE for INSERT to authenticated with check (((owner_id = auth.uid()) AND (verified = false)));
create policy "shops read" on public.shops as PERMISSIVE for SELECT to authenticated using ((verified OR (owner_id = auth.uid())));
create policy "shops update own" on public.shops as PERMISSIVE for UPDATE to authenticated using ((owner_id = auth.uid())) with check ((owner_id = auth.uid()));
create policy "stories delete own" on public.stories as PERMISSIVE for DELETE to authenticated using ((user_id = auth.uid()));
create policy "stories insert own" on public.stories as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "stories read active" on public.stories as PERMISSIVE for SELECT to authenticated using (((expires_at > now()) AND can_view(user_id)));
create policy "story_views insert own" on public.story_views as PERMISSIVE for INSERT to authenticated with check ((viewer_id = auth.uid()));
create policy "story_views read own" on public.story_views as PERMISSIVE for SELECT to authenticated using ((viewer_id = auth.uid()));
create policy "subs own" on public.post_subscriptions as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy tag_perm_own on public.tag_permissions as PERMISSIVE for ALL to authenticated using ((user_id = auth.uid())) with check ((user_id = auth.uid()));
create policy "tickets insert own" on public.support_tickets as PERMISSIVE for INSERT to authenticated with check ((user_id = auth.uid()));
create policy "tickets read own" on public.support_tickets as PERMISSIVE for SELECT to authenticated using ((user_id = auth.uid()));
revoke all on public."agora_groups_feed" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."agora_groups_feed" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."agora_groups_feed" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."agora_groups_feed" to service_role;
revoke all on public."app_admin_log" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."app_admin_log" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."app_admin_log" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."app_admin_log" to service_role;
revoke all on public."app_admins" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."app_admins" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."app_admins" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."app_admins" to service_role;
revoke all on public."app_theme_override" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."app_theme_override" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."app_theme_override" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."app_theme_override" to service_role;
revoke all on public."app_versions" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."app_versions" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."app_versions" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."app_versions" to service_role;
revoke all on public."b2b_companies" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_companies" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_companies" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_companies" to service_role;
revoke all on public."b2b_products" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_products" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_products" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_products" to service_role;
revoke all on public."b2b_purchase_orders" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_purchase_orders" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_purchase_orders" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_purchase_orders" to service_role;
revoke all on public."b2b_rfq_declines" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_declines" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_declines" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_declines" to service_role;
revoke all on public."b2b_rfq_questions" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_questions" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_questions" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_questions" to service_role;
revoke all on public."b2b_rfq_replies" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_replies" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_replies" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfq_replies" to service_role;
revoke all on public."b2b_rfqs" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfqs" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfqs" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."b2b_rfqs" to service_role;
revoke all on public."blocked_list" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."blocked_list" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."blocked_list" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."blocked_list" to service_role;
revoke all on public."blocks" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."blocks" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."blocks" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."blocks" to service_role;
revoke all on public."bookmarks" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."bookmarks" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."bookmarks" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."bookmarks" to service_role;
revoke all on public."call_sessions" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."call_sessions" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."call_sessions" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."call_sessions" to service_role;
revoke all on public."call_signals" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."call_signals" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."call_signals" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."call_signals" to service_role;
revoke all on public."chat_blocks" from public, anon, authenticated, service_role;
grant insert, select, update, delete, truncate, references, trigger on public."chat_blocks" to anon;
grant insert, select, update, delete, truncate, references, trigger on public."chat_blocks" to authenticated;
grant insert, select, update, delete, truncate, references, trigger on public."chat_blocks" to service_role;
revoke all on public."chat_conversations" from public, anon, authenticated, service_role;
