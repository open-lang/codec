//! Pure olang .env parser, serializer, and coerced env-map decoder.

use lib.error { CodecError, ParseFailed }
use lib.decode { decode_value_coerced }

fn unescape_env_double(text: String) -> String = {
    let chars = str.chars(text)
    let mut out = ""
    let mut i = 0
    let total = len(chars)
    while i < total {
        if chars[i] == "\\" && i + 1 < total => {
            let nxt = chars[i + 1]
            let ch = if nxt == "n" => "\n"
                else if nxt == "t" => "\t"
                else if nxt == "r" => "\r"
                else if nxt == "\"" => "\""
                else if nxt == "\\" => "\\"
                else => nxt
            out = out + ch
            i = i + 2
        } else => {
            out = out + chars[i]
            i = i + 1
        }
    }
    out
}

fn parse_quoted_value(raw_val: String, line_num: Int) -> Result<String, CodecError> = {
    let chars = str.chars(raw_val)
    let total = len(chars)
    let quote = chars[0]
    let mut i = 1
    let mut end_idx = -1
    while i < total {
        let ch = chars[i]
        if quote == "\"" && ch == "\\" && i + 1 < total => {
            i = i + 2
        } else if ch == quote => {
            end_idx = i
            break
        } else => {
            i = i + 1
        }
    }
    if end_idx < 0 => return Err(ParseFailed("dotenv", `unterminated quote on line ${line_num}`))
    let rest = str.trim_start(str.substring(raw_val, end_idx + 1, total))
    if rest != "" && !str.starts_with(rest, "#") => {
        return Err(ParseFailed("dotenv", `unexpected trailing characters after quote on line ${line_num}: ${rest}`))
    }
    let inner = str.substring(raw_val, 1, end_idx)
    if quote == "\"" => Ok(unescape_env_double(inner)) else => Ok(inner)
}

share fn parse_dotenv(text: String) -> Result<Map, CodecError> = {
    let normalized = str.replace(text, "\r\n", "\n")
    let lines = str.split(normalized, "\n")
    let mut out = #{}
    for i in range(0, len(lines)) {
        let trimmed = str.trim(lines[i])
        if trimmed == "" || str.starts_with(trimmed, "#") => {}
        else => {
            let body = if str.starts_with(trimmed, "export ") || str.starts_with(trimmed, "export\t") =>
                str.trim_start(str.substring(trimmed, 7, str.length(trimmed)))
            else => trimmed
            let eq_idx = str.index_of(body, "=")
            if eq_idx == () || eq_idx <= 0 => return Err(ParseFailed("dotenv", `invalid entry on line ${i + 1}: ${trimmed}`))
            let key = str.trim(str.substring(body, 0, eq_idx))
            if key == "" => return Err(ParseFailed("dotenv", `empty key on line ${i + 1}: ${trimmed}`))
            let raw_val = str.trim(str.substring(body, eq_idx + 1, str.length(body)))
            let val = if str.starts_with(raw_val, "\"") || str.starts_with(raw_val, "'") =>
                parse_quoted_value(raw_val, i + 1)?
            else => {
                let hash_idx = str.index_of(raw_val, " #")
                let tab_hash = str.index_of(raw_val, "\t#")
                let cut = if hash_idx != () && tab_hash != () => min(hash_idx, tab_hash)
                    else if hash_idx != () => hash_idx
                    else => tab_hash
                if cut != () => str.trim_end(str.substring(raw_val, 0, cut)) else => raw_val
            }
            out = map_set(out, key, val)
        }
    }
    Ok(out)
}

share fn stringify_dotenv(values: Map) -> String =
    map(map_keys(values), (k) => {
        let v = to_string(map_get(values, k) ?? "")
        let needs_q = v == ""
            || str.contains(v, " ")
            || str.contains(v, "\n")
            || str.contains(v, "\r")
            || str.contains(v, "\t")
            || str.contains(v, "#")
            || str.contains(v, "\"")
            || str.contains(v, "'")
            || str.contains(v, "\\")
        let encoded = if needs_q => {
            let escaped = v
                |> str.replace("\\", "\\\\")
                |> str.replace("\"", "\\\"")
                |> str.replace("\n", "\\n")
                |> str.replace("\r", "\\r")
                |> str.replace("\t", "\\t")
            "\"" + escaped + "\""
        } else => v
        `${k}=${encoded}`
    }) |> join("\n")

share fn decode_env(schema, env_map: Map) -> Result<Any, CodecError> =
    decode_value_coerced(schema, env_map)
