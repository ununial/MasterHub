set check_function_bodies = off;
create extension if not exists "pg_cron";
create extension if not exists "pg_net" with schema extensions;
create extension if not exists "pg_stat_statements" with schema extensions;
create extension if not exists "pgcrypto" with schema extensions;
create extension if not exists "uuid-ossp" with schema extensions;
create sequence if not exists public.app_admin_log_id_seq;
create sequence if not exists public.b2b_po_seq;
create sequence if not exists public.call_signals_id_seq;
create sequence if not exists public.order_seq;
create table public.app_admin_log (
  id bigint default nextval('app_admin_log_id_seq'::regclass) not null,
  admin_id uuid not null,
  action text not null,
  target_type text,
  target_id text,
  detail jsonb,
  created_at timestamp with time zone default now() not null
);
create table public.app_admins (
  user_id uuid not null,
  created_at timestamp with time zone default now() not null,
  role text default 'admin'::text not null,
  note text
);
create table public.app_theme_override (
  id integer default 1 not null,
  theme_id text,
  until timestamp with time zone,
  updated_at timestamp with time zone default now() not null,
  enabled boolean default true not null
);
create table public.app_versions (
  id bigint generated always as identity not null,
  version_code integer not null,
  version_name text not null,
  apk_url text not null,
  notes text,
  created_at timestamp with time zone default now() not null
);
create table public.b2b_companies (
  id uuid default gen_random_uuid() not null,
  owner_id uuid default auth.uid() not null,
  shop_id uuid,
  name text not null,
  tagline text,
  about text,
  business_type text default 'Manufacturer'::text not null,
  main_categories text,
  city text,
  region text,
  year_established integer,
  employees text,
  certifications text,
  website text,
  phone text,
  email text,
  logo_url text,
  cover_url text,
  design jsonb default '{}'::jsonb not null,
  verified boolean default false not null,
  active boolean default true not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  verification_status text default 'pending'::text not null,
  verification_note text,
  mod_status text default 'visible'::text not null,
  mod_until timestamp with time zone,
  mod_note text,
  mod_by uuid,
  mod_at timestamp with time zone
);
create table public.b2b_products (
  id uuid default gen_random_uuid() not null,
  company_id uuid not null,
  name text not null,
  category text,
  description text,
  images text[] default '{}'::text[] not null,
  moq numeric,
  unit text,
  price_min numeric,
  price_max numeric,
  currency text default 'MMK'::text not null,
  lead_time_days integer,
  specs jsonb default '[]'::jsonb not null,
  featured boolean default false not null,
  active boolean default true not null,
  sort integer default 100 not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  mod_status text default 'visible'::text not null,
  mod_until timestamp with time zone,
  mod_note text,
  mod_by uuid,
  mod_at timestamp with time zone
);
create table public.b2b_purchase_orders (
  id uuid default gen_random_uuid() not null,
  po_number text not null,
  rfq_id uuid not null,
  reply_id uuid,
  buyer_id uuid not null,
  supplier_company_id uuid not null,
  buyer_company text,
  item_title text not null,
  description text,
  quantity numeric,
  unit text,
  unit_price numeric,
  currency text default 'MMK'::text not null,
  total numeric,
  moq numeric,
  lead_time_days integer,
  delivery_location text,
  needed_by date,
  status text default 'pending_acceptance'::text not null,
  created_at timestamp with time zone default now() not null,
  accepted_at timestamp with time zone,
  delivered_at timestamp with time zone,
  completed_at timestamp with time zone
);
create table public.b2b_rfq_declines (
  rfq_id uuid not null,
  company_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.b2b_rfq_questions (
  id uuid default gen_random_uuid() not null,
  rfq_id uuid not null,
  asker_id uuid not null,
  asker_company_id uuid,
  question text not null,
  answer text,
  answered_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);
create table public.b2b_rfq_replies (
  id uuid default gen_random_uuid() not null,
  rfq_id uuid not null,
  company_id uuid not null,
  sender_id uuid default auth.uid() not null,
  message text,
  unit_price numeric,
  currency text default 'MMK'::text not null,
  moq numeric,
  lead_time_days integer,
  created_at timestamp with time zone default now() not null,
  version integer default 1 not null,
  side text default 'supplier'::text not null,
  status text default 'sent'::text not null
);
create table public.b2b_rfqs (
  id uuid default gen_random_uuid() not null,
  buyer_id uuid default auth.uid() not null,
  company_id uuid,
  product_id uuid,
  title text not null,
  description text,
  quantity numeric,
  unit text,
  target_price numeric,
  currency text default 'MMK'::text not null,
  delivery_location text,
  needed_by date,
  buyer_company text,
  buyer_phone text,
  status text default 'open'::text not null,
  created_at timestamp with time zone default now() not null,
  awarded_company_id uuid,
  awarded_reply_id uuid,
  expires_at timestamp with time zone
);
create table public.blocks (
  blocker_id uuid default auth.uid() not null,
  blocked_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.bookmarks (
  user_id uuid default auth.uid() not null,
  post_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.call_sessions (
  id uuid default gen_random_uuid() not null,
  conv_id uuid,
  caller uuid not null,
  callee uuid not null,
  video boolean default true not null,
  status text default 'ringing'::text not null,
  created_at timestamp with time zone default now() not null,
  ended_at timestamp with time zone
);
create table public.call_signals (
  id bigint default nextval('call_signals_id_seq'::regclass) not null,
  session_id uuid not null,
  from_user uuid not null,
  to_user uuid not null,
  kind text not null,
  payload text,
  created_at timestamp with time zone default now() not null
);
create table public.chat_blocks (
  blocker uuid not null,
  blocked uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.chat_conversations (
  id uuid default gen_random_uuid() not null,
  scope text not null,
  shop_id uuid,
  created_at timestamp with time zone default now() not null,
  last_message_at timestamp with time zone,
  last_message text,
  last_sender uuid,
  theme text,
  company_id uuid,
  is_group boolean default false not null,
  title text,
  avatar_url text,
  created_by uuid,
  discoverable boolean default true not null
);
create table public.chat_join_requests (
  conv_id uuid not null,
  user_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.chat_members (
  conv_id uuid not null,
  user_id uuid not null,
  last_read_at timestamp with time zone default now() not null,
  last_delivered_at timestamp with time zone,
  role text default 'member'::text not null,
  joined_at timestamp with time zone default now() not null
);
create table public.chat_messages (
  id uuid default gen_random_uuid() not null,
  conv_id uuid not null,
  sender_id uuid not null,
  as_shop uuid,
  kind text default 'text'::text not null,
  body text,
  url text,
  file_name text,
  created_at timestamp with time zone default now() not null,
  bubble_theme text,
  reply_to uuid,
  reply_snippet text,
  reply_sender text,
  edited boolean default false not null,
  deleted boolean default false not null,
  updated_at timestamp with time zone default now() not null
);
create table public.chat_typing (
  conv_id uuid not null,
  user_id uuid not null,
  updated_at timestamp with time zone default now() not null
);
create table public.collection_items (
  collection_id uuid not null,
  post_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.collections (
  id uuid default gen_random_uuid() not null,
  user_id uuid default auth.uid() not null,
  name text not null,
  created_at timestamp with time zone default now() not null
);
create table public.comment_reactions (
  comment_id uuid not null,
  user_id uuid default auth.uid() not null,
  kind text not null,
  created_at timestamp with time zone default now() not null
);
create table public.comments (
  id uuid default gen_random_uuid() not null,
  post_id uuid not null,
  user_id uuid default auth.uid() not null,
  author_name text,
  author_avatar text,
  body text not null,
  created_at timestamp with time zone default now() not null,
  parent_id uuid
);
create table public.content_reports (
  id uuid default gen_random_uuid() not null,
  reporter_id uuid default auth.uid() not null,
  target_type text not null,
  target_id text not null,
  reason text not null,
  details text,
  status text default 'open'::text not null,
  resolution text,
  handled_by uuid,
  handled_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);
create table public.device_tokens (
  token text not null,
  user_id uuid not null,
  platform text default 'android'::text not null,
  updated_at timestamp with time zone default now() not null
);
create table public.favorites (
  user_id uuid default auth.uid() not null,
  other_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.follows (
  follower_id uuid default auth.uid() not null,
  followee_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.friendships (
  requester_id uuid default auth.uid() not null,
  addressee_id uuid not null,
  status text default 'pending'::text not null,
  created_at timestamp with time zone default now() not null
);
create table public.group_activity_log (
  id uuid default gen_random_uuid() not null,
  group_id uuid not null,
  actor_id uuid,
  actor_name text,
  action text not null,
  target_user_id uuid,
  target_name text,
  post_id uuid,
  note text,
  created_at timestamp with time zone default now() not null
);
create table public.group_alerts (
  id uuid default gen_random_uuid() not null,
  group_id uuid not null,
  kind text not null,
  post_id uuid,
  user_id uuid,
  user_name text,
  detail text,
  handled boolean default false not null,
  created_at timestamp with time zone default now() not null
);
create table public.group_assist_rules (
  id uuid default gen_random_uuid() not null,
  group_id uuid not null,
  kind text not null,
  value text,
  action text not null,
  enabled boolean default true not null,
  created_by uuid,
  created_at timestamp with time zone default now() not null
);
create table public.group_events (
  id uuid default gen_random_uuid() not null,
  group_id uuid not null,
  user_id uuid default auth.uid() not null,
  title text not null,
  details text,
  location text,
  starts_at timestamp with time zone not null,
  created_at timestamp with time zone default now() not null
);
create table public.group_members (
  group_id uuid not null,
  user_id uuid default auth.uid() not null,
  role text default 'member'::text not null,
  created_at timestamp with time zone default now() not null,
  status text default 'active'::text not null,
  badge text
);
create table public.group_report_actions (
  group_id uuid not null,
  post_id uuid not null,
  action text not null,
  actor_id uuid,
  created_at timestamp with time zone default now() not null
);
create table public.group_scheduled_posts (
  id uuid default gen_random_uuid() not null,
  group_id uuid not null,
  user_id uuid not null,
  author_name text,
  author_avatar text,
  body text not null,
  scheduled_at timestamp with time zone not null,
  status text default 'scheduled'::text not null,
  error text,
  created_at timestamp with time zone default now() not null,
  published_at timestamp with time zone
);
create table public.group_spam_flags (
  group_id uuid not null,
  post_id uuid not null,
  reason text,
  created_at timestamp with time zone default now() not null
);
create table public.groups (
  id uuid default gen_random_uuid() not null,
  name text not null,
  description text,
  owner_id uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null,
  is_private boolean default false not null,
  feed_type text default 'main'::text not null,
  shop_id uuid,
  post_approval boolean default false not null,
  paused boolean default false not null,
  features jsonb default '{}'::jsonb not null,
  announcement text,
  announcement_at timestamp with time zone,
  rules text,
  cover_url text
);
create table public.market_items (
  key text not null,
  label text not null,
  value text not null,
  note text,
  sort integer default 100 not null,
  updated_at timestamp with time zone default now() not null
);
create table public.notifications (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  actor_id uuid not null,
  actor_name text,
  actor_avatar text,
  type text not null,
  post_id uuid,
  comment_id uuid,
  kind text,
  body text,
  dedupe_key text,
  read boolean default false not null,
  created_at timestamp with time zone default now() not null
);
create table public.order_items (
  id uuid default gen_random_uuid() not null,
  order_id uuid not null,
  product_id uuid,
  name text not null,
  unit_price integer not null,
  qty integer not null,
  line_total integer generated always as ((unit_price * qty)) stored
);
create table public.orders (
  id uuid default gen_random_uuid() not null,
  order_no text,
  shop_id uuid not null,
  buyer_id uuid default auth.uid() not null,
  post_id uuid,
  source text default 'form'::text not null,
  status text default 'pending'::text not null,
  buyer_name text not null,
  buyer_phone text not null,
  delivery_method text default 'delivery'::text not null,
  address text,
  payment_method text default 'cod'::text not null,
  note text,
  subtotal integer default 0 not null,
  delivery_fee integer default 0 not null,
  discount integer default 0 not null,
  total integer default 0 not null,
  paid boolean default false not null,
  created_at timestamp with time zone default now() not null,
  confirmed_at timestamp with time zone,
  device_id text,
  device_geo text
);
create table public.post_feedback (
  user_id uuid default auth.uid() not null,
  post_id uuid not null,
  kind text not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_history (
  id uuid default gen_random_uuid() not null,
  post_id uuid not null,
  owner_id uuid not null,
  shop_id uuid,
  action text not null,
  snapshot jsonb not null,
  viewers uuid[] default '{}'::uuid[] not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_image_comment_reactions (
  comment_id uuid not null,
  user_id uuid default auth.uid() not null,
  kind text not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_image_comments (
  id uuid default gen_random_uuid() not null,
  post_id uuid not null,
  image_idx integer not null,
  user_id uuid not null,
  body text not null,
  author_name text default 'Oyez! user'::text not null,
  author_avatar text,
  created_at timestamp with time zone default now() not null,
  parent_id uuid
);
create table public.post_image_reactions (
  post_id uuid not null,
  idx integer not null,
  user_id uuid default auth.uid() not null,
  kind text not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_image_saves (
  id uuid default gen_random_uuid() not null,
  post_id uuid not null,
  image_idx integer not null,
  user_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_image_shares (
  id uuid default gen_random_uuid() not null,
  post_id uuid not null,
  image_idx integer not null,
  user_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_media_reactions (
  id uuid default gen_random_uuid() not null,
  post_id uuid not null,
  image_idx integer not null,
  user_id uuid not null,
  kind text not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null
);
create table public.post_reports (
  user_id uuid default auth.uid() not null,
  post_id uuid not null,
  reason text not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_subscriptions (
  user_id uuid default auth.uid() not null,
  post_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.post_tags (
  post_id uuid not null,
  user_id uuid not null,
  status text default 'pending'::text not null,
  created_at timestamp with time zone default now() not null
);
create table public.posts (
  id uuid default gen_random_uuid() not null,
  user_id uuid default auth.uid() not null,
  author_name text,
  author_avatar text,
  body text,
  image_url text,
  created_at timestamp with time zone default now() not null,
  wall_user_id uuid,
  wall_user_name text,
  group_id uuid,
  audience text default 'public'::text not null,
  location text,
  feeling text,
  tags jsonb default '[]'::jsonb not null,
  topics text[] default '{}'::text[] not null,
  feed_type text default 'main'::text not null,
  shop_id uuid,
  shop_products jsonb default '[]'::jsonb not null,
  video_url text,
  video_mime_type text,
  mod_status text default 'visible'::text not null,
  mod_until timestamp with time zone,
  mod_note text,
  mod_by uuid,
  mod_at timestamp with time zone,
  style jsonb,
  blocks jsonb,
  images jsonb,
  link_url text,
  link_cta text,
  media_category text,
  group_pending boolean default false not null
);
create table public.product_marks (
  product_id uuid not null,
  user_id uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null
);
create table public.product_price_history (
  id uuid default gen_random_uuid() not null,
  product_id uuid not null,
  price integer not null,
  sale_price integer,
  changed_at timestamp with time zone default now() not null
);
create table public.products (
  id uuid default gen_random_uuid() not null,
  shop_id uuid not null,
  name text not null,
  price integer not null,
  unit text default 'ခု'::text not null,
  stock integer,
  category text,
  description text,
  images text[] default '{}'::text[] not null,
  active boolean default true not null,
  created_at timestamp with time zone default now() not null,
  archived_at timestamp with time zone,
  sale_price integer,
  variations jsonb default '[]'::jsonb not null,
  wholesale jsonb default '[]'::jsonb not null,
  item text,
  mod_status text default 'visible'::text not null,
  mod_until timestamp with time zone,
  mod_note text,
  mod_by uuid,
  mod_at timestamp with time zone
);
create table public.profiles (
  id uuid not null,
  username text,
  display_name text default ''::text not null,
  bio text default ''::text not null,
  avatar_url text,
  cover_url text,
  relationship text default ''::text not null,
  city text default ''::text not null,
  birthday date,
  is_private boolean default false not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  backup_email text
);
create table public.push_config (
  key text not null,
  value text not null
);
create table public.reactions (
  post_id uuid not null,
  user_id uuid default auth.uid() not null,
  kind text not null,
  created_at timestamp with time zone default now() not null
);
create table public.reel_comments (
  id uuid default gen_random_uuid() not null,
  reel_id uuid not null,
  user_id uuid not null,
  body text not null,
  created_at timestamp with time zone default now() not null
);
create table public.reel_reactions (
  id uuid default gen_random_uuid() not null,
  reel_id uuid not null,
  user_id uuid not null,
  kind text default 'like'::text not null,
  created_at timestamp with time zone default now() not null
);
create table public.reel_saves (
  id uuid default gen_random_uuid() not null,
  reel_id uuid not null,
  user_id uuid not null,
  created_at timestamp with time zone default now() not null
);
create table public.reels (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  caption text default ''::text not null,
  video_url text not null,
  storage_path text not null,
  mime_type text not null,
  file_size_bytes bigint default 0 not null,
  created_at timestamp with time zone default now() not null,
  mod_status text default 'visible'::text not null,
  mod_until timestamp with time zone,
  mod_note text,
  mod_by uuid,
  mod_at timestamp with time zone,
  link_url text,
  link_cta text,
  media_category text
);
create table public.relationship_log (
  user_id uuid default auth.uid() not null,
  other_id uuid not null,
  kind text not null,
  until timestamp with time zone,
  created_at timestamp with time zone default now() not null
);
create table public.shop_categories (
  id text not null,
  label text not null,
  kind text default 'other'::text not null,
  sort integer default 0 not null
);
create table public.shop_change_log (
  id uuid default gen_random_uuid() not null,
  shop_id uuid not null,
  product_id uuid,
  product_name text,
  actor_id uuid,
  kind text not null,
  old_value text,
  new_value text,
  qty_delta integer,
  reason text,
  created_at timestamp with time zone default now() not null
);
create table public.shop_follows (
  shop_id uuid not null,
  user_id uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null
);
create table public.shop_prefs (
  shop_id uuid not null,
  user_id uuid default auth.uid() not null,
  saved boolean default false not null,
  notif boolean default false not null
);
create table public.shop_reviews (
  id uuid default gen_random_uuid() not null,
  shop_id uuid not null,
  user_id uuid default auth.uid() not null,
  rating integer not null,
  body text,
  created_at timestamp with time zone default now() not null
);
create table public.shopcard_reactions (
  shop_id uuid not null,
  user_id uuid default auth.uid() not null,
  kind text not null,
  created_at timestamp with time zone default now() not null
);
create table public.shopcards (
  shop_id uuid not null,
  product_ids uuid[] default '{}'::uuid[] not null,
  images text[] default '{}'::text[] not null,
  headline text,
  body text,
  updated_at timestamp with time zone default now() not null,
  contact_links jsonb default '[]'::jsonb not null,
  mod_status text default 'visible'::text not null,
  mod_until timestamp with time zone,
  mod_note text,
  mod_by uuid,
  mod_at timestamp with time zone
);
create table public.shops (
  id uuid default gen_random_uuid() not null,
  owner_id uuid default auth.uid() not null,
  name text not null,
  category_id text not null,
  address text not null,
  phone text not null,
  avatar_url text,
  description text,
  verified boolean default false not null,
  verified_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  verification_status text default 'pending'::text not null,
  verification_note text,
  design jsonb default '{}'::jsonb not null
);
create table public.stories (
  id uuid default gen_random_uuid() not null,
  user_id uuid default auth.uid() not null,
  author_name text,
  author_avatar text,
  image_url text not null,
  caption text,
  created_at timestamp with time zone default now() not null,
  expires_at timestamp with time zone default (now() + '24:00:00'::interval) not null
);
create table public.story_views (
  story_id uuid not null,
  viewer_id uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null
);
create table public.support_tickets (
  id uuid default gen_random_uuid() not null,
  user_id uuid default auth.uid() not null,
  category text not null,
  message text not null,
  app_version text,
  status text default 'open'::text not null,
  created_at timestamp with time zone default now() not null
);
create table public.tag_permissions (
  user_id uuid default auth.uid() not null,
  mode text default 'everyone'::text not null,
  allowed uuid[] default '{}'::uuid[] not null,
  updated_at timestamp with time zone default now() not null
);
create table public.user_interests (
  user_id uuid default auth.uid() not null,
  topic text not null,
  created_at timestamp with time zone default now() not null
);
create table public.user_presence (
  user_id uuid not null,
  last_active_at timestamp with time zone,
  show_active boolean default true not null
);
create table public.user_restrictions (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  kind text not null,
  reason text,
  until timestamp with time zone,
  active boolean default true not null,
  created_by uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null
);
create table public.user_settings (
  user_id uuid default auth.uid() not null,
  wall_policy text default 'friends'::text not null,
  notify_react boolean default true not null,
  notify_comment boolean default true not null,
  notify_follow boolean default true not null,
  notify_friend boolean default true not null,
  updated_at timestamp with time zone default now() not null,
  notify_favorite boolean default true not null
);
create table public.user_warnings (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  message text not null,
  created_by uuid default auth.uid() not null,
  created_at timestamp with time zone default now() not null,
  seen_at timestamp with time zone
);
CREATE OR REPLACE FUNCTION public._actor(uid uuid, OUT nm text, OUT av text)
 RETURNS record
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(nullif(display_name, ''), 'Oyez! user'), avatar_url
  from public.profiles where id = uid
$function$;
CREATE OR REPLACE FUNCTION public._chat_group_admin(p_conv uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.chat_members m
                  where m.conv_id = p_conv and m.user_id = auth.uid() and m.role = 'admin')
$function$;
CREATE OR REPLACE FUNCTION public._chat_name(u uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user') from public.public_profiles p where p.id = u
$function$;
CREATE OR REPLACE FUNCTION public._chat_notify(p_conv uuid, p_to uuid, p_ev text, p_msg text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t text;
begin
  if p_to is null or p_to = auth.uid() then return; end if;
  select coalesce(nullif(c.title, ''), 'Group') into t from public.chat_conversations c where c.id = p_conv;
  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, kind, body, dedupe_key)
  values (p_to, auth.uid(), t, null, 'group_chat', p_ev || ':' || p_conv::text, t || ' · ' || p_msg, 'gc:' || gen_random_uuid()::text);
exception when others then
  null;
end $function$;
CREATE OR REPLACE FUNCTION public._chat_sys(p_conv uuid, p_text text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  begin
    insert into public.chat_messages (conv_id, sender_id, kind, body) values (p_conv, auth.uid(), 'system', p_text);
    update public.chat_conversations set last_message_at = now(), last_message = left(p_text, 80), last_sender = auth.uid() where id = p_conv;
  exception when others then
    null;
  end;
end $function$;
CREATE OR REPLACE FUNCTION public._galert(gid uuid, k text, pid uuid, uid uuid, uname text, d text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.group_alerts (group_id, kind, post_id, user_id, user_name, detail) values (gid, k, pid, uid, uname, d);
end $function$;
CREATE OR REPLACE FUNCTION public._glog(gid uuid, act text, tuid uuid, tname text, pid uuid, n text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.group_activity_log (group_id, actor_id, actor_name, action, target_user_id, target_name, post_id, note)
  values (gid, auth.uid(), (select pp.display_name from public.public_profiles pp where pp.id = auth.uid()), act, tuid, tname, pid, n);
end $function$;
CREATE OR REPLACE FUNCTION public._gnotify(gid uuid, to_user uuid, ev text, msg text, pid uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare g record;
begin
  if to_user is null or to_user = auth.uid() then return; end if;
  select gg.name, gg.cover_url, gg.feed_type, gg.owner_id into g from public.groups gg where gg.id = gid;
  if g.name is null then return; end if;
  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, post_id, kind, body, dedupe_key)
  values (to_user, coalesce(auth.uid(), g.owner_id), g.name, nullif(g.cover_url, ''),
          case when g.feed_type = 'shops' then 'group_agora' else 'group_event' end,
          pid, ev || ':' || gid::text, g.name || ' · ' || msg, 'grp:' || gen_random_uuid()::text);
exception when others then
  null;
end $function$;
CREATE OR REPLACE FUNCTION public._gnotify_members(gid uuid, ev text, msg text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  for r in select m.user_id from public.group_members m
            where m.group_id = gid and m.status = 'active' order by m.created_at limit 500 loop
    perform public._gnotify(gid, r.user_id, ev, msg, null);
  end loop;
end $function$;
CREATE OR REPLACE FUNCTION public._gnotify_staff(gid uuid, ev text, msg text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  for r in select m.user_id from public.group_members m
            where m.group_id = gid and m.status = 'active' and m.role in ('owner','admin','moderator') loop
    perform public._gnotify(gid, r.user_id, ev, msg, null);
  end loop;
end $function$;
CREATE OR REPLACE FUNCTION public._grank(gid uuid, uid uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select case m.role when 'owner' then 3 when 'admin' then 2 when 'moderator' then 1 else 0 end
                   from public.group_members m
                   where m.group_id = gid and m.user_id = coalesce(uid, auth.uid()) and m.status = 'active'), 0)
$function$;
CREATE OR REPLACE FUNCTION public._greq(gid uuid, minrank integer)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public._grank(gid) < minrank then
    raise exception 'ဒီလုပ်ဆောင်ချက်ကို လုပ်ခွင့်မရှိပါ';
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.accept_friend(p_user uuid)
 RETURNS void
 LANGUAGE sql
AS $function$
  update public.friendships set status = 'accepted'
  where requester_id = p_user and addressee_id = auth.uid()
$function$;
CREATE OR REPLACE FUNCTION public.accepted_tag_posts(p_user uuid)
 RETURNS SETOF uuid
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select post_id from public.post_tags where user_id = p_user and status = 'accepted'
   order by created_at desc limit 100;
$function$;
CREATE OR REPLACE FUNCTION public.add_group_owner()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into public.group_members (group_id, user_id, role) values (new.id, new.owner_id, 'owner')
  on conflict do nothing;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.admin_lift_restriction(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  update user_restrictions set active = false where id = p_id;
  perform app_log('lift_restriction', 'restriction', p_id::text, null);
end $function$;
CREATE OR REPLACE FUNCTION public.admin_list_admins()
 RETURNS SETOF app_admins
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  return query select * from app_admins order by created_at;
end $function$;
CREATE OR REPLACE FUNCTION public.admin_log_recent(p_limit integer DEFAULT 50)
 RETURNS SETOF app_admin_log
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin']);
  return query select * from app_admin_log order by id desc limit least(coalesce(p_limit, 50), 200);
end $function$;
CREATE OR REPLACE FUNCTION public.admin_moderate_content(p_type text, p_id text, p_action text, p_hours integer DEFAULT NULL::integer, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  st text;
  until_ts timestamptz;
  r text;
begin
  r := app_require_role(array['owner', 'admin', 'moderator']);
  if p_action = 'delete' and r = 'moderator' then raise exception 'admin only'; end if;
  st := case p_action
          when 'hide' then 'hidden' when 'snooze' then 'snoozed' when 'archive' then 'archived'
          when 'delete' then 'deleted' when 'restore' then 'visible' else null end;
  if st is null then raise exception 'bad action'; end if;
  until_ts := case when p_action = 'snooze' then now() + make_interval(hours => coalesce(p_hours, 24)) else null end;

  if p_type = 'post' then
    update posts set mod_status = st, mod_until = until_ts, mod_note = p_note, mod_by = auth.uid(), mod_at = now() where id = p_id::uuid;
  elsif p_type = 'reel' then
    update reels set mod_status = st, mod_until = until_ts, mod_note = p_note, mod_by = auth.uid(), mod_at = now() where id = p_id::uuid;
  elsif p_type = 'shopcard' then
    update shopcards set mod_status = st, mod_until = until_ts, mod_note = p_note, mod_by = auth.uid(), mod_at = now() where shop_id = p_id::uuid;
  elsif p_type = 'product' then
    update products set mod_status = st, mod_until = until_ts, mod_note = p_note, mod_by = auth.uid(), mod_at = now(),
           active = (st = 'visible'),
           archived_at = case when st in ('archived', 'deleted') then now() when st = 'visible' then null else archived_at end
     where id = p_id::uuid;
  elsif p_type = 'b2b_company' then
    update b2b_companies set mod_status = st, mod_until = until_ts, mod_note = p_note, mod_by = auth.uid(), mod_at = now(),
           active = (st = 'visible') where id = p_id::uuid;
  elsif p_type = 'b2b_product' then
    update b2b_products set mod_status = st, mod_until = until_ts, mod_note = p_note, mod_by = auth.uid(), mod_at = now(),
           active = (st = 'visible') where id = p_id::uuid;
  else
    raise exception 'unsupported type';
  end if;
  perform app_log('content_' || p_action, p_type, p_id, jsonb_build_object('note', p_note, 'hours', p_hours));
end $function$;
CREATE OR REPLACE FUNCTION public.admin_report_context(p_type text, p_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare res jsonb;
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  if p_type = 'post' then
    select jsonb_build_object('owner_id', user_id, 'title', author_name, 'preview', left(coalesce(body, ''), 400),
                              'image', image_url, 'status', mod_status) into res from posts where id = p_id::uuid;
  elsif p_type = 'reel' then
    select jsonb_build_object('owner_id', user_id, 'title', 'Reel', 'preview', left(coalesce(caption, ''), 400),
                              'image', null, 'video', video_url, 'status', mod_status) into res from reels where id = p_id::uuid;
  elsif p_type = 'shopcard' then
    select jsonb_build_object('owner_id', s.owner_id, 'title', coalesce(c.headline, s.name), 'preview', left(coalesce(c.body, ''), 400),
                              'image', c.images[1], 'status', c.mod_status) into res
      from shopcards c join shops s on s.id = c.shop_id where c.shop_id = p_id::uuid;
  elsif p_type = 'product' then
    select jsonb_build_object('owner_id', s.owner_id, 'title', p.name, 'preview', left(coalesce(p.description, ''), 400),
                              'image', p.images[1], 'status', p.mod_status) into res
      from products p join shops s on s.id = p.shop_id where p.id = p_id::uuid;
  elsif p_type = 'b2b_company' then
    select jsonb_build_object('owner_id', owner_id, 'title', name, 'preview', left(coalesce(about, tagline, ''), 400),
                              'image', logo_url, 'status', mod_status) into res from b2b_companies where id = p_id::uuid;
  elsif p_type = 'b2b_product' then
    select jsonb_build_object('owner_id', c.owner_id, 'title', p.name, 'preview', left(coalesce(p.description, ''), 400),
                              'image', p.images[1], 'status', p.mod_status) into res
      from b2b_products p join b2b_companies c on c.id = p.company_id where p.id = p_id::uuid;
  elsif p_type = 'profile' then
    select jsonb_build_object('owner_id', id, 'title', coalesce(display_name, username), 'preview', coalesce('@' || username, ''),
                              'image', avatar_url, 'status', 'visible') into res from public_profiles where id = p_id::uuid;
  end if;
  return coalesce(res, '{}'::jsonb);
exception when others then
  return '{}'::jsonb;
end $function$;
CREATE OR REPLACE FUNCTION public.admin_reports(p_status text DEFAULT 'open'::text, p_limit integer DEFAULT 50)
 RETURNS SETOF content_reports
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  perform app_unsnooze_expired();
  return query select * from content_reports
    where (p_status is null or p_status = '' or status = p_status)
    order by created_at desc limit least(coalesce(p_limit, 50), 200);
end $function$;
CREATE OR REPLACE FUNCTION public.admin_resolve_report(p_id uuid, p_status text, p_resolution text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  if p_status not in ('reviewing', 'resolved', 'dismissed') then raise exception 'bad status'; end if;
  update content_reports set status = p_status, resolution = p_resolution, handled_by = auth.uid(), handled_at = now()
   where id = p_id;
  perform app_log('report_' || p_status, 'report', p_id::text, jsonb_build_object('resolution', p_resolution));
end $function$;
CREATE OR REPLACE FUNCTION public.admin_restrict_user(p_user uuid, p_kind text, p_reason text, p_hours integer DEFAULT NULL::integer)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r text; v_id uuid;
begin
  r := app_require_role(array['owner', 'admin', 'moderator']);
  if p_kind in ('suspended', 'banned') and r = 'moderator' then raise exception 'admin only'; end if;
  if p_user = auth.uid() or exists (select 1 from app_admins where user_id = p_user) then
    raise exception 'cannot restrict an admin';
  end if;
  insert into user_restrictions (user_id, kind, reason, until)
  values (p_user, p_kind, p_reason, case when p_hours is null then null else now() + make_interval(hours => p_hours) end)
  returning id into v_id;
  perform app_log('restrict', 'user', p_user::text, jsonb_build_object('kind', p_kind, 'hours', p_hours, 'reason', p_reason));
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.admin_user_overview(p_user uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me text;
begin
  me := app_require_role(array['owner', 'admin', 'moderator']);
  return jsonb_build_object(
    'profile', (select jsonb_build_object('id', id, 'display_name', display_name, 'username', username, 'avatar_url', avatar_url)
                from public_profiles where id = p_user),
    'joined', (select created_at from auth.users where id = p_user),
    'email', case when me = 'owner' then (select email from auth.users where id = p_user) else null end,
    'admin_role', (select role from app_admins where user_id = p_user),
    'restrictions', coalesce((select jsonb_agg(to_jsonb(r) order by r.created_at desc)
                              from (select * from user_restrictions where user_id = p_user order by created_at desc limit 20) r), '[]'::jsonb),
    'warnings', coalesce((select jsonb_agg(jsonb_build_object('message', w.message, 'created_at', w.created_at, 'seen', w.seen_at is not null) order by w.created_at desc)
                          from (select * from user_warnings where user_id = p_user order by created_at desc limit 10) w), '[]'::jsonb),
    'reports_against', (select count(*) from content_reports
                        where target_type = 'profile' and target_id = p_user::text and status in ('open', 'reviewing')),
    'hidden_items', (select count(*) from posts where user_id = p_user and mod_status <> 'visible')
                  + (select count(*) from reels where user_id = p_user and mod_status <> 'visible')
  );
end $function$;
CREATE OR REPLACE FUNCTION public.admin_user_restrictions(p_user uuid)
 RETURNS SETOF user_restrictions
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  return query select * from user_restrictions where user_id = p_user order by created_at desc limit 50;
end $function$;
CREATE OR REPLACE FUNCTION public.admin_verification_list(p_status text DEFAULT 'pending'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin']);
  if p_status not in ('pending', 'approved', 'rejected') then raise exception 'bad status'; end if;
  return jsonb_build_object(
    'companies', coalesce((select jsonb_agg(to_jsonb(c) order by c.created_at desc)
                           from (select * from b2b_companies where verification_status = p_status and active
                                 order by created_at desc limit 100) c), '[]'::jsonb),
    'shops',     coalesce((select jsonb_agg(to_jsonb(s) order by s.created_at desc)
                           from (select * from shops where verification_status = p_status
                                 order by created_at desc limit 100) s), '[]'::jsonb)
  );
end $function$;
CREATE OR REPLACE FUNCTION public.admin_verify_b2b(p_company uuid, p_verified boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin']);
  update b2b_companies
     set verified = p_verified,
         verification_status = case when p_verified then 'approved' else 'rejected' end,
         verification_note = p_note
   where id = p_company;
  perform app_log(case when p_verified then 'verify_b2b' else 'reject_b2b' end, 'b2b_company', p_company::text,
                  jsonb_build_object('note', p_note));
end $function$;
CREATE OR REPLACE FUNCTION public.admin_verify_shop(p_shop uuid, p_verified boolean, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin']);
  update shops
     set verified = p_verified,
         verified_at = case when p_verified then now() else null end,
         verification_status = case when p_verified then 'approved' else 'rejected' end,
         verification_note = p_note
   where id = p_shop;
  perform app_log(case when p_verified then 'verify_shop' else 'reject_shop' end, 'shop', p_shop::text,
                  jsonb_build_object('note', p_note));
end $function$;
CREATE OR REPLACE FUNCTION public.admin_warn_user(p_user uuid, p_message text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform app_require_role(array['owner', 'admin', 'moderator']);
  insert into user_warnings (user_id, message) values (p_user, p_message);
  perform app_log('warn', 'user', p_user::text, jsonb_build_object('message', p_message));
end $function$;
CREATE OR REPLACE FUNCTION public.app_admins_limit()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  if tg_op = 'INSERT'
     and not exists (select 1 from public.app_admins where user_id = new.user_id)
     and (select count(*) from public.app_admins) >= 4 then
    raise exception 'admin limit reached (max 4)';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.app_log(p_action text, p_type text, p_target text, p_detail jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into app_admin_log (admin_id, action, target_type, target_id, detail)
  values (auth.uid(), p_action, p_type, p_target, p_detail);
$function$;
CREATE OR REPLACE FUNCTION public.app_mark_warnings_seen()
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update user_warnings set seen_at = now() where user_id = auth.uid() and seen_at is null;
$function$;
CREATE OR REPLACE FUNCTION public.app_my_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select role from app_admins where user_id = auth.uid();
$function$;
CREATE OR REPLACE FUNCTION public.app_require_role(p_roles text[])
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r text;
begin
  select role into r from app_admins where user_id = auth.uid();
  if r is null or not (r = any (p_roles)) then raise exception 'admin only'; end if;
  return r;
end $function$;
CREATE OR REPLACE FUNCTION public.app_theme_enabled_set(p_enabled boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(public.app_my_role(), '') not in ('owner', 'admin') then
    raise exception 'admin only';
  end if;
  update public.app_theme_override set enabled = coalesce(p_enabled, true), updated_at = now() where id = 1;
  return public.app_theme_get();
end;
$function$;
CREATE OR REPLACE FUNCTION public.app_theme_get()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'enabled', enabled,
    'theme_id', case when theme_id is not null and (until is null or until > now()) then theme_id else null end,
    'until',    case when theme_id is not null and (until is null or until > now()) then until else null end
  )
  from public.app_theme_override where id = 1
$function$;
CREATE OR REPLACE FUNCTION public.app_theme_set(p_theme text, p_days integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(public.app_my_role(), '') not in ('owner', 'admin') then
    raise exception 'admin only';
  end if;
  if p_theme is null or length(trim(p_theme)) = 0 then
    update public.app_theme_override set theme_id = null, until = null, updated_at = now() where id = 1;
  else
    update public.app_theme_override
       set theme_id = left(trim(p_theme), 40),
           until = case when coalesce(p_days, 0) > 0 then now() + make_interval(days => p_days) else null end,
           updated_at = now()
     where id = 1;
  end if;
  return public.app_theme_get();
end;
$function$;
CREATE OR REPLACE FUNCTION public.app_unsnooze_expired()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update posts set mod_status = 'visible', mod_until = null where mod_status = 'snoozed' and mod_until <= now();
  update reels set mod_status = 'visible', mod_until = null where mod_status = 'snoozed' and mod_until <= now();
  update shopcards set mod_status = 'visible', mod_until = null where mod_status = 'snoozed' and mod_until <= now();
  update products set mod_status = 'visible', mod_until = null, active = true where mod_status = 'snoozed' and mod_until <= now();
  update b2b_companies set mod_status = 'visible', mod_until = null, active = true where mod_status = 'snoozed' and mod_until <= now();
  update b2b_products set mod_status = 'visible', mod_until = null, active = true where mod_status = 'snoozed' and mod_until <= now();
end $function$;
CREATE OR REPLACE FUNCTION public.approve_member(p_group uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not exists (select 1 from public.groups where id = p_group and owner_id = auth.uid()) then
    raise exception 'owner only';
  end if;
  update public.group_members set status = 'active' where group_id = p_group and user_id = p_user;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_company_website_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.website is not null and btrim(new.website) <> '' then
    if new.website !~* '^https://' or not public.is_safe_link(btrim(new.website)) then
      raise exception 'Website link မမှန်ပါ (https:// ပုံစံသာ၊ IP/link တို/@ မရပါ)';
    end if;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_expire_rfqs()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare n integer;
begin
  update public.b2b_rfqs set status = 'expired'
   where status in ('open', 'negotiating') and expires_at is not null and expires_at < now();
  get diagnostics n = row_count;
  return n;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_guard_verified()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
declare is_adm boolean := coalesce(public.market_is_admin(), false) or coalesce(auth.role(), '') = 'service_role';
begin
  if tg_op = 'INSERT' then
    new.verified := false;
    new.verification_status := 'pending';
    new.verification_note := null;
    return new;
  end if;
  if not is_adm then
    new.verified := old.verified;
    new.verification_note := old.verification_note;
    new.verification_status := case when old.verification_status = 'rejected' then 'pending' else old.verification_status end;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_notify(p_user uuid, p_actor uuid, p_event text, p_ref uuid, p_body text, p_key text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_name text; v_avatar text;
begin
  if p_user is null or p_actor is null then return; end if;
  if p_user = p_actor and p_event <> 'expired' then return; end if;
  select coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user'), coalesce(p.avatar_url, '')
    into v_name, v_avatar from public.public_profiles p where p.id = p_actor;
  insert into public.notifications (user_id, actor_id, actor_name, actor_avatar, type, kind, body, dedupe_key)
  values (p_user, p_actor, coalesce(v_name, 'Oyez! user'), coalesce(v_avatar, ''), 'order_update',
          'b2b_' || p_event || ':' || p_ref::text, left(coalesce(p_body, ''), 200), p_key)
  on conflict (dedupe_key) do nothing;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_owner(p_company uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select owner_id from public.b2b_companies where id = p_company;
$function$;
CREATE OR REPLACE FUNCTION public.b2b_po_accept(p_po uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_owner uuid; v_status text;
begin
  select c.owner_id, p.status into v_owner, v_status from public.b2b_purchase_orders p join public.b2b_companies c on c.id = p.supplier_company_id where p.id = p_po;
  if v_owner is distinct from auth.uid() then raise exception 'Supplier သာ လက်ခံနိုင်ပါတယ်'; end if;
  if v_status <> 'pending_acceptance' then raise exception 'ဒီ PO ကို လက်ခံပြီးသားပါ'; end if;
  update public.b2b_purchase_orders set status = 'in_progress', accepted_at = now() where id = p_po;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_po_complete(p_po uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_buyer uuid; v_status text; v_rfq uuid;
begin
  select buyer_id, status, rfq_id into v_buyer, v_status, v_rfq from public.b2b_purchase_orders where id = p_po;
  if v_buyer is distinct from auth.uid() then raise exception 'Buyer သာ အတည်ပြုနိုင်ပါတယ်'; end if;
  if v_status <> 'delivered' then raise exception 'Supplier က ပို့ပြီးကြောင်း မှတ်ပြီးမှ အတည်ပြုနိုင်ပါတယ်'; end if;
  update public.b2b_purchase_orders set status = 'completed', completed_at = now() where id = p_po;
  update public.b2b_rfqs set status = 'closed' where id = v_rfq;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_po_create(p_rfq uuid, p_reply uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.b2b_rfqs%rowtype; q public.b2b_rfq_replies%rowtype; v_id uuid;
begin
  select * into r from public.b2b_rfqs where id = p_rfq;
  select * into q from public.b2b_rfq_replies where id = p_reply;
  select id into v_id from public.b2b_purchase_orders where rfq_id = p_rfq;
  if v_id is not null then return v_id; end if;
  insert into public.b2b_purchase_orders (po_number, rfq_id, reply_id, buyer_id, supplier_company_id, buyer_company, item_title, description,
      quantity, unit, unit_price, currency, total, moq, lead_time_days, delivery_location, needed_by)
  values ('PO-' || to_char(now(), 'YYMMDD') || '-' || lpad(nextval('public.b2b_po_seq')::text, 4, '0'),
      p_rfq, p_reply, r.buyer_id, q.company_id, r.buyer_company, r.title, r.description,
      r.quantity, r.unit, q.unit_price, coalesce(q.currency, r.currency, 'MMK'),
      coalesce(r.quantity, 0) * coalesce(q.unit_price, 0), q.moq, q.lead_time_days, r.delivery_location, r.needed_by)
  returning id into v_id;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_po_deliver(p_po uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_owner uuid; v_status text;
begin
  select c.owner_id, p.status into v_owner, v_status from public.b2b_purchase_orders p join public.b2b_companies c on c.id = p.supplier_company_id where p.id = p_po;
  if v_owner is distinct from auth.uid() then raise exception 'Supplier သာ ပြုလုပ်နိုင်ပါတယ်'; end if;
  if v_status <> 'in_progress' then raise exception 'PO ကို အရင်လက်ခံရပါမယ်'; end if;
  update public.b2b_purchase_orders set status = 'delivered', delivered_at = now() where id = p_po;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_reply_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_status text; v_exp timestamptz; v_next int;
begin
  select status, expires_at into v_status, v_exp from public.b2b_rfqs where id = new.rfq_id;
  if v_status is null then raise exception 'RFQ မတွေ့ပါ'; end if;
  if v_status not in ('open', 'negotiating') then raise exception 'ဒီ RFQ က ပိတ်ပြီးသားပါ'; end if;
  if v_exp is not null and v_exp < now() then
    update public.b2b_rfqs set status = 'expired' where id = new.rfq_id;
    raise exception 'ဒီ RFQ ရဲ့ Quotation ပို့ရမယ့် သက်တမ်း ကုန်သွားပါပြီ';
  end if;
  if new.unit_price is not null then
    if (new.currency = 'MMK' and new.unit_price < 100) or new.unit_price <= 0 then
      raise exception 'ဈေးနှုန်း မမှန်ပါ (MMK ဆိုရင် အနည်းဆုံး ၁၀၀ ကျပ်)';
    end if;
  end if;
  select coalesce(max(version), 0) + 1 into v_next from public.b2b_rfq_replies
   where rfq_id = new.rfq_id and company_id = new.company_id;
  new.version := v_next;
  if v_next >= 2 and v_status = 'open' then
    update public.b2b_rfqs set status = 'negotiating' where id = new.rfq_id;
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_answer(p_question uuid, p_answer text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_buyer uuid;
begin
  select r.buyer_id into v_buyer from public.b2b_rfq_questions q join public.b2b_rfqs r on r.id = q.rfq_id where q.id = p_question;
  if v_buyer is distinct from auth.uid() then raise exception 'RFQ ပိုင်ရှင်သာ ဖြေနိုင်ပါတယ်'; end if;
  update public.b2b_rfq_questions set answer = btrim(p_answer), answered_at = now() where id = p_question;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_ask(p_rfq uuid, p_question text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); r public.b2b_rfqs%rowtype; v_co uuid;
begin
  select * into r from public.b2b_rfqs where id = p_rfq;
  if r.id is null then raise exception 'RFQ မတွေ့ပါ'; end if;
  if r.buyer_id = v_me then raise exception 'ကိုယ့် RFQ ကို ကိုယ်တိုင် မမေးနိုင်ပါ'; end if;
  if r.status not in ('open', 'negotiating') then raise exception 'ဒီ RFQ ပိတ်ပြီးပါပြီ'; end if;
  select id into v_co from public.b2b_companies where owner_id = v_me limit 1;
  if v_co is null then raise exception 'Company profile ရှိမှ မေးနိုင်ပါတယ်'; end if;
  if r.company_id is not null and r.company_id <> v_co then raise exception 'ဒီ RFQ ကို မေးခွင့်မရှိပါ'; end if;
  insert into public.b2b_rfq_questions (rfq_id, asker_id, asker_company_id, question) values (p_rfq, v_me, v_co, btrim(p_question));
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_confirm(p_rfq uuid, p_company uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_buyer uuid; v_status text; v_last record;
begin
  select buyer_id, status into v_buyer, v_status from public.b2b_rfqs where id = p_rfq;
  if v_buyer is distinct from v_me then raise exception 'RFQ ပိုင်ရှင်သာ Confirm လုပ်နိုင်ပါတယ်'; end if;
  if v_status not in ('open', 'negotiating') then raise exception 'ဒီ RFQ ကို Confirm လုပ်ပြီး/ပိတ်ပြီးပါပြီ'; end if;
  select id, side into v_last from public.b2b_rfq_replies where rfq_id = p_rfq and company_id = p_company order by version desc limit 1;
  if v_last.id is null then raise exception 'Quotation မတွေ့ပါ'; end if;
  if v_last.side = 'buyer' then raise exception 'Supplier ပြန်လာဖို့ စောင့်ပါ'; end if;
  update public.b2b_rfq_replies set status = 'accepted' where id = v_last.id;
  update public.b2b_rfq_replies set status = 'not_selected' where rfq_id = p_rfq and company_id <> p_company;
  update public.b2b_rfqs set status = 'awarded', awarded_company_id = p_company, awarded_reply_id = v_last.id where id = p_rfq;
  return public.b2b_po_create(p_rfq, v_last.id);
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_counter(p_rfq uuid, p_company uuid, p_unit_price numeric, p_moq numeric, p_lead integer, p_message text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_buyer uuid; v_cur text; v_last text;
begin
  select buyer_id into v_buyer from public.b2b_rfqs where id = p_rfq;
  if v_buyer is distinct from v_me then raise exception 'RFQ ပိုင်ရှင်သာ ညှိနှိုင်းနိုင်ပါတယ်'; end if;
  select currency, side into v_cur, v_last from public.b2b_rfq_replies
   where rfq_id = p_rfq and company_id = p_company order by version desc limit 1;
  if v_cur is null then raise exception 'ဒီ Supplier ဆီက Quotation မရှိသေးပါ'; end if;
  if v_last = 'buyer' then raise exception 'Supplier ပြန်လာဖို့ စောင့်ပါ'; end if;
  insert into public.b2b_rfq_replies (rfq_id, company_id, sender_id, side, unit_price, currency, moq, lead_time_days, message)
  values (p_rfq, p_company, v_me, 'buyer', p_unit_price, v_cur, p_moq, p_lead, nullif(p_message, ''));
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_decline(p_rfq uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); r public.b2b_rfqs%rowtype; v_co uuid;
begin
  select * into r from public.b2b_rfqs where id = p_rfq;
  select id into v_co from public.b2b_companies where owner_id = v_me limit 1;
  if r.id is null or v_co is null or r.company_id is distinct from v_co then raise exception 'Direct RFQ ကိုသာ ငြင်းပယ်နိုင်ပါတယ်'; end if;
  if r.status not in ('open', 'negotiating') then raise exception 'ဒီ RFQ ပိတ်ပြီးပါပြီ'; end if;
  if exists (select 1 from public.b2b_rfq_replies where rfq_id = p_rfq and company_id = v_co) then
    raise exception 'Quotation ပို့ပြီးသားမို့ ငြင်းပယ်လို့မရတော့ပါ';
  end if;
  insert into public.b2b_rfq_declines (rfq_id, company_id) values (p_rfq, v_co) on conflict do nothing;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_forward(p_rfq uuid, p_company uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.b2b_rfqs%rowtype;
begin
  select * into r from public.b2b_rfqs where id = p_rfq;
  if r.buyer_id is distinct from auth.uid() then raise exception 'RFQ ပိုင်ရှင်သာ ထပ်ဆင့်ပို့နိုင်ပါတယ်'; end if;
  if r.company_id is null then raise exception 'Direct RFQ သာ ထပ်ဆင့်ပို့လို့ရပါတယ်'; end if;
  if not exists (select 1 from public.b2b_rfq_declines where rfq_id = p_rfq and company_id = r.company_id) then
    raise exception 'လက်ရှိ Supplier က ငြင်းပယ်ပြီးမှ ထပ်ဆင့်ပို့နိုင်ပါတယ်';
  end if;
  if p_company = r.company_id or exists (select 1 from public.b2b_rfq_declines where rfq_id = p_rfq and company_id = p_company) then
    raise exception 'တခြား Supplier ကို ရွေးပါ';
  end if;
  if not exists (select 1 from public.b2b_companies where id = p_company and verified) then raise exception 'Verified Supplier ကိုသာ ပို့နိုင်ပါတယ်'; end if;
  update public.b2b_rfqs set company_id = p_company, status = 'open' where id = p_rfq;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_rfq_withdraw(p_rfq uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_buyer uuid; v_status text;
begin
  select buyer_id, status into v_buyer, v_status from public.b2b_rfqs where id = p_rfq;
  if v_buyer is distinct from v_me then raise exception 'RFQ ပိုင်ရှင်သာ ရုတ်သိမ်းနိုင်ပါတယ်'; end if;
  if v_status not in ('open', 'negotiating') then raise exception 'ဒီအဆင့်မှာ ရုတ်သိမ်းလို့မရတော့ပါ'; end if;
  update public.b2b_rfqs set status = 'withdrawn' where id = p_rfq;
end $function$;
CREATE OR REPLACE FUNCTION public.b2b_search_companies(p_q text, p_type text DEFAULT NULL::text, p_limit integer DEFAULT 30)
 RETURNS SETOF b2b_companies
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select c.* from b2b_companies c
  where c.active
    and (p_type is null or p_type = '' or c.business_type = p_type)
    and (coalesce(p_q, '') = '' or c.name ilike '%' || p_q || '%' or c.tagline ilike '%' || p_q || '%'
         or c.main_categories ilike '%' || p_q || '%' or c.city ilike '%' || p_q || '%'
         or exists (select 1 from b2b_products p where p.company_id = c.id and p.active and (p.name ilike '%' || p_q || '%' or p.category ilike '%' || p_q || '%')))
  order by c.verified desc, c.updated_at desc
  limit least(coalesce(p_limit, 30), 60);
$function$;
CREATE OR REPLACE FUNCTION public.b2b_touch()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin new.updated_at = now(); return new; end $function$;
CREATE OR REPLACE FUNCTION public.block_user(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_user = auth.uid() then raise exception 'cannot block yourself'; end if;
  insert into public.blocks (blocker_id, blocked_id) values (auth.uid(), p_user) on conflict do nothing;
  delete from public.follows
    where (follower_id = auth.uid() and followee_id = p_user)
       or (follower_id = p_user and followee_id = auth.uid());
  delete from public.friendships
    where (requester_id = auth.uid() and addressee_id = p_user)
       or (requester_id = p_user and addressee_id = auth.uid());
end $function$;
CREATE OR REPLACE FUNCTION public.call_incoming()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((
    select jsonb_agg(t) from (
      select s.id, s.conv_id, s.caller, s.video, pp.display_name as name, pp.avatar_url as avatar
      from public.call_sessions s left join public.public_profiles pp on pp.id = s.caller
      where s.callee = auth.uid() and s.status = 'ringing' and s.created_at > now() - interval '50 seconds'
      order by s.created_at desc limit 1
    ) t), '[]'::jsonb);
$function$;
CREATE OR REPLACE FUNCTION public.call_signal_send(p_session uuid, p_kind text, p_payload text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); s public.call_sessions; other uuid; n int;
begin
  select * into s from public.call_sessions where id = p_session;
  if not found or (s.caller <> me and s.callee <> me) then raise exception 'Call မတွေ့ပါ'; end if;
  other := case when s.caller = me then s.callee else s.caller end;
  if s.status in ('ended','declined','missed') and p_kind not in ('bye','decline') then raise exception 'Call ပြီးသွားပါပြီ'; end if;
  if p_kind in ('offer') and s.caller <> me then raise exception 'ခွင့်မရှိပါ'; end if;
  if p_kind in ('answer','decline') and s.callee <> me then raise exception 'ခွင့်မရှိပါ'; end if;
  select count(*) into n from public.call_signals where session_id = p_session;
  if n > 300 then raise exception 'signal များလွန်းပါတယ်'; end if;

  insert into public.call_signals (session_id, from_user, to_user, kind, payload) values (p_session, me, other, p_kind, p_payload);

  if p_kind = 'answer' then update public.call_sessions set status = 'active' where id = p_session and status = 'ringing';
  elsif p_kind = 'decline' then update public.call_sessions set status = 'declined', ended_at = now() where id = p_session and status = 'ringing';
  elsif p_kind = 'bye' then
    update public.call_sessions set status = case when status = 'ringing' then 'missed' else 'ended' end, ended_at = now()
      where id = p_session and status in ('ringing','active');
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.call_signals_fetch(p_session uuid, p_after bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); s public.call_sessions;
begin
  select * into s from public.call_sessions where id = p_session;
  if not found or (s.caller <> me and s.callee <> me) then raise exception 'Call မတွေ့ပါ'; end if;
  return jsonb_build_object(
    'status', s.status,
    'signals', coalesce((
      select jsonb_agg(t order by t.id) from (
        select g.id, g.kind, g.payload from public.call_signals g
        where g.session_id = p_session and g.to_user = me and g.id > coalesce(p_after, 0)
        order by g.id limit 60) t), '[]'::jsonb));
end $function$;
CREATE OR REPLACE FUNCTION public.call_start(p_callee uuid, p_conv uuid, p_video boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); sid uuid; pr public.user_presence;
begin
  if me is null or p_callee is null or p_callee = me then raise exception 'ခေါ်လို့မရပါ'; end if;
  if not public.presence_visible(p_callee) then raise exception 'ဒီသူကို ခေါ်ခွင့်မရှိပါ (သူငယ်ချင်း သို့ Chat ပြောဖူးမှ ခေါ်လို့ရမယ်)'; end if;

  -- နှစ်ဖက်လုံး online ဖြစ်မှ ခေါ်လို့ရ (တစ်ဖက်သူ status ဖျောက်ထားရင် မသိနိုင်လို့ ခွင့်ပြု)
  select * into pr from public.user_presence where user_id = p_callee;
  if found and pr.show_active and (pr.last_active_at is null or pr.last_active_at < now() - interval '150 seconds') then
    raise exception 'တစ်ဖက်လူ offline ဖြစ်နေပါတယ်';
  end if;

  delete from public.call_sessions where created_at < now() - interval '1 day';
  update public.call_sessions set status = 'missed', ended_at = now()
    where caller = me and status = 'ringing' and created_at < now() - interval '60 seconds';
  update public.call_sessions set status = 'ended', ended_at = now()
    where (caller = me or callee = me) and status = 'active' and created_at < now() - interval '8 hours';
  if exists (select 1 from public.call_sessions where caller = me and status = 'ringing') then
    raise exception 'ခေါ်ဆိုနေဆဲပါ';
  end if;

  insert into public.call_sessions (conv_id, caller, callee, video) values (p_conv, me, p_callee, coalesce(p_video, true))
  returning id into sid;
  return sid;
end $function$;
CREATE OR REPLACE FUNCTION public.can_view(author uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select author = auth.uid()
    or (
      not public.is_blocked(author)
      and (
        not coalesce((select is_private from public.profiles where id = author), false)
        or exists (select 1 from public.follows where follower_id = auth.uid() and followee_id = author)
        or public.is_friend(auth.uid(), author)
      )
    )
$function$;
CREATE OR REPLACE FUNCTION public.can_view_group(gid uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from public.groups g
    where g.id = gid and (not g.is_private or public.is_member(gid))
  )
$function$;
CREATE OR REPLACE FUNCTION public.cancel_order(p_order uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update public.orders set status = 'cancelled'
    where id = p_order and buyer_id = auth.uid() and status = 'pending';
  if not found then
    raise exception 'Order ကို ပယ်ဖျက်လို့မရပါ (ဆိုင်က အတည်ပြုပြီးသားဖြစ်နိုင်ပါတယ်)';
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_auto_order_form()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_shop uuid; v_owner uuid;
begin
  begin
    select c.shop_id into v_shop from public.chat_conversations c where c.id = new.conv_id and c.scope = 'agora';
    if v_shop is null then return new; end if;
    select s.owner_id into v_owner from public.shops s where s.id = v_shop;
    if v_owner is null or new.sender_id = v_owner then return new; end if;
    if exists (select 1 from public.chat_messages m where m.conv_id = new.conv_id and m.kind = 'order_form') then return new; end if;
    insert into public.chat_messages (conv_id, sender_id, as_shop, kind, body)
    values (new.conv_id, v_owner, v_shop, 'order_form', 'ပစ္စည်း မှာယူရန် Order form');
    update public.chat_conversations
       set last_message = '[Order form]', last_message_at = now(), last_sender = v_owner where id = new.conv_id;
  exception when others then
    null;   -- Order form မပို့နိုင်လည်း ဝယ်သူရဲ့ စာပို့တာ မပျက်စေ
  end;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_auto_order_reply()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_shop uuid;
  v_owner uuid;
  v_text text;
  v_sub text;
  v_claims text;
begin
  -- ဝယ်သူပို့တဲ့ Order စာ (ဆိုင်ကနေပို့တာ မဟုတ်) ကိုပဲ
  if new.kind <> 'text' or new.as_shop is not null or new.body is null
     or new.body not like 'Order မှာယူပါပြီ%' then
    return new;
  end if;

  select c.shop_id into v_shop
    from chat_conversations c where c.id = new.conv_id and c.scope = 'agora';
  if v_shop is null then return new; end if;

  select owner_id into v_owner from shops where id = v_shop;
  if v_owner is null or v_owner = new.sender_id then return new; end if;

  select value into v_text from push_config where key = 'order_auto_reply';
  if v_text is null or length(v_text) = 0 then return new; end if;

  v_sub := current_setting('request.jwt.claim.sub', true);
  v_claims := current_setting('request.jwt.claims', true);

  -- ဆိုင်ပိုင်ရှင်အနေနဲ့ chat_send ကို ခေါ်ပေး (ရှိပြီးသား logic အတိုင်း)
  perform set_config('request.jwt.claim.sub', v_owner::text, true);
  perform set_config('request.jwt.claims',
    json_build_object('sub', v_owner, 'role', 'authenticated')::text, true);
  perform chat_send(p_conv := new.conv_id, p_kind := 'text', p_body := v_text, p_url := null, p_name := null);
  perform set_config('request.jwt.claim.sub', coalesce(v_sub, ''), true);
  perform set_config('request.jwt.claims', coalesce(v_claims, ''), true);
  return new;
exception when others then
  return new;   -- ပျက်ရင် ဝယ်သူရဲ့ စာပို့တာ မပျက်စေ
end $function$;
CREATE OR REPLACE FUNCTION public.chat_b2b_auto()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_company uuid; v_owner uuid; v_text text; v_kind text := 'text';
begin
  select c.company_id into v_company from public.chat_conversations c where c.id = new.conv_id;
  if v_company is null then return new; end if;
  select owner_id into v_owner from public.b2b_companies where id = v_company;
  if v_owner is null or new.sender_id = v_owner then return new; end if;

  if new.kind = 'rfq_request' then
    v_text := 'စျေးမေးမှုအတွက် ကျေးဇူးတင်ပါတယ်။ လက်ခံရရှိပါပြီ၊ မကြာမီ စျေးနှုန်း ပြန်လည်ပို့ပေးပါမယ်။';
  elsif new.kind = 'rfq_accept' then
    v_text := 'ယုံကြည်စွာ ရွေးချယ်ပေးတဲ့အတွက် ကျေးဇူးအများကြီးတင်ပါတယ်။ ဆက်လက်ညှိနှိုင်းကြပါစို့။';
  elsif new.kind = 'text'
        and not exists (select 1 from public.chat_messages x where x.conv_id = new.conv_id and x.kind = 'rfq_form') then
    v_kind := 'rfq_form'; v_text := '';
  else
    return new;
  end if;

  insert into public.chat_messages (conv_id, sender_id, kind, body) values (new.conv_id, v_owner, v_kind, v_text);
  update public.chat_conversations
     set last_message = case when v_kind = 'rfq_form' then 'RFQ form' else left(v_text, 60) end, last_message_at = now()
   where id = new.conv_id;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_block(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or p_user is null or p_user = auth.uid() then
    raise exception 'bad request';
  end if;
  insert into chat_blocks (blocker, blocked) values (auth.uid(), p_user) on conflict do nothing;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_block_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if exists (select 1 from chat_conversations c where c.id = new.conv_id and c.is_group) then
    return new;
  end if;
  if exists (
    select 1
    from chat_members m
    join chat_blocks b
      on (b.blocker = m.user_id and b.blocked = new.sender_id)
      or (b.blocker = new.sender_id and b.blocked = m.user_id)
    where m.conv_id = new.conv_id and m.user_id <> new.sender_id
  ) then
    raise exception 'ဒီ Chat မှာ စာမပို့နိုင်ပါ';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_blocked_list()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(blocked order by created_at desc), '[]'::jsonb)
  from chat_blocks where blocker = auth.uid();
$function$;
CREATE OR REPLACE FUNCTION public.chat_conv_info(p_conv uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  me uuid := auth.uid();
  t text; g boolean;
  ib boolean := false; bm boolean := false;
  orr timestamptz; odl timestamptz; rds jsonb;
begin
  if me is null or not exists (select 1 from chat_members where conv_id = p_conv and user_id = me) then
    raise exception 'not a member';
  end if;
  select theme, is_group into t, g from chat_conversations where id = p_conv;
  if not g then
    select exists (
      select 1 from chat_members m join chat_blocks b on b.blocker = me and b.blocked = m.user_id
      where m.conv_id = p_conv and m.user_id <> me
    ) into ib;
    select exists (
      select 1 from chat_members m join chat_blocks b on b.blocker = m.user_id and b.blocked = me
      where m.conv_id = p_conv and m.user_id <> me
    ) into bm;
  end if;
  select max(last_read_at),
         max(greatest(coalesce(last_delivered_at, 'epoch'::timestamptz), coalesce(last_read_at, 'epoch'::timestamptz)))
    into orr, odl
    from chat_members where conv_id = p_conv and user_id <> me;
  select coalesce(jsonb_agg(last_read_at), '[]'::jsonb) into rds
    from chat_members where conv_id = p_conv and user_id <> me;
  return jsonb_build_object(
    'theme', t, 'i_blocked', ib, 'blocked_me', bm,
    'other_read_at', orr, 'other_delivered_at', odl, 'reads', rds, 'is_group', g
  );
end $function$;
CREATE OR REPLACE FUNCTION public.chat_delete(p_msg uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m record;
begin
  select * into m from public.chat_messages where id = p_msg;
  if m.id is null or m.sender_id <> auth.uid() then
    raise exception 'ဒီစာကို ဖျက်ခွင့်မရှိပါ';
  end if;
  update public.chat_messages
     set deleted = true, body = null, url = null, file_name = null, updated_at = now()
   where id = p_msg;
  if (select x.id from public.chat_messages x where x.conv_id = m.conv_id order by x.created_at desc limit 1) = p_msg then
    update public.chat_conversations set last_message = '[ဖျက်ပြီး]' where id = m.conv_id;
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_edit(p_msg uuid, p_body text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m record; b text := trim(coalesce(p_body, ''));
begin
  select * into m from public.chat_messages where id = p_msg;
  if m.id is null or m.sender_id <> auth.uid() or m.kind <> 'text' or m.deleted then
    raise exception 'ဒီစာကို ပြင်ခွင့်မရှိပါ';
  end if;
  if length(b) = 0 then raise exception 'စာအလွတ် မဖြစ်ရပါ'; end if;
  if length(b) > 6000 then raise exception 'စာ အရှည်လွန်းပါတယ်'; end if;
  update public.chat_messages set body = b, edited = true, updated_at = now() where id = p_msg;
  if (select x.id from public.chat_messages x where x.conv_id = m.conv_id order by x.created_at desc limit 1) = p_msg then
    update public.chat_conversations set last_message = left(b, 80) where id = m.conv_id;
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_add(p_conv uuid, p_users uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); u uuid; names text := ''; n int := 0; total int;
begin
  if not public.chat_is_member(p_conv) then raise exception 'ဒီ Group ထဲမှာ မပါပါ'; end if;
  if not exists (select 1 from public.chat_conversations c where c.id = p_conv and c.is_group) then raise exception 'Group မဟုတ်ပါ'; end if;
  select count(*) into total from public.chat_members where conv_id = p_conv;
  foreach u in array coalesce(p_users, '{}'::uuid[]) loop
    exit when total + n >= 100;
    if u is not null and exists (select 1 from public.profiles where id = u)
       and not exists (select 1 from public.chat_members m where m.conv_id = p_conv and m.user_id = u)
       and not exists (select 1 from public.chat_blocks b where (b.blocker = me and b.blocked = u) or (b.blocker = u and b.blocked = me)) then
      insert into public.chat_members (conv_id, user_id, role) values (p_conv, u, 'member');
      n := n + 1;
      if n <= 3 then names := names || case when names = '' then '' else ', ' end || public._chat_name(u); end if;
    end if;
  end loop;
  if n = 0 then raise exception 'ထည့်လို့ရတဲ့သူ မရှိပါ (ပါပြီးသား သို့ Block ထားတာ ဖြစ်နိုင်)'; end if;
  perform public._chat_sys(p_conv, public._chat_name(me) || ' က ' || names || (case when n > 3 then ' နဲ့ အခြား ' || (n - 3) || ' ယောက်' else '' end) || ' ကို ထည့်လိုက်ပါတယ်');
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_cancel_request(p_conv uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.chat_join_requests where conv_id = p_conv and user_id = auth.uid();
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_create(p_title text, p_members uuid[])
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); cid uuid; u uuid; n int := 0; t text := left(trim(coalesce(p_title, '')), 60);
begin
  if me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if p_members is null or coalesce(array_length(p_members, 1), 0) = 0 then raise exception 'အဖွဲ့ဝင် အနည်းဆုံး ၁ ယောက် ရွေးပါ'; end if;
  if array_length(p_members, 1) > 99 then raise exception 'အဖွဲ့ဝင် ၉၉ ယောက်ထက် မထည့်နိုင်ပါ'; end if;
  if t = '' then
    select string_agg(public._chat_name(x), ', ') into t from (select distinct x from unnest(p_members) x limit 3) q;
    t := left(coalesce(nullif(t, ''), 'Group'), 60);
  end if;
  insert into public.chat_conversations (scope, is_group, title, created_by) values ('main', true, t, me) returning id into cid;
  insert into public.chat_members (conv_id, user_id, role) values (cid, me, 'admin');
  foreach u in array p_members loop
    if u is not null and u <> me
       and exists (select 1 from public.profiles where id = u)
       and not exists (select 1 from public.chat_blocks b where (b.blocker = me and b.blocked = u) or (b.blocker = u and b.blocked = me))
       and not exists (select 1 from public.chat_members m where m.conv_id = cid and m.user_id = u) then
      insert into public.chat_members (conv_id, user_id, role) values (cid, u, 'member');
      n := n + 1;
    end if;
  end loop;
  if n = 0 then
    delete from public.chat_members where conv_id = cid;
    delete from public.chat_conversations where id = cid;
    raise exception 'ထည့်လို့ရတဲ့ အဖွဲ့ဝင် မရှိပါ';
  end if;
  perform public._chat_sys(cid, public._chat_name(me) || ' က Group ကို ဆောက်လိုက်ပါတယ်');
  return cid;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_decide(p_conv uuid, p_user uuid, p_approve boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public._chat_group_admin(p_conv) then raise exception 'Admin ပဲ လုပ်နိုင်ပါတယ်'; end if;
  if not exists (select 1 from public.chat_join_requests where conv_id = p_conv and user_id = p_user) then
    return;
  end if;
  if p_approve then
    if (select count(*) from public.chat_members where conv_id = p_conv) >= 100 then
      raise exception 'အဖွဲ့ဝင် ၁၀၀ ပြည့်နေပါပြီ';
    end if;
    insert into public.chat_members (conv_id, user_id, role) values (p_conv, p_user, 'member') on conflict do nothing;
    delete from public.chat_join_requests where conv_id = p_conv and user_id = p_user;
    perform public._chat_sys(p_conv, public._chat_name(auth.uid()) || ' က ' || public._chat_name(p_user) || ' ကို လက်ခံလိုက်ပါတယ်');
    perform public._chat_notify(p_conv, p_user, 'approved', 'ဝင်ခွင့် လက်ခံလိုက်ပါပြီ');
  else
    delete from public.chat_join_requests where conv_id = p_conv and user_id = p_user;
    perform public._chat_notify(p_conv, p_user, 'declined', 'ဝင်ခွင့်ကို ငြင်းလိုက်ပါတယ်');
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_info(p_conv uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record;
begin
  if not public.chat_is_member(p_conv) then raise exception 'not a member'; end if;
  select cc.title, cc.avatar_url, cc.discoverable into c from public.chat_conversations cc where cc.id = p_conv;
  return jsonb_build_object(
    'title', coalesce(c.title, 'Group'), 'avatar', coalesce(c.avatar_url, ''),
    'discoverable', coalesce(c.discoverable, true),
    'requests', case when public._chat_group_admin(p_conv)
                     then (select count(*) from public.chat_join_requests r where r.conv_id = p_conv) else 0 end,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object(
               'user_id', m.user_id,
               'name', coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user'),
               'username', coalesce(p.username, ''),
               'avatar', coalesce(p.avatar_url, ''),
               'role', m.role) order by (m.role = 'admin') desc, m.joined_at)
        from public.chat_members m left join public.public_profiles p on p.id = m.user_id
       where m.conv_id = p_conv), '[]'::jsonb)
  );
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_leave(p_conv uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); nxt uuid;
begin
  if not public.chat_is_member(p_conv) then return; end if;
  perform public._chat_sys(p_conv, public._chat_name(me) || ' က Group က ထွက်သွားပါပြီ');
  delete from public.chat_members where conv_id = p_conv and user_id = me;
  if not exists (select 1 from public.chat_members where conv_id = p_conv and role = 'admin') then
    select m.user_id into nxt from public.chat_members m where m.conv_id = p_conv order by m.joined_at limit 1;
    if nxt is not null then update public.chat_members set role = 'admin' where conv_id = p_conv and user_id = nxt; end if;
  end if;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_remove(p_conv uuid, p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public._chat_group_admin(p_conv) then raise exception 'Admin ပဲ ဖယ်နိုင်ပါတယ်'; end if;
  if p_user = auth.uid() then raise exception 'ကိုယ့်ကိုယ်ကို ဖယ်မရပါ၊ Group က ထွက်ပါ'; end if;
  if not exists (select 1 from public.chat_members where conv_id = p_conv and user_id = p_user) then raise exception 'အဖွဲ့ဝင် မဟုတ်ပါ'; end if;
  perform public._chat_sys(p_conv, public._chat_name(auth.uid()) || ' က ' || public._chat_name(p_user) || ' ကို ဖယ်လိုက်ပါတယ်');
  delete from public.chat_members where conv_id = p_conv and user_id = p_user;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_rename(p_conv uuid, p_title text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare t text := left(trim(coalesce(p_title, '')), 60);
begin
  if not public.chat_is_member(p_conv) then raise exception 'ဒီ Group ထဲမှာ မပါပါ'; end if;
  if length(t) = 0 then raise exception 'Group နာမည် ထည့်ပါ'; end if;
  update public.chat_conversations set title = t where id = p_conv and is_group;
  perform public._chat_sys(p_conv, public._chat_name(auth.uid()) || ' က Group နာမည်ကို "' || t || '" လို့ ပြောင်းလိုက်ပါတယ်');
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_request_join(p_conv uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare me uuid := auth.uid(); a record;
begin
  if me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if not exists (select 1 from public.chat_conversations c where c.id = p_conv and c.is_group and c.discoverable) then
    raise exception 'ဒီ Group ကို ဝင်ခွင့်တောင်း၍ မရပါ';
  end if;
  if exists (select 1 from public.chat_members m where m.conv_id = p_conv and m.user_id = me) then
    raise exception 'ဒီ Group မှာ ပါပြီးသားပါ';
  end if;
  insert into public.chat_join_requests (conv_id, user_id) values (p_conv, me) on conflict do nothing;
  for a in select m.user_id from public.chat_members m where m.conv_id = p_conv and m.role = 'admin' loop
    perform public._chat_notify(p_conv, a.user_id, 'request', public._chat_name(me) || ' က ဝင်ခွင့် တောင်းထားပါတယ်');
  end loop;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_requests(p_conv uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public._chat_group_admin(p_conv) then raise exception 'Admin ပဲ ကြည့်နိုင်ပါတယ်'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'user_id', r.user_id,
             'name', coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user'),
             'username', coalesce(p.username, ''),
             'avatar', coalesce(p.avatar_url, '')) order by r.created_at)
      from public.chat_join_requests r left join public.public_profiles p on p.id = r.user_id
     where r.conv_id = p_conv), '[]'::jsonb);
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_search(p_q text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare q text := lower(trim(coalesce(p_q, ''))); me uuid := auth.uid(); res jsonb;
begin
  if me is null or length(q) < 2 then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
           'conv_id', c.id, 'title', coalesce(c.title, 'Group'), 'avatar', coalesce(c.avatar_url, ''),
           'member_count', (select count(*) from public.chat_members m where m.conv_id = c.id),
           'is_member', exists (select 1 from public.chat_members m where m.conv_id = c.id and m.user_id = me),
           'requested', exists (select 1 from public.chat_join_requests r where r.conv_id = c.id and r.user_id = me)
         ) order by c.created_at desc), '[]'::jsonb)
    into res
    from (select c0.* from public.chat_conversations c0
           where c0.is_group and position(q in lower(coalesce(c0.title, ''))) > 0
             and (c0.discoverable or exists (select 1 from public.chat_members m where m.conv_id = c0.id and m.user_id = me))
           order by c0.created_at desc limit 15) c;
  return res;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_set_admin(p_conv uuid, p_user uuid, p_admin boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public._chat_group_admin(p_conv) then raise exception 'Admin ပဲ ပေးနိုင်ပါတယ်'; end if;
  if not p_admin and (select count(*) from public.chat_members where conv_id = p_conv and role = 'admin') <= 1
     and exists (select 1 from public.chat_members where conv_id = p_conv and user_id = p_user and role = 'admin') then
    raise exception 'Admin အနည်းဆုံး ၁ ယောက် ရှိရမယ်';
  end if;
  update public.chat_members set role = case when p_admin then 'admin' else 'member' end
   where conv_id = p_conv and user_id = p_user;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_group_set_discoverable(p_conv uuid, p_on boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public._chat_group_admin(p_conv) then raise exception 'Admin ပဲ ပြောင်းနိုင်ပါတယ်'; end if;
  update public.chat_conversations set discoverable = coalesce(p_on, true) where id = p_conv and is_group;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_is_member(p_conv uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.chat_members m where m.conv_id = p_conv and m.user_id = auth.uid())
$function$;
CREATE OR REPLACE FUNCTION public.chat_list(p_scope text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_out jsonb := '[]'::jsonb; r record; v_title text; v_avatar text; v_other uuid;
        v_unread int; v_owner uuid; v_shopname text; v_shopavatar text;
        v_cowner uuid; v_cname text; v_clogo text; v_count int;
begin
  for r in
    select c.* from public.chat_conversations c
     where c.scope = p_scope and public.chat_is_member(c.id)
     order by coalesce(c.last_message_at, c.created_at) desc limit 100
  loop
    select m.user_id into v_other from public.chat_members m where m.conv_id = r.id and m.user_id <> v_me limit 1;
    v_title := ''; v_avatar := ''; v_owner := null; v_cowner := null; v_count := 0;
    if r.is_group then
      v_title := coalesce(nullif(r.title, ''), 'Group');
      v_avatar := coalesce(r.avatar_url, '');
      select count(*) into v_count from public.chat_members m where m.conv_id = r.id;
      v_other := null;
    else
      if r.shop_id is not null then
        select s.owner_id, s.name, s.avatar_url into v_owner, v_shopname, v_shopavatar from public.shops s where s.id = r.shop_id;
      end if;
      if r.company_id is not null then
        select b.owner_id, b.name, coalesce(b.logo_url, '') into v_cowner, v_cname, v_clogo from public.b2b_companies b where b.id = r.company_id;
      end if;
      if r.company_id is not null and v_cowner is distinct from v_me then
        v_title := coalesce(v_cname, 'Company'); v_avatar := coalesce(v_clogo, '');
      elsif r.shop_id is not null and v_owner is distinct from v_me then
        v_title := coalesce(v_shopname, 'ဆိုင်'); v_avatar := coalesce(v_shopavatar, '');
      else
        select coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user'), coalesce(p.avatar_url, '')
          into v_title, v_avatar from public.public_profiles p where p.id = v_other;
      end if;
    end if;
    select count(*) into v_unread from public.chat_messages x
     where x.conv_id = r.id and x.sender_id <> v_me
       and x.created_at > (select m.last_read_at from public.chat_members m where m.conv_id = r.id and m.user_id = v_me);
    v_out := v_out || jsonb_build_object(
      'conv_id', r.id, 'title', coalesce(v_title, ''), 'avatar', coalesce(v_avatar, ''),
      'last_message', coalesce(r.last_message, ''), 'last_at', coalesce(r.last_message_at, r.created_at),
      'unread', v_unread, 'shop_id', r.shop_id, 'other_user', v_other,
      'with_shop', (r.shop_id is not null and v_owner is distinct from v_me),
      'company_id', r.company_id,
      'b2b_owner', (r.company_id is not null and v_cowner = v_me),
      'with_company', (r.company_id is not null and v_cowner is distinct from v_me),
      'is_group', r.is_group, 'member_count', v_count
    );
  end loop;
  return v_out;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_mark_delivered()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then return; end if;
  update chat_members set last_delivered_at = now() where user_id = auth.uid();
end $function$;
CREATE OR REPLACE FUNCTION public.chat_mark_read(p_conv uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  update public.chat_members set last_read_at = now() where conv_id = p_conv and user_id = auth.uid()
$function$;
CREATE OR REPLACE FUNCTION public.chat_members_clear_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.chat_join_requests where conv_id = new.conv_id and user_id = new.user_id;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_messages_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.kind = 'call' then
    if new.url is null or new.url !~ '^https://meet\.jit\.si/oyez-[A-Za-z0-9]{8,64}(#[A-Za-z0-9=&._-]{0,80})?$' then
      raise exception 'Call link မမှန်ပါ';
    end if;
  elsif new.kind in ('image', 'file') then
    if new.url is null or length(new.url) > 300 or new.url ~ '\.\.' or new.url ~ '[[:cntrl:]\\]' then
      raise exception 'file path မှားနေပါတယ်';
    end if;
  else
    new.url := null;   -- စာ/Order/RFQ စတာတွေမှာ url မလို (အလွဲသုံးစားမှု မရအောင်)
  end if;
  if new.file_name is not null then
    new.file_name := left(regexp_replace(regexp_replace(new.file_name, '^.*[/\\]', ''), '[[:cntrl:]"*:<>?|]', '_', 'g'), 120);
    if btrim(new.file_name) = '' then new.file_name := null; end if;
  end if;
  if new.body is not null and length(new.body) > 6000 then
    raise exception 'စာ အရှည်လွန်းပါတယ်';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_path_member(p_name text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_conv uuid;
begin
  begin
    v_conv := split_part(p_name, '/', 1)::uuid;
  exception when others then
    return false;
  end;
  return public.chat_is_member(v_conv);
end $function$;
CREATE OR REPLACE FUNCTION public.chat_push_notify()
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
    body := jsonb_build_object('record', jsonb_build_object(
      'id', new.id, 'conv_id', new.conv_id, 'sender_id', new.sender_id, 'kind', new.kind))
  );
  return new;
exception when others then
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_restrict_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if is_user_restricted(new.sender_id, array['search_only', 'suspended', 'banned']) then
    raise exception 'ဒီအကောင့်ကို ကန့်သတ်ထားပါတယ်';
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_send(p_conv uuid, p_kind text, p_body text, p_url text, p_name text, p_theme text DEFAULT NULL::text, p_reply uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_shop uuid; v_as uuid; v_id uuid; v_preview text; v_grp boolean;
        v_theme text; v_rs text; v_rsender text; r record;
begin
  if not public.chat_is_member(p_conv) then raise exception 'ဒီ chat ထဲမှာ မပါပါ'; end if;
  if p_kind not in ('text', 'image', 'file', 'call', 'order_offer') then raise exception 'kind မှားနေပါတယ်'; end if;
  if p_kind = 'text' and length(trim(coalesce(p_body, ''))) = 0 then raise exception 'စာအလွတ် မပို့နိုင်ပါ'; end if;
  if p_kind in ('image', 'file') and (p_url is null or split_part(p_url, '/', 1) <> p_conv::text) then
    raise exception 'file path မှားနေပါတယ်';
  end if;
  if p_kind = 'order_offer' then
    if not exists (select 1 from public.shops s where s.owner_id = v_me) then
      raise exception 'ဆိုင်ရှင်ပဲ Order form ပို့နိုင်ပါတယ်';
    end if;
    if p_body is null or p_body !~ '^\s*\{' then raise exception 'Order form မှားနေပါတယ်'; end if;
  end if;
  select c.shop_id, c.is_group into v_shop, v_grp from public.chat_conversations c where c.id = p_conv;
  if v_shop is not null and exists (select 1 from public.shops s where s.id = v_shop and s.owner_id = v_me) then
    v_as := v_shop;
  end if;
  v_theme := case when p_kind = 'text' and p_theme ~ '^[a-z_]{2,30}$' then p_theme else null end;
  if p_reply is not null then
    select m.id, m.sender_id, m.as_shop, m.kind, m.body, m.file_name into r
      from public.chat_messages m where m.id = p_reply and m.conv_id = p_conv and not m.deleted;
    if r.id is not null then
      v_rs := case r.kind
                when 'text' then left(coalesce(r.body, ''), 100)
                when 'image' then '[ပုံ]'
                when 'file' then '[File] ' || coalesce(r.file_name, '')
                when 'call' then '[Call]'
                else '[Message]' end;
      if r.as_shop is not null then
        select s.name into v_rsender from public.shops s where s.id = r.as_shop;
      end if;
      if v_rsender is null then
        select coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user') into v_rsender
          from public.public_profiles p where p.id = r.sender_id;
      end if;
    else
      p_reply := null;
    end if;
  end if;
  insert into public.chat_messages (conv_id, sender_id, as_shop, kind, body, url, file_name,
                                    bubble_theme, reply_to, reply_snippet, reply_sender)
  values (p_conv, v_me, v_as, p_kind, nullif(trim(coalesce(p_body, '')), ''), p_url, p_name,
          v_theme, p_reply, v_rs, v_rsender)
  returning id into v_id;
  v_preview := case p_kind
    when 'image' then '[ပုံ]'
    when 'file' then '[File] ' || coalesce(p_name, '')
    when 'call' then '[Call]'
    when 'order_offer' then '[Order form]'
    else left(trim(p_body), 80) end;
  if v_grp then
    v_preview := left(coalesce((select coalesce(nullif(p.display_name, ''), p.username, 'Oyez! user')
                                  from public.public_profiles p where p.id = v_me), 'Oyez! user'), 18) || ': ' || v_preview;
  end if;
  update public.chat_conversations set last_message_at = now(), last_message = v_preview, last_sender = v_me where id = p_conv;
  update public.chat_members set last_read_at = now() where conv_id = p_conv and user_id = v_me;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_send_b2b(p_conv uuid, p_kind text, p_body text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_company uuid; v_owner uuid; v_prev text;
begin
  if v_me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if p_kind not in ('rfq_request', 'rfq_quote', 'rfq_accept') then raise exception 'kind မှားနေပါတယ်'; end if;
  if not public.chat_is_member(p_conv) then raise exception 'ဒီ chat ထဲမှာ မပါပါ'; end if;
  select c.company_id into v_company from public.chat_conversations c where c.id = p_conv;
  if v_company is null then raise exception 'B2B chat မဟုတ်ပါ'; end if;
  select owner_id into v_owner from public.b2b_companies where id = v_company;
  if p_kind = 'rfq_quote' and v_me <> v_owner then raise exception 'Company ပိုင်ရှင်သာ Quote ပို့နိုင်ပါတယ်'; end if;
  if p_kind in ('rfq_request', 'rfq_accept') and v_me = v_owner then raise exception 'ဝယ်သူသာ ပို့နိုင်ပါတယ်'; end if;
  v_prev := case p_kind when 'rfq_request' then 'RFQ ပို့ထားသည်' when 'rfq_quote' then 'Quote ပို့ထားသည်' else 'Quote လက်ခံသည်' end;
  insert into public.chat_messages (conv_id, sender_id, kind, body) values (p_conv, v_me, p_kind, coalesce(p_body, ''));
  update public.chat_conversations set last_message = v_prev, last_message_at = now() where id = p_conv;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_set_theme(p_conv uuid, p_theme text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (
    select 1 from chat_members where conv_id = p_conv and user_id = auth.uid()
  ) then
    raise exception 'not a member';
  end if;
  if p_theme is not null and p_theme <> ''
     and p_theme not in ('blue','rose','mint','sunset','lavender','night') then
    raise exception 'bad theme';
  end if;
  update chat_conversations set theme = nullif(p_theme, '') where id = p_conv;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_start_company(p_company uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_owner uuid; v_id uuid;
begin
  if v_me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  select owner_id into v_owner from public.b2b_companies where id = p_company and (verified or owner_id = v_me);
  if v_owner is null then raise exception 'Company မတွေ့ပါ'; end if;
  if v_owner = v_me then raise exception 'ကိုယ့် Company ကို chat မလုပ်နိုင်ပါ'; end if;
  select c.id into v_id from public.chat_conversations c
   where c.scope = 'agora' and c.company_id = p_company
     and exists (select 1 from public.chat_members m where m.conv_id = c.id and m.user_id = v_me)
   limit 1;
  if v_id is null then
    insert into public.chat_conversations (scope, company_id) values ('agora', p_company) returning id into v_id;
    insert into public.chat_members (conv_id, user_id) values (v_id, v_me), (v_id, v_owner);
  end if;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_start_direct(p_scope text, p_other uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_id uuid;
begin
  if v_me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if p_other is null or p_other = v_me then raise exception 'ကိုယ့်ကိုယ်ကို chat မလုပ်နိုင်ပါ'; end if;
  if p_scope not in ('main', 'agora') then raise exception 'scope မှားနေပါတယ်'; end if;
  if not exists (select 1 from public.profiles where id = p_other) then raise exception 'အသုံးပြုသူ မတွေ့ပါ'; end if;
  select c.id into v_id from public.chat_conversations c
   where c.scope = p_scope and c.shop_id is null and c.company_id is null and not c.is_group
     and exists (select 1 from public.chat_members a where a.conv_id = c.id and a.user_id = v_me)
     and exists (select 1 from public.chat_members b where b.conv_id = c.id and b.user_id = p_other)
   limit 1;
  if v_id is null then
    insert into public.chat_conversations (scope) values (p_scope) returning id into v_id;
    insert into public.chat_members (conv_id, user_id) values (v_id, v_me), (v_id, p_other);
  end if;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_start_shop(p_shop uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_owner uuid; v_id uuid;
begin
  if v_me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  select owner_id into v_owner from public.shops where id = p_shop and (verified or owner_id = v_me);
  if v_owner is null then raise exception 'ဆိုင် မတွေ့ပါ'; end if;
  if v_owner = v_me then raise exception 'ကိုယ့်ဆိုင်ကို chat မလုပ်နိုင်ပါ'; end if;
  select c.id into v_id from public.chat_conversations c
   where c.scope = 'agora' and c.shop_id = p_shop
     and exists (select 1 from public.chat_members m where m.conv_id = c.id and m.user_id = v_me)
   limit 1;
  if v_id is null then
    insert into public.chat_conversations (scope, shop_id) values ('agora', p_shop) returning id into v_id;
    insert into public.chat_members (conv_id, user_id) values (v_id, v_me), (v_id, v_owner);
  end if;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_start_with_buyer(p_shop uuid, p_buyer uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_me uuid := auth.uid(); v_id uuid;
begin
  if v_me is null then raise exception 'login ဝင်ထားဖို့ လိုပါတယ်'; end if;
  if not exists (select 1 from public.shops s where s.id = p_shop and s.owner_id = v_me) then
    raise exception 'ကိုယ့်ဆိုင်အတွက်ပဲ လုပ်နိုင်ပါတယ်';
  end if;
  if p_buyer is null or p_buyer = v_me then raise exception 'ဝယ်သူ မှားနေပါတယ်'; end if;
  if not exists (select 1 from public.orders o where o.shop_id = p_shop and o.buyer_id = p_buyer) then
    raise exception 'ဒီဝယ်သူက သင့်ဆိုင်မှာ Order မမှာဖူးပါ';
  end if;
  select c.id into v_id from public.chat_conversations c
   where c.scope = 'agora' and c.shop_id = p_shop
     and exists (select 1 from public.chat_members m where m.conv_id = c.id and m.user_id = p_buyer)
   limit 1;
  if v_id is null then
    insert into public.chat_conversations (scope, shop_id) values ('agora', p_shop) returning id into v_id;
    insert into public.chat_members (conv_id, user_id) values (v_id, v_me), (v_id, p_buyer);
  end if;
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.chat_typing(p_conv uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null or not exists (
    select 1 from chat_members where conv_id = p_conv and user_id = auth.uid()
  ) then
    return;
  end if;
  insert into chat_typing (conv_id, user_id, updated_at) values (p_conv, auth.uid(), now())
  on conflict (conv_id, user_id) do update set updated_at = now();
end $function$;
CREATE OR REPLACE FUNCTION public.chat_typing_state(p_conv uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from chat_members m where m.conv_id = p_conv and m.user_id = auth.uid())
     and exists (select 1 from chat_typing t
                 where t.conv_id = p_conv and t.user_id <> auth.uid()
                   and t.updated_at > now() - interval '5 seconds');
$function$;
CREATE OR REPLACE FUNCTION public.chat_typing_stop(p_conv uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from chat_typing where conv_id = p_conv and user_id = auth.uid();
end $function$;
CREATE OR REPLACE FUNCTION public.chat_unblock(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then raise exception 'bad request'; end if;
  delete from chat_blocks where blocker = auth.uid() and blocked = p_user;
end $function$;
CREATE OR REPLACE FUNCTION public.classify_topics(txt text)
 RETURNS text[]
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
declare
  t text := lower(coalesce(txt, ''));
  res text[] := '{}';
begin
  -- ၁၂ မျိုး (Interests)
  if t ~ 'သတင်း|news|breaking|ကြေညာ|ထုတ်ပြန်|အစိုးရ|ရွေးကောက်ပွဲ' then res := array_append(res, 'news'::text); end if;
  if t ~ 'ဘောလုံး|football|soccer|အားကစား|sport|ပြိုင်ပွဲ|ကစားသမား|tennis' then res := array_append(res, 'sports'::text); end if;
  if t ~ '\yai\y|အေအိုင်|နည်းပညာ|\ytech\y|ဆော့ဖ်ဝဲ|software|\yapp\y|ဖုန်း|phone|ကွန်ပျူတာ|computer|အင်တာနက်|internet|\ycode\y|robot' then res := array_append(res, 'tech'::text); end if;
  if t ~ 'စားသောက်|ဟင်း|ဆိုင်|ကော်ဖီ|လက်ဖက်ရည်|\yfood\y|recipe|ချက်ပြုတ်|မုန့်|ထမင်း|နံနက်စာ|ညစာ|အရသာ' then res := array_append(res, 'food'::text); end if;
  if t ~ 'ခရီး|travel|\ytrip\y|ကမ်းခြေ|ပင်လယ်|ဟိုတယ်|hotel|လေယာဉ်|ရှုခင်း' then res := array_append(res, 'travel'::text); end if;
  if t ~ 'ကျန်းမာ|health|ဆေး|ရောဂါ|ဆရာဝန်|ဆေးရုံ|exercise|လေ့ကျင့်ခန်း|covid' then res := array_append(res, 'health'::text); end if;
  if t ~ 'ရုပ်ရှင်|ဇာတ်ကား|movie|film|သီချင်း|music|အဆိုတော်|ဂီတ|ဟာသ|ဖျော်ဖြေ|ကဗျာ|netflix|youtube' then res := array_append(res, 'entertainment'::text); end if;
  if t ~ 'ကျောင်း|ပညာ|သင်ခန်းစာ|education|သင်တန်း|စာမေးပွဲ|ကျောင်းသား|ဆရာ|course|study|ဘွဲ့|တက္ကသိုလ်' then res := array_append(res, 'education'::text); end if;
  if t ~ 'ဈေး|ရောင်းချ|ရောင်းမယ်|ဘဏ်|business|\ysme\y|ရင်းနှီး|အလုပ်အကိုင်|ဒေါ်လာ|ရွှေ|ကုန်သွယ်|ဖောက်သည်|အရောင်း|\yprice\y|\yshop\y|ကုမ္ပဏီ' then res := array_append(res, 'business'::text); end if;
  if t ~ 'ဘုရား|ကျောင်းတိုက်|ဆွမ်း|ဝတ်ပြု|ဘာသာ|church|mosque|ဒါန|ရဟန်း|ဆရာတော်|ကထိန်|သီလ|ဓမ္မ|ပရိတ်|မေတ္တာ' then res := array_append(res, 'religion'::text); end if;
  if t ~ 'မိသားစု|family|ကလေး|သားသမီး|မွေးနေ့|birthday|လက်ထပ်|ချစ်သူ|ဖခင်|မိခင်|အမေ|အဖေ|မောင်နှမ်|အမှတ်တရ' then res := array_append(res, 'family'::text); end if;
  if t ~ 'သဘာဝ|ပန်း|သစ်ပင်|ဥယျာဉ်|တောတောင်|nature|garden|မိုးရွာ|ရာသီဥတု|weather|ငှက်|တိရစ္ဆာန်|နေဝင်|နေထွက်|ငှက်ပျော|သစ်သီး|စိုက်ပျိုး|လယ်' then res := array_append(res, 'nature'::text); end if;

  -- Others ၈ မျိုး (၁၂ မျိုးမှာမပါတဲ့ အသုံးဝင်ပေမယ့် လူတွေသိပ်မသိတဲ့ အကြောင်းအရာများ)
  if t ~ 'ဥပဒေ|တရားရုံး|တရားစီရင်|အခွင့်အရေး|\ylaw\y|\ylegal\y|ရှေ့နေ|စာချုပ်|အမှုအခင်း' then res := array_append(res, 'law'::text); end if;
  if t ~ 'သမိုင်း|ရာဇဝင်|ရှေးဟောင်း|\yhistory\y|ဘုရင်|ရှေးခေတ်|ပုဂံ|ကျောက်စာ' then res := array_append(res, 'history'::text); end if;
  if t ~ 'သိပ္ပံ|\yscience\y|စမ်းသပ်ချက်|ဓာတ်ခွဲ|အာကာသ|\yspace\y|\yphysics\y|ဓာတုဗေဒ|သုတေသန' then res := array_append(res, 'science'::text); end if;
  if t ~ 'လက်မှု|\ydiy\y|handmade|ရက်ကန်း|ပန်းပု|ပန်းချီ|ပြုပြင်ရေး|\ycraft\y|ပုံဆွဲ|အနုပညာ' then res := array_append(res, 'craft'::text); end if;
  if t ~ 'စိတ်ပညာ|psychology|စိတ်ဖိစီး|စိတ်ဓာတ်|motivation|mindset|ကိုယ်ပိုင်ဖွံ့ဖြိုး|ကိုယ်ရည်ကိုယ်သွေး|အတွေးအမြင်' then res := array_append(res, 'psychology'::text); end if;
  if t ~ 'ငွေကြေး|ချွေတာ|စုငွေ|အကြွေး|အခွန်|\yfinance\y|\ysaving\y|\ybudget\y|ဘဏ္ဍာရေး|အာမခံ|အတိုးနှုန်း|crypto' then res := array_append(res, 'finance'::text); end if;
  if t ~ 'စာပေ|ဝတ္ထု|စာအုပ်|စာရေးဆရာ|literature|\ybook\y|\ynovel\y|ဘာသာစကား|စကားလုံး|ဆောင်းပါး|အဘိဓာန်' then res := array_append(res, 'literature'::text); end if;
  if t ~ 'စေတနာ့ဝန်ထမ်း|volunteer|လှူဒါန်း|အလှူ|\ydonat|charity|လူမှုကူညီ|ရန်ပုံငွေ' then res := array_append(res, 'volunteer'::text); end if;

  return res;
end $function$;
CREATE OR REPLACE FUNCTION public.clear_unfollow_log()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.relationship_log
   where user_id = new.follower_id and other_id = new.followee_id and kind = 'unfollowed';
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.clear_unfriend_log()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status = 'accepted' then
    delete from public.relationship_log
     where kind = 'unfriended'
       and ((user_id = new.requester_id and other_id = new.addressee_id)
         or (user_id = new.addressee_id and other_id = new.requester_id));
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.confirm_shop_verified(p_shop uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
declare last_in timestamptz;
begin
  if not exists (select 1 from public.shops where id = p_shop and owner_id = auth.uid()) then
    raise exception 'ဒီ Shops page က သင့်ဟာ မဟုတ်ပါ';
  end if;
  select last_sign_in_at into last_in from auth.users where id = auth.uid();
  if last_in is null or last_in < now() - interval '3 minutes' then
    raise exception 'Email ကုဒ် အတည်ပြုချက် မရှိသေးပါ (သို့) အချိန်ကုန်သွားပါပြီ၊ ကုဒ်ပြန်ယူပါ';
  end if;
  update public.shops set verified = true, verified_at = now() where id = p_shop;
end $function$;
CREATE OR REPLACE FUNCTION public.create_agora_group(p_name text, p_description text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_shop uuid;
  v_id uuid;
  v_name text := trim(coalesce(p_name, ''));
begin
  if auth.uid() is null then raise exception 'login မဝင်ရသေးပါ'; end if;
  select id into v_shop from public.shops where owner_id = auth.uid();
  if v_shop is null then
    raise exception 'ဆိုင်ပိုင်ရှင်များသာ Agora Group ဆောက်နိုင်ပါတယ်';
  end if;
  if length(v_name) < 2 or length(v_name) > 60 then
    raise exception 'Group နာမည် စာလုံး ၂ မှ ၆၀ အတွင်းထည့်ပါ';
  end if;
  insert into public.groups (name, description, owner_id, is_private, feed_type, shop_id)
  values (v_name, nullif(trim(coalesce(p_description, '')), ''), auth.uid(), false, 'shops', v_shop)
  returning id into v_id;     -- add_group_owner trigger adds the owner as member
  return v_id;
end $function$;
CREATE OR REPLACE FUNCTION public.get_post_media_reactions(p_post uuid)
 RETURNS TABLE(idx integer, calm bigint, happy bigint, sad bigint, mine text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
    select r.image_idx,
           count(*) filter (where r.kind = 'calm'),
           count(*) filter (where r.kind = 'happy'),
           count(*) filter (where r.kind = 'sad'),
           max(r.kind) filter (where r.user_id = auth.uid())
    from public.post_media_reactions r
    where r.post_id = p_post
    group by r.image_idx
    order by r.image_idx;
$function$;
CREATE OR REPLACE FUNCTION public.group_about(p_group uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  g jsonb;
  me uuid := auth.uid();
  priv boolean;
  ok boolean;
  total int;
  wk int;
  today int;
  staff jsonb;
  recent jsonb;
begin
  select to_jsonb(x) into g from public.groups x where x.id = p_group;
  if g is null then raise exception 'Group မတွေ့ပါ'; end if;
  priv := coalesce((g->>'is_private')::boolean, false);
  ok := exists (select 1 from public.group_members m
                where m.group_id = p_group and m.user_id = me and m.status = 'active');

  select count(*) into total from public.group_members m where m.group_id = p_group and m.status = 'active';
  select count(*) into wk from public.group_members m
    where m.group_id = p_group and m.status = 'active' and m.created_at >= now() - interval '7 days';

  if priv and not ok then
    return jsonb_build_object('created_at', g->>'created_at', 'is_private', true, 'members', total,
                              'new_week', wk, 'visible', false);
  end if;

  select count(*) into today from public.posts p
    where p.group_id = p_group and not coalesce(p.group_pending, false)
      and p.created_at >= date_trunc('day', now());

  select coalesce(jsonb_agg(t order by t.rk, t.joined), '[]'::jsonb) into staff from (
    select m.user_id as uid, pp.display_name as name, pp.avatar_url as avatar, m.role as role,
           case m.role when 'owner' then 0 when 'admin' then 1 else 2 end as rk, m.created_at as joined
    from public.group_members m left join public.public_profiles pp on pp.id = m.user_id
    where m.group_id = p_group and m.status = 'active' and m.role <> 'member'
    order by 5, m.created_at limit 12) t;

  select coalesce(jsonb_agg(t order by t.joined), '[]'::jsonb) into recent from (
    select m.user_id as uid, pp.display_name as name, pp.avatar_url as avatar, m.created_at as joined
    from public.group_members m left join public.public_profiles pp on pp.id = m.user_id
    where m.group_id = p_group and m.status = 'active'
    order by m.created_at limit 12) t;

  return jsonb_build_object(
    'created_at', g->>'created_at', 'is_private', priv, 'members', total, 'new_week', wk,
    'posts_today', today, 'staff', staff, 'recent', recent, 'visible', true);
end $function$;
CREATE OR REPLACE FUNCTION public.group_activity(p_group uuid, p_limit integer DEFAULT 80)
 RETURNS TABLE(created_at timestamp with time zone, actor_name text, action text, target_name text, post_id uuid, note text)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select l.created_at, l.actor_name, l.action, l.target_name, l.post_id, l.note
    from public.group_activity_log l where l.group_id = p_group
    order by l.created_at desc limit least(coalesce(p_limit, 80), 200);
end $function$;
CREATE OR REPLACE FUNCTION public.group_alert_dismiss(p_group uuid, p_alert uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public._greq(p_group, 1);
  update public.group_alerts set handled = true
   where group_id = p_group and not handled and (p_alert is null or id = p_alert);
end $function$;
CREATE OR REPLACE FUNCTION public.group_alerts_list(p_group uuid)
 RETURNS TABLE(alert_id uuid, kind text, post_id uuid, uid uuid, user_name text, detail text, created_at timestamp with time zone)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
#variable_conflict use_column
begin
  perform public._greq(p_group, 1);
  return query
    select a.id, a.kind, a.post_id, a.user_id, a.user_name, a.detail, a.created_at
    from public.group_alerts a where a.group_id = p_group and not a.handled
    order by a.created_at desc limit 100;
end $function$;
CREATE OR REPLACE FUNCTION public.group_alerts_notify()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m text;
begin
  m := case new.kind
         when 'reported_often' then 'Post တစ်ခုကို Report များနေပါတယ်'
         when 'repeat_reported' then 'အဖွဲ့ဝင်တစ်ဦးရဲ့ post များ Report ခံနေရပါတယ်'
         when 'auto_declined' then 'ဝင်ခွင့်တောင်းသူကို Admin Assist က အလိုအလျောက် ငြင်းခဲ့ပါတယ်'
         else null end;
  if m is not null then
    perform public._gnotify_staff(new.group_id, 'staff_alert', m);
  end if;
  return new;
end $function$;
CREATE OR REPLACE FUNCTION public.group_assist_delete(p_rule uuid)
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
  delete from public.group_assist_rules where id = p_rule;
  perform public._glog(gid, 'assist_changed', null, null, null, 'deleted');
end $function$;
