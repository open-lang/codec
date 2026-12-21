//! Pure olang YAML subset parser and serializer.
//! Covers indentation mappings/sequences, flow []/{}, comments, quotes, |/> blocks, and scalars.

use lib.error { CodecError, ParseFailed }
use lib.decode { decode_value, encode_value }

fn count_indent(line: String) -> Int = {
    let chars = str.chars(line)
    let mut n = 0
    while n < len(chars) && chars[n] == " " {
        n = n + 1
    }
    n
}

fn strip_comment(line: String) -> String = {
    let chars = str.chars(line)
    let mut in_single = false
    let mut in_double = false
    let mut out = ""
    let mut i = 0
    let total = len(chars)
    while i < total {
        let ch = chars[i]
        if ch == "\\" && in_double && i + 1 < total => {
            out = out + ch + chars[i + 1]
            i = i + 2
        } else if ch == "'" && !in_double => {
            in_single = !in_single
            out = out + ch
            i = i + 1
        } else if ch == "\"" && !in_single => {
            in_double = !in_double
            out = out + ch
            i = i + 1
        } else if ch == "#" && !in_single && !in_double && (i == 0 || chars[i - 1] == " " || chars[i - 1] == "\t") => {
            break
        } else => {
            out = out + ch
            i = i + 1
        }
    }
    str.trim_end(out)
}

fn unescape_double(text: String) -> String = {
    let chars = str.chars(text)
    let mut out = ""
    let mut i = 0
    let total = len(chars)
    while i < total {
        if chars[i] == "\\" && i + 1 < total => {
            let nxt = chars[i + 1]
            let mapped = if nxt == "n" => "\n"
                else if nxt == "t" => "\t"
                else if nxt == "r" => "\r"
                else if nxt == "\"" => "\""
                else if nxt == "\\" => "\\"
                else => nxt
            out = out + mapped
            i = i + 2
        } else => {
            out = out + chars[i]
            i = i + 1
        }
    }
    out
}

fn split_flow(text: String) -> [String] = {
    let chars = str.chars(text)
    let mut parts = []
    let mut cur = ""
    let mut depth = 0
    let mut in_single = false
    let mut in_double = false
    let mut i = 0
    let total = len(chars)
    while i < total {
        let ch = chars[i]
        if ch == "\\" && in_double && i + 1 < total => {
            cur = cur + ch + chars[i + 1]
            i = i + 2
        } else if ch == "'" && !in_double => {
            in_single = !in_single
            cur = cur + ch
            i = i + 1
        } else if ch == "\"" && !in_single => {
            in_double = !in_double
            cur = cur + ch
            i = i + 1
        } else if !in_single && !in_double => {
            if ch == "[" || ch == "{" => { depth = depth + 1; cur = cur + ch }
            else if ch == "]" || ch == "}" => { depth = depth - 1; cur = cur + ch }
            else if ch == "," && depth == 0 => {
                if str.trim(cur) != "" => { parts = parts + [str.trim(cur)] }
                cur = ""
            } else => { cur = cur + ch }
            i = i + 1
        } else => {
            cur = cur + ch
            i = i + 1
        }
    }
    if str.trim(cur) != "" => { parts = parts + [str.trim(cur)] }
    parts
}

fn find_unquoted_colon(text: String) -> Int = {
    let chars = str.chars(text)
    let mut in_single = false
    let mut in_double = false
    let mut i = 0
    let total = len(chars)
    while i < total {
        let ch = chars[i]
        if ch == "\\" && in_double && i + 1 < total => {
            i = i + 2
        } else if ch == "'" && !in_double => {
            in_single = !in_single
            i = i + 1
        } else if ch == "\"" && !in_single => {
            in_double = !in_double
            i = i + 1
        } else if ch == ":" && !in_single && !in_double && (i + 1 == total || chars[i + 1] == " ") => {
            return i
        } else => {
            i = i + 1
        }
    }
    -1
}

fn find_flow_colon(text: String) -> Int = {
    let chars = str.chars(text)
    let mut in_single = false
    let mut in_double = false
    let mut i = 0
    let total = len(chars)
    while i < total {
        let ch = chars[i]
        if ch == "\\" && in_double && i + 1 < total => {
            i = i + 2
        } else if ch == "'" && !in_double => {
            in_single = !in_single
            i = i + 1
        } else if ch == "\"" && !in_single => {
            in_double = !in_double
            i = i + 1
        } else if ch == ":" && !in_single && !in_double => {
            return i
        } else => {
            i = i + 1
        }
    }
    -1
}

fn parse_block_indicator(text: String) = {
    if text == "|" => { folded: false, chomp: "strip" }
    else if text == "|-" => { folded: false, chomp: "strip" }
    else if text == "|+" => { folded: false, chomp: "keep" }
    else if text == ">" => { folded: true, chomp: "strip" }
    else if text == ">-" => { folded: true, chomp: "strip" }
    else if text == ">+" => { folded: true, chomp: "keep" }
    else => ()
}

fn parse_key_scalar(raw_key: String) -> String = {
    let s = str.trim(raw_key)
    if str.length(s) >= 2 && str.starts_with(s, "\"") && str.ends_with(s, "\"") =>
        unescape_double(str.substring(s, 1, str.length(s) - 1))
    else if str.length(s) >= 2 && str.starts_with(s, "'") && str.ends_with(s, "'") =>
        str.replace(str.substring(s, 1, str.length(s) - 1), "''", "'")
    else => s
}

fn is_quoted_or_flow(s: String) -> Bool =
    (str.length(s) >= 2 && ((str.starts_with(s, "\"") && str.ends_with(s, "\"")) || (str.starts_with(s, "'") && str.ends_with(s, "'"))))
        || (str.starts_with(s, "[") && str.ends_with(s, "]"))
        || (str.starts_with(s, "{") && str.ends_with(s, "}"))

fn parse_scalar(raw: String) = {
    let s = str.trim(raw)
    if s == "" || s == "null" || s == "~" => return ()
    if s == "true" => return true
    if s == "false" => return false
    if str.length(s) >= 2 && str.starts_with(s, "\"") && str.ends_with(s, "\"") =>
        return unescape_double(str.substring(s, 1, str.length(s) - 1))
    if str.length(s) >= 2 && str.starts_with(s, "'") && str.ends_with(s, "'") =>
        return str.replace(str.substring(s, 1, str.length(s) - 1), "''", "'")
    if str.starts_with(s, "[") && str.ends_with(s, "]") => {
        let inner = str.trim(str.substring(s, 1, str.length(s) - 1))
        if inner == "" => return []
        return map(split_flow(inner), parse_scalar)
    }
    if str.starts_with(s, "{") && str.ends_with(s, "}") => {
        let inner = str.trim(str.substring(s, 1, str.length(s) - 1))
        if inner == "" => return #{}
        let mut out = #{}
        for entry in split_flow(inner) {
            let idx = find_flow_colon(entry)
            if idx >= 0 => {
                let k = parse_key_scalar(str.substring(entry, 0, idx))
                let v = parse_scalar(str.substring(entry, idx + 1, str.length(entry)))
                out = map_set(out, k, v)
            }
        }
        return out
    }
    match str.parse_int(s) {
        Ok(i_val) => return i_val,
        Err(_) => {},
    }
    if str.contains(s, ".") || str.contains(s, "e") || str.contains(s, "E") => {
        match str.parse_float(s) {
            Ok(f_val) => return f_val,
            Err(_) => {},
        }
    }
    s
}

fn next_non_empty(lines: [String], start: Int) -> Int = {
    let mut i = start
    while i < len(lines) {
        let cleaned = strip_comment(lines[i])
        if str.trim(cleaned) != "" => return i
        i = i + 1
    }
    len(lines)
}

fn read_block_scalar(lines: [String], start: Int, parent_indent: Int, folded: Bool, chomp: String = "strip") -> (String, Int) = {
    let mut i = start
    let mut collected = []
    let mut block_indent = -1
    while i < len(lines) {
        let raw_line = lines[i]
        if str.trim(raw_line) == "" => {
            collected = collected + [""]
            i = i + 1
        } else => {
            let ind = count_indent(raw_line)
            if ind <= parent_indent => break
            if block_indent < 0 => { block_indent = ind }
            let cut = min(ind, block_indent)
            let sliced = if str.length(raw_line) >= cut =>
                str.substring(raw_line, cut, str.length(raw_line))
            else => str.trim_start(raw_line)
            collected = collected + [sliced]
            i = i + 1
        }
    }
    if chomp == "keep" => {
        let nl = "\n"
        let text = if folded => join(collected, " ") else => join(collected, nl)
        return (text, i)
    }
    let trimmed_len = {
        let mut end = len(collected)
        while end > 0 && collected[end - 1] == "" { end = end - 1 }
        end
    }
    let kept = collected[0..trimmed_len]
    let text = if folded => join(kept, " ") else => join(kept, "\n")
    (text, i)
}

fn parse_block(lines: [String], start: Int, min_indent: Int) -> Result<Any, CodecError> = {
    let i = next_non_empty(lines, start)
    if i >= len(lines) => return Ok(((), i))
    let first_cleaned = strip_comment(lines[i])
    let base_indent = count_indent(first_cleaned)
    if base_indent < min_indent => return Ok(((), i))
    let first_trimmed = str.trim_start(first_cleaned)
    if first_trimmed == "..." => return Ok(((), i))
    if first_trimmed == "-" || str.starts_with(first_trimmed, "- ") =>
        parse_seq(lines, i, base_indent)
    else if find_unquoted_colon(first_trimmed) >= 0 =>
        parse_mapping(lines, i, base_indent)
    else =>
        Ok((parse_scalar(first_trimmed), i + 1))
}

fn parse_seq(lines: [String], start: Int, indent: Int) -> Result<Any, CodecError> = {
    let mut items = []
    let mut i = start
    while i < len(lines) {
        let idx = next_non_empty(lines, i)
        if idx >= len(lines) => break
        let cleaned = strip_comment(lines[idx])
        let ind = count_indent(cleaned)
        if ind < indent => break
        if ind > indent => return Err(ParseFailed("YAML", `unexpected indentation on line ${idx + 1}`))
        let trimmed = str.trim_start(cleaned)
        if trimmed == "..." => break
        if trimmed != "-" && !str.starts_with(trimmed, "- ") => break
        let after_dash = if trimmed == "-" => "" else => str.trim_start(str.substring(trimmed, 2, str.length(trimmed)))
        let blk_ind = parse_block_indicator(after_dash)
        if after_dash == "" => {
            let (nested, nxt) = parse_block(lines, idx + 1, indent + 1)?
            items = items + [nested]
            i = nxt
        } else if blk_ind != () => {
            let (blk, nxt) = read_block_scalar(lines, idx + 1, indent, blk_ind.folded, blk_ind.chomp)
            items = items + [blk]
            i = nxt
        } else if !is_quoted_or_flow(after_dash) && find_unquoted_colon(after_dash) >= 0 => {
            let colon = find_unquoted_colon(after_dash)
            let key = parse_key_scalar(str.substring(after_dash, 0, colon))
            let val_text = str.trim_start(str.substring(after_dash, colon + 1, str.length(after_dash)))
            let key_indent = indent + 2
            let mut item_map = #{}
            let mut nxt = idx + 1
            let val_blk = parse_block_indicator(val_text)
            if val_text == "" => {
                let nxt_idx = next_non_empty(lines, idx + 1)
                if nxt_idx < len(lines) && count_indent(strip_comment(lines[nxt_idx])) > key_indent => {
                    let (nested, after_nested) = parse_block(lines, nxt_idx, key_indent + 1)?
                    item_map = map_set(item_map, key, nested)
                    nxt = after_nested
                } else => {
                    item_map = map_set(item_map, key, ())
                }
            } else if val_blk != () => {
                let (blk, after_blk) = read_block_scalar(lines, idx + 1, key_indent, val_blk.folded, val_blk.chomp)
                item_map = map_set(item_map, key, blk)
                nxt = after_blk
            } else => {
                item_map = map_set(item_map, key, parse_scalar(val_text))
            }
            let more_idx = next_non_empty(lines, nxt)
            if more_idx < len(lines) => {
                let more_ind = count_indent(strip_comment(lines[more_idx]))
                let more_trimmed = str.trim_start(strip_comment(lines[more_idx]))
                if more_ind > indent && more_trimmed != "..." && find_unquoted_colon(more_trimmed) >= 0 => {
                    let (rest_map, after_rest) = parse_mapping(lines, more_idx, more_ind)?
                    item_map = map_merge(item_map, rest_map)
                    nxt = after_rest
                }
            }
            items = items + [item_map]
            i = nxt
        } else => {
            items = items + [parse_scalar(after_dash)]
            i = idx + 1
        }
    }
    Ok((items, i))
}

fn parse_mapping(lines: [String], start: Int, indent: Int) -> Result<Any, CodecError> = {
    let mut out = #{}
    let mut i = start
    while i < len(lines) {
        let idx = next_non_empty(lines, i)
        if idx >= len(lines) => break
        let cleaned = strip_comment(lines[idx])
        let ind = count_indent(cleaned)
        if ind < indent => break
        if ind > indent => return Err(ParseFailed("YAML", `unexpected indentation on line ${idx + 1}`))
        let trimmed = str.trim_start(cleaned)
        if trimmed == "..." => break
        if str.starts_with(trimmed, "- ") || trimmed == "-" => break
        let colon = find_unquoted_colon(trimmed)
        if colon < 0 => return Err(ParseFailed("YAML", `expected ':' on line ${idx + 1}: ${trimmed}`))
        let raw_key = str.trim(str.substring(trimmed, 0, colon))
        let key = parse_key_scalar(raw_key)
        let val_text = str.trim_start(str.substring(trimmed, colon + 1, str.length(trimmed)))
        let blk_ind = parse_block_indicator(val_text)
        if val_text == "" => {
            let nxt_idx = next_non_empty(lines, idx + 1)
            if nxt_idx < len(lines) => {
                let nxt_cleaned = strip_comment(lines[nxt_idx])
                let nxt_ind = count_indent(nxt_cleaned)
                let nxt_trimmed = str.trim_start(nxt_cleaned)
                let same_indent_seq = nxt_ind == indent && (nxt_trimmed == "-" || str.starts_with(nxt_trimmed, "- "))
                if nxt_ind > indent || same_indent_seq => {
                    let min_ind = if same_indent_seq => indent else => indent + 1
                    let (nested, nxt) = parse_block(lines, nxt_idx, min_ind)?
                    out = map_set(out, key, nested)
                    i = nxt
                } else => {
                    out = map_set(out, key, ())
                    i = idx + 1
                }
            } else => {
                out = map_set(out, key, ())
                i = idx + 1
            }
        } else if blk_ind != () => {
            let (blk, nxt) = read_block_scalar(lines, idx + 1, indent, blk_ind.folded, blk_ind.chomp)
            out = map_set(out, key, blk)
            i = nxt
        } else => {
            out = map_set(out, key, parse_scalar(val_text))
            i = idx + 1
        }
    }
    Ok((out, i))
}

share fn parse_yaml(text: String) -> Result<Any, CodecError> = {
    let normalized = str.replace(text, "\r\n", "\n")
    let lines = str.split(normalized, "\n")
    let mut start = next_non_empty(lines, 0)
    while start < len(lines) && str.trim(strip_comment(lines[start])) == "---" {
        start = next_non_empty(lines, start + 1)
    }
    let (val, next_i) = parse_block(lines, start, 0)?
    let trailing = next_non_empty(lines, next_i)
    if trailing < len(lines) && str.trim(strip_comment(lines[trailing])) != "..." => {
        return Err(ParseFailed("YAML", `unexpected trailing content on line ${trailing + 1}: ${str.trim(lines[trailing])}`))
    }
    Ok(val)
}

fn quote_yaml_string(s: String) -> String = {
    let lo = str.to_lower(s)
    let first_ch = if str.length(s) > 0 => str.substring(s, 0, 1) else => ""
    let bad_lead = contains(["-", "?", "*", "&", "!", "%", "@", "`"], first_ch)
    let needs_quote = s == ""
        || lo == "true" || lo == "false" || lo == "null" || s == "~"
        || bad_lead
        || str.contains(s, "\n")
        || str.contains(s, "\r")
        || str.contains(s, "\t")
        || str.contains(s, ":")
        || str.contains(s, "#")
        || str.contains(s, "\"")
        || str.contains(s, "'")
        || str.contains(s, "[")
        || str.contains(s, "]")
        || str.contains(s, "{")
        || str.contains(s, "}")
        || str.contains(s, ",")
        || str.starts_with(s, " ")
        || str.ends_with(s, " ")
        || is_ok(str.parse_int(s))
        || is_ok(str.parse_float(s))
    if !needs_quote => s
    else => {
        let escaped = s
            |> str.replace("\\", "\\\\")
            |> str.replace("\"", "\\\"")
            |> str.replace("\n", "\\n")
            |> str.replace("\r", "\\r")
            |> str.replace("\t", "\\t")
        "\"" + escaped + "\""
    }
}

fn stringify_at(value, indent: Int) -> String = {
    let pad = str.repeat(" ", indent)
    let nl = "\n"
    let ty = typeof(value)
    if value == () => "null"
    else if ty == "Bool" => if value => "true" else => "false"
    else if ty == "Int" || ty == "Float" => to_string(value)
    else if ty == "String" => quote_yaml_string(value)
    else if ty == "List" => {
        if len(value) == 0 => "[]"
        else => map(value, (item) => {
            let item_ty = typeof(item)
            if (item_ty == "Map" || item_ty == "Object" || item_ty == "JsonObject") && len(map_keys(item)) == 0 =>
                `${pad}- {}`
            else if item_ty == "List" && len(item) == 0 =>
                `${pad}- []`
            else if item_ty == "Map" || item_ty == "Object" || item_ty == "JsonObject" || item_ty == "List" =>
                pad + "-" + nl + stringify_at(item, indent + 2)
            else => `${pad}- ${stringify_at(item, 0)}`
        }) |> join(nl)
    }
    else if ty == "Map" || ty == "Object" || ty == "JsonObject" => {
        let keys = map_keys(value)
        if len(keys) == 0 => "{}"
        else => map(keys, (k) => {
            let v = map_get(value, k)
            let vty = typeof(v)
            let qk = quote_yaml_string(k)
            if (vty == "Map" || vty == "Object" || vty == "JsonObject") && len(map_keys(v)) > 0 =>
                pad + qk + ":" + nl + stringify_at(v, indent + 2)
            else if vty == "List" && len(v) > 0 =>
                pad + qk + ":" + nl + stringify_at(v, indent + 2)
            else => `${pad}${qk}: ${stringify_at(v, 0)}`
        }) |> join(nl)
    }
    else => quote_yaml_string(to_string(value))
}

share fn stringify_yaml(value) -> String =
    stringify_at(value, 0) + "\n"

share fn decode_yaml(schema, text: String) -> Result<Any, CodecError> = {
    let parsed = parse_yaml(text)?
    decode_value(schema, parsed)
}

share fn encode_yaml(schema, value) -> String =
    stringify_yaml(encode_value(schema, value))
