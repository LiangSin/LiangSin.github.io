begin;

create table if not exists public.ntuh_roadmap_edits (
  id text primary key,
  revision integer not null default 0,
  content jsonb
);

-- A null content value means the page uses the original HTML for that record.
insert into public.ntuh_roadmap_edits (id) values
  ('_version'), ('disclosure'), ('intake'), ('coi'), ('patentDecision'),
  ('patentNotice'), ('patentReview'), ('patentSelfDecision'), ('patent'),
  ('poc'), ('irb'), ('patentSelf'), ('patentStop'), ('value'),
  ('valuationReview'), ('commercialDecision'), ('commercialNotice'),
  ('commercialReview'), ('commercialSelfDecision'), ('route'),
  ('commercialSelf'), ('commercialStop'), ('transfer'), ('startup'),
  ('end'), ('startupReview'), ('startupApproval'), ('incorporate'), ('monitor')
on conflict (id) do nothing;

alter table public.ntuh_roadmap_edits enable row level security;
revoke all on public.ntuh_roadmap_edits from public, anon, authenticated;
grant select on public.ntuh_roadmap_edits to anon, authenticated;

do $policy$
begin
  create policy "Read shared roadmap" on public.ntuh_roadmap_edits
    for select to anon, authenticated using (true);
exception when duplicate_object then
  null;
end;
$policy$;

create or replace function public.save_ntuh_roadmap_edit(
  edit_id text, expected_revision integer, edit_content jsonb
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_revision integer;
begin
  if edit_content is null or pg_catalog.octet_length(edit_content::text) > 100000 then
    raise sqlstate 'PT400' using message = 'Invalid roadmap content size';
  end if;

  if edit_id = '_version' then
    if jsonb_typeof(edit_content) is distinct from 'string'
        or char_length(btrim(edit_content #>> '{}')) not between 1 and 32 then
      raise sqlstate 'PT400' using message = 'Invalid roadmap version';
    end if;
  else
    if jsonb_typeof(edit_content) is distinct from 'object'
        or jsonb_typeof(edit_content->'title') is distinct from 'string'
        or btrim(edit_content->>'title') = ''
        or jsonb_typeof(edit_content->'status') is distinct from 'string'
        or edit_content->>'status' not in ('待釐清', '已確認', '尚未建立')
        or jsonb_typeof(edit_content->'sections') is distinct from 'array'
        or jsonb_typeof(edit_content->'links') is distinct from 'array'
        or (edit_content - array['title', 'status', 'sections', 'links']) <> '{}'::jsonb then
      raise sqlstate 'PT400' using message = 'Invalid station content';
    end if;

    if exists (
      select 1 from jsonb_array_elements(edit_content->'sections') as section(value)
      where jsonb_typeof(value) is distinct from 'object'
        or jsonb_typeof(value->'title') is distinct from 'string'
        or btrim(value->>'title') = ''
        or jsonb_typeof(value->'body') is distinct from 'string'
    ) or exists (
      select 1 from jsonb_array_elements(edit_content->'links') as link(value)
      where jsonb_typeof(value) is distinct from 'object'
        or jsonb_typeof(value->'label') is distinct from 'string'
        or jsonb_typeof(value->'url') is distinct from 'string'
        or value->>'url' !~* '^https?://[^[:space:]]+$'
    ) then
      raise sqlstate 'PT400' using message = 'Invalid station sections or links';
    end if;
  end if;

  update public.ntuh_roadmap_edits
  set content = edit_content, revision = revision + 1
  where id = edit_id and revision = expected_revision
  returning revision into new_revision;

  if not found then
    raise sqlstate 'PT409' using message = 'The roadmap record has changed';
  end if;

  return new_revision;
end;
$$;

revoke all on function public.save_ntuh_roadmap_edit(text, integer, jsonb)
  from public, anon, authenticated;
grant execute on function public.save_ntuh_roadmap_edit(text, integer, jsonb)
  to anon, authenticated;

commit;
