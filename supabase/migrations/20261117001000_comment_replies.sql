-- Replies keep the same work and chapter as their parent. No publication or
-- story-access policy is changed. Existing comments remain top-level.
begin;
alter table public.comments add column if not exists parent_id uuid references public.comments(id) on delete set null;
create index if not exists comments_parent_idx on public.comments(parent_id);
create or replace function public.validate_comment_reply() returns trigger
language plpgsql set search_path=public,pg_temp as $$
declare parent public.comments; parent_key uuid; level integer;
begin
 if new.parent_id is null then return new; end if;
 parent_key:=new.parent_id;
 for level in 1..4 loop
  if parent_key=new.id then raise exception 'Нельзя создать цикл ответов'; end if;
  select * into parent from public.comments where id=parent_key;
  if not found or parent.work_id<>new.work_id or parent.chapter_id is distinct from new.chapter_id then
   raise exception 'Ответ должен относиться к тому же произведению и главе';
  end if;
  if parent.parent_id is null then return new; end if;
  parent_key:=parent.parent_id;
 end loop;
 raise exception 'Не более четырёх уровней ответов';
end$$;
revoke all on function public.validate_comment_reply() from public,anon,authenticated;
drop trigger if exists comments_validate_reply on public.comments;
create trigger comments_validate_reply before insert or update of parent_id,work_id,chapter_id on public.comments for each row execute function public.validate_comment_reply();
commit;
