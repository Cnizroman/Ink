-- A cycle can reuse a cover belonging to one of its own member works. This
-- introduces no independent public file or bypass around story moderation.
begin;
alter table public.work_groups add column if not exists cover_work_id text;
create or replace function public.validate_group_cover() returns trigger
language plpgsql set search_path=public,pg_temp as $$
begin
 if new.cover_work_id is null or new.cover_work_id=any(new.work_ids) then return new; end if;
 -- Removing a member (including cascade cleanup on work deletion) clears the
 -- old choice. Explicit attempts to select an unrelated work are rejected.
 if tg_op='UPDATE' and old.cover_work_id is not distinct from new.cover_work_id then
  new.cover_work_id=null;return new;
 end if;
 raise exception 'Обложка цикла должна принадлежать произведению из этого цикла';
end$$;
revoke all on function public.validate_group_cover() from public,anon,authenticated;
drop trigger if exists work_groups_cover_validate on public.work_groups;
create trigger work_groups_cover_validate before insert or update on public.work_groups for each row execute function public.validate_group_cover();
commit;
