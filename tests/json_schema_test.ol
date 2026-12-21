use index {
    t_int, t_float, t_string, t_bool, t_enum, t_optional, t_default,
    t_list, t_map, t_tuple, t_record, t_union, describe,
    to_json_schema,
}

test "to_json_schema emits Draft 2020-12 shapes" {
    let s = t_record({
        host: t_default(t_string({ min: 1 }), "localhost") |> describe("Host"),
        port: t_int({ min: 1, max: 65535 }),
        ratio: t_float({ min: 0.0, max: 1.0 }),
        mode: t_enum(["dev", "prod"]),
        debug: t_bool(),
        note: t_optional(t_string({ format: "email" })),
        tags: t_list(t_string(), { min: 1, max: 10 }),
        pair: t_tuple([t_int(), t_string()]),
        meta: t_map(t_int()),
        choice: t_union([t_int(), t_string()]),
    }, { strict: true })

    let js = to_json_schema(s)
    assert_eq(js.type, "object")
    assert_eq(js.additionalProperties, false)
    assert_true(!contains(js.required, "host"))
    assert_true(!contains(js.required, "note"))
    assert_true(contains(js.required, "port"))
    assert_eq(js.properties.host.default, "localhost")
    assert_eq(js.properties.host.description, "Host")
    assert_eq(js.properties.port.minimum, 1)
    assert_eq(js.properties.port.maximum, 65535)
    assert_eq(js.properties.mode.enum, ["dev", "prod"])
    assert_eq(js.properties.tags.minItems, 1)
    assert_eq(js.properties.pair.minItems, 2)
    assert_eq(len(js.properties.choice.anyOf), 2)
    assert_eq(js.properties.note.anyOf[0].format, "email")
}

test "regression: to_json_schema honors key_case and maps standard format names" {
    let s = t_record({
        created_at: t_string({ format: "iso_date" }),
        updated_at: t_string({ format: "iso_datetime" }),
        homepage_url: t_string({ format: "url" }),
    }, { key_case: "camel" })
    let js = to_json_schema(s)
    assert_true(contains(js.required, "createdAt"))
    assert_eq(js.properties.createdAt.format, "date")
    assert_eq(js.properties.updatedAt.format, "date-time")
    assert_eq(js.properties.homepageUrl.format, "uri")
}
