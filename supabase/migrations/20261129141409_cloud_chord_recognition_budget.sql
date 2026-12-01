-- New inference-only budget. Contains counts/owner UUIDs, never source ink,
-- chord text, prompts or provider responses. Existing billing, free-beta,
-- retention and recognition-study policy are deliberately untouched.
begin;

create table private.cloud_chord_recognition_budget_policy (
    singleton boolean primary key default true check (singleton),
    enabled boolean not null default true,
    owner_minute_limit integer not null default 120 check (owner_minute_limit between 1 and 600),
    owner_day_limit integer not null default 2000 check (owner_day_limit between 1 and 20000),
    global_day_limit integer not null default 10000 check (global_day_limit between 1 and 1000000)
);
insert into private.cloud_chord_recognition_budget_policy(singleton) values (true);

create table private.cloud_chord_recognition_daily_counts (
    budget_day date not null,
    owner_id uuid not null,
    requests integer not null check (requests >= 0),
    primary key (budget_day, owner_id)
);
create table private.cloud_chord_recognition_minute_counts (
    owner_id uuid primary key,
    bucket_start timestamptz not null,
    requests integer not null check (requests >= 0)
);
alter table private.cloud_chord_recognition_budget_policy enable row level security;
alter table private.cloud_chord_recognition_daily_counts enable row level security;
alter table private.cloud_chord_recognition_minute_counts enable row level security;
revoke all on table private.cloud_chord_recognition_budget_policy from public, anon, authenticated, service_role;
revoke all on table private.cloud_chord_recognition_daily_counts from public, anon, authenticated, service_role;
revoke all on table private.cloud_chord_recognition_minute_counts from public, anon, authenticated, service_role;

create function public.reserve_cloud_chord_recognition(target_owner_id uuid, target_request_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
    policy private.cloud_chord_recognition_budget_policy%rowtype;
    v_budget_day date := (statement_timestamp() at time zone 'UTC')::date;
    v_minute_start timestamptz := date_trunc('minute', statement_timestamp());
    global_owner constant uuid := '00000000-0000-0000-0000-000000000000';
    global_count integer;
    owner_count integer;
    minute_count integer;
begin
    -- Both function ACL and verified PostgREST role must be service-only.
    -- Do not grant service_role blanket private-schema USAGE.
    if current_setting('role', true) is distinct from 'service_role'
        and session_user is distinct from 'service_role' then
        raise exception 'Cloud recognition budget requires the service role' using errcode = '42501';
    end if;
    if target_owner_id is null or target_request_id is null or target_owner_id = global_owner then
        return false;
    end if;
    -- One lock covers all three limits, including concurrent worker instances.
    -- Failed upstream requests still consume their reservation conservatively.
    perform pg_catalog.pg_advisory_xact_lock(1730861240, 1);
    select * into policy from private.cloud_chord_recognition_budget_policy where singleton = true;
    if not found or policy.enabled is not true then return false; end if;

    select requests into global_count from private.cloud_chord_recognition_daily_counts
        where cloud_chord_recognition_daily_counts.budget_day = v_budget_day and owner_id = global_owner;
    select requests into owner_count from private.cloud_chord_recognition_daily_counts
        where cloud_chord_recognition_daily_counts.budget_day = v_budget_day and owner_id = target_owner_id;
    select requests into minute_count from private.cloud_chord_recognition_minute_counts
        where owner_id = target_owner_id and bucket_start = v_minute_start;
    if coalesce(global_count, 0) >= policy.global_day_limit
        or coalesce(owner_count, 0) >= policy.owner_day_limit
        or coalesce(minute_count, 0) >= policy.owner_minute_limit then return false; end if;

    insert into private.cloud_chord_recognition_daily_counts as counts (budget_day, owner_id, requests)
        values (v_budget_day, global_owner, 1), (v_budget_day, target_owner_id, 1)
        on conflict (budget_day, owner_id) do update set requests = counts.requests + 1;
    insert into private.cloud_chord_recognition_minute_counts as counts (owner_id, bucket_start, requests)
        values (target_owner_id, v_minute_start, 1)
        on conflict (owner_id) do update set bucket_start = excluded.bucket_start,
            requests = case when counts.bucket_start = excluded.bucket_start then counts.requests + 1 else 1 end;
    return true;
end;
$$;
revoke all on function public.reserve_cloud_chord_recognition(uuid, uuid) from public, anon, authenticated, service_role;
grant execute on function public.reserve_cloud_chord_recognition(uuid, uuid) to service_role;
comment on function public.reserve_cloud_chord_recognition(uuid, uuid) is
    'Service-only atomic per-minute/per-day/global inference reservation; records counts only. Duplicate upstream attempts count again; client coalesces exact-source reads.';

commit;
