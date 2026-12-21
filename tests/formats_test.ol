use index {
    t_int, t_string, t_bool, t_list, t_record,
    parse_yaml, stringify_yaml, decode_yaml, encode_yaml,
    parse_dotenv, stringify_dotenv, decode_env,
}

test "YAML parses nested maps, sequences, flow collections, comments, blocks, and scalars" {
    let src = "
# App configuration
name: demo # inline comment
port: 8080
debug: true
empty: null
tags: [alpha, beta]
inline: { a: 1, b: \"two\" }
notes: |
  line one
  line two
summary: >
  hello
  world
server:
  host: localhost
  ports:
    - 80
    - 443
"
    let parsed = unwrap(parse_yaml(src))
    assert_eq(parsed.name, "demo")
    assert_eq(parsed.port, 8080)
    assert_eq(parsed.debug, true)
    assert_eq(parsed.empty, ())
    assert_eq(parsed.tags, ["alpha", "beta"])
    assert_eq(parsed.inline.a, 1)
    assert_eq(parsed.inline.b, "two")
    assert_eq(parsed.notes, "line one\nline two")
    assert_eq(parsed.summary, "hello world")
    assert_eq(parsed.server.host, "localhost")
    assert_eq(parsed.server.ports, [80, 443])

    let schema = t_record({
        name: t_string(),
        port: t_int(),
        debug: t_bool(),
        tags: t_list(t_string()),
    })
    let typed = unwrap(decode_yaml(schema, src))
    let roundtrip = unwrap(decode_yaml(schema, encode_yaml(schema, typed)))
    assert_eq(roundtrip.name, "demo")
    assert_eq(roundtrip.port, 8080)
    assert_eq(roundtrip.tags, ["alpha", "beta"])

    let dumped = stringify_yaml(#{ "a": "true", "b": 42, "c": [1, 2] })
    let again = unwrap(parse_yaml(dumped))
    assert_eq(again.a, "true")
    assert_eq(again.b, 42)
    assert_eq(again.c, [1, 2])
}

test "dotenv parses exports, quotes, comments, and coerces env values" {
    let env_text = "
# comment
export host=0.0.0.0
port=9090 # comment
debug=true
greeting=\"hello\\nworld\"
single='raw # value'
"
    let parsed = unwrap(parse_dotenv(env_text))
    assert_eq(parsed.host, "0.0.0.0")
    assert_eq(parsed.port, "9090")
    assert_eq(parsed.greeting, "hello\nworld")
    assert_eq(parsed.single, "raw # value")

    let schema = t_record({
        host: t_string(),
        port: t_int({ min: 1 }),
        debug: t_bool(),
    })
    let decoded = unwrap(decode_env(schema, parsed))
    assert_eq(decoded.port, 9090)
    assert_eq(decoded.debug, true)

    let ser = stringify_dotenv(#{ "A": "1", "B": "hello world" })
    let back = unwrap(parse_dotenv(ser))
    assert_eq(back.A, "1")
    assert_eq(back.B, "hello world")
}
