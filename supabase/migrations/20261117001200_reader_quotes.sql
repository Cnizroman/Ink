-- Quotes can only be captured from publicly readable, unprotected chapters.
-- They are private to their owner and are removed when a work is withdrawn or
-- becomes password protected. Never store excerpts from protected works.
begin;
create table if not exists public.reader_quotes (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles(id) on delete cascade,
 work_id uuid not null references public.works(id) on delete cascade,
 chapter_id uuid not null references public.chapters(id) on delete cascade,
 quote text not null check(length(trim(quote)) between 1 and 500),
 created_at timestamptz not null default now()
);
create index if not exists reader_quotes_owner_idx on public.reader_quotes(user_id,created_at desc);
alter table public.reader_quotes enable row level security;
revoke all on public.reader_quotes from public,anon,authenticated;
grant select,insert,delete on public.reader_quotes to authenticated;
drop policy if exists reader_quotes_select on public.reader_quotes;
create policy reader_quotes_select on public.reader_quotes for select to authenticated using(user_id=auth.uid());
drop policy if exists reader_quotes_insert on public.reader_quotes;
create policy reader_quotes_insert on public.reader_quotes for insert to authenticated with check(user_id=auth.uid());
drop policy if exists reader_quotes_delete on public.reader_quotes;
create policy reader_quotes_delete on public.reader_quotes for delete to authenticated using(user_id=auth.uid());

create or replace function public.validate_reader_quote() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
declare w public.works; chapter_body text;
begin
 select * into w from public.works where id=new.work_id for share;
 if not found or w.moderation_status<>'approved' or w.password_protected then
  raise exception 'Цитаты доступны только из опубликованных произведений без пароля';
 end if;
 select body into chapter_body from public.chapters where id=new.chapter_id and work_id=w.id and status='published' for share;
 if not found or position(new.quote in chapter_body)=0 then raise exception 'Выберите точный фрагмент опубликованной главы'; end if;
 return new;
end$$;
revoke all on function public.validate_reader_quote() from public,anon,authenticated;
drop trigger if exists reader_quotes_validate on public.reader_quotes;
create trigger reader_quotes_validate before insert on public.reader_quotes for each row execute function public.validate_reader_quote();

create or replace function public.clear_nonpublic_reader_quotes() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.moderation_status<>'approved' or new.password_protected then
  delete from public.reader_quotes where work_id=new.id;
 end if;
 return new;
end$$;
revoke all on function public.clear_nonpublic_reader_quotes() from public,anon,authenticated;
drop trigger if exists works_clear_nonpublic_reader_quotes on public.works;
create trigger works_clear_nonpublic_reader_quotes after update of moderation_status,password_protected on public.works for each row execute function public.clear_nonpublic_reader_quotes();
-- Withdrawing a chapter must also remove previously captured excerpts.
create or replace function public.clear_unpublished_chapter_quotes() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if new.status<>'published' then delete from public.reader_quotes where chapter_id=new.id; end if;
 return new;
end$$;
revoke all on function public.clear_unpublished_chapter_quotes() from public,anon,authenticated;
drop trigger if exists chapters_clear_unpublished_quotes on public.chapters;
create trigger chapters_clear_unpublished_quotes after update of status on public.chapters for each row execute function public.clear_unpublished_chapter_quotes();
commit;
