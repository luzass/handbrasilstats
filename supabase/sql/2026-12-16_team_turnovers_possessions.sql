-- Extend existing match event types without replacing the enum or old events.
do $$
declare
  event_type_oid oid;
  enum_schema text;
  enum_name text;
begin
  select a.atttypid into event_type_oid
  from pg_attribute a
  where a.attrelid = 'public.match_events'::regclass
    and a.attname = 'event_type' and not a.attisdropped;

  select n.nspname, t.typname into enum_schema, enum_name
  from pg_type t join pg_namespace n on n.oid = t.typnamespace
  where t.oid = event_type_oid and t.typtype = 'e';

  if enum_name is not null then
    execute format('alter type %I.%I add value if not exists %L', enum_schema, enum_name, 'pass_error');
    execute format('alter type %I.%I add value if not exists %L', enum_schema, enum_name, 'technical_error');
  end if;
end $$;

alter table public.shot_events
  add column if not exists possession_retained boolean not null default false;

notify pgrst, 'reload schema';
