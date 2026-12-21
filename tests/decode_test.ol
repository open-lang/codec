use index {
    t_int, t_float, t_string, t_bool, t_enum, t_optional, t_default,
    t_list, t_map, t_tuple, t_record, t_union, t_tagged_union, t_literal,
    refine, transform, coerce_string, rename_keys, describe,
    decode_value, decode_value_coerced, encode_value, decode_json, encode_json, decode_toml, encode_toml,
    issues_of, format_codec_error, t_bytes, to_json_schema,
}

test "all-issues decoder collects nested dotted and indexed paths" {
    let order_schema = t_record({
        email: t_string({ format: "email" }),
        items: t_list(t_record({
            sku: t_string({ min: 2 }),
            qty: t_int({ min: 1 }),
        })),
    }, { strict: true })

    let res = decode_value(order_schema, #{
        "email": "nope",
        "items": [
            #{ "sku": "A1", "qty": 2 },
            #{ "sku": "X", "qty": 0 },
        ],
        "extra": true,
    })
    assert_true(is_err(res))
    match res {
        Err(err) => {
            let paths = map(issues_of(err), (it) => it.path)
            assert_true(contains(paths, "email"))
            assert_true(contains(paths, "items[1].sku"))
            assert_true(contains(paths, "items[1].qty"))
            assert_true(contains(paths, "extra"))
            assert_true(str.contains(format_codec_error(err), "items[1].qty"))
        },
        Ok(_) => assert_true(false),
    }
}

test "defaults, optionals, coercion, rename_keys, refine, and transform" {
    let cfg_schema = t_record({
        bind_host: t_default(t_string({ min: 1 }), "127.0.0.1"),
        bind_port: t_int({ min: 1, max: 65535 }) |> coerce_string,
        debug_mode: t_bool() |> coerce_string,
        note: t_optional(t_string() |> transform(str.trim)),
        ratio: t_float({ min: 0.0, max: 1.0 }) |> coerce_string,
        role: t_enum(["dev", "prod"]),
    }, { key_case: "camel" }) |> refine((m) => m.bind_port != 22, "port 22 is reserved")

    let decoded = unwrap(decode_value(cfg_schema, #{
        "bindPort": "8080",
        "debugMode": "true",
        "note": "  hi  ",
        "ratio": "0.5",
        "role": "prod",
    }))
    assert_eq(decoded.bind_host, "127.0.0.1")
    assert_eq(decoded.bind_port, 8080)
    assert_eq(decoded.debug_mode, true)
    assert_eq(decoded.note, "hi")
    assert_eq(decoded.ratio, 0.5)

    let encoded = encode_value(cfg_schema, decoded)
    assert_eq(encoded.bindPort, 8080)
    assert_eq(encoded.debugMode, true)

    assert_true(is_err(decode_value(cfg_schema, #{ "bindPort": "22", "debugMode": "no", "ratio": "0.1", "role": "dev" })))
}

test "maps, tuples, unions, tagged unions, JSON, and TOML" {
    let ev = t_tagged_union("type", #{
        "click": t_record({ type: t_literal("click"), point: t_tuple([t_int(), t_int()]) }),
        "note": t_record({ type: t_literal("note"), tags: t_map(t_int()) }),
    })
    let c = unwrap(decode_json(ev, "{\"type\":\"click\",\"point\":[3,4]}"))
    assert_eq(c.point, [3, 4])

    let n = unwrap(decode_value(ev, #{ "type": "note", "tags": #{ "a": 1 } }))
    assert_eq(n.tags.a, 1)

    assert_true(is_err(decode_value(ev, #{ "type": "unknown" })))

    let u = t_union([t_int(), t_string()])
    assert_eq(unwrap(decode_value(u, 5)), 5)
    assert_eq(unwrap(decode_value(u, "ok")), "ok")
    assert_true(is_err(decode_value(u, true)))

    let t = t_record({ name: t_string() |> describe("Name"), count: t_int() }) |> rename_keys("snake")
    let parsed_toml = unwrap(decode_toml(t, "name = \"demo\"\ncount = 3\n"))
    assert_eq(parsed_toml.name, "demo")
    assert_eq(unwrap(encode_json(t, parsed_toml)), "{\"name\":\"demo\",\"count\":3}")
    assert_eq(unwrap(decode_value_coerced(t_int(), "42")), 42)
}

test "regression: acronym snake_case, chained transform, strict tagged_union, enum coercion, and encode_toml nulls" {
    let s = t_record({
        http_server: t_string() |> transform(str.trim) |> transform(str.to_upper),
        user_id: t_int(),
    }, { key_case: "camel" })
    let dec_s = unwrap(decode_value(s, #{ "httpServer": "  api  ", "userId": 7 }))
    assert_eq(dec_s.http_server, "API")

    let snake_schema = t_record({ HTTPServer: t_string(), userID: t_int() }) |> rename_keys("snake")
    let dec_sn = unwrap(decode_value(snake_schema, #{ "http_server": "ok", "user_id": 9 }))
    assert_eq(dec_sn.HTTPServer, "ok")
    assert_eq(dec_sn.userID, 9)

    let ev = t_tagged_union("kind", #{
        "ping": t_record({ seq: t_int() }, { strict: true }),
    })
    let decoded_ev = unwrap(decode_value(ev, #{ "kind": "ping", "seq": 3 }))
    assert_eq(decoded_ev.seq, 3)
    let encoded_ev = encode_value(ev, #{ "kind": "ping", "seq": 3 })
    assert_eq(encoded_ev.kind, "ping")
    assert_eq(encoded_ev.seq, 3)

    assert_eq(unwrap(decode_value_coerced(t_enum([true, false]), "yes")), true)
    assert_eq(unwrap(decode_value_coerced(t_enum([1.5, 2.5]), "1.5")), 1.5)

    let tuple_schema = t_tuple([t_record({ a_b: t_int() }, { key_case: "camel" }), t_string()])
    let enc_tup = encode_value(tuple_schema, [#{ "a_b": 5 }, "x"])
    assert_eq(enc_tup[0].aB, 5)

    let toml_schema = t_record({ title: t_string(), note: t_optional(t_string()) })
    let toml_mod = unwrap(encode_toml(toml_schema, #{ "title": "hi", "note": () }))
    assert_true(str.contains(toml_mod, "title"))
    assert_true(!str.contains(toml_mod, "note"))
}

test "bytes are base64 text on the wire" {
    let s = t_record({ blob: t_bytes() })
    let text = unwrap(encode_json(s, #{ "blob": bytes.from_string("hi") }))
    assert_eq(text, "{\"blob\":\"aGk=\"}")
    assert_eq(unwrap(decode_json(s, text)).blob, bytes.from_string("hi"))
    assert_true(is_err(decode_json(s, "{\"blob\":\"not base64!\"}")))
}

test "a tagged union's JSON Schema names the tag of each variant" {
    let js = to_json_schema(t_tagged_union("kind", #{ "ping": t_record({ seq: t_int() }, { strict: true }) }))
    assert_eq(js.oneOf[0].properties.kind.const, "ping")
    assert_eq(js.oneOf[0].required, ["kind", "seq"])
}
