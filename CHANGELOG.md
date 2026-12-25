# Changelog

## 0.2.0

- Needs olang 1.2.2 or newer.
- The README says where `@codec` and `@json_codec` work in a packaged program: in the main file. It said they never do.

## 0.1.1

- The README's example passes `olang check`: it imports `decode_value`, which the code that `@codec` writes calls.
- Needs olang 1.2.0 or newer.

## 0.1.0

The first release.

- Shapes for numbers, text, bytes, lists, maps, tuples, records and unions, with limits, defaults, descriptions and your own checks.
- Decoding that lists every problem with its path, and encoding.
- `@codec` and `@json_codec` write a struct and its decoder.
- JSON Schema 2020-12 from any shape.
- Saved data with a version, brought up to date one step at a time.
- JSON, TOML, YAML and `.env`.
