#!/usr/bin/env bash
# CI smoke for bloodstack-graphql: README example output verbatim, and
# a clean consumer package running the README quick-start snippet
# verbatim through a path dependency. No CLI ships in examples/
# (it is a runnable example program, not a CLI), so there are no
# CLI exit codes to pin beyond the example's own exit 0.
set -u
export PATH="$HOME/.blood/bin:$PATH"
BLOOD_BIN="${BLOOD_BIN:-blood}"
cd "$(dirname "$0")" || exit 1
TMP="$(mktemp -d /tmp/bloodstack-graphql-smoke.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT
fails=0
expect_rc() { # wanted label command...
  local want="$1" label="$2"; shift 2
  "$@" > "$TMP/out.txt" 2> "$TMP/err.txt"
  local rc=$?
  if [ "$rc" -ne "$want" ]; then
    echo "SMOKE FAIL: $label: exit $rc, want $want"
    cat "$TMP/out.txt" "$TMP/err.txt"
    fails=$((fails+1))
  else
    echo "ok: $label (exit $rc)"
  fi
}

# README example, verbatim output (examples/README.md promises the
# first line verbatim and describes the second, introspection line;
# both are pinned here so either drifting is red).
run_example() { (cd examples && timeout 300 "$BLOOD_BIN" run); }
expect_rc 0 "example blood run" run_example
cat > "$TMP/expected-example.txt" <<'EOF'
{"data":{"me":{"id":"2","name":"Budi","role":"MEMBER","friends":[{"name":"Ana"}]},"viewer":{"name":"Budi"}}}
{"data":{"__type":{"name":"User","kind":"OBJECT","fields":[{"name":"id","type":{"kind":"NON_NULL","name":null,"ofType":{"kind":"SCALAR","name":"ID"}}},{"name":"name","type":{"kind":"NON_NULL","name":null,"ofType":{"kind":"SCALAR","name":"String"}}},{"name":"role","type":{"kind":"NON_NULL","name":null,"ofType":{"kind":"ENUM","name":"Role"}}},{"name":"friends","type":{"kind":"NON_NULL","name":null,"ofType":{"kind":"LIST","name":null}}}]}}}
EOF
diff -u "$TMP/expected-example.txt" "$TMP/out.txt" \
  || { echo "SMOKE FAIL: example output drifted from README"; fails=$((fails+1)); }

# Clean consumer: fresh package, path dependency on this library,
# README quick-start snippet verbatim as its main.
mkdir -p "$TMP/ws/consumer"
cp -r "$PWD" "$TMP/ws/bloodstack-graphql"
cat > "$TMP/ws/workspace.blood" <<'EOF'
Workspace {
    members: ["consumer", "bloodstack-graphql"]
    toolchain: "0.0.29"
}
EOF
cat > "$TMP/ws/consumer/package.blood" <<'EOF'
Package {
    name: "graphql_consumer"
    version: "0.1.0"
    entry: "my_app.main"
    caps: [.Stdio]
    deps: [
        Dep { name: "bloodstack_graphql", source: .Path { path: "../bloodstack-graphql" }, caps: [] }
    ]
}
EOF
cat > "$TMP/ws/consumer/main.blood" <<'EOF'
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
EOF
run_consumer() { (cd "$TMP/ws/consumer" && timeout 300 "$BLOOD_BIN" run); }
expect_rc 0 "clean consumer blood run" run_consumer
cat > "$TMP/expected-consumer.txt" <<'EOF'
{"data":{"me":{"id":"1","name":"Ana","role":"ADMIN"},"viewer":{"name":"Ana"}}}
EOF
diff -u "$TMP/expected-consumer.txt" "$TMP/out.txt" \
  || { echo "SMOKE FAIL: consumer quick-start output drifted from README"; fails=$((fails+1)); }

echo "graphql smoke: $fails failure(s)"
[ "$fails" -eq 0 ]
