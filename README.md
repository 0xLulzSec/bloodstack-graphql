# bloodstack-graphql

GraphQL execution in pure Blood: a query parser, schema definition in
SDL or through a builder API, resolver execution over plain values,
introspection, structured errors, and production limits: weighted
complexity with pagination caps, response and input caps, a
cooperative timeout, optional introspection shutdown, and error
masking.
No dependencies beyond the standard library. The caller hands in a
query string plus variable values and gets a response value or a JSON
response string back, ready to serve from any transport -- or use the
built-in loopback HTTP transport (`http_listen_loopback` /
`http_serve_n`, below).

## What it covers

- **Query parser.** Shorthand and named operations (`query`,
  `mutation`, `subscription`), aliases, arguments with every literal
  kind (int, float, string with escapes and unicode surrogate pairs,
  block strings with dedent, boolean, null, enum, list, input
  object), variables with types and defaults, directives, named and
  inline fragments, comments, and insignificant commas. Parse errors
  carry line and column.
- **Schema definition, two ways.** `parse_schema` reads SDL: object,
  input, interface, enum, scalar, and union types, `implements`,
  argument defaults, descriptions, directive definitions, and an
  optional `schema { ... }` block naming the root operation types
  (the conventional `Query` / `Mutation` / `Subscription` names are
  picked up when no block is present). The builder API
  (`Schema.new`, `object_type`, `field_args`, `arg_default`, ...)
  constructs the same schema value in code. Schema shape is
  validated fail-closed for both routes: root operation types must
  be object types, defined types must not shadow the built-in
  scalars or the reserved `__` namespace, enum values must not be
  `true` / `false` / `null`, union members must be defined object
  types listed once, and every object/interface type must declare
  the fields of every interface it implements (transitively) with
  compatible field types and identical argument types and
  defaults -- so merged-field execution never depends on
  occurrence order and a concrete type's `@auth` cannot hide
  behind an abstract root or an undeclared interface field.
- **Validation before execution.** Unknown fields, arguments, and
  directives; required arguments; selection sets on leaf fields and
  their absence on object fields; unknown fragments, fragment
  cycles, and fragments on unknown or non-composite types;
  variables used but not defined and defined but never used;
  overlapping fields that share a response key but disagree on
  name, arguments, directives, or type (mutually exclusive union
  branches may differ); and literal argument values checked
  against their declared types. Validation failures are request
  errors: an `errors` array with no `data` key. When a depth or
  complexity limit is breached, validation rejects on the limit
  alone instead of spending more work on the document.
- **Resolver execution.** Fields resolve from the parent object by
  default. A registered resolver for `Type.field` receives the parent
  value, the deep-coerced arguments as an object (defaults applied,
  absent variables omitted), and a caller-supplied context value, and
  returns a value or an error string. A resolver registered for the
  concrete type wins over one registered for the interface or union
  the field was collected through. Repeated response keys merge
  their sub-selections, `@skip` / `@include` are honoured on fields
  and fragments, and interface and union values must name a possible
  concrete type through a `__typename` entry in the value: an
  unknown, non-object, non-implementing, or missing `__typename` is
  an `ABSTRACT_TYPE_RESOLUTION_FAILED` field error, never a guess,
  and an object value naming a different type is refused the same
  way, so another type's fields cannot resolve through a spoofed
  `__typename`.
- **Result coercion.** Non-null positions bubble null upward exactly
  as the specification requires, single values wrap into lists,
  enums check membership, and the built-in scalars coerce with the
  usual rules (`ID` accepts integers, `Float` accepts integers,
  `Int` accepts integral floats). Custom scalars pass values
  through, except that non-finite floats and values nested past
  the depth cap are coercion errors in both directions.
- **Introspection.** `__typename` on any object, plus `__schema` and
  `__type(name:)` on the query root: type kinds, fields with
  argument definitions and defaults, enum values, input fields,
  interfaces (transitive closure), possible types (object types
  only), directives, `defaultValue` rendered as a GraphQL literal
  (enum defaults unquoted), and `NON_NULL` / `LIST`
  wrapper chains through `ofType`; deprecated fields, enum values,
  input fields, and arguments are hidden unless
  `includeDeprecated: true` is passed, as the specification
  defaults. Introspection can be turned off
  (`with_introspection(false)`, and off in the production preset):
  `__schema` / `__type` and fragments on introspection types are
  then `INTROSPECTION_DISABLED` request errors, while `__typename`
  keeps working. When it is on, `__schema` / `__type` carry a
  complexity base weight of 100, and deny-by-default authorization
  denies them unless the hook explicitly allows them.
- **Weighted complexity, pagination, and size/time budgets.**
  Every operation is measured after fragment expansion. Depth is
  the deepest field nesting. Complexity is weighted, not a plain
  field count: a field costs 1 (100 for `__schema` / `__type`)
  plus its children's cost times a multiplier — the pagination
  argument (`first` / `last` / `limit` / `count` / `take` /
  `pageSize` / `page_size` / `perPage` / `per_page` /
  `pageLimit` / `page_limit` / `maxResults` / `max_results` /
  `size` / `rows` / `perpage` / `pagesize` / `maxCount` /
  `max_count` / `batchSize` / `batch_size` / `numResults` /
  `num_results` / `limitCount` / `limit_count`, plus offset-style
  `offset` / `skip` charged by rows scanned (below),
  directly or nested in an input object
  such as `filter: { limit: 10 }`) when one is present, an assumed
  list size of 10 for other list fields, and 1 otherwise, so
  `users(first: 100) { friends(first: 100) { name } }` costs
  1 + 100 * (1 + 100), not 3. A leaf scalar list charges its
  multiplier too: `tags(first: 100)` and `[[String]]` each cost
  101, like an object list of the same page size. Pagination values above the page-size
  cap, or negative, are rejected before any resolver runs, whether
  they arrive as literals, schema defaults, or variables
  (`validate` measures literals and defaults; `execute`
  re-measures with the coerced variables). Breaches are request
  errors with `DEPTH_LIMIT_EXCEEDED` / `COMPLEXITY_LIMIT_EXCEEDED`
  / `PAGINATION_LIMIT_EXCEEDED` codes. Page sizes are recognized in
  every shape a schema might declare them — `Int`, `Float`
  (`100000.0`), numeric `String` (`"100000"`, `"1e5"`, `"100000.0"`,
  `"100_000"`), or a list of sizes —
  and defaults are followed through input objects, so
  `users(filter: {})` against `input Filter { limit: Int = 100000 }`
  is charged for the page size coercion will actually apply; an
  unprovided pagination default is checked even when another
  pagination argument is provided -- including when the argument
  is present only as a variable the client did not provide, which
  coercion omits in favour of that default (an explicitly
  provided null or small value does override it) -- `first: 0`
  still charges its children once, a null or unreadable page size
  charges the assumed list size wherever it nests and whatever
  other pagination arguments were provided, and nested list
  wrappers multiply (`[[User]]` is 10 x 10, not 10). Offset-style
  `offset` / `skip` arguments charge their scanned-row count
  against complexity, floored at the assumed list size, and a
  negative offset is rejected; this branch also hard-caps them at
  `max_page_size` (stricter than main), so deep offsets report
  both pagination and complexity breaches. Skipped selections
  (`@skip(if: true)` / `@include(if: false)`, including a variable
  flag whose declared default or provided value skips) are charged
  neither complexity, depth, aliases, nor pagination errors --
  uniformly for fields, fragment spreads, and inline fragments --
  while directives inside the skipped subtree still count against
  the directive cap. A variable default the client overrode is not
  charged as if it will be used: execution measures with the
  provided values (standalone `validate` measures literals and
  declared defaults). Expanded alias and
  directive counts are capped separately
  (`ALIAS_LIMIT_EXCEEDED` / `DIRECTIVE_LIMIT_EXCEEDED`, directives
  counted even on skipped fields), so aliased mutations cannot
  spray past the complexity budget one cheap field at a time.
  Measurement is memoized per
  fragment and validation/field collection expand each fragment
  once per selection set, so fragments that spread a doubling
  fragment (2^30 expanded fields from a small query) are measured
  and rejected in time linear in the document size, with complexity
  saturating instead of overflowing. The parser additionally caps
  nesting (64 levels in selection sets, input values, type
  references, and JSON), document size (4 MiB), fragment and
  operation counts (512 each), argument lists and variable
  definitions (256 each), input-object literals (1000 fields),
  and name length (256 characters, aliases included), and refuses
  duplicate fragment, operation, and type definitions. Parser
  work is linear in document size: position tracking is
  incremental and duplicate-key checks sort instead of rescanning,
  so a hostile document cannot make parsing quadratic before a
  limit rejects it. Lone unicode surrogates in string escapes are
  parse errors, never silently dropped (which would turn
  `"ADMIN\uD800"` into the enum value `ADMIN`).
- **Response, input, and execution budgets.** Completed response
  values are counted against node and approximate byte caps while
  the response is being built, so an enormous resolver list cannot
  expand into an enormous response (`RESPONSE_TOO_LARGE`, already
  completed siblings preserved); custom-scalar values are charged
  their real nested byte size (strings and keys included), and
  field errors are charged their serialized size, so neither can
  expand the envelope past the byte cap, argument-coercion errors
  are charged the same way, and at most 100 errors are returned or
  serialized, so error amplification cannot expand the envelope
  either. Coerced input lists, total input nodes, and total input
  bytes (string and key bytes included) are capped cumulatively
  across variables, arguments, aliases, and batch items, so
  splitting an input does not multiply the cap. Execution has a cooperative
  budget checked between fields and list items: a step cap
  (`EXECUTION_BUDGET_EXCEEDED`) and a millisecond timeout
  (`EXECUTION_TIMEOUT`) driven by a caller-supplied monotonic
  clock, since this package holds no clock capability of its own.
  A single resolver that blocks forever cannot be interrupted, but
  no further field resolves once the budget passes; configuring a
  timeout without a clock fails closed with
  `TIMEOUT_CLOCK_REQUIRED` instead of running unbounded.
- **Deep input coercion.** Variable values, literal arguments,
  directive arguments, and declared defaults are coerced against
  their types before any resolver runs: scalars check kind
  (GraphQL `Int` is 32-bit, `Float` must be finite, `ID` accepts
  and normalizes integers), enums check membership (unquoted in
  literals, strings in variables), lists wrap single values,
  input objects reject unknown or repeated fields, require
  non-null fields without defaults, and apply field defaults, and
  a variable must fit the nullability/list structure of the
  position it fills. Failures are `BAD_USER_INPUT` request errors
  (or field errors for argument coercion at execution) whose
  messages name the position and expected type, never the supplied
  value. Custom scalars pass values through, counted against the
  input caps.
- **Limit presets.** `default_limits()` allows depth 12, weighted
  complexity 1000, page size 1000, 10000 response nodes / 1 MiB,
  input lists of 1000, 1 MiB of input bytes, 100 aliases, 200
  directives, batches of 10, introspection on, and unmasked errors.
  `production_limits()` tightens every bound (depth 10, complexity
  500, page size 100, 5000 nodes / 512 KiB, input lists of 100,
  512 KiB of input bytes, 30 aliases, 100 directives, batches of 5,
  a 2s timeout, introspection off, masked errors) with no bound at
  zero; attach the clock with `production_limits_with_clock(clock)`
  or `with_clock`. Individual bounds adjust through `with_*`
  methods (`with_max_depth`, `with_max_page_size`,
  `with_max_response_nodes`, `with_timeout_ms`,
  `with_introspection`, `with_mask_errors`, ...); setting a bound
  to 0 disables that check and is always an explicit call.
  `limits(depth, complexity)` sets only those two and leaves the
  other bounds disabled, for trusted queries. Two further limit
  fields are not bounds: `validate_unused_fragments` (on in every
  preset, below) and `max_batch_response_bytes` (0/off in every
  preset, below).
- **Per-field authorization.** `@auth` in SDL — on a field, an
  object type, or an interface — is recorded and enforced before
  any resolver or default parent-object resolution runs:
  `@auth` requires an authenticated context, `@auth(role: "ADMIN")`
  / `@auth(roles: [...])` require any listed role, and
  `@auth(scope: "tokens:read")` / `@auth(scopes: [...])` require
  any listed scope. Roles and scopes are read from the context
  value (`roles`/`role`, `scopes`/`scope`, at the top level or
  under `auth`, each a string or list of strings; authentication
  via `authenticated: true`, a valid `user`/`subject` identity
  (non-empty string, positive integer id, or an object carrying
  one under `id`/`sub`/`subject`/`user`/`username`/`name`/`email`),
  or any non-empty role/scope — `user: false`, `user: 0`,
  `user: {}`, `subject: ""`, and `roles: [""]` are not an identity,
  a present-but-invalid identity vetoes `authenticated: true`, and
  a role never satisfies a
  scope requirement or vice versa). Interface policies apply
  transitively (`interface Node implements Named` in SDL, or the
  builder equivalent: a policy on `Named.secret` governs a concrete
  type that implements only `Node`). An `@auth` on an interface
  field stays in force when the concrete type redefines the field,
  and an `@auth` on the concrete field stays in force when the
  field is collected through an interface fragment or alias:
  policies are gathered from the collected definition, the concrete
  definition, and every type condition traversed to reach the field
  (union conditions included), with merged occurrences unioning
  their policies so occurrence order cannot pick the weakest one.
  The policy gate runs before argument coercion, so a denied field
  answers `FORBIDDEN`, never an argument-shape oracle. Denial is a `FORBIDDEN`
  field error with a null value (bubbling through non-null
  positions) and the resolver is never invoked. The builder API
  equivalent is `field_auth` / `field_args_auth` /
  `FieldDef.require_role` / `TypeDef.require_role`. For custom
  policy, `execute_with_authz` / `execute_query_with_authz` /
  `execute_json_with_authz` take an `Authz` hook
  `(context, type, field, args) -> bool` that must also allow the
  field (a hook denial likewise answers `FORBIDDEN` rather than
  an argument-coercion error); `Authz.deny_by_default()` (or `deny_by_default_with(hook)`)
  denies every field that carries no `@auth` policy unless the
  hook explicitly allows it (`__typename` is always allowed).
  SDL directives are never silently dropped: only `@auth`,
  `@deprecated`, and `@specifiedBy` are accepted, each only where
  it is recorded and enforced (deprecation and `specifiedByURL`
  surface in introspection); anything else is a schema error.
- **Structured errors.** The response envelope follows the
  specification: `data` when execution ran (null when a non-null
  root field bubbled), `errors` when anything was recorded. Each
  error carries `message`, `locations` and `path` when known, and an
  `extensions.code` such as `GRAPHQL_PARSE_FAILED`,
  `GRAPHQL_VALIDATION_FAILED`, `BAD_USER_INPUT`, `FIELD_ERROR`,
  `NON_NULL_VIOLATION`, or `SCALAR_COERCION_FAILED`. Field errors
  keep partial data for sibling fields. With error masking on (the
  production preset), resolver messages and coercion details that
  could echo resolver-returned values are replaced with
  `"internal error"`, keeping the code and path; validation and
  input errors stay specific because they describe the client's
  own query. Masking therefore does not hide schema existence: a
  protected field (`FORBIDDEN`), an unknown field, and a literal
  argument error on a protected field remain distinguishable even
  with introspection off, as in standard GraphQL validation.
  Schema-shape errors (an interface field the client never
  queried, a reserved type name, a broken schema default, a
  missing operation root, a field whose declared type does not
  exist) and server-misconfiguration errors (a timeout with no
  clock, a conflicting persisted-query registry) are not the
  client's document, so masking collapses those to
  `"internal error"` too, keeping the code; call `validate` with
  unmasked limits for schema diagnostics.
- **JSON in and out.** `execute_json` takes variables as a JSON
  object string and returns the response as a JSON string;
  `parse_json` and `value_json` are exposed for callers wiring their
  own transport. Duplicate JSON object keys are rejected, never
  first-wins or last-wins.
- **Loopback HTTP transport.** `handle_http_request` parses one raw
  HTTP/1.1 request strictly and fail-closed (POST only, exact
  configured path, one Host and one Content-Length, no duplicate
  headers, no obs-fold, no `Transfer-Encoding` / `Expect` /
  `Upgrade`, JSON content type only, body exactly Content-Length --
  trailing bytes and pipelining are rejected whole), caps header and
  body sizes before execution, and answers generic error envelopes
  that never echo request bytes, header values, JSON keys, or
  variable values. Unknown request keys, `extensions` included, are
  refused; batched arrays are off unless `allow_batch` is set.
  `http_listen_loopback(port)` binds 127.0.0.1 by construction (no
  host parameter to widen) and `http_serve_one` / `http_serve_n`
  answer connections sequentially, enforcing the same caps while
  reading -- an oversized declared body is answered 413 from the
  head alone. There is no TLS in this package: this is not a
  public-internet server, so put a TLS terminator you operate in
  front of the loopback listener. Identity is never minted from the
  wire: `Authorization` / `X-Roles` headers and identity-shaped
  variables grant nothing by themselves. Supply the authenticated
  context value, or `handle_http_request_with_context_hook` /
  `http_serve_one_with_context_hook`, whose hook receives the
  validated headers and returns the context after your own
  credential check (a non-object return is unauthenticated).
  `@auth`, depth/complexity/pagination caps, and error masking are
  the executor's, unchanged by transport.
  The listener is a linear value: `defer http_close(move listener)`
  immediately after binding. A request that never
  executed answers 400; an executed operation answers 200 even with
  field errors.
- **Batching under one aggregate budget.** `execute_json_batch`
  takes a JSON array of `{query, variables, operationName}` items.
  Batch size is capped, and aggregate complexity, aliases, and
  directives across all items must fit the same limits a single
  operation must fit; execution steps, the timeout clock, response
  nodes, and coerced input are likewise shared across items, and
  each item gets only the remaining cumulative response byte room
  (an item at exactly the cap does not execute). Aggregate breaches
  and malformed batches (non-array, empty, unknown item keys,
  `extensions` payloads) execute nothing. An item that fails
  parsing, validation, or variable coercion executes nothing,
  charges no aggregate budget, and answers its own per-item error
  envelope without vetoing valid siblings. By default the
  cumulative `max_response_bytes` accounting does not include the
  `RESPONSE_TOO_LARGE` envelopes answering items past the cap, so
  the total array can exceed it by those envelopes (bounded by
  `max_batch_size`). Opt into a strict total with
  `with_max_batch_response_bytes(n)`: the whole serialized array
  -- brackets, commas, and every per-item envelope -- must fit
  `n` bytes. Envelope space for remaining items is reserved
  before an item executes, an item whose envelope would not fit
  its reserved room is answered `RESPONSE_TOO_LARGE` instead
  (array shape preserved), and a cap too small for even one
  too-large envelope per item answers a single
  `RESPONSE_TOO_LARGE` envelope and executes nothing. The hard
  cap also bounds single-envelope answers (malformed batch,
  aggregate breach); a cap below one envelope cannot be honoured
  with valid JSON and still answers that envelope.
- **Persisted queries as an operator allowlist.**
  `PersistedQueries` is populated by the server operator
  (`registry.add(hash, query)`); `execute_persisted_json` executes
  only registered text. An unknown hash is
  `PERSISTED_QUERY_NOT_FOUND` and a supplied query that does not
  exactly match the registered text is `PERSISTED_QUERY_MISMATCH`;
  nothing is auto-registered from a request, so clients cannot
  poison the registry or execute unapproved queries. The hash is
  an opaque operator-chosen identifier, matched exactly
  (case-sensitive); `registry.add` under an existing hash replaces
  the registered text (an operator action), while conflicting
  duplicate entries constructed directly fail closed with
  `PERSISTED_QUERY_MISMATCH` instead of letting entry order pick a
  query. `PERSISTED_QUERY_NOT_FOUND` vs
  `PERSISTED_QUERY_MISMATCH` distinguishes unknown hashes from
  known ones, and `operationName` remains the caller's choice: if a
  registered document contains several operations, whoever controls
  `operationName` can pick among them, so register
  single-operation documents unless that choice is intended.
- **Directive flags fail closed.** `@skip` / `@include` are only
  valid on fields, fragment spreads, and inline fragments — on an
  operation or fragment definition they are validation errors. A
  flag that is not a boolean at execution (a nullable variable with
  a default explicitly set to null) is a `BAD_USER_INPUT` error and
  the selection is excluded, so `@skip(if: $hide)` cannot fail open
  when the client nulls the flag. Repeating `@skip` or `@include`
  on one selection is a validation error (they are not repeatable).
- **Unused fragments are validated, fail closed.** By default
  (`validate_unused_fragments`, on in every preset) a fragment the
  selected operation never spreads is still validated standalone:
  an unknown directive, field, argument, or type condition inside
  it, or a fragment cycle through it, is a validation error
  instead of a payload a later operation selection would execute
  unexamined. Unused fragments are validated with no variable
  scope (one written for another operation may reference that
  operation's variables), and a variable used only inside an
  unused fragment still counts as unused by the operation.
  Overlapping-fields conflicts wholly inside an unused fragment
  are not checked. Legacy documents carrying fragments that are
  not meant to validate against this schema can opt out with
  `with_validate_unused_fragments(false)`.
- **Schema validation cache.** Schema-side validation scans every
  type, field, argument, and interface closure; for a large
  schema that scan otherwise runs on every request (and twice
  per batch item). `SchemaValidationCache` is a caller-held cache
  keyed by `schema_fingerprint(schema)` -- a hash of the root
  type names and every type/field/argument/directive/default --
  plus the input caps the scan reads. Keep one cache per schema
  and pass it to `validate_with_schema_cache` /
  `execute_json_with_schema_cache` /
  `execute_json_with_authz_and_schema_cache` across requests;
  batch execution always shares one cache across its items
  internally. Any schema change, including direct mutation of
  the public fields, changes the fingerprint and rescans; cached
  errors are served as-is, so a bad schema never becomes valid by
  being cached. The fingerprint is a cache key for an
  operator-supplied schema, not a cryptographic identity -- do
  not use it for authorization or persisted-query identity.
  `cache.hits` / `cache.misses` count reuse.

## Install

No release tag exists yet for this package (local development version 0.1.1), so there is no pinned `blood pkg add github:…@vX.Y.Z` install to copy today. Clone the repository next to your project and vendor it as a path dependency in `package.blood`:

```blood
Dep { name: "bloodstack_graphql", source: .Path { path: "../bloodstack-graphql" }, caps: [] }
```

Path dependencies must be workspace members: put a `workspace.blood`
at the common ancestor of your project and the clone, declaring both
(a bare `../bloodstack-graphql` path dependency without it is refused by the
toolchain):

```blood
Workspace {
    members: ["app", "bloodstack-graphql"]
    toolchain: "0.0.28"
}
```

That is, `app/` (your project; replace `app` with its directory name)
sits next to `bloodstack-graphql/` under that ancestor, and the `Dep` above goes in
`app/package.blood`. If your layout differs, adjust the member names
and the `Dep` path together so both still resolve to workspace members.

## Quick start

Define the schema in SDL, register a resolver for the fields that
need logic, and execute. Fields without a resolver read from the
parent object value.

```blood
namespace my_app

fn resolve_user(parent: bloodstack_graphql.Value, args: bloodstack_graphql.Value, context: bloodstack_graphql.Value) -> Result<bloodstack_graphql.Value, str> {
    let wanted = args.get("id").as_text()
    for user in match context.get("users") { .List(xs) => xs, _ => Vec.new<bloodstack_graphql.Value>() } {
        if user.get("id").as_text() == wanted { return .Ok(user.clone()) }
    }
    .Err("no user with id ${wanted}")
}

pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    let schema = match bloodstack_graphql.parse_schema("
        enum Role { ADMIN MEMBER }
        type User { id: ID! name: String! role: Role! friends: [User!]! }
        type Query { user(id: ID!): User viewer: User }
    ") {
        .Ok(v) => v,
        .Err(e) => {
            std.sys.Stdio.write_out("schema error: ${e.message}\n")?
            return
        },
    }
    let ana = bloodstack_graphql.obj([("id", bloodstack_graphql.text("1")), ("name", bloodstack_graphql.text("Ana")), ("role", bloodstack_graphql.text("ADMIN")), ("friends", bloodstack_graphql.Value.List(Vec.new<bloodstack_graphql.Value>()))])
    let context = bloodstack_graphql.obj([("users", bloodstack_graphql.Value.List([ana.clone()]))])
    let root = bloodstack_graphql.obj([("viewer", ana.clone())])
    let resolvers = bloodstack_graphql.Resolvers.new()
    resolvers.add("Query", "user", resolve_user)
    let query = "query GetUser($$id: ID!) { me: user(id: $$id) { id name role } viewer { name } }"
    let out = bloodstack_graphql.execute_json(schema, query, root, "{\"id\": \"1\"}", "GetUser", resolvers, context, bloodstack_graphql.default_limits())
    std.sys.Stdio.write_out("${out}\n")?
}
```

Output:

```json
{"data":{"me":{"id":"1","name":"Ana","role":"ADMIN"},"viewer":{"name":"Ana"}}}
```

Note the `$$` in the query string: Blood interpolates `$name` inside
string literals, so a literal GraphQL variable is written `$$id` in
Blood source. Queries arriving over the wire need no escaping.

## API sketch

- `parse_document(source) -> Result<Document, GqlError>` and
  `parse_schema(source) -> Result<Schema, GqlError>`
- `validate(schema, document, operation_name, limits) -> Vec<GqlError>`;
  `validate_with_schema_cache(..., mut cache)` and
  `schema_fingerprint(schema)` for the schema validation cache
- `execute(schema, document, root, variables, operation_name, resolvers, context, limits) -> Response`
- `execute_query(...)` takes a query string instead of a document;
  `execute_json(...)` takes variables as JSON and returns JSON;
  `execute_json_batch(...)` executes a batched JSON array under one
  aggregate budget; `execute_persisted_json(registry, hash, ...)`
  executes operator-registered persisted queries only; the
  `*_with_authz` variants additionally take an `Authz` hook, and
  `execute_json_with_schema_cache` /
  `execute_json_with_authz_and_schema_cache` take a
  `SchemaValidationCache`
- `operation_depth(document, operation)` and
  `operation_complexity(document, operation)` expose the depth and
  the unweighted expanded field count;
  `operation_weighted_complexity(schema, document, operation,
  variables, limits)` exposes the weighted complexity the limits
  enforce
- `default_limits()`, `production_limits()`,
  `production_limits_with_clock(clock)`, and `limits(depth,
  complexity)` build limit sets, adjusted with `with_*` methods
- `http_transport_config()` builds the transport config (path,
  body/header caps, timeout, `allow_batch`);
  `handle_http_request(raw, schema, root, resolvers, context,
  limits, config) -> HttpResponse` and its `*_with_authz` /
  `*_with_context_hook` variants parse and execute one raw request;
  `http_response_wire(response)` renders the wire bytes;
  `http_listen_loopback(port)`, `http_local_port(listener)`,
  `http_serve_one(...)`, `http_serve_n(...)`, and `http_close(fd)`
  serve real loopback sockets
- Values are built with `text`, `int`, `float`, `boolean`, `list`,
  and `obj`; `Value.get` / `Value.has` read object entries

## Limits of this package

Execution is synchronous and in-memory: resolvers return values
directly, so resolver-level batching (DataLoader-style), caching,
and I/O live in the caller's context value and resolver functions;
request batching is `execute_json_batch` above. The HTTP transport
is loopback-only plain HTTP/1.1, one request per connection, served
sequentially: no TLS, no keep-alive, no chunked bodies, no
concurrent connection handling -- front it with your own TLS
terminator / proxy for anything beyond loopback, and scale by
running more processes behind it. Subscriptions execute against a
subscription root type when one is defined; streaming delivery is
not part of the HTTP transport. Schema extensions (`extend type ...`) are
refused by `parse_schema`; merge definitions before parsing.
Introspection type references are shallow beyond the queried type,
which covers the standard introspection query shape. The timeout
is cooperative (checked between fields and list items), pagination
weighting is name-based (the argument names listed above, wherever
they nest in an input object): page-size arguments with other
names are not hard-capped, but on list-returning fields an
unknown numeric argument is charged as the complexity multiplier
(floored at the assumed list size), so renaming a page size
cannot make its cost invisible; cursor-style `after` / `before`
arguments are opaque and likewise not charged beyond the assumed
multiplier. `@auth` on a union type is rejected
in SDL and only available through the builder API (where the
fragment-trail policy is enforced). Unused fragments never
execute; they are validated by default (above) unless
`validate_unused_fragments` is explicitly turned off.
Overlapping-fields checking is
strict inside merged sub-selections even under mutually exclusive
branches. Custom scalar input and output values pass through
unvalidated beyond size counting and the finite/depth rules
above, so a custom scalar's own rules remain the resolver's job.
A batch whose cumulative byte cap is already spent still answers
one `RESPONSE_TOO_LARGE` envelope per remaining item (the array
shape is preserved), so without the opt-in
`max_batch_response_bytes` hard cap, total batch output can exceed
`max_response_bytes` by those envelopes -- bounded by
`max_batch_size`. Schema validation is cached by fingerprint
(above) when the caller holds a `SchemaValidationCache`, and
always within one batch; without a held cache it rescans per
request. Introspection still scans the schema on each request, so
very large schemas (thousands of types) cost proportionally more
for `__schema` / `__type`; the fingerprint walk itself is linear
in schema size.

## Development

```bash
blood test   # 123 tests
cd examples && blood run    # the example in main.blood
```

Tested with Blood toolchain 0.0.29. MIT licensed; see `LICENSE`.
