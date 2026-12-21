use index {
    t_int, t_float, t_string, t_bool, t_enum, t_optional, t_default,
    t_list, t_map, t_tuple, t_record, t_union, t_tagged_union, t_literal,
    refine, transform, coerce_string, rename_keys, describe,
    decode_value, decode_value_coerced, encode_value, decode_json, encode_json, decode_toml,
    issues_of, format_codec_error,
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
