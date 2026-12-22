//! All-issues-at-once decoder, encoder, key-case conversion, and JSON/TOML helpers.

use lib.error { CodecIssue, CodecError, Issues, ParseFailed, issue }

let EMAIL_PATTERN = "^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$"
let UUID_PATTERN = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
let URL_PATTERN = "^https?://[^\\s/]+(/.*)?$"
let ISO_DATE_PATTERN = "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"
let ISO_DATETIME_PATTERN = "^[0-9]{4}-[0-9]{2}-[0-9]{2}[T ][0-9]{2}:[0-9]{2}(:[0-9]{2}(\\.[0-9]+)?)?(Z|[+-][0-9]{2}:[0-9]{2})?$"

fn join_path(base: String, key: String) -> String =
    if base == "" => key else => `${base}.${key}`

fn index_path(base: String, idx: Int) -> String =
    `${base}[${idx}]`

let NON_MAP_TYPES = ["Int", "Float", "String", "Bool", "Bytes", "Unit", "List", "Tuple", "Function", "Closure", "Result"]

share fn as_map(value) -> Map | () = {
    let ty = typeof(value)
    if ty == "Map" => value
    else if ty == "Object" || ty == "JsonObject" => fold(map_keys(value), #{}, (acc, k) => map_set(acc, k, map_get(value, k)))
    else if !contains(NON_MAP_TYPES, ty) => {
        match attempt(() => map_keys(value)) {
            Ok(keys) => fold(keys, #{}, (acc, k) => map_set(acc, k, map_get(value, k))),
            Err(_) => (),
        }
    }
    else => ()
}

fn to_snake_case(text: String) -> String = {
    let chars = str.chars(text)
    let total = len(chars)
    let mut out = ""
    let mut prev_lower = false
    let mut prev_upper = false
    for i in range(0, total) {
        let ch = chars[i]
        let up = str.to_upper(ch)
        let lo = str.to_lower(ch)
        let is_up = up == ch && lo != ch
        let is_lo = lo == ch && up != ch
        let next_lower = if i + 1 < total => {
            let nc = chars[i + 1]
            str.to_lower(nc) == nc && str.to_upper(nc) != nc
        } else => false
        if is_up && (prev_lower || (prev_upper && next_lower)) => {
            out = out + "_"
        }
        out = out + lo
        prev_lower = is_lo
        prev_upper = is_up
    }
    out
}

fn to_camel_case(text: String) -> String = {
    let parts = str.split(text, "_")
    if len(parts) == 0 => text
    else => {
        let first_part = parts[0]
        let rest = map(col.slice(parts, 1, len(parts)), (p) =>
            if str.length(p) == 0 => ""
            else => str.to_upper(str.substring(p, 0, 1)) + str.substring(p, 1, str.length(p)))
        first_part + join(rest, "")
    }
}

share fn convert_key(key: String, style) -> String =
    if style == "camel" => to_camel_case(key)
    else if style == "snake" => to_snake_case(key)
    else => key

fn format_pattern_for(fmt: String) -> String | () =
    if fmt == "email" => EMAIL_PATTERN
    else if fmt == "uuid" => UUID_PATTERN
    else if fmt == "url" => URL_PATTERN
    else if fmt == "iso_date" => ISO_DATE_PATTERN
    else if fmt == "iso_datetime" => ISO_DATETIME_PATTERN
    else => ()

fn parse_bool_string(text: String) -> Bool | () = {
    let lower = str.to_lower(str.trim(text))
    if lower == "true" || lower == "1" || lower == "yes" || lower == "on" => true
    else if lower == "false" || lower == "0" || lower == "no" || lower == "off" => false
    else => ()
}

fn apply_post(schema, value, path: String) -> (Any, [CodecIssue]) = {
    let mut errs: [CodecIssue] = []
    for ref in map_get(schema, "refinements") ?? [] {
        if !(ref.predicate)(value) => {
            errs = errs + [issue(path, "refine", "predicate", typeof(value), ref.message)]
        }
    }
    if len(errs) > 0 => return ((), errs)
    let tx = map_get(schema, "transform")
    let out = if tx == () => value else => tx(value)
    (out, [])
}

fn decode_node(schema, raw, path: String, force_coerce: Bool) -> (Any, [CodecIssue]) = {
    let kind = map_get(schema, "kind")
    let coerce = force_coerce || (map_get(schema, "coerce_from_string") ?? false)

    if kind == "any" => return apply_post(schema, raw, path)

    if kind == "optional" => {
        if raw == () => return apply_post(schema, (), path)
        let (val, errs) = decode_node(map_get(schema, "inner"), raw, path, coerce)
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, val, path)
    }

    if kind == "default" => {
        let base_val = if raw == () => map_get(schema, "default") else => raw
        let (val, errs) = decode_node(map_get(schema, "inner"), base_val, path, coerce)
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, val, path)
    }

    if kind == "int" => {
        let parsed = if typeof(raw) == "Int" => raw
            else if coerce && typeof(raw) == "String" => unwrap_or(str.parse_int(str.trim(raw)), ())
            else => ()
        if parsed == () => {
            return ((), [issue(path, "type", "Int", typeof(raw), `expected Int, got ${typeof(raw)}`)])
        }
        let mut errs: [CodecIssue] = []
        let min_v = map_get(schema, "min")
        let max_v = map_get(schema, "max")
        if min_v != () && parsed < min_v => {
            errs = errs + [issue(path, "min", `>= ${min_v}`, to_string(parsed), `expected Int >= ${min_v}, got ${parsed}`)]
        }
        if max_v != () && parsed > max_v => {
            errs = errs + [issue(path, "max", `<= ${max_v}`, to_string(parsed), `expected Int <= ${max_v}, got ${parsed}`)]
        }
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, parsed, path)
    }

    if kind == "float" => {
        let parsed = if typeof(raw) == "Float" => raw
            else if typeof(raw) == "Int" => to_float(raw)
            else if coerce && typeof(raw) == "String" => unwrap_or(str.parse_float(str.trim(raw)), ())
            else => ()
        if parsed == () => {
            return ((), [issue(path, "type", "Float", typeof(raw), `expected Float, got ${typeof(raw)}`)])
        }
        let mut errs: [CodecIssue] = []
        let min_v = map_get(schema, "min")
        let max_v = map_get(schema, "max")
        if min_v != () && parsed < min_v => {
            errs = errs + [issue(path, "min", `>= ${min_v}`, to_string(parsed), `expected Float >= ${min_v}, got ${parsed}`)]
        }
        if max_v != () && parsed > max_v => {
            errs = errs + [issue(path, "max", `<= ${max_v}`, to_string(parsed), `expected Float <= ${max_v}, got ${parsed}`)]
        }
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, parsed, path)
    }

    if kind == "bool" => {
        let parsed = if typeof(raw) == "Bool" => raw
            else if coerce && typeof(raw) == "String" => parse_bool_string(raw)
            else => ()
        if parsed == () => {
            return ((), [issue(path, "type", "Bool", typeof(raw), `expected Bool, got ${typeof(raw)}`)])
        }
        return apply_post(schema, parsed, path)
    }

    if kind == "bytes" => {
        // JSON, TOML and YAML have no bytes, so on the wire they are base64 text.
        let parsed = if typeof(raw) == "Bytes" => raw
            else if typeof(raw) == "String" => unwrap_or(base64.decode_bytes(raw), ())
            else => ()
        if parsed == () => {
            return ((), [issue(path, "type", "Bytes", typeof(raw), `expected Bytes or base64 text, got ${typeof(raw)}`)])
        }
        return apply_post(schema, parsed, path)
    }

    if kind == "string" => {
        if typeof(raw) != "String" => {
            return ((), [issue(path, "type", "String", typeof(raw), `expected String, got ${typeof(raw)}`)])
        }
        let mut errs: [CodecIssue] = []
        let slen = str.length(raw)
        let min_v = map_get(schema, "min")
        let max_v = map_get(schema, "max")
        let pat = map_get(schema, "pattern")
        let fmt = map_get(schema, "format")
        if min_v != () && slen < min_v => {
            errs = errs + [issue(path, "min_length", `length >= ${min_v}`, to_string(slen), `expected length >= ${min_v}, got ${slen}`)]
        }
        if max_v != () && slen > max_v => {
            errs = errs + [issue(path, "max_length", `length <= ${max_v}`, to_string(slen), `expected length <= ${max_v}, got ${slen}`)]
        }
        if pat != () => {
            match re.is_match(pat, raw) {
                Ok(matched) => if !matched => {
                    errs = errs + [issue(path, "pattern", pat, raw, `does not match pattern ${pat}`)]
                },
                Err(why) => {
                    errs = errs + [issue(path, "pattern", pat, raw, `invalid pattern: ${why}`)]
                },
            }
        }
        if fmt != () => {
            let fpat = format_pattern_for(fmt)
            if fpat != () => {
                match re.is_match(fpat, raw) {
                    Ok(matched) => if !matched => {
                        errs = errs + [issue(path, "format", fmt, raw, `expected valid ${fmt}`)]
                    },
                    Err(_) => {},
                }
            }
        }
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, raw, path)
    }

    if kind == "literal" => {
        let expected = map_get(schema, "value")
        let matches = typeof(raw) == typeof(expected) && raw == expected
        if !matches => {
            return ((), [issue(path, "literal", show(expected), show(raw), `expected ${show(expected)}, got ${show(raw)}`)])
        }
        return apply_post(schema, raw, path)
    }

    if kind == "enum" => {
        let allowed = map_get(schema, "values") ?? []
        let parsed = if coerce && typeof(raw) == "String" && !contains(allowed, raw) => {
            let trimmed = str.trim(raw)
            let as_bool = parse_bool_string(trimmed)
            let as_int = unwrap_or(str.parse_int(trimmed), ())
            let as_float = unwrap_or(str.parse_float(trimmed), ())
            if as_bool != () && contains(allowed, as_bool) => as_bool
            else if as_int != () && contains(allowed, as_int) => as_int
            else if as_float != () && contains(allowed, as_float) => as_float
            else => raw
        } else => raw
        if !contains(allowed, parsed) => {
            return ((), [issue(path, "enum", show(allowed), show(raw), `expected one of ${show(allowed)}, got ${show(raw)}`)])
        }
        return apply_post(schema, parsed, path)
    }

    if kind == "list" => {
        if typeof(raw) != "List" => {
            return ((), [issue(path, "type", "List", typeof(raw), `expected List, got ${typeof(raw)}`)])
        }
        let inner = map_get(schema, "inner")
        let mut errs: [CodecIssue] = []
        let min_v = map_get(schema, "min")
        let max_v = map_get(schema, "max")
        if min_v != () && len(raw) < min_v => {
            errs = errs + [issue(path, "min_items", `len >= ${min_v}`, to_string(len(raw)), `expected at least ${min_v} item(s), got ${len(raw)}`)]
        }
        if max_v != () && len(raw) > max_v => {
            errs = errs + [issue(path, "max_items", `len <= ${max_v}`, to_string(len(raw)), `expected at most ${max_v} item(s), got ${len(raw)}`)]
        }
        let mut out = []
        for i in range(0, len(raw)) {
            let (elem, elem_errs) = decode_node(inner, raw[i], index_path(path, i), coerce)
            if len(elem_errs) > 0 => { errs = errs + elem_errs }
            else => { out = out + [elem] }
        }
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, out, path)
    }

    if kind == "map" => {
        let obj = as_map(raw)
        if obj == () => {
            return ((), [issue(path, "type", "Map", typeof(raw), `expected Map, got ${typeof(raw)}`)])
        }
        let val_schema = map_get(schema, "value_schema")
        let mut out = #{}
        let mut errs: [CodecIssue] = []
        for k in map_keys(obj) {
            let (v, v_errs) = decode_node(val_schema, map_get(obj, k), join_path(path, k), coerce)
            if len(v_errs) > 0 => { errs = errs + v_errs }
            else => { out = map_set(out, k, v) }
        }
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, out, path)
    }

    if kind == "tuple" => {
        let is_seq = typeof(raw) == "List" || typeof(raw) == "Tuple"
        let item_schemas = map_get(schema, "items") ?? []
        if !is_seq => {
            return ((), [issue(path, "type", "Tuple", typeof(raw), `expected Tuple/List, got ${typeof(raw)}`)])
        }
        if len(raw) != len(item_schemas) => {
            return ((), [issue(path, "tuple_length", to_string(len(item_schemas)), to_string(len(raw)), `expected ${len(item_schemas)} item(s), got ${len(raw)}`)])
        }
        let mut out = []
        let mut errs: [CodecIssue] = []
        for i in range(0, len(item_schemas)) {
            let (v, v_errs) = decode_node(item_schemas[i], raw[i], index_path(path, i), coerce)
            if len(v_errs) > 0 => { errs = errs + v_errs }
            else => { out = out + [v] }
        }
        if len(errs) > 0 => return ((), errs)
        return apply_post(schema, out, path)
    }

    if kind == "record" => {
        let obj = as_map(raw)
        if obj == () => {
            return ((), [issue(path, "type", "Object", typeof(raw), `expected Object/Map, got ${typeof(raw)}`)])
        }
        let fields_map = as_map(map_get(schema, "fields")) ?? #{}
        let key_case = map_get(schema, "key_case")
        let is_strict = map_get(schema, "strict") ?? false
        let mut out = #{}
        let mut errs: [CodecIssue] = []
        let mut consumed = []
        for fname in map_keys(fields_map) {
            let fschema = map_get(fields_map, fname)
            let wire_key = if key_case != () => convert_key(fname, key_case) else => fname
            let fval = if map_has_key(obj, wire_key) => {
                consumed = consumed + [wire_key]
                map_get(obj, wire_key)
            } else if map_has_key(obj, fname) => {
                consumed = consumed + [fname]
                map_get(obj, fname)
            } else => ()
            let (decoded, ferrs) = decode_node(fschema, fval, join_path(path, fname), coerce)
            if len(ferrs) > 0 => { errs = errs + ferrs }
            else => { out = map_set(out, fname, decoded) }
        }
        if is_strict => {
            for k in map_keys(obj) {
                if !contains(consumed, k) => {
                    errs = errs + [issue(join_path(path, k), "unknown_key", "known field", k, `unknown field '${k}'`)]
                }
            }
        }
        if len(errs) > 0 => return ((), errs)
        let ctor = map_get(schema, "construct")
        let final_val = if ctor != () => ctor(out) else => out
        return apply_post(schema, final_val, path)
    }

    if kind == "union" => {
        let branches = map_get(schema, "branches") ?? []
        for branch in branches {
            let (val, b_errs) = decode_node(branch, raw, path, coerce)
            if len(b_errs) == 0 => return apply_post(schema, val, path)
        }
        return ((), [issue(path, "union", "one of union branches", typeof(raw), `did not match any union branch (got ${typeof(raw)})`)])
    }

    if kind == "tagged_union" => {
        let obj = as_map(raw)
        if obj == () => {
            return ((), [issue(path, "type", "Object", typeof(raw), `expected Object/Map, got ${typeof(raw)}`)])
        }
        let tag_field = map_get(schema, "tag_field")
        let tag_val = map_get(obj, tag_field)
        let variants = as_map(map_get(schema, "variants")) ?? #{}
        let variant_key = if tag_val == () => () else => to_string(tag_val)
        let variant_schema = if variant_key == () => () else => map_get(variants, variant_key)
        if variant_schema == () => {
            return ((), [issue(join_path(path, tag_field), "tag", show(map_keys(variants)), show(tag_val), `unknown tag '${show(tag_val)}'`)])
        }
        let v_fields = as_map(map_get(variant_schema, "fields")) ?? #{}
        let target_obj = if map_get(variant_schema, "kind") == "record" && (map_get(variant_schema, "strict") ?? false) && !map_has_key(v_fields, tag_field) => {
            let mut stripped = #{}
            for k in map_keys(obj) {
                if k != tag_field => { stripped = map_set(stripped, k, map_get(obj, k)) }
            }
            stripped
        } else => obj
        let (val, v_errs) = decode_node(variant_schema, target_obj, path, coerce)
        if len(v_errs) > 0 => return ((), v_errs)
        return apply_post(schema, val, path)
    }

    ((), [issue(path, "schema", "known schema kind", to_string(kind), `unknown schema kind '${kind}'`)])
}

share fn decode_value(schema, raw) -> Result<Any, CodecError> = {
    let (val, errs) = decode_node(schema, raw, "", false)
    if len(errs) > 0 => Err(Issues(errs)) else => Ok(val)
}

share fn decode_value_coerced(schema, raw) -> Result<Any, CodecError> = {
    let (val, errs) = decode_node(schema, raw, "", true)
    if len(errs) > 0 => Err(Issues(errs)) else => Ok(val)
}

share fn encode_value(schema, value) = {
    if value == () => return ()
    let kind = map_get(schema, "kind")
    if kind == "optional" || kind == "default" => return encode_value(map_get(schema, "inner"), value)
    if kind == "bytes" => return if typeof(value) == "Bytes" => base64.encode(value) else => value
    if kind == "list" => return map(value, (item) => encode_value(map_get(schema, "inner"), item))
    if kind == "map" => {
        let obj = as_map(value) ?? #{}
        let vs = map_get(schema, "value_schema")
        let mut out = #{}
        for k in map_keys(obj) {
            out = map_set(out, k, encode_value(vs, map_get(obj, k)))
        }
        return out
    }
    if kind == "tuple" => {
        let item_schemas = map_get(schema, "items") ?? []
        let mut out = []
        for i in range(0, min(len(value), len(item_schemas))) {
            out = out + [encode_value(item_schemas[i], value[i])]
        }
        return out
    }
    if kind == "tagged_union" => {
        let obj = as_map(value) ?? #{}
        let tag_field = map_get(schema, "tag_field")
        let tag_val = map_get(obj, tag_field)
        let variants = as_map(map_get(schema, "variants")) ?? #{}
        let variant_key = if tag_val == () => () else => to_string(tag_val)
        let variant_schema = if variant_key == () => () else => map_get(variants, variant_key)
        if variant_schema == () => return obj
        let encoded = encode_value(variant_schema, obj)
        if typeof(encoded) == "Map" && tag_val != () && !map_has_key(encoded, tag_field) =>
            return map_set(encoded, tag_field, tag_val)
        return encoded
    }
    if kind == "record" => {
        let ty = typeof(value)
        let enc_fn = map_get(schema, "encode")
        let raw_map = if ty == "Map" => value
            else if ty == "Object" || ty == "JsonObject" => as_map(value) ?? #{}
            else if enc_fn != () => enc_fn(value)
            else => as_map(value) ?? #{}
        let fields_map = as_map(map_get(schema, "fields")) ?? #{}
        let key_case = map_get(schema, "key_case")
        let mut out = #{}
        for fname in map_keys(fields_map) {
            if map_has_key(raw_map, fname) => {
                let wire_key = if key_case != () => convert_key(fname, key_case) else => fname
                let enc = encode_value(map_get(fields_map, fname), map_get(raw_map, fname))
                out = map_set(out, wire_key, enc)
            }
        }
        return out
    }
    value
}

share fn decode_json(schema, text: String) -> Result<Any, CodecError> = {
    let parsed = match json.parse(text) {
        Ok(v) => v,
        Err(err) => return Err(ParseFailed("JSON", err)),
    }
    decode_value(schema, parsed)
}

share fn encode_json(schema, value) -> Result<String, CodecError> = {
    let encoded = encode_value(schema, value)
    match json.stringify(encoded) {
        Ok(text) => Ok(text),
        Err(err) => Err(ParseFailed("JSON", err)),
    }
}

share fn decode_toml(schema, text: String) -> Result<Any, CodecError> = {
    let parsed = match toml.parse(text) {
        Ok(v) => v,
        Err(err) => return Err(ParseFailed("TOML", err)),
    }
    decode_value(schema, parsed)
}

fn strip_nulls(value) = {
    let ty = typeof(value)
    if ty == "Map" || ty == "Object" || ty == "JsonObject" => {
        let mut out = #{}
        for k in map_keys(value) {
            let v = map_get(value, k)
            if v != () => { out = map_set(out, k, strip_nulls(v)) }
        }
        out
    } else if ty == "List" => {
        let mut out = []
        for item in value {
            if item != () => { out = out + [strip_nulls(item)] }
        }
        out
    } else => value
}

share fn encode_toml(schema, value) -> Result<String, CodecError> = {
    let encoded = strip_nulls(encode_value(schema, value))
    match toml.stringify(encoded) {
        Ok(text) => Ok(text),
        Err(err) => Err(ParseFailed("TOML", err)),
    }
}
