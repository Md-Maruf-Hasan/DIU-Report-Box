-- DIU Report Box backend schema.
-- Run in Supabase SQL Editor only after configuring Firebase as a third-party
-- authentication provider. This script creates new objects and does not migrate
-- or delete data from the existing Firebase/Firestore project.

create extension if not exists pgcrypto;

create table if not exists public.departments (
  id text primary key,
  name text not null,
  code text not null unique
);

create table if not exists public.rooms (
  id text primary key,
  department_id text not null references public.departments(id) on update cascade,
  room_no text not null,
  building text,
  floor text,
  unique (department_id, room_no)
);

create table if not exists public.users (
  id text primary key,
  email text not null,
  name text not null default '',
  bio text not null default '',
  student_id text,
  department_id text references public.departments(id) on update cascade,
  role text not null default 'student'
    check (role in ('student', 'teacher', 'admin')),
  photo_url text,
  fcm_tokens text[] not null default '{}',
  created_at timestamptz not null default now()
);

create table if not exists public.lost_found (
  id text primary key default gen_random_uuid()::text,
  type text not null check (type in ('lost', 'found')),
  title text not null,
  description text not null,
  category text not null,
  location text not null,
  event_date timestamptz not null,
  image_paths text[] not null default '{}',
  contact text,
  status text not null default 'open' check (status in ('open', 'resolved')),
  author_uid text not null references public.users(id),
  author_name text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.qa_posts (
  id text primary key default gen_random_uuid()::text,
  title text not null,
  body text not null,
  image_path text,
  is_anonymous boolean not null default false,
  author_uid text references public.users(id),
  author_name text,
  like_count integer not null default 0 check (like_count >= 0),
  comment_count integer not null default 0 check (comment_count >= 0),
  created_at timestamptz not null default now(),
  check (
    (is_anonymous and author_uid is null and author_name is null)
    or (not is_anonymous and author_uid is not null)
  )
);

create table if not exists public.qa_post_authors (
  post_id text primary key references public.qa_posts(id) on delete cascade,
  author_uid text not null references public.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.qa_comments (
  id text primary key default gen_random_uuid()::text,
  post_id text not null references public.qa_posts(id) on delete cascade,
  text text not null,
  is_anonymous boolean not null default false,
  author_uid text references public.users(id),
  author_name text,
  created_at timestamptz not null default now(),
  check (
    (is_anonymous and author_uid is null and author_name is null)
    or (not is_anonymous and author_uid is not null)
  )
);

create table if not exists public.qa_comment_authors (
  comment_id text primary key references public.qa_comments(id) on delete cascade,
  post_id text not null references public.qa_posts(id) on delete cascade,
  author_uid text not null references public.users(id),
  created_at timestamptz not null default now()
);

create table if not exists public.qa_likes (
  post_id text not null references public.qa_posts(id) on delete cascade,
  user_id text not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.reports (
  id text primary key default gen_random_uuid()::text,
  ref_no text not null unique,
  reporter_uid text not null references public.users(id),
  reporter_name text not null,
  department_id text not null references public.departments(id),
  room_id text not null references public.rooms(id),
  room_no text not null,
  category text not null,
  description text not null,
  image_paths text[] not null default '{}',
  status text not null default 'submitted'
    check (status in ('submitted', 'sms_sent', 'in_progress', 'resolved', 'rejected')),
  sms_status text not null default 'pending'
    check (sms_status in ('pending', 'sent', 'failed')),
  sms_attempts integer not null default 0 check (sms_attempts >= 0),
  last_sms_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.report_notes (
  id text primary key default gen_random_uuid()::text,
  report_id text not null references public.reports(id) on delete cascade,
  by_uid text not null references public.users(id),
  by_name text not null,
  text text not null,
  new_status text,
  created_at timestamptz not null default now()
);

create table if not exists public.resources (
  id text primary key default gen_random_uuid()::text,
  subsection text not null check (subsection in ('previous_questions', 'notes', 'others')),
  title text not null,
  department_id text not null references public.departments(id),
  course_code text not null,
  course_title text not null,
  term text not null,
  description text,
  attachments jsonb not null default '[]'::jsonb
    check (jsonb_typeof(attachments) = 'array'),
  uploader_uid text not null references public.users(id),
  uploader_name text not null,
  status text not null default 'approved' check (status in ('approved', 'pending')),
  created_at timestamptz not null default now()
);

create table if not exists public.moderation_reports (
  id text primary key default gen_random_uuid()::text,
  target_type text not null check (target_type in ('lostFound', 'qa_post', 'resource')),
  target_id text not null,
  reason text not null,
  by_uid text not null references public.users(id),
  handled boolean not null default false,
  handled_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.maintenance_contacts (
  id text primary key default gen_random_uuid()::text,
  department_id text not null references public.departments(id) on delete cascade,
  name text not null,
  phone text not null,
  active boolean not null default true,
  categories text[] not null default '{}'
);

create sequence if not exists public.report_reference_seq start with 1001;

create index if not exists lost_found_feed_idx
  on public.lost_found (status, created_at desc);
create index if not exists qa_posts_feed_idx
  on public.qa_posts (created_at desc);
create index if not exists qa_comments_post_idx
  on public.qa_comments (post_id, created_at);
create index if not exists reports_reporter_created_idx
  on public.reports (reporter_uid, created_at desc);
create index if not exists reports_status_idx
  on public.reports (status, created_at desc);
create index if not exists resources_feed_idx
  on public.resources (subsection, status, created_at desc);
create index if not exists moderation_queue_idx
  on public.moderation_reports (handled, created_at desc);

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'users', 'departments', 'rooms', 'lost_found', 'qa_posts', 'qa_comments',
    'qa_likes', 'reports', 'report_notes', 'resources', 'moderation_reports',
    'maintenance_contacts'
  ] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = table_name
    ) then
      execute format('alter publication supabase_realtime add table public.%I', table_name);
    end if;
  end loop;
end;
$$;

create or replace function public.current_app_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select u.role from public.users as u where u.id = (select auth.uid())::text),
    'student'
  );
$$;

create or replace function public.is_staff()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.current_app_role() in ('teacher', 'admin');
$$;

revoke all on function public.current_app_role() from public;
revoke all on function public.is_staff() from public;
grant execute on function public.current_app_role() to authenticated;
grant execute on function public.is_staff() to authenticated;

alter table public.departments enable row level security;
alter table public.rooms enable row level security;
alter table public.users enable row level security;
alter table public.lost_found enable row level security;
alter table public.qa_posts enable row level security;
alter table public.qa_post_authors enable row level security;
alter table public.qa_comments enable row level security;
alter table public.qa_comment_authors enable row level security;
alter table public.qa_likes enable row level security;
alter table public.reports enable row level security;
alter table public.report_notes enable row level security;
alter table public.resources enable row level security;
alter table public.moderation_reports enable row level security;
alter table public.maintenance_contacts enable row level security;

grant usage on schema public to authenticated;
grant select on public.departments, public.rooms, public.users, public.lost_found,
  public.qa_posts, public.qa_comments, public.qa_likes, public.reports,
  public.report_notes, public.resources, public.moderation_reports,
  public.maintenance_contacts to authenticated;
grant insert, update, delete on public.users, public.lost_found, public.qa_posts,
  public.qa_comments, public.qa_likes, public.resources,
  public.moderation_reports to authenticated;
grant update on public.reports, public.report_notes, public.maintenance_contacts to authenticated;
grant insert on public.report_notes, public.maintenance_contacts to authenticated;
grant delete on public.report_notes, public.maintenance_contacts to authenticated;
grant usage, select on sequence public.report_reference_seq to authenticated;

-- Profiles are keyed by Firebase UID. Clients cannot assign or change roles.
revoke insert, update, delete on public.users from authenticated;
grant insert (id, email, name, bio, student_id, department_id, photo_url, fcm_tokens, created_at)
  on public.users to authenticated;
grant update (name, bio, student_id, department_id, photo_url, fcm_tokens)
  on public.users to authenticated;

create policy "departments_read_authenticated" on public.departments
  for select to authenticated using (true);
create policy "departments_admin_manage" on public.departments
  for all to authenticated using (public.current_app_role() = 'admin')
  with check (public.current_app_role() = 'admin');
create policy "rooms_read_authenticated" on public.rooms
  for select to authenticated using (true);
create policy "rooms_admin_manage" on public.rooms
  for all to authenticated using (public.current_app_role() = 'admin')
  with check (public.current_app_role() = 'admin');

create policy "users_read_self_or_staff" on public.users
  for select to authenticated
  using (id = (select auth.uid())::text or public.is_staff());
create policy "users_insert_self_student" on public.users
  for insert to authenticated
  with check (id = (select auth.uid())::text and role = 'student');
create policy "users_update_self_or_admin" on public.users
  for update to authenticated
  using (id = (select auth.uid())::text or public.current_app_role() = 'admin')
  with check (id = (select auth.uid())::text or public.current_app_role() = 'admin');
create policy "users_admin_delete" on public.users
  for delete to authenticated using (public.current_app_role() = 'admin');

create policy "lost_found_read_authenticated" on public.lost_found
  for select to authenticated using (true);
create policy "lost_found_insert_owner" on public.lost_found
  for insert to authenticated with check (
    author_uid = (select auth.uid())::text
    and author_name = coalesce((select name from public.users where id = (select auth.uid())::text), 'Student')
    and status = 'open'
  );
create policy "lost_found_update_owner_or_staff" on public.lost_found
  for update to authenticated using (
    author_uid = (select auth.uid())::text or public.is_staff()
  ) with check (author_uid = (select auth.uid())::text or public.is_staff());
create policy "lost_found_delete_owner_or_staff" on public.lost_found
  for delete to authenticated using (
    author_uid = (select auth.uid())::text or public.is_staff()
  );

create policy "qa_posts_read_authenticated" on public.qa_posts
  for select to authenticated using (true);
create policy "qa_posts_insert_regular_owner" on public.qa_posts
  for insert to authenticated with check (
    not is_anonymous and author_uid = (select auth.uid())::text
    and author_name = coalesce((select name from public.users where id = (select auth.uid())::text), 'Student')
    and like_count = 0 and comment_count = 0
  );
create policy "qa_posts_update_staff" on public.qa_posts
  for update to authenticated using (public.is_staff()) with check (public.is_staff());
create policy "qa_posts_delete_regular_owner_or_staff" on public.qa_posts
  for delete to authenticated using (author_uid = (select auth.uid())::text or public.is_staff());

create policy "qa_comments_read_authenticated" on public.qa_comments
  for select to authenticated using (true);
create policy "qa_comments_insert_regular_owner" on public.qa_comments
  for insert to authenticated with check (
    not is_anonymous and author_uid = (select auth.uid())::text
    and author_name = coalesce((select name from public.users where id = (select auth.uid())::text), 'Student')
  );
create policy "qa_comments_delete_owner_or_staff" on public.qa_comments
  for delete to authenticated using (author_uid = (select auth.uid())::text or public.is_staff());

create policy "qa_likes_manage_own" on public.qa_likes
  for all to authenticated using (user_id = (select auth.uid())::text)
  with check (user_id = (select auth.uid())::text);
create policy "qa_post_authors_staff_read" on public.qa_post_authors
  for select to authenticated using (public.is_staff());
create policy "qa_comment_authors_staff_read" on public.qa_comment_authors
  for select to authenticated using (public.is_staff());

create policy "reports_read_owner_or_staff" on public.reports
  for select to authenticated using (
    reporter_uid = (select auth.uid())::text or public.is_staff()
  );
create policy "reports_staff_update" on public.reports
  for update to authenticated using (public.is_staff()) with check (public.is_staff());
create policy "report_notes_read_owner_or_staff" on public.report_notes
  for select to authenticated using (
    public.is_staff() or exists (
      select 1 from public.reports r
      where r.id = report_id and r.reporter_uid = (select auth.uid())::text
    )
  );
create policy "report_notes_staff_insert" on public.report_notes
  for insert to authenticated with check (
    public.is_staff() and by_uid = (select auth.uid())::text
  );
create policy "report_notes_staff_delete" on public.report_notes
  for delete to authenticated using (public.current_app_role() = 'admin');

create policy "resources_read_approved_or_owner_or_staff" on public.resources
  for select to authenticated using (
    status = 'approved' or uploader_uid = (select auth.uid())::text or public.is_staff()
  );
create policy "resources_insert_owner_pending" on public.resources
  for insert to authenticated with check (
    uploader_uid = (select auth.uid())::text and status = 'approved'
  );
create policy "resources_update_staff" on public.resources
  for update to authenticated using (public.is_staff()) with check (public.is_staff());
create policy "resources_delete_owner_or_staff" on public.resources
  for delete to authenticated using (
    uploader_uid = (select auth.uid())::text or public.is_staff()
  );

create policy "moderation_reports_insert_self" on public.moderation_reports
  for insert to authenticated with check (
    by_uid = (select auth.uid())::text and handled = false
  );
create policy "moderation_reports_staff_read" on public.moderation_reports
  for select to authenticated using (public.is_staff());
create policy "moderation_reports_admin_update" on public.moderation_reports
  for update to authenticated using (public.current_app_role() = 'admin')
  with check (public.current_app_role() = 'admin');
create policy "maintenance_contacts_staff_read" on public.maintenance_contacts
  for select to authenticated using (public.is_staff());
create policy "maintenance_contacts_admin_manage" on public.maintenance_contacts
  for all to authenticated using (public.current_app_role() = 'admin')
  with check (public.current_app_role() = 'admin');

create or replace function public.create_anonymous_qa_post(
  p_title text, p_body text, p_image_path text default null
)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id text := gen_random_uuid()::text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_title, ''))) = 0 or length(trim(coalesce(p_body, ''))) = 0 then
    raise exception 'Title and body are required';
  end if;
  insert into public.qa_posts (id, title, body, image_path, is_anonymous)
  values (v_id, trim(p_title), trim(p_body), p_image_path, true);
  insert into public.qa_post_authors (post_id, author_uid)
  values (v_id, auth.uid()::text);
  return v_id;
end;
$$;

create or replace function public.create_anonymous_qa_comment(p_post_id text, p_text text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id text := gen_random_uuid()::text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_text, ''))) = 0 then raise exception 'Comment text is required'; end if;
  insert into public.qa_comments (id, post_id, text, is_anonymous)
  values (v_id, p_post_id, trim(p_text), true);
  insert into public.qa_comment_authors (comment_id, post_id, author_uid)
  values (v_id, p_post_id, auth.uid()::text);
  return v_id;
end;
$$;

create or replace function public.delete_qa_post(p_post_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if not public.is_staff() and not exists (
    select 1 from public.qa_posts p
    left join public.qa_post_authors a on a.post_id = p.id
    where p.id = p_post_id
      and coalesce(a.author_uid, p.author_uid) = auth.uid()::text
  ) then raise exception 'Not authorized to delete this post'; end if;
  delete from public.qa_posts where id = p_post_id;
end;
$$;

create or replace function public.delete_qa_comment(p_comment_id text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_comment public.qa_comments%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select * into v_comment from public.qa_comments where id = p_comment_id;
  if not found then return; end if;
  if not public.is_staff() and not exists (
    select 1 from public.qa_comment_authors a
    where a.comment_id = p_comment_id and a.author_uid = auth.uid()::text
  ) and v_comment.author_uid is distinct from auth.uid()::text then
    raise exception 'Not authorized to delete this comment';
  end if;
  delete from public.qa_comments where id = p_comment_id;
end;
$$;

create or replace function public.create_report(
  p_department_id text,
  p_room_id text,
  p_room_no text,
  p_category text,
  p_description text,
  p_image_paths text[] default '{}'
)
returns table (report_id text, ref_no text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid text := auth.uid()::text;
  v_report_id text := gen_random_uuid()::text;
  v_ref_no text;
  v_reporter_name text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if length(trim(coalesce(p_description, ''))) < 15 then
    raise exception 'Description must be at least 15 characters';
  end if;
  if not exists (
    select 1 from public.rooms r
    where r.id = p_room_id
      and r.department_id = p_department_id
      and r.room_no = p_room_no
  ) then
    raise exception 'The selected room does not belong to the selected department';
  end if;
  perform pg_advisory_xact_lock(hashtext(v_uid));
  if (
    select count(*) from public.reports
    where reporter_uid = v_uid and created_at >= now() - interval '24 hours'
  ) >= 5 then
    raise exception 'Anti-spam limit reached: at most 5 reports per 24 hours';
  end if;
  select name into v_reporter_name from public.users where id = v_uid;
  v_ref_no := 'R-' || nextval('public.report_reference_seq')::text;
  insert into public.reports (
    id, ref_no, reporter_uid, reporter_name, department_id, room_id, room_no,
    category, description, image_paths
  ) values (
    v_report_id, v_ref_no, v_uid, coalesce(v_reporter_name, 'Student'),
    p_department_id, p_room_id, p_room_no, p_category, trim(p_description),
    coalesce(p_image_paths[1:3], '{}')
  );
  return query select v_report_id, v_ref_no;
end;
$$;

create or replace function public.check_existing_similar_report(
  p_department_id text, p_room_no text, p_category text
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.reports r
    where r.department_id = p_department_id
      and r.room_no = p_room_no
      and r.category = p_category
      and r.status in ('submitted', 'sms_sent', 'in_progress')
  );
$$;

create or replace function public.set_report_status(
  p_report_id text, p_new_status text, p_note text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if auth.uid() is null or not public.is_staff() then
    raise exception 'Only teachers and administrators may update reports';
  end if;
  if p_new_status not in ('submitted', 'sms_sent', 'in_progress', 'resolved', 'rejected') then
    raise exception 'Invalid report status';
  end if;
  select name into v_name from public.users where id = auth.uid()::text;
  update public.reports set status = p_new_status, updated_at = now()
    where id = p_report_id;
  if not found then raise exception 'Report not found'; end if;
  if nullif(trim(p_note), '') is not null then
    insert into public.report_notes (report_id, by_uid, by_name, text, new_status)
    values (p_report_id, auth.uid()::text, coalesce(v_name, 'Staff'), trim(p_note), p_new_status);
  end if;
end;
$$;

create or replace function public.resolve_moderation_report(
  p_report_id text, p_delete_content boolean, p_target_type text, p_target_id text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or public.current_app_role() <> 'admin' then
    raise exception 'Only administrators may resolve moderation reports';
  end if;
  if p_delete_content then
    if p_target_type = 'lostFound' then delete from public.lost_found where id = p_target_id;
    elsif p_target_type = 'qa_post' then delete from public.qa_posts where id = p_target_id;
    elsif p_target_type = 'resource' then delete from public.resources where id = p_target_id;
    else raise exception 'Unsupported moderation target type'; end if;
  end if;
  update public.moderation_reports
    set handled = true, handled_at = now()
    where id = p_report_id and target_type = p_target_type and target_id = p_target_id;
  if not found then raise exception 'Moderation report not found'; end if;
end;
$$;

create or replace function public.update_qa_counts()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'qa_comments' then
    update public.qa_posts
      set comment_count = greatest(comment_count + case when tg_op = 'INSERT' then 1 else -1 end, 0)
      where id = case when tg_op = 'INSERT' then new.post_id else old.post_id end;
  elsif tg_table_name = 'qa_likes' then
    update public.qa_posts
      set like_count = greatest(like_count + case when tg_op = 'INSERT' then 1 else -1 end, 0)
      where id = case when tg_op = 'INSERT' then new.post_id else old.post_id end;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

drop trigger if exists qa_comment_count_update on public.qa_comments;
create trigger qa_comment_count_update
  after insert or delete on public.qa_comments
  for each row execute function public.update_qa_counts();
drop trigger if exists qa_like_count_update on public.qa_likes;
create trigger qa_like_count_update
  after insert or delete on public.qa_likes
  for each row execute function public.update_qa_counts();

revoke all on function public.create_anonymous_qa_post(text, text, text) from public;
revoke all on function public.create_anonymous_qa_comment(text, text) from public;
revoke all on function public.delete_qa_post(text) from public;
revoke all on function public.delete_qa_comment(text) from public;
revoke all on function public.create_report(text, text, text, text, text, text[]) from public;
revoke all on function public.check_existing_similar_report(text, text, text) from public;
revoke all on function public.set_report_status(text, text, text) from public;
revoke all on function public.resolve_moderation_report(text, boolean, text, text) from public;
grant execute on function public.create_anonymous_qa_post(text, text, text) to authenticated;
grant execute on function public.create_anonymous_qa_comment(text, text) to authenticated;
grant execute on function public.delete_qa_post(text) to authenticated;
grant execute on function public.delete_qa_comment(text) to authenticated;
grant execute on function public.create_report(text, text, text, text, text, text[]) to authenticated;
grant execute on function public.check_existing_similar_report(text, text, text) to authenticated;
grant execute on function public.set_report_status(text, text, text) to authenticated;
grant execute on function public.resolve_moderation_report(text, boolean, text, text) to authenticated;
