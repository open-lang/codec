//! Composable immutable schema descriptor builders and modifiers.

share type KeyCase = "camel" | "snake" | ()
share type StringFormat = "email" | "uuid" | "url" | "iso_date" | "iso_datetime"

share type Refinement = {
    predicate: Any,
    message: String,
}

share fn base_schema(kind: String, extras = #{}) = {
    let base = #{
        "kind": kind,
        "description": (),
        "refinements": [],
        "transform": (),
        "key_case": (),
        "coerce_from_string": false,
    }
    map_merge(base, extras)
}

share fn t_int(opts = {}) = base_schema("int", #{
    "min": opts.min ?? (),
    "max": opts.max ?? (),
})

share fn t_float(opts = {}) = base_schema("float", #{
    "min": opts.min ?? (),
    "max": opts.max ?? (),
})

share fn t_string(opts = {}) = base_schema("string", #{
    "min": opts.min ?? (),
    "max": opts.max ?? (),
    "pattern": opts.pattern ?? (),
    "format": opts.format ?? (),
})

share fn t_bool(opts = {}) = base_schema("bool", #{})
share fn t_bytes(opts = {}) = base_schema("bytes", #{})
share fn t_any(opts = {}) = base_schema("any", #{})

share fn t_literal(value) = base_schema("literal", #{ "value": value })

share fn t_enum(values: [Any]) = base_schema("enum", #{ "values": values })

share fn t_optional(inner) = base_schema("optional", #{ "inner": inner })

share fn t_default(inner, value) = base_schema("default", #{
    "inner": inner,
    "default": value,
})

share fn t_list(inner, opts = {}) = base_schema("list", #{
    "inner": inner,
    "min": opts.min ?? (),
    "max": opts.max ?? (),
})

share fn t_map(value_schema) = base_schema("map", #{ "value_schema": value_schema })

share fn t_tuple(items: [Any]) = base_schema("tuple", #{ "items": items })

share fn t_record(fields, opts = {}) = base_schema("record", #{
    "fields": fields,
    "strict": opts.strict ?? false,
    "key_case": opts.key_case ?? (),
    "construct": opts.construct ?? (),
    "encode": opts.encode ?? (),
})

share fn t_union(branches: [Any]) = base_schema("union", #{ "branches": branches })

share fn t_tagged_union(tag_field: String, variants: Map) = base_schema("tagged_union", #{
    "tag_field": tag_field,
    "variants": variants,
})

share fn describe(schema, text: String) =
    map_set(schema, "description", text)

share fn refine(schema, predicate, message: String) = {
    let current = map_get(schema, "refinements") ?? []
    map_set(schema, "refinements", current + [{ predicate: predicate, message: message }])
}

share fn transform(schema, mapper) = {
    let prev = map_get(schema, "transform")
    let next = if prev == () => mapper else => ((v) => mapper(prev(v)))
    map_set(schema, "transform", next)
}

share fn coerce_string(schema) =
    map_set(schema, "coerce_from_string", true)

share fn rename_keys(schema, style: "camel" | "snake") =
    map_set(schema, "key_case", style)
