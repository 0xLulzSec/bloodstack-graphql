# Changelog

All notable changes to this package are documented in this file.
The format follows Keep a Changelog, and versions follow semantic versioning.

## [Unreleased]

- Library shape for registry listing (bloodbank): removed `entry` from the
  library manifest, declared `caps: []` (smallest true set; see manifest),
  moved the example program to the `examples/` workspace member, and pinned
  the toolchain in `workspace.blood`.

## [0.1.0] - 2026-12-31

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

Tested with Blood toolchain 0.0.28.
