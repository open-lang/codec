# codec

Typed boundary decoding, JSON Schema 2020-12 export, versioned schema evolution, YAML, and `.env` for [olang](https://github.com/open-lang/olang).

## Quick start

```olang
use codec { codec, t_int, t_string, t_bool, t_default, t_enum, describe, decode_yaml, to_json_schema }

@codec
share let SERVER = {
    model: "ServerConfig",
    strict: true,
    fields: {
        host: t_default(t_string({ min: 1 }), "127.0.0.1") |> describe("Bind host"),
        port: t_int({ min: 1, max: 65535 }) |> describe("Listen port"),
        mode: t_enum(["dev", "prod"]),
        debug: t_default(t_bool(), false),
    },
}

let cfg = unwrap(decode_yaml(SERVER, "port: 8080\nmode: prod\n"))
let schema = to_json_schema(SERVER)
```

## Modules

| Module | Does |
|---|---|
| `lib/error.ol` | `CodecError` enum and path-accurate `CodecIssue` formatting |
| `lib/types.ol` | Schema combinators (`t_int`, `t_string`, `t_list`, `t_record`, `t_union`, `t_tagged_union`, modifiers) |
| `lib/decode.ol` | All-issues decoder, encoder, key-case conversion, JSON and TOML helpers |
| `lib/json_schema.ol` | Draft 2020-12 JSON Schema export |
| `lib/macro.ol` | `@codec` and `@json_codec` decorators |
| `lib/versioned.ol` | Versioned decoders with chained upcasters |
| `lib/yaml.ol` | Pure olang YAML subset parser and serializer |
| `lib/dotenv.ol` | Pure olang `.env` parser, serializer, and coerced env decoder |

## Development

```bash
olang check .
olang test
olang examples/config.ol
tools/verify.sh
```

## License

MIT
