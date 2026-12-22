//! A YAML subset, parsed and written in olang: block mappings and sequences,
//! one-line flow collections, comments, quoted strings, block scalars, and plain
//! scalars. What it does not read (anchors, aliases, tags, explicit keys, values
//! over several lines) is a ParseFailed with its line, never a guess.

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

fn yaml_error(line: Int, why: String) = Err(ParseFailed("YAML", `${why} on line ${line}`))

// An apostrophe inside a word (`don't`) is text. A quote opens a string only
// where a value or a key can start.
fn opens_quote(chars: [String], i: Int) -> Bool =
    i == 0 || contains([" ", "\t", "[", "{", ",", ":"], chars[i - 1])

// Where the string that starts at the first character ends, -1 when it does not.
fn closing_quote(text: String) -> Int = {
    let chars = str.chars(text)
    let quote = chars[0]
    let mut i = 1
    while i < len(chars) {
        if quote == "\"" && chars[i] == "\\" => { i = i + 2 }
        else if chars[i] == quote => {
            if quote == "'" && i + 1 < len(chars) && chars[i + 1] == "'" => { i = i + 2 }
            else => return i
        }
        else => { i = i + 1 }
    }
    -1
}

fn is_quoted(s: String) -> Bool =
    (str.starts_with(s, "\"") || str.starts_with(s, "'")) && closing_quote(s) == str.length(s) - 1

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
        } else if ch == "'" && !in_double && (in_single || opens_quote(chars, i)) => {
            in_single = !in_single
            out = out + ch
            i = i + 1
        } else if ch == "\"" && !in_single && (in_double || opens_quote(chars, i)) => {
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

fn hex_escape(chars: [String], start: Int, digits: Int, line: Int) -> Result<Int, CodecError> = {
    if start + digits > len(chars) => return yaml_error(line, "an escape is cut short")
    let mut code = 0
    for ch in col.slice(chars, start, start + digits) {
        let digit = str.index_of("0123456789abcdef", str.to_lower(ch))
        if digit == () => return yaml_error(line, "an escape has a character that is not hexadecimal")
        code = code * 16 + digit
    }
    Ok(code)
}

fn char_of(code: Int, line: Int) -> Result<String, CodecError> =
    match attempt(() => str.from_char_code(code)) {
        Ok(ch) => Ok(ch),
        Err(_) => yaml_error(line, "an escape names no character"),
    }

let SIMPLE_ESCAPES = #{
    "n": "\n", "t": "\t", "r": "\r", "\"": "\"", "\\": "\\", "/": "/", " ": " ",
}
let CODE_ESCAPES = #{
    "0": 0, "a": 7, "b": 8, "v": 11, "f": 12, "e": 27, "N": 133, "_": 160, "L": 8232, "P": 8233,
}
let HEX_ESCAPES = #{ "x": 2, "u": 4, "U": 8 }

fn unescape_double(text: String, line: Int) -> Result<String, CodecError> = {
    let chars = str.chars(text)
    let mut out = ""
    let mut i = 0
    let total = len(chars)
    while i < total {
        if chars[i] != "\\" => {
            out = out + chars[i]
            i = i + 1
        } else => {
            let name = if i + 1 < total => chars[i + 1] else => ""
            i = i + 2
            if map_has_key(SIMPLE_ESCAPES, name) => { out = out + map_get(SIMPLE_ESCAPES, name) }
            else if map_has_key(CODE_ESCAPES, name) => { out = out + str.from_char_code(map_get(CODE_ESCAPES, name)) }
            else if map_has_key(HEX_ESCAPES, name) => {
                let digits = map_get(HEX_ESCAPES, name)
                let mut code = hex_escape(chars, i, digits, line)?
                i = i + digits
                // JSON writes a character past U+FFFF as two \u escapes.
                if name == "u" && code >= 55296 && code < 56320 && i + 1 < total && chars[i] == "\\" && chars[i + 1] == "u" => {
                    let low = hex_escape(chars, i + 2, 4, line)?
                    code = 65536 + (code - 55296) * 1024 + (low - 56320)
                    i = i + 6
                }
                out = out + char_of(code, line)?
            }
            else => return yaml_error(line, `unknown escape \\${name}`)
        }
    }
    Ok(out)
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
        } else if ch == "'" && !in_double && (in_single || opens_quote(chars, i)) => {
            in_single = !in_single
            cur = cur + ch
            i = i + 1
        } else if ch == "\"" && !in_single && (in_double || opens_quote(chars, i)) => {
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
        } else if ch == "'" && !in_double && (in_single || opens_quote(chars, i)) => {
            in_single = !in_single
            i = i + 1
        } else if ch == "\"" && !in_single && (in_double || opens_quote(chars, i)) => {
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
        } else if ch == "'" && !in_double && (in_single || opens_quote(chars, i)) => {
            in_single = !in_single
            i = i + 1
        } else if ch == "\"" && !in_single && (in_double || opens_quote(chars, i)) => {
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
    if text == "|" => { folded: false, chomp: "clip" }
    else if text == "|-" => { folded: false, chomp: "strip" }
    else if text == "|+" => { folded: false, chomp: "keep" }
    else if text == ">" => { folded: true, chomp: "clip" }
    else if text == ">-" => { folded: true, chomp: "strip" }
    else if text == ">+" => { folded: true, chomp: "keep" }
    else => ()
}

fn parse_quoted(s: String, line: Int) -> Result<String, CodecError> = {
    if !is_quoted(s) => return yaml_error(line, `expected one quoted string, got ${s}`)
    let inner = str.substring(s, 1, str.length(s) - 1)
    if str.starts_with(s, "\"") => unescape_double(inner, line)
    else => Ok(str.replace(inner, "''", "'"))
}

fn starts_quoted(s: String) -> Bool = str.starts_with(s, "\"") || str.starts_with(s, "'")

fn refuse_unsupported(s: String, line: Int) -> Result<(), CodecError> = {
    let lead = str.substring(s, 0, 1)
    if lead == "&" || lead == "*" => yaml_error(line, `anchors and aliases are not supported: ${s}`)
    else if lead == "!" => yaml_error(line, `tags are not supported: ${s}`)
    else if lead == "@" || lead == "`" || lead == "%" => yaml_error(line, `a plain value cannot start with ${lead}`)
    else if lead == "|" || lead == ">" => yaml_error(line, `unsupported block scalar header ${s}`)
    else if s == "?" || str.starts_with(s, "? ") => yaml_error(line, "explicit keys are not supported")
    else => Ok(())
}

fn parse_key_scalar(raw_key: String, line: Int) -> Result<String, CodecError> = {
    let s = str.trim(raw_key)
    if starts_quoted(s) => return parse_quoted(s, line)
    refuse_unsupported(s, line)?
    Ok(s)
}

// The first of two equal keys would vanish, so the second is an error.
fn put_key(out: Map, key: String, value, line: Int) -> Result<Map, CodecError> =
    if map_has_key(out, key) => yaml_error(line, `duplicate key ${key}`)
    else => Ok(map_set(out, key, value))

fn is_flow(s: String) -> Bool =
    (str.starts_with(s, "[") && str.ends_with(s, "]")) || (str.starts_with(s, "{") && str.ends_with(s, "}"))

fn parse_flow_list(inner: String, line: Int) -> Result<Any, CodecError> = {
    let mut out = []
    for entry in split_flow(inner) { out = out + [parse_scalar(entry, line)?] }
    Ok(out)
}

fn parse_flow_map(inner: String, line: Int) -> Result<Any, CodecError> = {
    let mut out = #{}
    for entry in split_flow(inner) {
        let idx = find_flow_colon(entry)
        let key = parse_key_scalar(if idx < 0 => entry else => str.substring(entry, 0, idx), line)?
        let value = if idx < 0 => () else => parse_scalar(str.substring(entry, idx + 1, str.length(entry)), line)?
        out = put_key(out, key, value, line)?
    }
    Ok(out)
}

fn parse_scalar(raw: String, line: Int) -> Result<Any, CodecError> = {
    let s = str.trim(raw)
    if contains(["", "null", "Null", "NULL", "~"], s) => return Ok(())
    if contains(["true", "True", "TRUE"], s) => return Ok(true)
    if contains(["false", "False", "FALSE"], s) => return Ok(false)
    if starts_quoted(s) => return parse_quoted(s, line)
    if is_flow(s) => {
        let inner = str.trim(str.substring(s, 1, str.length(s) - 1))
        return if str.starts_with(s, "[") => parse_flow_list(inner, line) else => parse_flow_map(inner, line)
    }
    if str.starts_with(s, "[") || str.starts_with(s, "{") =>
        return yaml_error(line, "a flow collection has to open and close on one line, and does not")
    if s == "-" || str.starts_with(s, "- ") => return yaml_error(line, "a sequence inside a sequence item needs its own line, and starts")
    refuse_unsupported(s, line)?
    match str.parse_int(s) {
        Ok(i_val) => return Ok(i_val),
        Err(_) => {},
    }
    if re.is_match("^[-+]?([0-9]+(\\.[0-9]*)?|\\.[0-9]+)([eE][-+]?[0-9]+)?$", s) == Ok(true) => {
        match str.parse_float(s) {
            Ok(f_val) => return Ok(f_val),
            Err(_) => {},
        }
    }
    Ok(s)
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

// Folding turns one line break into a space and keeps the breaks around empty
// lines and around lines indented further than the block.
fn fold_lines(lines: [String]) -> String = {
    let mut out = ""
    let mut blanks = 0
    let mut started = false
    let mut prev_deep = false
    for line in lines {
        if line == "" => { blanks = blanks + 1 }
        else => {
            let deep = str.starts_with(line, " ") || str.starts_with(line, "\t")
            let gap = if !started => str.repeat("\n", blanks)
                else if deep || prev_deep => str.repeat("\n", blanks + 1)
                else if blanks == 0 => " "
                else => str.repeat("\n", blanks)
            out = out + gap + line
            blanks = 0
            started = true
            prev_deep = deep
        }
    }
    out
}

fn read_block_scalar(lines: [String], start: Int, parent_indent: Int, folded: Bool, chomp: String) -> (String, Int) = {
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
    // The text's own last line break leaves one empty string after it.
    if i == len(lines) && len(collected) > 0 && last(collected) == "" => {
        collected = col.slice(collected, 0, len(collected) - 1)
    }
    let mut end = len(collected)
    while end > 0 && collected[end - 1] == "" { end = end - 1 }
    let body = if folded => fold_lines(col.slice(collected, 0, end)) else => join(col.slice(collected, 0, end), "\n")
    let tail = if chomp == "strip" => ""
        else if chomp == "keep" => str.repeat("\n", len(collected) - end + (if end > 0 => 1 else => 0))
        else => if end > 0 => "\n" else => ""
    (body + tail, i)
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
    else if !is_quoted(first_trimmed) && !is_flow(first_trimmed) && find_unquoted_colon(first_trimmed) >= 0 =>
        parse_mapping(lines, i, base_indent)
    else =>
        Ok((parse_scalar(first_trimmed, i + 1)?, i + 1))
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
        } else if !is_quoted(after_dash) && !is_flow(after_dash) && find_unquoted_colon(after_dash) >= 0 => {
            let colon = find_unquoted_colon(after_dash)
            let key = parse_key_scalar(str.substring(after_dash, 0, colon), idx + 1)?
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
                item_map = map_set(item_map, key, parse_scalar(val_text, idx + 1)?)
            }
            let more_idx = next_non_empty(lines, nxt)
            if more_idx < len(lines) => {
                let more_ind = count_indent(strip_comment(lines[more_idx]))
                let more_trimmed = str.trim_start(strip_comment(lines[more_idx]))
                if more_ind > indent && more_trimmed != "..." && find_unquoted_colon(more_trimmed) >= 0 => {
                    let (rest_map, after_rest) = parse_mapping(lines, more_idx, more_ind)?
                    if map_has_key(rest_map, key) => return yaml_error(more_idx + 1, `duplicate key ${key} in the item that continues`)
                    item_map = map_merge(item_map, rest_map)
                    nxt = after_rest
                }
            }
            items = items + [item_map]
            i = nxt
        } else => {
            items = items + [parse_scalar(after_dash, idx + 1)?]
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
        let key = parse_key_scalar(raw_key, idx + 1)?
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
                    out = put_key(out, key, nested, idx + 1)?
                    i = nxt
                } else => {
                    out = put_key(out, key, (), idx + 1)?
                    i = idx + 1
                }
            } else => {
                out = put_key(out, key, (), idx + 1)?
                i = idx + 1
            }
        } else if blk_ind != () => {
            let (blk, nxt) = read_block_scalar(lines, idx + 1, indent, blk_ind.folded, blk_ind.chomp)
            out = put_key(out, key, blk, idx + 1)?
            i = nxt
        } else => {
            out = put_key(out, key, parse_scalar(val_text, idx + 1)?, idx + 1)?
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
    let bad_lead = contains(["-", "?", "*", "&", "!", "%", "@", "`", "|", ">"], first_ch)
    let needs_quote = s == ""
        || lo == "true" || lo == "false" || lo == "null" || s == "~" || s == "..."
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
