-- Account-scoped QA access is separate from genuine Apple billing authority.
-- No grant is installed by this migration. No global policy, Apple receipt,
-- pricing, notification route, customer content or retention runner is changed.
-- Build 230 already understands the server-owned manual active projection.
create table private.qa_pro_access_grants (
    owner_id uuid primary key references auth.users(id) on delete cascade,
    revision bigint not null check (revision > 0),
    granted_at timestamptz not null,
    granted_by text not null check (length(btrim(granted_by)) between 1 and 120),
    reason text not null check (length(btrim(reason)) between 1 and 500),
    revoked_at timestamptz,
    revoked_by text,
    revocation_reason text,
    underlying_provider text not null check (underlying_provider in ('none', 'storekit', 'stripe', 'manual')),
    underlying_plan text not null,
    underlying_status text not null,
    underlying_updated_at timestamptz not null,
    retention_protected_until timestamptz,
    check ((revoked_at is null and revoked_by is null and revocation_reason is null)
        or (revoked_at is not null and length(btrim(revoked_by)) between 1 and 120
            and length(btrim(revocation_reason)) between 1 and 500)),
    check (retention_protected_until is null or isfinite(retention_protected_until))
);
create table private.qa_pro_access_audit (
    id bigint generated always as identity primary key,
    owner_id uuid not null references auth.users(id) on delete cascade,
    revision bigint not null,
    operation text not null check (operation in ('grant', 'revoke')),
    actor text not null check (length(btrim(actor)) between 1 and 120),
    reason text not null check (length(btrim(reason)) between 1 and 500),
    recorded_at timestamptz not null default clock_timestamp(),
    underlying_provider text not null,
    underlying_plan text not null,
    underlying_status text not null,
    retention_protected_until timestamptz,
    unique (owner_id, revision)
);
alter table private.qa_pro_access_grants enable row level security;
alter table private.qa_pro_access_audit enable row level security;
revoke all on table private.qa_pro_access_grants, private.qa_pro_access_audit
    from public, anon, authenticated, service_role;
revoke all on sequence private.qa_pro_access_audit_id_seq from public, anon, authenticated, service_role;

create function private.qa_pro_require_service_role()
returns void language plpgsql security invoker set search_path = ''
as $$
begin
    -- SECURITY DEFINER helpers see their owner as current_user. The actual
    -- invoking database role remains in role; direct service logins are valid too.
    if coalesce(nullif(nullif(current_setting('role', true), ''), 'none'), session_user)
        <> 'service_role' then
        raise exception 'Service role required.' using errcode = '42501';
    end if;
end;
$$;
revoke all on function private.qa_pro_require_service_role() from public, anon, authenticated, service_role;

create function private.qa_pro_account_eligible(p_owner_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
    select p_owner_id is not null and exists (
        select 1 from auth.users users where users.id = p_owner_id
            and users.deleted_at is null and users.is_anonymous is not true
            and (users.banned_until is null or users.banned_until <= now())
            and (users.email_confirmed_at is not null or users.phone_confirmed_at is not null)
    ) and not exists (
        select 1 from private.pdf_setlist_deletion_fences fence where fence.owner_id = p_owner_id
    );
$$;
revoke all on function private.qa_pro_account_eligible(uuid) from public, anon, authenticated, service_role;

create function private.has_qa_pro_access(p_owner_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
    select private.qa_pro_account_eligible(p_owner_id) and exists (
        select 1 from private.qa_pro_access_grants grant_record
        where grant_record.owner_id = p_owner_id and grant_record.revoked_at is null
    );
$$;
revoke all on function private.has_qa_pro_access(uuid) from public, anon, authenticated, service_role;

-- An existing client reads its own subscription directly. Do not expose a fresh
-- QA projection after the account becomes ineligible or deletion is fenced.
-- All ordinary, non-QA subscription SELECT semantics remain unchanged.
create function private.current_user_can_read_qa_subscription()
returns boolean language sql stable security definer set search_path = ''
as $$
    select not exists (select 1 from private.qa_pro_access_grants grant_record
        where grant_record.owner_id = (select auth.uid()) and grant_record.revoked_at is null)
        or private.qa_pro_account_eligible((select auth.uid()));
$$;
revoke all on function private.current_user_can_read_qa_subscription() from public, anon, authenticated, service_role;
grant execute on function private.current_user_can_read_qa_subscription() to authenticated;
create function public.current_user_can_read_qa_subscription()
returns boolean language sql stable security invoker set search_path = ''
begin atomic
    select private.current_user_can_read_qa_subscription();
end;
revoke all on function public.current_user_can_read_qa_subscription() from public, anon, authenticated, service_role;
grant execute on function public.current_user_can_read_qa_subscription() to authenticated;
alter policy subscriptions_select_own on public.subscriptions
    using (owner_id = (select auth.uid()) and (select public.current_user_can_read_qa_subscription()));

-- Caller already holds the existing owner advisory mutex. Store only the
-- underlying three access fields; every Apple identity/order/status/expiry field
-- remains in the original subscription row and is written only by its old path.
create function private.qa_pro_project_subscription_authority(
    p_owner_id uuid, p_provider text, p_plan text, p_status text, p_retention_deadline timestamptz
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare grant_record private.qa_pro_access_grants%rowtype;
begin
    perform private.qa_pro_require_service_role();
    select * into grant_record from private.qa_pro_access_grants
        where owner_id = p_owner_id for update;
    if found then
        update private.qa_pro_access_grants set underlying_provider = p_provider,
            underlying_plan = p_plan, underlying_status = p_status,
            underlying_updated_at = clock_timestamp()
        where owner_id = p_owner_id;
        p_retention_deadline := greatest(p_retention_deadline, grant_record.retention_protected_until);
        if grant_record.revoked_at is null and private.qa_pro_account_eligible(p_owner_id) then
            p_provider := 'manual'; p_plan := 'studioSubscription'; p_status := 'active';
        end if;
    end if;
    return jsonb_build_object('provider', p_provider, 'plan', p_plan, 'status', p_status,
        'cloud_retention_deadline', p_retention_deadline);
end;
$$;
revoke all on function private.qa_pro_project_subscription_authority(uuid, text, text, text, timestamptz)
    from public, anon, authenticated, service_role;

create function private.qa_pro_access_status(p_owner_id uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare grant_record private.qa_pro_access_grants%rowtype; subscription_record public.subscriptions%rowtype;
begin
    perform private.qa_pro_require_service_role();
    if p_owner_id is null then raise exception 'An owner is required.' using errcode = '22023'; end if;
    select * into grant_record from private.qa_pro_access_grants where owner_id = p_owner_id;
    select * into subscription_record from public.subscriptions where owner_id = p_owner_id;
    return jsonb_build_object('schema_version', 1, 'owner_id', p_owner_id,
        'revision', coalesce(grant_record.revision, 0),
        'granted', coalesce(grant_record.revoked_at is null and grant_record.owner_id is not null, false),
        'eligible', private.qa_pro_account_eligible(p_owner_id), 'active', private.has_qa_pro_access(p_owner_id),
        'granted_at', grant_record.granted_at, 'revoked_at', grant_record.revoked_at,
        'retention_protected_until', grant_record.retention_protected_until,
        'underlying_provider', grant_record.underlying_provider,
        'underlying_plan', grant_record.underlying_plan, 'underlying_status', grant_record.underlying_status,
        'subscription_provider', subscription_record.provider,
        'subscription_plan', subscription_record.plan, 'subscription_status', subscription_record.status);
end;
$$;
revoke all on function private.qa_pro_access_status(uuid) from public, anon, authenticated, service_role;
grant execute on function private.qa_pro_access_status(uuid) to service_role;
create function public.qa_pro_access_status(p_owner_id uuid)
returns jsonb language sql stable security invoker set search_path = ''
begin atomic
    select private.qa_pro_access_status(p_owner_id);
end;
revoke all on function public.qa_pro_access_status(uuid) from public, anon, authenticated, service_role;
grant execute on function public.qa_pro_access_status(uuid) to service_role;

create function private.set_qa_pro_access(
    p_owner_id uuid, p_enabled boolean, p_expected_revision bigint, p_reason text, p_actor text
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
    grant_record private.qa_pro_access_grants%rowtype;
    subscription_record public.subscriptions%rowtype;
    recorded_revision bigint;
    change_time timestamptz;
begin
    perform private.qa_pro_require_service_role();
    if p_owner_id is null or p_enabled is null or p_expected_revision is null or p_expected_revision < 0
        or p_reason is null or length(btrim(p_reason)) not between 1 and 500
        or p_actor is null or length(btrim(p_actor)) not between 1 and 120 then
        raise exception 'Owner, expected revision, bounded reason and actor are required.' using errcode = '22023';
    end if;
    -- NO KEY UPDATE serializes account changes/deletion and Forum publication,
    -- but is compatible with the FK KEY SHARE taken by existing PDF commit and
    -- deletion-fence inserts. Do not use FOR UPDATE here: PDF -> FK versus
    -- account -> PDF would otherwise form a lock cycle.
    perform 1 from auth.users where id = p_owner_id for no key update;
    if not found then raise exception 'A current owner is required.' using errcode = '22023'; end if;
    perform pg_advisory_xact_lock(hashtextextended('pdf-setlist:' || p_owner_id::text, 0));
    perform pg_advisory_xact_lock(1497066562, hashtext(p_owner_id::text));
    select * into grant_record from private.qa_pro_access_grants where owner_id = p_owner_id for update;
    recorded_revision := coalesce(grant_record.revision, 0);
    if p_expected_revision <> recorded_revision then
        raise exception 'QA grant revision changed.' using errcode = '40001';
    end if;
    if p_enabled and not private.qa_pro_account_eligible(p_owner_id) then
        raise exception 'A verified eligible owner without a deletion fence is required.' using errcode = '42501';
    end if;
    -- Equal state with the current revision is a no-op; it cannot reseed a
    -- revoked generation or overwrite the reason/evidence of a previous grant.
    if (p_enabled and grant_record.owner_id is not null and grant_record.revoked_at is null)
        or (not p_enabled and (grant_record.owner_id is null or grant_record.revoked_at is not null)) then
        return private.qa_pro_access_status(p_owner_id);
    end if;
    if recorded_revision = 9223372036854775807 then
        raise exception 'QA grant revision exhausted.' using errcode = '22003';
    end if;
    select * into subscription_record from public.subscriptions where owner_id = p_owner_id for update;
    if not found then
        insert into public.subscriptions(owner_id) values(p_owner_id) returning * into subscription_record;
    end if;
    change_time := clock_timestamp();
    if p_enabled then
        insert into private.qa_pro_access_grants(owner_id, revision, granted_at, granted_by, reason,
            underlying_provider, underlying_plan, underlying_status, underlying_updated_at)
        values(p_owner_id, recorded_revision + 1, change_time, btrim(p_actor), btrim(p_reason),
            subscription_record.provider, subscription_record.plan, subscription_record.status, change_time)
        on conflict(owner_id) do update set revision = excluded.revision, granted_at = excluded.granted_at,
            granted_by = excluded.granted_by, reason = excluded.reason,
            revoked_at = null, revoked_by = null, revocation_reason = null,
            underlying_provider = excluded.underlying_provider, underlying_plan = excluded.underlying_plan,
            underlying_status = excluded.underlying_status, underlying_updated_at = excluded.underlying_updated_at;
        update public.subscriptions set provider = 'manual', plan = 'studioSubscription', status = 'active'
            where owner_id = p_owner_id;
        update private.subscription_retention_events set suppressed_at = change_time,
            suppression_reason = 'qa-pro-access'
            where owner_id = p_owner_id and sent_at is null and suppressed_at is null;
    else
        -- This is server-owned content retention, not an invented Apple period.
        -- Old expiry evidence remains exact; removal cannot make QA-era backups
        -- instantly eligible for a historical retention deadline.
        update private.qa_pro_access_grants set revision = recorded_revision + 1,
            revoked_at = change_time, revoked_by = btrim(p_actor), revocation_reason = btrim(p_reason),
            retention_protected_until = greatest(retention_protected_until, change_time + interval '30 days')
            where owner_id = p_owner_id returning * into grant_record;
        update public.subscriptions set provider = grant_record.underlying_provider,
            plan = grant_record.underlying_plan, status = grant_record.underlying_status,
            cloud_retention_deadline = greatest(cloud_retention_deadline, grant_record.retention_protected_until)
            where owner_id = p_owner_id;
    end if;
    select * into grant_record from private.qa_pro_access_grants where owner_id = p_owner_id;
    insert into private.qa_pro_access_audit(owner_id, revision, operation, actor, reason,
        underlying_provider, underlying_plan, underlying_status, retention_protected_until)
    values(p_owner_id, grant_record.revision, case when p_enabled then 'grant' else 'revoke' end,
        btrim(p_actor), btrim(p_reason), grant_record.underlying_provider,
        grant_record.underlying_plan, grant_record.underlying_status, grant_record.retention_protected_until);
    return private.qa_pro_access_status(p_owner_id);
end;
$$;
revoke all on function private.set_qa_pro_access(uuid, boolean, bigint, text, text)
    from public, anon, authenticated, service_role;
grant execute on function private.set_qa_pro_access(uuid, boolean, bigint, text, text) to service_role;
create function public.grant_qa_pro_access(p_owner_id uuid, p_expected_revision bigint, p_reason text, p_actor text)
returns jsonb language sql security invoker set search_path = ''
begin atomic
    select private.set_qa_pro_access(p_owner_id, true, p_expected_revision, p_reason, p_actor);
end;
revoke all on function public.grant_qa_pro_access(uuid, bigint, text, text) from public, anon, authenticated, service_role;
grant execute on function public.grant_qa_pro_access(uuid, bigint, text, text) to service_role;
create function public.revoke_qa_pro_access(p_owner_id uuid, p_expected_revision bigint, p_reason text, p_actor text)
returns jsonb language sql security invoker set search_path = ''
begin atomic
    select private.set_qa_pro_access(p_owner_id, false, p_expected_revision, p_reason, p_actor);
end;
revoke all on function public.revoke_qa_pro_access(uuid, bigint, text, text) from public, anon, authenticated, service_role;
grant execute on function public.revoke_qa_pro_access(uuid, bigint, text, text) to service_role;

-- Original StoreKit authority validation and ordering, plus atomic QA projection.
-- Commit the Apple replay ledger and subscription authority together. All
-- verified claim/notification writers use the same original -> owner -> row
-- lock order, including when no subscription row exists yet.
create function private.apply_storekit_subscription_authority_with_qa(
    authority_update jsonb,
    claim_owner_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
    original_id text;
    notification_id text;
    mapped_owner_id uuid;
    current_subscription public.subscriptions%rowtype;
    incoming_subscription public.subscriptions%rowtype;
    saved_subscription public.subscriptions%rowtype;
    has_original boolean;
    has_owner boolean;
    is_claim boolean := claim_owner_id is not null;
    incoming_signed_at timestamptz;
    existing_order_time timestamptz;
    incoming_order_time timestamptz;
    existing_transaction text;
    incoming_transaction text;
    is_stale boolean := false;
    patch jsonb;
    qa_projection jsonb;
    qa_grant private.qa_pro_access_grants%rowtype;
    allowed_fields constant text[] := array[
        'provider', 'plan', 'status', 'storekit_product_id',
        'storekit_original_transaction_id', 'storekit_app_account_token',
        'storekit_environment', 'app_store_status', 'app_store_auto_renew_status',
        'app_store_notification_type', 'app_store_notification_uuid',
        'app_store_last_transaction_id', 'app_store_signed_at', 'current_period_end',
        'entitlement_expires_at', 'grace_period_expires_at', 'cloud_retention_deadline',
        'cloud_retention_deleted_at', 'expiration_warning_sent_at', 'revoked_at',
        'last_verified_at'
    ];
begin
    -- The private implementation retains an independent check of the actual
    -- invoking service role. SECURITY DEFINER itself is never authority to call.
    perform private.qa_pro_require_service_role();
    if authority_update is null or jsonb_typeof(authority_update) <> 'object' then
        raise invalid_parameter_value using message = 'Authority update must be an object.';
    end if;
    original_id := nullif(btrim(authority_update ->> 'storekit_original_transaction_id'), '');
    if original_id is null then
        return jsonb_build_object('stored', false, 'mapping_status', 'missing_original_transaction');
    end if;
    if exists (
        select 1 from jsonb_object_keys(authority_update) as fields(name)
        where not (fields.name = any(allowed_fields))
    ) then
        raise invalid_parameter_value using message = 'Unsupported authority field.';
    end if;
    patch := authority_update || jsonb_build_object('storekit_original_transaction_id', original_id);
    incoming_signed_at := (authority_update ->> 'app_store_signed_at')::timestamptz;
    notification_id := nullif(btrim(authority_update ->> 'app_store_notification_uuid'), '');

    -- Separate two-int namespaces keep original/owner hash collisions from
    -- reversing lock classes. Hash collisions within a class only serialize
    -- otherwise independent updates; they do not weaken ownership checks.
    perform pg_advisory_xact_lock(1497066561, hashtext(original_id));
    if is_claim then
        mapped_owner_id := claim_owner_id;
    else
        select subscriptions.owner_id into mapped_owner_id
        from public.subscriptions
        where subscriptions.storekit_original_transaction_id = original_id;
        if not found then
            return jsonb_build_object('stored', false, 'mapping_status', 'unmapped_original_transaction');
        end if;
    end if;
    perform pg_advisory_xact_lock(1497066562, hashtext(mapped_owner_id::text));

    select subscriptions.* into current_subscription
    from public.subscriptions
    where subscriptions.storekit_original_transaction_id = original_id
    for update;
    has_original := found;
    if is_claim and has_original and current_subscription.owner_id <> mapped_owner_id then
        return jsonb_build_object('stored', false, 'mapping_status', 'original_transaction_owner_conflict',
            'subscription', to_jsonb(current_subscription));
    end if;
    if not is_claim then
        if not has_original then
            -- While this notification waited for the owner lock, a verified
            -- claim may have moved that owner's row to a different original.
            return jsonb_build_object('stored', false, 'mapping_status', 'unmapped_original_transaction');
        end if;
        if current_subscription.owner_id <> mapped_owner_id then
            raise serialization_failure using message = 'Subscription mapping changed; retry.';
        end if;
    end if;

    has_owner := has_original;
    if is_claim and not has_original then
        select subscriptions.* into current_subscription
        from public.subscriptions
        where subscriptions.owner_id = mapped_owner_id
        for update;
        has_owner := found;
    end if;

    if not is_claim and notification_id is not null then
        insert into public.app_store_notification_events(notification_uuid, original_transaction_id, signed_at)
        values (notification_id, original_id, incoming_signed_at)
        on conflict (notification_uuid) do nothing;
        if not found then
            return jsonb_build_object('stored', false, 'mapping_status', 'duplicate_notification',
                'subscription', to_jsonb(current_subscription));
        end if;
    end if;

    -- Ordering is scoped to the original transaction. A newly claimed
    -- original retains the previous replacement semantics rather than being
    -- compared with an unrelated subscription's signed clock.
    if has_original and current_subscription.app_store_signed_at is not null then
        -- The previous JavaScript Date comparison had millisecond precision.
        -- Preserve that ordering for legacy PostgreSQL values with finer
        -- precision, without rewriting the timestamps stored in either table.
        existing_order_time := date_trunc('milliseconds', current_subscription.app_store_signed_at);
        incoming_order_time := date_trunc('milliseconds', incoming_signed_at);
        is_stale := incoming_order_time is null
            or incoming_order_time < existing_order_time;
        if incoming_order_time = existing_order_time then
            existing_transaction := btrim(current_subscription.app_store_last_transaction_id);
            incoming_transaction := btrim(authority_update ->> 'app_store_last_transaction_id');
            if existing_transaction ~ '^[0-9]+$' and incoming_transaction ~ '^[0-9]+$' then
                is_stale := incoming_transaction::numeric < existing_transaction::numeric;
            end if;
        end if;
    end if;
    if is_stale then
        -- Stale notification UUIDs remain acknowledged in the ledger, exactly
        -- as before. An update error below rolls this insert back as well.
        return jsonb_build_object('stored', false,
            'mapping_status', case when is_claim then 'stale_transaction_claim' else 'stale_notification' end,
            'subscription', to_jsonb(current_subscription));
    end if;

    if is_claim and has_owner and not has_original
        and coalesce(btrim(current_subscription.storekit_original_transaction_id), '') <> original_id
        and btrim(authority_update ->> 'provider') = 'storekit'
        and btrim(authority_update ->> 'status') = 'active' then
        patch := patch || jsonb_build_object('app_store_auto_renew_status', null);
    end if;
    if not has_owner then
        -- These are the existing table defaults. Populate before merging so
        -- an explicit JSON null still fails a NOT NULL constraint, whereas an
        -- omitted field retains its old default/presence semantics.
        current_subscription.provider := 'none';
        current_subscription.plan := 'free';
        current_subscription.status := 'inactive';
    end if;
    -- Sparse accepted patches inherit genuine underlying access fields, not
    -- the materialized manual QA projection. Explicit JSON fields (including
    -- nulls/invalid values) still apply through the original typed record merge.
    -- Rejected/stale/duplicate branches above never reach this reconstruction.
    select * into qa_grant from private.qa_pro_access_grants
        where owner_id = mapped_owner_id for update;
    if found and qa_grant.revoked_at is null then
        current_subscription.provider := qa_grant.underlying_provider;
        current_subscription.plan := qa_grant.underlying_plan;
        current_subscription.status := qa_grant.underlying_status;
    end if;
    incoming_subscription := jsonb_populate_record(current_subscription, patch);
    -- The prior validation, mapping, replay and signed ordering all finish before
    -- projection. A rejected/stale update never mutates the underlying QA tuple.
    qa_projection := private.qa_pro_project_subscription_authority(mapped_owner_id,
        incoming_subscription.provider, incoming_subscription.plan, incoming_subscription.status,
        incoming_subscription.cloud_retention_deadline);
    incoming_subscription.provider := qa_projection->>'provider';
    incoming_subscription.plan := qa_projection->>'plan';
    incoming_subscription.status := qa_projection->>'status';
    incoming_subscription.cloud_retention_deadline := (qa_projection->>'cloud_retention_deadline')::timestamptz;
    if has_owner then
        update public.subscriptions set
            provider = incoming_subscription.provider,
            plan = incoming_subscription.plan,
            status = incoming_subscription.status,
            storekit_product_id = incoming_subscription.storekit_product_id,
            storekit_original_transaction_id = incoming_subscription.storekit_original_transaction_id,
            storekit_app_account_token = incoming_subscription.storekit_app_account_token,
            storekit_environment = incoming_subscription.storekit_environment,
            app_store_status = incoming_subscription.app_store_status,
            app_store_auto_renew_status = incoming_subscription.app_store_auto_renew_status,
            app_store_notification_type = incoming_subscription.app_store_notification_type,
            app_store_notification_uuid = incoming_subscription.app_store_notification_uuid,
            app_store_last_transaction_id = incoming_subscription.app_store_last_transaction_id,
            app_store_signed_at = incoming_subscription.app_store_signed_at,
            current_period_end = incoming_subscription.current_period_end,
            entitlement_expires_at = incoming_subscription.entitlement_expires_at,
            grace_period_expires_at = incoming_subscription.grace_period_expires_at,
            cloud_retention_deadline = incoming_subscription.cloud_retention_deadline,
            cloud_retention_deleted_at = incoming_subscription.cloud_retention_deleted_at,
            expiration_warning_sent_at = incoming_subscription.expiration_warning_sent_at,
            revoked_at = incoming_subscription.revoked_at,
            last_verified_at = incoming_subscription.last_verified_at
        where subscriptions.id = current_subscription.id
        returning subscriptions.* into saved_subscription;
    else
        insert into public.subscriptions(
            owner_id, provider, plan, status, storekit_product_id,
            storekit_original_transaction_id, storekit_app_account_token, storekit_environment,
            app_store_status, app_store_auto_renew_status, app_store_notification_type,
            app_store_notification_uuid, app_store_last_transaction_id, app_store_signed_at,
            current_period_end, entitlement_expires_at, grace_period_expires_at,
            cloud_retention_deadline, cloud_retention_deleted_at, expiration_warning_sent_at,
            revoked_at, last_verified_at
        ) values (
            mapped_owner_id, incoming_subscription.provider, incoming_subscription.plan, incoming_subscription.status,
            incoming_subscription.storekit_product_id, incoming_subscription.storekit_original_transaction_id,
            incoming_subscription.storekit_app_account_token, incoming_subscription.storekit_environment,
            incoming_subscription.app_store_status, incoming_subscription.app_store_auto_renew_status,
            incoming_subscription.app_store_notification_type, incoming_subscription.app_store_notification_uuid,
            incoming_subscription.app_store_last_transaction_id, incoming_subscription.app_store_signed_at,
            incoming_subscription.current_period_end, incoming_subscription.entitlement_expires_at,
            incoming_subscription.grace_period_expires_at, incoming_subscription.cloud_retention_deadline,
            incoming_subscription.cloud_retention_deleted_at, incoming_subscription.expiration_warning_sent_at,
            incoming_subscription.revoked_at, incoming_subscription.last_verified_at
        ) returning subscriptions.* into saved_subscription;
    end if;
    return jsonb_build_object('stored', true,
        'mapping_status', case when is_claim then 'claimed' else 'updated' end,
        'subscription', to_jsonb(saved_subscription));
end;
$$;

revoke all on function private.apply_storekit_subscription_authority_with_qa(jsonb, uuid)
    from public, anon, authenticated, service_role;
grant execute on function private.apply_storekit_subscription_authority_with_qa(jsonb, uuid) to service_role;

-- Resolve the private function when this SQL body is created. The service role
-- keeps its existing API and EXECUTE capability without acquiring broad USAGE
-- on the private schema (which also holds separately parked research objects).
create or replace function public.apply_storekit_subscription_authority(
    authority_update jsonb, claim_owner_id uuid default null
)
returns jsonb language sql security invoker set search_path = ''
begin atomic
    select private.apply_storekit_subscription_authority_with_qa(authority_update, claim_owner_id);
end;
revoke all on function public.apply_storekit_subscription_authority(jsonb, uuid)
    from public, anon, authenticated, service_role;
grant execute on function public.apply_storekit_subscription_authority(jsonb, uuid) to service_role;

-- Feature access alternatives preserve every existing normal-user predicate.
create or replace function public.current_user_has_active_pro()
returns boolean language sql stable security definer set search_path = ''
as $$
    select private.has_qa_pro_access((select auth.uid()))
        or (private.free_pro_beta_account_eligible() and case
        when private.paid_features_enabled() then exists (
            select 1 from public.subscriptions
            where owner_id = (select auth.uid())
                and provider = 'storekit' and plan = 'studioSubscription' and status = 'active'
                and app_store_status = 'active' and entitlement_expires_at > now()
                and revoked_at is null and last_verified_at is not null
        )
        when private.free_pro_access_enabled() then public.current_user_has_free_pro_access()
        else exists (
            select 1 from public.subscriptions
            where owner_id = (select auth.uid())
                and plan = 'studioSubscription' and status = 'active'
                and (entitlement_expires_at is null or entitlement_expires_at > now())
                and revoked_at is null
        )
    end);
$$;
revoke all on function public.current_user_has_active_pro() from public, anon;
grant execute on function public.current_user_has_active_pro() to authenticated, service_role;

create or replace function private.publish_forum_chart_post(
    target_post_id uuid,
    target_owner_id uuid,
    target_byte_size bigint,
    target_sha256 text
)
returns jsonb language plpgsql security definer set search_path = ''
as $$
declare
    account_record auth.users%rowtype;
    post_record public.forum_chart_posts%rowtype;
    paid_record public.subscriptions%rowtype;
    allowed boolean;
    paid_features boolean;
begin
    -- target_owner_id is supplied only by the authenticated Edge handler, never
    -- taken from its JSON body. Clients cannot execute either RPC implementation.
    select * into account_record from auth.users
    where id = target_owner_id for update;
    if not found or account_record.deleted_at is not null
        or account_record.is_anonymous is true
        or (account_record.banned_until is not null and account_record.banned_until > now())
        or (account_record.email_confirmed_at is null and account_record.phone_confirmed_at is null) then
        raise exception 'Forum publishing access is no longer available' using errcode = '42501';
    end if;

    -- Each statement after the account lock sees a freshly committed membership
    -- choice under READ COMMITTED. Existing and initially absent rows are covered
    -- by the setter's account mutex. Do not reuse the Edge admission snapshot.
    -- Serializes publication with the administrative paid rollout update.
    -- A release switch completed before this lock cannot retain beta authority.
    select enabled into paid_features from private.ichart_paid_feature_policy
    where singleton for share;
    -- The account FOR UPDATE lock above serializes this decision with QA
    -- grant/revoke. A fresh owner-bound grant is an access alternative, never
    -- fabricated Apple authority or permission to bypass provenance/quota.
    if private.has_qa_pro_access(target_owner_id) then
        allowed := true;
    elsif not coalesce(paid_features, false) and private.free_pro_access_enabled() then
        select coalesce((select participating from private.free_pro_beta_memberships
            where owner_id = target_owner_id), true) into allowed;
    else
        -- Preserve the existing paid-policy fallback without creating a grant.
        -- A subscription update/revocation cannot complete across this lock.
        select * into paid_record from public.subscriptions
        where owner_id = target_owner_id for update;
        allowed := found and paid_record.plan = 'studioSubscription' and paid_record.status = 'active'
            and paid_record.revoked_at is null and case
                when paid_features then paid_record.provider = 'storekit'
                    and paid_record.app_store_status = 'active'
                    and paid_record.entitlement_expires_at > now()
                    and paid_record.last_verified_at is not null
                else paid_record.entitlement_expires_at is null or paid_record.entitlement_expires_at > now()
            end;
    end if;
    if allowed is not true then
        raise exception 'Forum publishing access is no longer available' using errcode = '42501';
    end if;

    select * into post_record from public.forum_chart_posts
    where id = target_post_id for update;
    if not found then
        raise exception 'Forum post changed before publication' using errcode = '55000';
    end if;
    if post_record.owner_id <> target_owner_id then
        raise exception 'Forum post belongs to a different account' using errcode = '42501';
    end if;
    -- Repeated eligible requests do not rewrite provenance or publication time.
    if post_record.status in ('published', 'flagged') then
        return to_jsonb(post_record);
    end if;
    if post_record.status <> 'pending' then
        raise exception 'Only pending forum posts can be published' using errcode = '55000';
    end if;
    if post_record.pdf_storage_bucket <> 'forum_chart_pdfs'
        or post_record.pdf_storage_path <> target_owner_id::text || '/' || target_post_id::text || '.pdf'
        or target_byte_size is null or target_byte_size <= 0 or target_byte_size > 10485760
        or lower(btrim(coalesce(target_sha256, ''))) !~ '^[a-f0-9]{64}$' then
        raise exception 'Forum PDF provenance input is invalid' using errcode = '22023';
    end if;
    perform 1 from storage.objects
    where bucket_id = 'forum_chart_pdfs' and name = post_record.pdf_storage_path
        and storage.extension(name) = 'pdf' for share;
    if not found then
        raise exception 'Forum PDF storage object is unavailable' using errcode = '22023';
    end if;

    -- Both provenance and visibility change in this transaction; an exception
    -- rolls them back together. Withdrawal/removal wins if it completed first.
    perform private.finalize_forum_chart_post_pdf(target_post_id, target_byte_size, target_sha256);
    update public.forum_chart_posts set status = 'published', published_at = now()
    where id = target_post_id and status = 'pending' returning * into post_record;
    if not found then
        raise exception 'Forum post changed before publication' using errcode = '55000';
    end if;
    return to_jsonb(post_record);
end;
$$;
revoke all on function private.publish_forum_chart_post(uuid, uuid, bigint, text)
    from public, anon, authenticated, service_role;
grant execute on function private.publish_forum_chart_post(uuid, uuid, bigint, text) to service_role;

create or replace function private.current_user_has_paid_setlist_cloud()
returns boolean language sql stable security definer set search_path = ''
as $$
    select private.has_qa_pro_access((select auth.uid())) or exists (
        select 1 from auth.users users
        join public.subscriptions subscription on subscription.owner_id = users.id
        where users.id = (select auth.uid())
            and users.deleted_at is null and users.is_anonymous is not true
            and (users.banned_until is null or users.banned_until <= now())
            and (users.email_confirmed_at is not null or users.phone_confirmed_at is not null)
            and subscription.provider = 'storekit'
            and subscription.plan = 'studioSubscription' and subscription.status = 'active'
            and subscription.app_store_status = 'active'
            and subscription.entitlement_expires_at > now()
            and subscription.revoked_at is null and subscription.last_verified_at is not null
            and not exists (select 1 from private.pdf_setlist_deletion_fences fence where fence.owner_id = users.id)
    );
$$;
revoke all on function private.current_user_has_paid_setlist_cloud() from public, anon, authenticated, service_role;
grant execute on function private.current_user_has_paid_setlist_cloud() to anon, authenticated;

comment on table private.qa_pro_access_grants is
'Private, revocable, non-expiring QA access authority. No Apple transaction is created. Underlying three-field subscription state is retained independently of its manual client projection.';
comment on function public.grant_qa_pro_access(uuid, bigint, text, text) is
'Service-only CAS QA grant. Initial expected revision is zero. No expiry, billing charge, global policy change or customer content write.';
comment on function public.revoke_qa_pro_access(uuid, bigint, text, text) is
'Service-only CAS revocation restoring latest underlying subscription fields and protecting cloud content for at least 30 days. Local clients observe revocation on their next successful entitlement refresh.';
