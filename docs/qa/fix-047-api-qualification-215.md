# FIX-047: online recognition qualification for Build 215

The request is to fix repeated reads of unchanged ink, then check efficiency,
accuracy, response time and local fallback in both chart styles without adding
stops to Write & Render. Build 214 remains the accepted physical-device baseline
until the replacement passes its combined checks, backup and installation.

## Repairs under test

- Target-relative stroke timing and atomic source-lease handoff keep an unchanged
  chord's HTTP work alive when an earlier chord clears. Publication still requires
  the current operation, current source and placement envelope. Manual Pencil
  callbacks retain only exact surviving prepared source; explicit cancellation,
  scope and mode resets clear ownership. See `fix-047-target-identity.md`.
- A 250 ms grace belongs to each new uncached source, rather than a page-wide
  debounce. Four working sources and eight FIFO waiters share their original
  five-second deadline. Known network loss returns current and queued work to
  the local reader immediately. Transient recovery does not bypass a rate-limit
  cooldown. No automatic retry loop or new render dialog is introduced.
- Server cancellation is forwarded to outstanding work. Technical observations
  gain random attempt identifiers, fixed model/schema metadata and numeric usage
  breakdowns. No ink, chord answer, account identifier or credential enters them.
  Cancellation is not evidence of a refund; missing token usage stays unknown.

The editor guide, How To, accessibility copy and Settings describe local fallback
when an online answer is unavailable or unusable. Barlines and endings stay local.
Automatic and Manual controls and review/ink-preservation behavior stay intact.

## Evidence and its limits

The first combined candidate executed 197 native tests: 194 passed and three
failed. Two failures exposed a genuine Manual lease gap, repaired separately.
The continuous-writing fixture was also extended beyond the existing two-second
structural maturity deadline without changing its 220 ms input cadence. The
eight-chord version retained the Automatic assertion that an earlier chord
renders before later writing ends, and exposed a separate real spacing failure:
a verified closing barline enlarged the selected source bounds, so an otherwise
separate next chord failed the generic word-gap requirement. This is a render
isolation issue, not an API response or maturity-clock failure. The retained red
must pass with a structural separator repair; increasing whitespace or dropping
the early-render assertion would not verify ordinary paper-style writing.
The repair permits an exact selected closing barline to separate retained ink
strictly to its right within the same verified row. Every other selected path
must lie wholly to the left of that boundary. It applies only to the structural
transaction; generic chord spacing, maturity, source coverage and placement
checks remain intact. Nearby unowned suffix ink before the boundary still blocks
consumption. The final gate includes the close-spacing positive and those source
ownership negatives, plus all four style/mode continuous editor paths.
The final combined native and signed-build receipts must name the same frozen
source; earlier focused results do not certify subsequent composition.

A controlled URLProtocol replay of nine saved source timelines measured 49,
46 and 40 mock uploads with 0, 150 and 250 ms grace respectively. The selected
250 ms window reduced this corpus's uploads by 18.4%, with up to a quarter second
of admission latency for an uncached source. This is not one request per chord,
measured production savings or a correct-render cost. Cache hits bypass grace.

The retained deployed-v4 observation window contained 455 terminal observations,
454 token-usage receipts and one timeout with unknown usage. Its recorded-token
estimate was $0.179944, using ordinary Terra input/output rates. Server latency
was 1,410 ms median and 2,066 ms nearest-rank p95. These observations lack a
correct-chord denominator and cannot establish accuracy. Separate month-to-date
OpenAI dashboard spend was $0.19 rounded to cents; the periods differ, so this is
not an exact invoice reconciliation. Provider thresholds were not enforced hard
caps; existing server limits count requests, not dollars.

The private live pilot is explicitly invoked in DEBUG through normal app
authentication. It attempts each of 11 cases once: nine prior regression samples
from one writer and two real barline controls. Expected labels never enter the
recognizer request. Raw private source is neither bundled nor committed. The
pilot records source hashes, normalized candidate, accepted policy text,
online provenance, timings and bounded technical events. Completion is not a
pass: trusted wrong answers count as wrong, and a null answer to a control is
not correct abstention unless its technical outcome distinguishes uncertainty
from timeout/error. These known samples cannot establish held-out population
accuracy, and direct crop recognition is not physical editor rendering.

## Completion boundaries

Final receipts live in the local FIX-047 QA packet, separate from source. Required
checks distinguish native editor/transport simulation, real API inference,
physical Pencil behavior and full stopped-app persistence readbacks. Any device
update requires current saved-work information and fresh stopped backups; the
standing install instruction does not prove unfinished review text is saved.

Only the already-authorized recognition endpoint is in the server repair scope.
Its JWT verification, model, prompt, quotas and six-field response remain intact.
Public free beta stays enabled, paid activation stays disabled, other workers
remain unchanged, and no training, source publication or release handoff is
implied by this qualification work. The existing source-keyed in-flight
coalescing behavior across an account switch remains an unqualified auth-context
boundary; token-scoped completed caching alone does not prove in-flight account
isolation.
