//! Versioned schema evolution with chained upcasters.

use lib.error { CodecError, ParseFailed, VersionUnsupported, Issues, issue }
use lib.decode { decode_value }

share type VersionedCodec = {
    version_field: String,
    latest: Int,
    decoders: Map,
    upcasters: Map,
}

fn as_map(value) -> Map | () = {
    let ty = typeof(value)
    if ty == "Map" => value
    else if ty == "Object" || ty == "JsonObject" => fold(map_keys(value), #{}, (acc, k) => map_set(acc, k, map_get(value, k)))
    else => ()
}

share fn versioned_codec(opts) -> VersionedCodec = {
    let mut up_map = #{}
    for pair in opts.upcasters ?? [] {
        up_map = map_set(up_map, to_string(pair[0]), pair[1])
    }
    {
        version_field: opts.version_field ?? "v",
        latest: opts.latest,
        decoders: as_map(opts.decoders) ?? #{},
        upcasters: up_map,
    }
}

share fn decode_versioned(vc: VersionedCodec, raw) -> Result<Any, CodecError> = {
    let obj = as_map(raw)
    if obj == () => {
        return Err(Issues([issue("", "type", "Object", typeof(raw), `expected Object/Map, got ${typeof(raw)}`)]))
    }
    let raw_ver = map_get(obj, vc.version_field)
    let ver = if raw_ver == () => 1
        else if typeof(raw_ver) == "Int" => raw_ver
        else => return Err(Issues([issue(vc.version_field, "type", "Int", typeof(raw_ver), `expected integer version, got ${typeof(raw_ver)}`)]))

    if ver > vc.latest => return Err(VersionUnsupported(ver, vc.latest))
    if ver < 1 => return Err(VersionUnsupported(ver, vc.latest))

    let dec = map_get(vc.decoders, to_string(ver))
    if dec == () => return Err(VersionUnsupported(ver, vc.latest))

    let mut value = decode_value(dec, obj)?
    let mut cur_ver = ver
    while cur_ver < vc.latest {
        let up = map_get(vc.upcasters, to_string(cur_ver))
        if up == () => return Err(VersionUnsupported(cur_ver, vc.latest))
        value = up(value)
        cur_ver = cur_ver + 1
    }
    let latest_dec = map_get(vc.decoders, to_string(vc.latest))
    if latest_dec != () && ver != vc.latest => decode_value(latest_dec, value)
    else => Ok(value)
}

share fn decode_versioned_json(vc: VersionedCodec, text: String) -> Result<Any, CodecError> = {
    let parsed = match json.parse(text) {
        Ok(v) => v,
        Err(err) => return Err(ParseFailed("JSON", err)),
    }
    decode_versioned(vc, parsed)
}
