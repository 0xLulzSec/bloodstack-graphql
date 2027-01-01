# Changelog

All notable changes to this package are documented in this file.
The format follows Keep a Changelog, and versions follow semantic versioning.

## [Unreleased]

- Loopback HTTP transport (`transport.blood`), eliminating the
  no-network-I/O limitation: strict fail-closed HTTP/1.1 request
  parsing (POST only, exact configured path, single Host /
  Content-Length, no duplicate headers, obs-fold, transfer
  encoding, or trailing bytes), header/body caps enforced before
  execution and while reading from the socket (oversized declared
  bodies answered 413 from the head alone), generic transport
  errors that never echo request data, unknown request keys and
  `extensions` refused, batching off unless explicitly enabled.
  `http_listen_loopback` binds 127.0.0.1 by construction;
  `http_serve_one` / `http_serve_n` serve sequentially, one
  request per connection. No TLS: front it with a terminator you
  operate. Identity is never minted from headers or variables --
  the caller supplies the context or a per-request context hook --
  so `@auth` fragment/variable/header bypass stays closed, and
  depth/complexity/pagination caps apply unchanged. 8 new tests
  (123 total), including a real loopback socket exchange.
  `package.blood` gains `test_caps: [.Net, .Clock, .Scheduler]`;
  library `caps` stay `[]`.

- Audit 2026-12-31 (GraphQL-01..04 + cross-check): interface-field
  `@auth` spread-order bypass pinned by regression test (already
  closed upstream via interface-directive merging in
  `field_def_for`); pagination measurement over recursive input
  defaults now runs under a shared traversal budget instead of
  expanding exponentially; `size`/`page`/`offset`/`skip`/`rows`
  and related spellings are hard-capped like `first`, and unknown
  numeric arguments on list fields are charged as complexity
  multipliers; `value_json` is depth-capped, builder type
  references past 64 wrappers are rejected at schema validation,
  and node counting stops once a cap trips. A present-but-invalid
  context identity (`user: 0`, `user: {}`, object without an
  identity key) no longer authenticates and vetoes
  `authenticated: true`.
- Integration of main's differential r6/r7 hardening into this
  branch (the audit snapshot predated it): the 8 r6/r7 tests are
  restored (115 tests total, a superset of main's 110) with
  size-like pagination names, numeric-text page sizes, masked
  schema-shape/server-config errors, absent-variable schema
  defaults, and null/unreadable assumed-size charging. Offset /
  skip keep this branch's hard page-size cap in addition to
  main's scanned-row complexity charge (stricter than main).
## [0.1.2] - 2027-01-01

### Changed

- Workspace toolchain pin moved from Blood 0.0.28 to Blood 0.0.29; package patch version bumped for the 0.0.29 retest. SHA256SUMS regenerated (workflow file excluded; it is landed separately).

## [0.1.1] - 2027-01-01

### Added

- NOTICE file with copyright and license attribution, added after the v0.1.0 tag; patch release so the tagged tree carries it.


## [0.1.0] - 2026-12-31

### Security

- Differential-review hardening r7 (offset / null / masking
  residual). Offset: `offset` / `skip` arguments (direct, nested
  in input objects, variables, numeric text, defaults) now charge
  their scanned-row count against complexity, floored at the
  assumed list size, and negative offsets are rejected; they are
  not page-size-cap rejected, so ordinary paging past the cap
  (`offset: 100, limit: 10` under a 100 cap) still executes and
  deep offsets are bounded by `max_complexity`. Null: a null or
  unreadable page size charges the assumed list size wherever it
  nests and whatever other pagination arguments were provided
  (previously only a direct argument charged it, and only when
  it came first, so `filter: { limit: null }` on a connection
  type and `first: 1, limit: null` rode at multiplier 1), and an
  argument or input field present only as a variable the client
  did not provide no longer hides the schema default coercion
  applies in its place (`users(first: $n)` with `$n` absent
  against `first: Int = 100000` previously executed with the
  default unchecked; an explicitly provided null or small value
  still overrides it). Masking: a missing operation root and a
  field whose declared type does not exist collapse to
  `"internal error"` under masked limits instead of confirming
  which roots the server defines or naming the internal type.
  These can reject documents previous versions accepted (deep or
  negative offsets, absent-variable defaults over the cap, and
  complexity budgets that relied on uncharged null page sizes).

### Security

- Differential-review hardening r6 (masking / pagination /
  introspection residual). Pagination: page sizes declared
  under `size` / `rows` / `perpage` / `pagesize` / `maxCount` /
  `max_count` / `batchSize` / `batch_size` / `numResults` /
  `num_results` / `limitCount` / `limit_count` are now charged
  and cap-checked like `first` / `limit` (at 100000 they
  previously passed the production cap of 100 untouched), and
  numeric text page sizes are recognized in every shape a
  resolver might parse (`"1e5"`, `"100000.0"`, `"100_000"`),
  not only plain digits. Masking: schema-shape errors and
  server-misconfiguration errors (timeout without a clock,
  conflicting persisted-query registry) collapse to
  `"internal error"` under masked limits instead of leaking
  internal schema names past introspection-off; client-document
  validation and input errors stay specific, as documented.
  Introspection-off was re-probed through aliases, inline and
  named fragments, the mutation root, and unused fragments on
  introspection types: already `INTROSPECTION_DISABLED`, now
  pinned by a regression test. These can reject documents
  previous versions accepted (oversized page sizes under the
  new names or text shapes).

### Fixed

- External audit (2026-12-31): explicit `authenticated: false`
  (top level or under `auth`) now vetoes stale user/role/scope
  grants instead of falling through to them; non-ASCII text in
  quoted/block strings and JSON output is copied per character
  instead of byte-sliced (which trapped mid-character). Concrete
  `@auth`/resolver enforcement through interface and inline
  fragments, the `__typename` possible-type guard, and non-null
  denial bubbling are pinned by regression tests (102 total).

### Security

- Differential-review hardening r5 (unused fragments / batch hard
  cap / schema validation cache). Unused fragments are now
  validated standalone by default (`validate_unused_fragments`,
  on in every preset; opt out with
  `with_validate_unused_fragments(false)`): an unknown directive,
  field, argument, or type condition, or a cycle, inside a
  fragment the selected operation never spreads is a validation
  error instead of an unexamined payload for a later operation
  selection. They validate with no variable scope, and variables
  used only there still count as unused. Batching gains an
  additive opt-in hard cap, `with_max_batch_response_bytes(n)`
  (0/off in every preset, legacy accounting unchanged): the total
  serialized batch array, framing and per-item
  `RESPONSE_TOO_LARGE` envelopes included, must fit `n` bytes --
  envelope space is reserved per remaining item, an item whose
  envelope would not fit is answered `RESPONSE_TOO_LARGE`, and a
  cap below the minimal array answers one such envelope and
  executes nothing. Schema-side validation is cached under
  `schema_fingerprint(schema)` plus the input caps in a
  caller-held `SchemaValidationCache`
  (`validate_with_schema_cache`,
  `execute_json_with_schema_cache`,
  `execute_json_with_authz_and_schema_cache`); batch execution
  shares one cache internally instead of rescanning the schema
  twice per item. Any schema change, including direct field
  mutation, changes the fingerprint and rescans. `Limits` gains
  the two fields above, so direct `Limits { ... }` literals must
  add them. These can reject documents previous versions
  accepted (unused fragments that do not validate).

### Security

- Differential-review hardening r4 (parser work / schema shape /
  surrogate smuggling / scalar-list complexity / custom scalars /
  hook oracle / introspection). Parser: field position tracking is
  incremental and JSON duplicate-key checking sorts, so parsing is
  linear in document size (20k fields or arguments previously took
  seconds of quadratic rescanning before any limit could reject);
  argument lists and variable definitions are capped at 256 and
  input-object literals at 1000 fields in the parser. Lone unicode
  surrogates in string escapes are parse errors instead of
  silently vanishing (`"ADMIN\uD800"` no longer coerces to the
  enum value `ADMIN`, and a `__type` name cannot lose its tail).
  Schema shape fails closed at validation for SDL and builder
  schemas alike: root operation types must be object types (an
  interface root executed with the interface as concrete type, so
  a concrete field's `@auth` was never gathered), defined types
  must not shadow built-in scalars or the reserved `__` namespace
  (a user `type String` broke `__type(name:)` itself), enum values
  must not be `true`/`false`/`null`, union members must be defined
  object types listed once, and object/interface types must
  declare every field of every interface they implement
  transitively, with compatible field types and identical argument
  types and defaults (differing defaults made merged execution
  depend on occurrence order). Execution now uses the concrete
  type's field definition for merged fields. Complexity: leaf
  scalar lists charge their multiplier (`tags(first: 100)` and
  `[[String]]` cost 101, not 1). Custom scalars: non-finite floats
  (`1e999`) are rejected in literals, variables, and resolver
  output, and resolver output nested past the depth cap is a
  `SCALAR_COERCION_FAILED` error instead of an unbounded
  serializer recursion. Errors: serialized message truncation
  respects UTF-8 boundaries (byte-512 slicing inside a multi-byte
  character trapped). Authorization: an `Authz` hook denial answers
  `FORBIDDEN` instead of leaking an argument-coercion oracle, like
  the `@auth` gate. Introspection: `possibleTypes` lists object
  types only (sub-interfaces and invalid union members excluded),
  and `defaultValue` is a GraphQL literal (enum defaults unquoted,
  input-object keys unquoted) instead of JSON. These can reject
  schemas, documents, and responses previous versions accepted.

### Security

- Differential-review hardening r3 (batch aggregate / persisted /
  directive coercion / pagination names / union+interface trail /
  introspection / error masking / fragment depth / variable
  defaults). Authorization: interface policies now apply through
  the transitive interface closure (`interface Node implements
  Named` parses in SDL; a policy on `Named.secret` governs concrete
  types implementing only `Node`, including through union
  fragments). Batching: steps, timeout clock, response nodes, and
  coerced input are shared across batch items instead of resetting
  per item, each item gets only the remaining cumulative response
  byte room, and an item at exactly the cumulative cap no longer
  executes; items failing parse/validation/variable coercion charge
  no aggregate budget and answer per-item without vetoing valid
  siblings (previously a heavy-but-invalid item could block the
  whole batch). Input caps are cumulative across variables,
  arguments, and aliases of one operation. Persisted queries:
  conflicting duplicate registry entries fail closed
  (`PERSISTED_QUERY_MISMATCH`) instead of last-entry-wins;
  `add()` replacement, the NOT_FOUND/MISMATCH distinction, and
  caller-chosen `operationName` over multi-operation documents are
  documented. Directives/measurement: skipped fields, spreads, and
  inline fragments uniformly charge neither complexity, depth,
  aliases, nor pagination errors (directives inside still count,
  including under a skipped field), a fragment first measured
  skipped still reports its pagination cap when spread unskipped,
  variable-default flags measure as execution will run them, an
  overridden variable default is no longer charged (a provided
  pagination variable may now be rejected by the page-size cap
  during validation, before variable coercion reports its type),
  repeated `@skip`/`@include` is a validation error, and fragment
  cycles no longer also report a saturated directive count.
  Pagination: `pageLimit`/`page_limit`/`maxResults`/`max_results`
  are recognized page-size names; `size`/`offset`/`skip` remain
  unrecognized and are documented as a schema/resolver
  responsibility. Introspection: deprecated fields, enum values,
  input fields, and arguments are hidden unless
  `includeDeprecated: true` (previously always shown). Errors: at
  most 100 errors are returned/serialized, argument-coercion errors
  are charged against the response byte cap, errors stop being
  recorded once execution aborts, and variable names in messages
  render as `$name` instead of a literal `${name}` placeholder.
  Masking still does not hide schema existence (validation /
  `FORBIDDEN` oracle), documented in the README. These can reject
  or truncate responses previous versions accepted.

- Differential-review hardening (alias/fragment/directive/batch/
  persisted/authz/complexity/masking). Authorization: an `@auth` on
  a concrete field can no longer be bypassed by collecting the
  field through an interface fragment or alias, or by merging an
  interface occurrence first; policies gather from the collected
  and concrete definitions and every traversed type condition
  (union conditions included), and the policy gate runs before
  argument coercion (`FORBIDDEN`, not an argument oracle).
  `user: false` / `subject: ""` / `roles: [""]` are not an
  identity, and roles never satisfy scope requirements (or vice
  versa) — contexts relying on either break. Complexity: page
  sizes in `Float`, numeric-`String`, and list shapes are charged
  and cap-checked like `Int`; defaults are followed through input
  objects (`filter: {}` against `limit: Int = 100000`), unprovided
  pagination defaults are checked beside provided arguments,
  `first: 0` and null/unreadable page sizes still charge children,
  and nested list wrappers multiply. Expanded alias and directive
  counts are capped (`ALIAS_LIMIT_EXCEEDED` /
  `DIRECTIVE_LIMIT_EXCEEDED`); literally skipped selections are
  charged neither complexity, depth, nor aliases. Directives:
  `@skip`/`@include` on an operation or fragment definition are
  validation errors, and a non-boolean flag at execution (nullable
  variable explicitly nulled) excludes the selection with
  `BAD_USER_INPUT` instead of failing open. Batching:
  `execute_json_batch` caps batch size and aggregate
  complexity/aliases/directives under the single-operation limits,
  rejecting the whole batch before any resolver runs; malformed
  batches and `extensions` payloads execute nothing. Persisted
  queries: `PersistedQueries` + `execute_persisted_json` are an
  operator allowlist — unknown hash `PERSISTED_QUERY_NOT_FOUND`,
  mismatched supplied query `PERSISTED_QUERY_MISMATCH`, never
  client-registered. Masking/size: custom-scalar values and field
  errors are charged their real serialized bytes against the
  response cap, input string/key bytes against a new input byte
  cap, serialized error messages are truncated, duplicate JSON
  object keys are rejected, and names (aliases included) are
  capped at 256 characters. `Limits` gained `max_input_bytes`,
  `max_aliases`, `max_directives`, and `max_batch_size` fields
  (struct literals must add them or use a preset/`with_*` method);
  the presets bound all four, `limits(depth, complexity)` leaves
  them disabled as before.

- Weighted complexity and pagination caps: list fields and
  pagination arguments (`first`/`last`/`limit`/`count`/`take`/
  `pageSize`/`perPage`, including nested in input objects and
  schema defaults) multiply the cost of their children, page sizes
  above the cap or negative are rejected before resolvers run
  (literals, defaults, and variable values, re-measured in
  `execute`), and `__schema`/`__type` carry a base weight of 100.
  Response node/byte caps and input list/node caps bound expansion
  while values are completed/coerced, and a cooperative step
  budget plus caller-clock timeout stops further resolvers once
  exceeded (a timeout without a clock fails closed). This can
  reject list-heavy queries a plain field count accepted.
- Introspection can be disabled (`with_introspection(false)`;
  off in the new `production_limits()` preset, which also tightens
  every bound, masks resolver/internal error messages to
  "internal error" while keeping codes and paths, and never uses
  a zero bound). `__typename` keeps working with introspection
  off. `default_limits()` now also caps page size, response size,
  and input size; `limits(depth, complexity)` leaves those bounds
  disabled as before. `Limits` gained fields, so struct literals
  must add them or use a preset/`with_*` method.
- Concrete type resolution is strict: interface and union values
  must name a possible type through `__typename`, and object
  values naming a different type are refused
  (`ABSTRACT_TYPE_RESOLUTION_FAILED`) instead of resolving another
  type's fields. Overlapping fields sharing a response key must
  agree on name, arguments, directives, and type (mutually
  exclusive union branches may differ), in validation and again
  at field collection.
- Deep input coercion: variables, literal arguments, directive
  arguments, and declared defaults are coerced against their
  types (32-bit `Int`, finite `Float`, `ID` normalization, enum
  membership, list wrapping and caps, input-object unknown/
  repeated/missing-required fields and defaults, variable
  position compatibility) before resolvers run, with
  value-free `BAD_USER_INPUT` messages. Schema argument/input
  types must be input types and defaults must coerce. Output
  `Int` outside the 32-bit range and non-finite `Float` are now
  coercion errors instead of passing through.

- Fragment-expansion DoS closed: depth/complexity measurement is
  memoized per fragment (complexity saturates instead of
  overflowing), and validation and field collection expand each
  fragment once per selection set, so doubling fragments are
  rejected in time linear in the document size even with limits
  disabled. The parser caps nesting at 64 levels (selection sets,
  input values, type references, JSON), document/schema/JSON size
  at 4 MiB, and fragments/operations at 512 each; duplicate
  fragment, operation, type, field, argument, and enum-value
  definitions are refused.
- Per-field authorization: SDL `@auth` on fields, object types, and
  interfaces is recorded and enforced before resolvers and default
  resolution (authenticated / role / scope requirements read from
  the context), including interface policies a concrete type
  redefines without them. Denial is a `FORBIDDEN` field error.
  Added `Authz` hooks with optional deny-by-default mode
  (`execute_with_authz` and friends) and builder equivalents
  (`field_auth`, `require_role`, ...). Unknown or misplaced SDL
  directives are now schema errors instead of being silently
  dropped; `@deprecated` and `@specifiedBy` are recorded and
  surface in introspection. `FieldDef`, `TypeDef`, `ArgDef`, and
  `VariableDef` gained a `directives` field (and `TypeDef` an
  `enum_directives` field), so struct literals must add them.

- Library shape for registry listing (bloodbank): removed `entry` from the
  library manifest, declared `caps: []` (smallest true set; see manifest),
  moved the example program to the `examples/` workspace member, and pinned
  the toolchain in `workspace.blood`.

### Added

- Query parser for operations, aliases, arguments, variables,
  directives, and named and inline fragments, with line and column
  on parse errors.
- Schema definition through SDL (`parse_schema`) and a builder API,
  covering object, input, interface, enum, scalar, and union types.
- Validation of fields, arguments, directives, fragments, fragment
  cycles, and variable use before execution.
- Resolver execution over plain values with default field
  resolution, field merging, `@skip` / `@include`, non-null
  bubbling, list wrapping, and scalar and enum coercion.
- Introspection through `__typename`, `__schema`, and `__type`.
- Depth and complexity limits measured after fragment expansion.
- Structured error envelope with message, locations, path, and
  `extensions.code`; JSON variables in and JSON response out.

### Known limitations

- No network I/O of its own: the caller supplies the query and
  variables and serves the response from its own transport.
- Overlapping-fields conflicts wholly inside an unused fragment are
  not checked (documented in the README; validation of unused
  fragments can be opted out with `with_validate_unused_fragments(false)`).

Tested with Blood toolchain 0.0.28.
