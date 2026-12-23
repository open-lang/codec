# Changelog

## Unreleased

- The README's example passes `olang check`: it imports `decode_value`, which the code that `@codec` writes calls.
- Runs on the released olang 1.1.3. The first version used field shorthand and slices, which 1.1.3 does not have, and stopped with a parse error.

## 0.1.0

The first release.

- Shapes for numbers, text, bytes, lists, maps, tuples, records and unions, with limits, defaults, descriptions and your own checks.
- Decoding that lists every problem with its path, and encoding.
- `@codec` and `@json_codec` write a struct and its decoder.
- JSON Schema 2020-12 from any shape.
- Saved data with a version, brought up to date one step at a time.
- JSON, TOML, YAML and `.env`.
