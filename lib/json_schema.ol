//! Draft 2020-12 JSON Schema generator from codec descriptors.

use lib.decode { as_map, convert_key }

fn json_schema_format(fmt: String) -> String =
    if fmt == "iso_date" => "date"
    else if fmt == "iso_datetime" => "date-time"
    else if fmt == "url" => "uri"
    else => fmt

fn with_desc(schema, out: Map) -> Map = {
    let desc = map_get(schema, "description")
    if desc != () => map_set(out, "description", desc) else => out
}

fn is_optional_or_default(schema) -> Bool = {
    let k = map_get(schema, "kind")
    k == "optional" || k == "default"
}

// The decoder picks a variant by its tag, so the schema has to name the tag even
// when the variant's own record leaves it out.
fn with_tag(variant: Map, tag_field: String, key: String) -> Map = {
    let props = map_get(variant, "properties")
    if props == () => return variant
    let tagged = if map_has_key(props, tag_field) => props else => map_set(props, tag_field, #{ "const": key })
    let required = map_get(variant, "required") ?? []
    let needed = if contains(required, tag_field) => required else => [tag_field] + required
    map_set(map_set(variant, "properties", tagged), "required", needed)
}

share fn to_json_schema(schema) -> Map = {
    let kind = map_get(schema, "kind")
    if kind == "optional" => {
        let inner = to_json_schema(map_get(schema, "inner"))
        return with_desc(schema, map_set(#{}, "anyOf", [inner, #{ "type": "null" }]))
    }
    if kind == "default" => {
        let inner = to_json_schema(map_get(schema, "inner"))
        let with_def = map_set(inner, "default", map_get(schema, "default"))
        return with_desc(schema, with_def)
    }
    if kind == "int" => {
        let mut out = #{ "type": "integer" }
        if map_get(schema, "min") != () => { out = map_set(out, "minimum", map_get(schema, "min")) }
        if map_get(schema, "max") != () => { out = map_set(out, "maximum", map_get(schema, "max")) }
        return with_desc(schema, out)
    }
    if kind == "float" => {
        let mut out = #{ "type": "number" }
        if map_get(schema, "min") != () => { out = map_set(out, "minimum", map_get(schema, "min")) }
        if map_get(schema, "max") != () => { out = map_set(out, "maximum", map_get(schema, "max")) }
        return with_desc(schema, out)
    }
    if kind == "string" => {
        let mut out = #{ "type": "string" }
        if map_get(schema, "min") != () => { out = map_set(out, "minLength", map_get(schema, "min")) }
        if map_get(schema, "max") != () => { out = map_set(out, "maxLength", map_get(schema, "max")) }
        if map_get(schema, "pattern") != () => { out = map_set(out, "pattern", map_get(schema, "pattern")) }
        if map_get(schema, "format") != () => { out = map_set(out, "format", json_schema_format(map_get(schema, "format"))) }
        return with_desc(schema, out)
    }
    if kind == "bool" => return with_desc(schema, #{ "type": "boolean" })
    if kind == "bytes" => return with_desc(schema, #{ "type": "string", "contentEncoding": "base64" })
    if kind == "any" => return with_desc(schema, #{})
    if kind == "literal" => return with_desc(schema, #{ "const": map_get(schema, "value") })
    if kind == "enum" => return with_desc(schema, #{ "enum": map_get(schema, "values") ?? [] })
    if kind == "list" => {
        let mut out = #{ "type": "array", "items": to_json_schema(map_get(schema, "inner")) }
        if map_get(schema, "min") != () => { out = map_set(out, "minItems", map_get(schema, "min")) }
        if map_get(schema, "max") != () => { out = map_set(out, "maxItems", map_get(schema, "max")) }
        return with_desc(schema, out)
    }
    if kind == "map" => {
        return with_desc(schema, #{
            "type": "object",
            "additionalProperties": to_json_schema(map_get(schema, "value_schema")),
        })
    }
    if kind == "tuple" => {
        let items = map(map_get(schema, "items") ?? [], to_json_schema)
        return with_desc(schema, #{
            "type": "array",
            "prefixItems": items,
            "minItems": len(items),
            "maxItems": len(items),
        })
    }
    if kind == "record" => {
        let fields_map = as_map(map_get(schema, "fields")) ?? #{}
        let key_case = map_get(schema, "key_case")
        let mut props = #{}
        let mut required = []
        for fname in map_keys(fields_map) {
            let fschema = map_get(fields_map, fname)
            let wire_key = if key_case != () => convert_key(fname, key_case) else => fname
            props = map_set(props, wire_key, to_json_schema(fschema))
            if !is_optional_or_default(fschema) => {
                required = required + [wire_key]
            }
        }
        let mut out = #{
            "type": "object",
            "properties": props,
            "required": required,
        }
        if map_get(schema, "strict") ?? false => {
            out = map_set(out, "additionalProperties", false)
        }
        return with_desc(schema, out)
    }
    if kind == "union" => {
        let branches = map(map_get(schema, "branches") ?? [], to_json_schema)
        return with_desc(schema, #{ "anyOf": branches })
    }
    if kind == "tagged_union" => {
        let variants = as_map(map_get(schema, "variants")) ?? #{}
        let branches = map(map_keys(variants), (k) => with_tag(to_json_schema(map_get(variants, k)), map_get(schema, "tag_field"), k))
        return with_desc(schema, #{ "oneOf": branches })
    }
    with_desc(schema, #{})
}
