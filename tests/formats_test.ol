use index {
    t_int, t_string, t_bool, t_list, t_record,
    parse_yaml, stringify_yaml, decode_yaml, encode_yaml,
    parse_dotenv, stringify_dotenv, decode_env, format_codec_error,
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
    assert_eq(parsed.notes, "line one\nline two\n")
    assert_eq(parsed.summary, "hello world\n")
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

test "regression: YAML handles seq-of-maps, same-indent seq, markers, chomping, JSON flow, and quoting" {
    let doc = "---
users:
- name: alice
  role: admin
- name: bob
  role: user
null: literal-null-key
json_in: {\"a\":1,\"b\":2}
keep: |+
  one

strip: |-
  two

...
"
    let p = unwrap(parse_yaml(doc))
    assert_eq(len(p.users), 2)
    assert_eq(p.users[0].name, "alice")
    assert_eq(p.users[0].role, "admin")
    assert_eq(p.users[1].name, "bob")
    assert_eq(map_get(p, "null"), "literal-null-key")
    assert_eq(p.json_in.a, 1)
    assert_eq(p.strip, "two")
    assert_true(str.ends_with(p.keep, "\n"))

    assert_true(is_err(parse_yaml("a: 1\njust trailing text\n")))

    let special = #{ "k:1": "a, b", "empty": "", "boolish": "TRUE", "arr": [#{}, []], "esc": "x\ty\rz" }
    let rt = unwrap(parse_yaml(stringify_yaml(special)))
    assert_eq(map_get(rt, "k:1"), "a, b")
    assert_eq(rt.empty, "")
    assert_eq(rt.boolish, "TRUE")
    assert_eq(rt.arr[0], #{})
    assert_eq(rt.arr[1], [])
    assert_eq(rt.esc, "x\ty\rz")
}

test "regression: dotenv handles quoted inline comments, rejects bad keys/quotes, and roundtrips escapes" {
    let ok_env = "export\tA=\"bar\" # comment\nB='baz' # note\n"
    let parsed = unwrap(parse_dotenv(ok_env))
    assert_eq(parsed.A, "bar")
    assert_eq(parsed.B, "baz")

    assert_true(is_err(parse_dotenv("  =val\n")))
    assert_true(is_err(parse_dotenv("A=\"bar\" trailing\n")))
    assert_true(is_err(parse_dotenv("A=\"unterminated\n")))

    let tricky = #{ "K": "a\\b\tc\rd\"e'f", "EMPTY": "" }
    let rt = unwrap(parse_dotenv(stringify_dotenv(tricky)))
    assert_eq(rt.K, "a\\b\tc\rd\"e'f")
    assert_eq(rt.EMPTY, "")
}

test "YAML block scalars fold and chomp as the spec says" {
    let doc = "clip: |\n  a\n\n  b\n\nstrip: >-\n  one\n  two\n\n  three\n    code\n  four\nkeep: |+\n  x\n\n"
    let p = unwrap(parse_yaml(doc))
    assert_eq(p.clip, "a\n\nb\n")
    assert_eq(p.strip, "one two\nthree\n  code\nfour")
    assert_eq(p.keep, "x\n\n")
}

test "YAML escapes, apostrophes in words, and flow at the top" {
    let p = unwrap(parse_yaml("a: \"q\\u00e9 \\x41 \\uD83D\\uDE00\"\nit's: don't # note\nb: 'it''s'\n"))
    assert_eq(p.a, "q\u{e9} A \u{1F600}")
    assert_eq(map_get(p, "it's"), "don't")
    assert_eq(p.b, "it's")
    assert_eq(unwrap(parse_yaml("{\"a\": 1, b: [x, 'y, z']}")).b, ["x", "y, z"])
    assert_eq(unwrap(parse_yaml("- \"a\": \"b\"\n"))[0].a, "b")
}

test "YAML refuses what it does not read, with the line" {
    for doc in [
        "a: 1\nb: &x 1\n", "a: 1\nb: *x\n", "a: 1\nb: !!str 1\n", "a: 1\na: 2\n",
        "a: 1\nb: {c: 1, c: 2}\n", "a: 1\nb: [1,\n  2]\n", "a: 1\n? b\n: 2\n", "a: 1\nb: \"x\" y\n",
        "a: 1\nb: \"\\q\"\n", "- 1\n- - 2\n", "a: 1\nb: \"open\n",
    ] {
        match parse_yaml(doc) {
            Err(why) => assert_true(str.contains(format_codec_error(why), "line 2"), doc),
            Ok(got) => assert_true(false, `${doc} gave ${show(got)}`),
        }
    }
}
