use index {
    codec, json_codec,
    t_int, t_float, t_string, t_bool, t_enum, t_optional, t_default, t_list, t_record,
    describe, decode_value, encode_value, to_json_schema,
}

@codec
share let APP_CONFIG = {
    model: "AppConfig",
    strict: true,
    fields: {
        host: t_default(t_string({ min: 1 }), "127.0.0.1") |> describe("Bind host"),
        port: t_int({ min: 1, max: 65535 }) |> describe("Listen port"),
        mode: t_enum(["dev", "prod"]),
        debug: t_default(t_bool(), false),
        origins: t_default(t_list(t_string()), []),
        dsn: t_optional(t_string()),
    },
}

@json_codec
share type Point = struct {
    x: Float,
    y: Float,
    label: String | (),
}

test "@codec generates struct, typed decoder, encoder, and JSON Schema" {
    let cfg = unwrap(decode_app_config(#{ "port": 8080, "mode": "prod" }))
    assert_eq(typeof(cfg), "AppConfig")
    assert_eq(cfg.host, "127.0.0.1")
    assert_eq(cfg.port, 8080)
    assert_eq(cfg.debug, false)
    assert_eq(cfg.origins, [])
    assert_eq(cfg.dsn, ())

    let back = encode_app_config(cfg)
    assert_eq(back.port, 8080)
    assert_eq(back.mode, "prod")

    let js = to_json_schema(APP_CONFIG)
    assert_eq(js.type, "object")
    assert_eq(js.additionalProperties, false)
    assert_eq(js.properties.port.minimum, 1)
    assert_true(is_err(decode_app_config(#{ "port": 8080, "mode": "prod", "extra": 1 })))
}

test "@json_codec derives schema, decoder, and encoder from a struct" {
    let p = unwrap(decode_point(#{ "x": 1.5, "y": 2, "label": "origin" }))
    assert_eq(typeof(p), "Point")
    assert_eq(p.x, 1.5)
    assert_eq(p.y, 2.0)
    assert_eq(encode_point(p).label, "origin")
    let js = to_json_schema(point_codec())
    assert_eq(js.properties.x.type, "number")
    assert_true(!contains(js.required, "label"))
}
