# codec

Checks data that comes from outside a program, for
[olang](https://github.com/open-lang/olang). You describe the shape once. From
that you get a decoder that reports every problem with its path, an encoder, a
JSON Schema, and a struct if you want one. It reads JSON, TOML, YAML and `.env`.

```olang
use codec { codec, t_int, t_string, t_bool, t_default, t_enum, describe, decode_value, decode_yaml, to_json_schema, format_codec_error }

@codec
let SERVER = {
    model: "ServerConfig",
    strict: true,
    fields: {
        host: t_default(t_string({ min: 1 }), "127.0.0.1") |> describe("Bind host"),
        port: t_int({ min: 1, max: 65535 }) |> describe("Listen port"),
        mode: t_enum(["dev", "prod"]),
        debug: t_default(t_bool(), false),
    },
}

let config = unwrap(decode_yaml(SERVER, "port: 8080\nmode: prod\n"))
println(`${config.host}:${config.port}`)              // 127.0.0.1:8080

match decode_yaml(SERVER, "port: 99999\nmode: test\n") {
    Ok(_) => println("fine"),
    Err(e) => println(format_codec_error(e)),         // both problems, each with its path
}

println(join(to_json_schema(SERVER).required, ", "))  // port, mode
```

The code that `@codec` writes calls `decode_value`, so import it too. What
`@json_codec` writes also uses `t_record` and the `t_` shape of each field.

## Install

```bash
otc add open-lang/codec
```

It needs olang 1.2.2 or newer and has no dependencies.

## What it has

| module | does |
|---|---|
| `lib/types.ol` | the shapes: `t_int`, `t_string`, `t_list`, `t_record`, `t_union`, `t_tagged_union` and the rest, with limits, defaults and descriptions |
| `lib/decode.ol` | decoding with every problem listed, encoding, renamed keys, JSON and TOML |
| `lib/json_schema.ol` | JSON Schema 2020-12 from a shape |
| `lib/macro.ol` | `@codec` and `@json_codec`, which write a struct and its decoder |
| `lib/versioned.ol` | saved data with a version, brought up to date one step at a time |
| `lib/yaml.ol` | a YAML reader and writer |
| `lib/dotenv.ol` | a `.env` reader and writer, and settings from environment variables |
| `lib/error.ol` | the errors and how they read |

## Status

Version 0.1. The API can change before 1.0. What is still open is on the
[roadmap](docs/roadmap.md).

The YAML reader takes the part of YAML that configuration files use: block and
flow maps and lists, quoted strings, block text and comments. Anchors, aliases,
tags, explicit keys (`? key`) and flow values over several lines are errors that
name the line.

Encoding is the reverse of decoding except in two places. A value inside a plain
`t_union` is written as it is, so renamed keys and bytes in it are not converted.
A `transform` is not undone.

`@codec` and `@json_codec` do not work yet in a program packaged with
`olang build --app` when they are used in a module the main file imports. olang
1.2.2 does not find the macro there, and the program stops when it starts. In
the main file they work. Elsewhere, use `t_record`, which decodes to a map.

## Development

```bash
tools/verify.sh
```

It checks the types, runs the tests and runs the example.

## License

MIT. See [LICENSE](LICENSE).
