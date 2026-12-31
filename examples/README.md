# Example

`main.blood` at the package root is a runnable program: it defines a
schema in SDL, registers a `Query.user` resolver that looks users up
in the context value, executes a named query with a variable, an
alias, and a fragment, and then runs an introspection query for the
`User` type.

Run it from the package root:

```bash
cd examples && blood run
```

Expected output (first line):

```json
{"data":{"me":{"id":"2","name":"Budi","role":"MEMBER","friends":[{"name":"Ana"}]},"viewer":{"name":"Budi"}}}
```

The second line is the introspection response describing `User` and
its field types, including the `NON_NULL` / `LIST` wrapper chain on
`friends`.
