-- Private work subscriptions; notifications reuse the existing publication
-- type and preferences. Following an author and a work produces one event.
begin;
create table if not exists public.work_subscriptions (
 user_id uuid not null references public.profiles(id) on delete cascade,
 work_id uuid not null references public.works(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key(user_id,work_id)
);
alter table public.work_subscriptions enable row level security;
revoke all on public.work_subscriptions from public,anon,authenticated;
grant select,insert,delete on public.work_subscriptions to authenticated;
drop policy if exists work_subscriptions_read on public.work_subscriptions;
create policy work_subscriptions_read on public.work_subscriptions for select to authenticated using(user_id=auth.uid());
drop policy if exists work_subscriptions_insert on public.work_subscriptions;
create policy work_subscriptions_insert on public.work_subscriptions for insert to authenticated with check(user_id=auth.uid() and exists(select 1 from public.works w where w.id=work_subscriptions.work_id and w.moderation_status='approved'));
drop policy if exists work_subscriptions_delete on public.work_subscriptions;
create policy work_subscriptions_delete on public.work_subscriptions for delete to authenticated using(user_id=auth.uid());

create or replace function public.ink_notify_work_status() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.moderation_status is not distinct from old.moderation_status then return new; end if;
 if new.moderation_status='pending' then
  insert into public.ink_notifications(recipient_id,kind,work_id)
  select p.id,'review_pending',new.id from public.profiles p
  left join public.ink_notification_settings s on s.user_id=p.id
  where p.role='admin' and p.id<>new.author_id and coalesce(s.moderation,true);
 elsif old.moderation_status='pending' and new.moderation_status in ('approved','rejected') then
  insert into public.ink_notifications(recipient_id,kind,work_id)
  select new.author_id,case when new.moderation_status='approved' then 'review_approved' else 'review_rejected' end,new.id
  where coalesce((select moderation from public.ink_notification_settings where user_id=new.author_id),true);
 end if;
 if new.moderation_status='approved' and old.moderation_status='pending' then
  insert into public.ink_notifications(recipient_id,kind,work_id)
  select recipients.user_id,'publication',new.id from (
   select follower_id as user_id from public.follows where author_id=new.author_id
   union select user_id from public.work_subscriptions where work_id=new.id
  ) recipients left join public.ink_notification_settings s on s.user_id=recipients.user_id
  where recipients.user_id<>new.author_id and coalesce(s.publications,true);
 end if;
 return new;
end$$;
revoke all on function public.ink_notify_work_status() from public,anon,authenticated;

create or replace function public.ink_notify_published_chapter() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
declare w public.works;
begin
 if new.status<>'published' or (tg_op='UPDATE' and old.status='published') then return new; end if;
 select * into w from public.works where id=new.work_id;
 if w.moderation_status='approved' then
  insert into public.ink_notifications(recipient_id,kind,work_id)
  select recipients.user_id,'publication',w.id from (
   select follower_id as user_id from public.follows where author_id=w.author_id
   union select user_id from public.work_subscriptions where work_id=w.id
  ) recipients left join public.ink_notification_settings s on s.user_id=recipients.user_id
  where recipients.user_id<>w.author_id and coalesce(s.publications,true);
 end if;
 return new;
end$$;
revoke all on function public.ink_notify_published_chapter() from public,anon,authenticated;
commit;
