# Ongoing QA Pro access

This feature gives an administrator-approved, verified iChart account Pro access
for ongoing product QA. The grant belongs to the account and survives app
updates. It has no automatic expiry and can be revoked. Account identity and
individual grant receipts belong in the private release records, never in this
document or a migration seed.

TestFlight membership is independent. A tester can remain an external tester
without receiving an App Store Connect team role. Membership persists across
builds, but the release operator must make each appropriate normal build
available to that tester or group, including any required Apple Beta Review.
Do not automatically distribute isolated billing or development builds as normal
product QA updates.

## Authority and access

- `private.qa_pro_access_grants` is server administered. An ordinary app account
  cannot create, edit, revoke or inspect another account's grant.
- The grant has revision-checked administrative operations and an audit trail.
- An active grant projects the existing supported `manual` provider,
  `studioSubscription` plan and `active` access status into the account's
  subscription response. No Apple product, transaction, signature, verification
  timestamp or paid-through date is invented.
- Genuine Apple updates continue to be validated and recorded. The latest
  underlying provider, plan and status are preserved separately so that an
  Apple expiry or refund cannot erase the QA grant and revocation can restore
  the latest actual underlying state.
- The same QA authority is checked by chart/cloud Pro admission, locked Forum
  publication and private PDF/setlist backup and storage admission. Account
  eligibility, ownership and deletion fences still apply.
- Ordinary manual subscription rows do not qualify for the QA exception. Other
  accounts continue through the existing verified StoreKit or free-offer rules.

The global paid-access phase, public free-offer policy, Apple prices and
subscription notification URLs are separate operations. This feature does not
change them.

## Administrative grant and revocation

Use only the reviewed, deployed migration and the administrator's existing
authenticated service connection. Confirm the account against the user's
request before preparing any write. The service-only interfaces are:

```sql
select public.qa_pro_access_status(:owner_id);
select public.grant_qa_pro_access(
  :owner_id, :expected_revision, :reason, :actor
);
select public.revoke_qa_pro_access(
  :owner_id, :expected_revision, :reason, :actor
);
```

The initial grant expects revision zero. Use the returned revision for later
changes. A stale revision is an error, not permission to overwrite a newer
decision. Inspect the current status and resolve the discrepancy before retrying.
Record the actual owner identity, approval, preimage, revision and verification
privately. Do not paste a privileged key into a command or commit.

Revocation restores the latest underlying access state. It also preserves a
server-owned cloud retention floor of at least 30 days so an old Apple expiry
cannot immediately dispose of backups created during QA access. Existing
retention pauses and account-deletion behavior are not automatically changed.
Grant and revocation do not delete charts, ink, PDFs or setlists.

If an account temporarily loses eligibility, its QA access stops. An accepted
Apple update during that period may replace the client projection with the
underlying subscription state. After eligibility returns, inspect status and
the subscription tuple. If the grant is active but the client tuple is no longer
manual Pro, revoke at the current revision, then grant at the returned revision.
This explicit reconciliation restores the projection without inventing Apple
state. Repeating a same-state grant alone is a no-op. Preserve the audit receipts
and verify both client access and the retained underlying tuple afterward.

For a feature rollback, revoke all active QA grants through these reviewed CAS
operations and verify their latest underlying subscription state before restoring
the prior functions or removing grant support. A source revert alone is unsafe:
it could leave a manual client projection without the matching server authority.

## Client compatibility and limits

The released 2.0.1 (230) client already understands a server-owned active manual
subscription record. Its ordinary claim response and fresh signed-in
subscription read both need the same projection. The compatibility proof must
use those actual source models and the migration's real projected output.

An existing client displays its ordinary Pro label; it does not display a new
QA badge or hide every purchase action. A QA grant is not a local Apple receipt.
Build 230 can fall back to Basic/unavailable after an unsuccessful server refresh
without a valid local StoreKit entitlement. This backend feature therefore does
not establish a new offline QA lease. An already displayed unbounded manual Pro
snapshot also changes on refresh, so server revocation and local UI revocation
are separate observations.

Use a separate account for purchase, restore and expiry acceptance. A QA grant
intentionally keeps independent Pro access active and would mask a subscriber's
normal downgrade in a billing test.

## Required verification

Before a live grant, retain the exact source and migration hash and verify:

1. Synthetic admin-only grant, revision conflicts, eligibility and account
   isolation; ordinary authenticated/anonymous callers cannot self-grant.
2. Chart/cloud, Forum, PDF and setlist admission for the grantee and denial for
   an unchanged control account.
3. Genuine StoreKit claims/notifications, duplicate and stale ordering,
   foreign-owner rejection, expiry/refund during QA and latest-state restoration.
4. Actual PostgreSQL competing-session behavior for grant/revoke, publication,
   storage and account deletion; a single-session engine is not race evidence.
5. Retention preservation and unchanged saved content on revoke.
6. Actual shipped client model/recovery compatibility with synthetic projected
   records, separately from physical tester confirmation.
7. The current production migration/function baseline, production auto-deploy
   OFF, targeted deployment and an account-only verification readback.

The automated suites are `scripts/test_qa_pro_access_grants.mjs` and
`scripts/test_qa_pro_access_concurrency.py`. Their results are evidence only when
actually executed against the exact candidate. Preparing this document does not
mean the feature or an individual grant has been deployed.
