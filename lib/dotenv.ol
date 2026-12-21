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

share fn parse_dotenv(text: String) -> Result<Map, CodecError> = {
    let normalized = str.replace(text, "\r\n", "\n")
    let lines = str.split(normalized, "\n")
    let mut out = #{}
    for i in range(0, len(lines)) {
        let trimmed = str.trim(lines[i])
        if trimmed == "" || str.starts_with(trimmed, "#") => {}
        else => {
            let body = if str.starts_with(trimmed, "export ") =>
                str.trim_start(str.substring(trimmed, 7, str.length(trimmed)))
            else => trimmed
            let eq_idx = str.index_of(body, "=")
            if eq_idx == () || eq_idx <= 0 => return Err(ParseFailed("dotenv", `invalid entry on line ${i + 1}: ${trimmed}`))
            let key = str.trim(str.substring(body, 0, eq_idx))
            let raw_val = str.trim(str.substring(body, eq_idx + 1, str.length(body)))
            let val = if str.length(raw_val) >= 2 && str.starts_with(raw_val, "\"") && str.ends_with(raw_val, "\"") =>
                unescape_env_double(str.substring(raw_val, 1, str.length(raw_val) - 1))
            else if str.length(raw_val) >= 2 && str.starts_with(raw_val, "'") && str.ends_with(raw_val, "'") =>
                str.substring(raw_val, 1, str.length(raw_val) - 1)
            else => {
                let hash_idx = str.index_of(raw_val, " #")
                if hash_idx != () => str.trim_end(str.substring(raw_val, 0, hash_idx)) else => raw_val
            }
            out = map_set(out, key, val)
        }
    }
    Ok(out)
}

share fn stringify_dotenv(values: Map) -> String =
    map(map_keys(values), (k) => {
        let v = to_string(map_get(values, k) ?? "")
        let needs_q = str.contains(v, " ") || str.contains(v, "\n") || str.contains(v, "#") || str.contains(v, "\"")
        let encoded = if needs_q =>
            "\"" + str.replace(str.replace(str.replace(v, "\\", "\\\\"), "\"", "\\\""), "\n", "\\n") + "\""
        else => v
        `${k}=${encoded}`
    }) |> join("\n")

share fn decode_env(schema, env_map: Map) -> Result<Any, CodecError> =
    decode_value_coerced(schema, env_map)
