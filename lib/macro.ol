//! Compile-time @codec and @json_codec decorators.
//! All helpers remain meta fn inside this file so expansion is self-contained.

meta fn strip_share(src) = {
    let trimmed = str.trim_start(src)
    if str.starts_with(trimmed, "share ") => (true, str.trim_start(str.substring(trimmed, 6, str.length(trimmed))))
    else => (false, trimmed)
}

meta fn snake_lower(name) = {
    let chars = str.chars(name)
    let mut out = ""
    let mut prev_lower = false
    for ch in chars {
        let up = str.to_upper(ch)
        let lo = str.to_lower(ch)
        let is_up = up == ch && lo != ch
        if is_up && prev_lower => { out = out + "_" }
        out = out + lo
        prev_lower = lo == ch && up != ch
    }
    out
}

meta fn pascal_name(name) = {
    let parts = str.split(str.to_lower(name), "_")
    parts
        |> filter((p) => str.length(p) > 0)
        |> map((p) => str.to_upper(str.substring(p, 0, 1)) + str.substring(p, 1, str.length(p)))
        |> join("")
}

meta fn find_field(fields, key) = {
    let hits = filter(fields, (f) => f.name == key)
    if len(hits) == 0 => () else => hits[0].value
}

// Unwrap `t_int(...) |> describe(...) |> coerce_string` back to the root schema call.
meta fn unwrap_pipe_root(node) = {
    if node == () => ()
    else if node.kind == "pipeline" || node.kind == "pipe" || (node.kind == "binary" && node.op == "|>") => unwrap_pipe_root(node.left)
    else => node
}

meta fn infer_field_type(expr) = {
    let root = unwrap_pipe_root(expr)
    if root == () || root.kind != "call" => "Any"
    else => {
        let t = root.target
        if t == "t_int" => "Int"
        else if t == "t_float" => "Float"
        else if t == "t_string" => "String"
        else if t == "t_enum" => {
            if len(root.args) > 0 && root.args[0].kind == "list" && len(root.args[0].items) > 0 => {
                let items = root.args[0].items
                let first_k = items[0].kind
                let all_same = len(filter(items, (it) => it.kind == first_k)) == len(items)
                if all_same && first_k == "str" => "String"
                else if all_same && first_k == "int" => "Int"
                else if all_same && first_k == "bool" => "Bool"
                else => "Any"
            } else => "Any"
        }
        else if t == "t_bool" => "Bool"
        else if t == "t_bytes" => "Bytes"
        else if t == "t_optional" => {
            if len(root.args) > 0 => {
                let inner_t = infer_field_type(root.args[0])
                if inner_t == "Any" => "Any" else => `${inner_t} | ()`
            } else => "Any"
        }
        else if t == "t_default" => {
            if len(root.args) > 0 => infer_field_type(root.args[0]) else => "Any"
        }
        else if t == "t_list" => {
            if len(root.args) > 0 => `[${infer_field_type(root.args[0])}]` else => "[Any]"
        }
        else => "Any"
    }
}

meta fn olang_type_to_codec_expr(type_text) = {
    let trimmed = str.trim(type_text)
    let nullable = str.contains(trimmed, "| ()") || str.contains(trimmed, "() |")
    let base = str.trim(str.replace(str.replace(trimmed, "| ()", ""), "() |", ""))
    let inner =
        if base == "Int" => "t_int()"
        else if base == "Float" => "t_float()"
        else if base == "Bool" => "t_bool()"
        else if base == "Bytes" => "t_bytes()"
        else if base == "String" => "t_string()"
        else if base == "Map" => "t_map(t_any())"
        else if str.starts_with(base, "[") && str.ends_with(base, "]") =>
            `t_list(${olang_type_to_codec_expr(str.substring(base, 1, str.length(base) - 1))})`
        else => "t_any()"
    if nullable => `t_optional(${inner})` else => inner
}

meta fn codec(decl) = {
    let (is_shared, body_src) = strip_share(decl)
    let parsed = meta.parse(body_src)
    let node = match parsed {
        Ok(nodes) => if len(nodes) > 0 => nodes[0] else => raise("@codec: expected a let declaration"),
        Err(err) => raise("@codec: " + err),
    }
    if node.kind != "let" => raise("@codec: must decorate a `let` declaration")
    if node.value == () || node.value.kind != "object" =>
        raise("@codec: value must be a record literal `{ fields: { ... } }`")
    let top_fields = node.value.fields
    let fields_node = find_field(top_fields, "fields")
    if fields_node == () || fields_node.kind != "object" =>
        raise("@codec: missing record field `fields`")
    if len(fields_node.fields) == 0 =>
        raise("@codec: `fields` cannot be empty")

    let model_node = find_field(top_fields, "model")
    let model_name = if model_node != () && model_node.kind == "str" => model_node.value else => pascal_name(node.name)
    let fn_suffix = snake_lower(model_name)
    let prefix = if is_shared => "share " else => ""
    let var_name = node.name
    let raw_spec_src = str.substring(body_src, node.value.start, node.value.end)

    let mut struct_fields = []
    let mut ctor_fields = []
    let mut enc_fields = []
    let mut field_names = []
    for f in fields_node.fields {
        let fname = f.name
        let ftype = infer_field_type(f.value)
        struct_fields = struct_fields + [`${fname}: ${ftype}`]
        ctor_fields = ctor_fields + [`${fname}: map_get(m, ${meta.lit(fname)})`]
        enc_fields = enc_fields + [`${meta.lit(fname)}: rec.${fname}`]
        field_names = field_names + [meta.lit(fname)]
    }

    let struct_src = join(struct_fields, ", ")
    let ctor_src = join(ctor_fields, ", ")
    let enc_src = join(enc_fields, ", ")
    let names_src = "[" + join(field_names, ", ") + "]"

    `${prefix}type ${model_name} = struct { ${struct_src} }
${prefix}fn encode_${fn_suffix}(rec: ${model_name}) -> Map = #{ ${enc_src} }
${prefix}let ${var_name} = { strict: false, key_case: (), description: (), refinements: [], transform: (), coerce_from_string: false, ...${raw_spec_src}, kind: "record", model: ${meta.lit(model_name)}, field_names: ${names_src}, construct: (m) => ${model_name} { ${ctor_src} }, encode: encode_${fn_suffix} }
${prefix}fn decode_${fn_suffix}(raw) = decode_value(${var_name}, raw)`
}

meta fn json_codec(decl) = {
    let (is_shared, body_src) = strip_share(decl)
    let parsed = meta.parse(body_src)
    let node = match parsed {
        Ok(nodes) => if len(nodes) > 0 => nodes[0] else => raise("@json_codec: expected a type declaration"),
        Err(err) => raise("@json_codec: " + err),
    }
    if node.kind != "type" || node.definition != "struct" =>
        raise("@json_codec: must decorate a `type Name = struct { ... }` declaration")
    let model_name = node.name
    let fn_suffix = snake_lower(model_name)
    let prefix = if is_shared => "share " else => ""
    let field_entries = node.fields
        |> map((f) => `${f.name}: ${olang_type_to_codec_expr(f.type)}`)
        |> join(", ")
    let ctor_entries = node.fields
        |> map((f) => `${f.name}: map_get(m, ${meta.lit(f.name)})`)
        |> join(", ")
    let enc_entries = node.fields
        |> map((f) => `${meta.lit(f.name)}: rec.${f.name}`)
        |> join(", ")

    `${decl}
${prefix}fn encode_${fn_suffix}(rec: ${model_name}) -> Map = #{ ${enc_entries} }
${prefix}fn ${fn_suffix}_codec() = t_record({ ${field_entries} }, { construct: (m) => ${model_name} { ${ctor_entries} }, encode: encode_${fn_suffix} })
${prefix}fn decode_${fn_suffix}(raw) = decode_value(${fn_suffix}_codec(), raw)`
}
