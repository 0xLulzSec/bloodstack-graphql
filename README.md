# bloodstack-graphql

GraphQL execution in pure Blood: a query parser, schema definition in
SDL or through a builder API, resolver execution over plain values,
introspection, structured errors, and depth and complexity limits.
No dependencies beyond the standard library and no network I/O of its
own: the caller hands in a query string plus variable values and gets
a response value or a JSON response string back, ready to serve from
any transport.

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
  constructs the same schema value in code.
- **Validation before execution.** Unknown fields, arguments, and
  directives; required arguments; selection sets on leaf fields and
  their absence on object fields; unknown fragments, fragment
  cycles, and fragments on unknown types; variables used but not
  defined and defined but never used. Validation failures are
  request errors: an `errors` array with no `data` key.
- **Resolver execution.** Fields resolve from the parent object by
  default. A registered resolver for `Type.field` receives the parent
  value, the resolved arguments as an object (defaults applied,
  absent variables omitted), and a caller-supplied context value, and
  returns a value or an error string. Repeated response keys merge
  their sub-selections, `@skip` / `@include` are honoured on fields
  and fragments, and interface and union values name their concrete
  type through a `__typename` entry in the value.
- **Result coercion.** Non-null positions bubble null upward exactly
  as the specification requires, single values wrap into lists,
  enums check membership, and the built-in scalars coerce with the
  usual rules (`ID` accepts integers, `Float` accepts integers,
  `Int` accepts integral floats). Custom scalars pass values through.
- **Introspection.** `__typename` on any object, plus `__schema` and
  `__type(name:)` on the query root: type kinds, fields with
  argument definitions and defaults, enum values, input fields,
  interfaces, possible types, directives, and `NON_NULL` / `LIST`
  wrapper chains through `ofType`.
- **Depth and complexity limits.** Every operation is measured after
  fragment expansion: depth is the deepest field nesting, complexity
  is the total expanded field count. `default_limits()` allows depth
  12 and complexity 1000; `limits(depth, complexity)` sets explicit
  bounds, and a bound of 0 disables that check. Breaches are request
  errors with `DEPTH_LIMIT_EXCEEDED` / `COMPLEXITY_LIMIT_EXCEEDED`
  codes, decided before any resolver runs.
- **Structured errors.** The response envelope follows the
  specification: `data` when execution ran (null when a non-null
  root field bubbled), `errors` when anything was recorded. Each
  error carries `message`, `locations` and `path` when known, and an
  `extensions.code` such as `GRAPHQL_PARSE_FAILED`,
  `GRAPHQL_VALIDATION_FAILED`, `BAD_USER_INPUT`, `FIELD_ERROR`,
  `NON_NULL_VIOLATION`, or `SCALAR_COERCION_FAILED`. Field errors
  keep partial data for sibling fields.
- **JSON in and out.** `execute_json` takes variables as a JSON
  object string and returns the response as a JSON string;
  `parse_json` and `value_json` are exposed for callers wiring their
  own transport.

## Install

```bash
blood pkg add github:0xLulzSec/bloodstack-graphql@v0.1.0 --name bloodstack_graphql
```

Or vendor the package and add it as a path dependency in
`package.blood`. No capabilities are required.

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
- `validate(schema, document, operation_name, limits) -> Vec<GqlError>`
- `execute(schema, document, root, variables, operation_name, resolvers, context, limits) -> Response`
- `execute_query(...)` takes a query string instead of a document;
  `execute_json(...)` takes variables as JSON and returns JSON
- `operation_depth(document, operation)` and
  `operation_complexity(document, operation)` expose the measurements
  the limits enforce
- Values are built with `text`, `int`, `float`, `boolean`, `list`,
  and `obj`; `Value.get` / `Value.has` read object entries

## Limits of this package

Execution is synchronous and in-memory: resolvers return values
directly, so batching, caching, and I/O live in the caller's context
value and resolver functions. Subscriptions execute against a
subscription root type when one is defined; streaming delivery is
the transport's job. Schema extensions (`extend type ...`) are
refused by `parse_schema`; merge definitions before parsing.
Introspection type references are shallow beyond the queried type,
which covers the standard introspection query shape. Argument and
variable values are checked for presence and nullability; deep
input-object shape checking against input types is left to resolvers.

## Development

```bash
blood test   # 32 tests
cd examples && blood run    # the example in main.blood
```

Tested with Blood toolchain 0.0.28. MIT licensed; see `LICENSE`.
