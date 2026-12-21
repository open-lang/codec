//! codec: shapes for data from outside a program, with decoding, encoding, JSON
//! Schema, YAML, `.env` and versions.

use lib.macro
share use lib.macro { codec, json_codec }

share use lib.error {
    CodecIssue, CodecError, Issues, ParseFailed, VersionUnsupported,
    issue, format_issue, format_codec_error, issues_of,
}
share use lib.types {
    KeyCase, StringFormat, Refinement,
    t_int, t_float, t_string, t_bool, t_bytes, t_any, t_literal, t_enum,
    t_optional, t_default, t_list, t_map, t_tuple, t_record, t_union, t_tagged_union,
    describe, refine, transform, coerce_string, rename_keys,
}
share use lib.decode {
    decode_value, decode_value_coerced, encode_value,
    decode_json, encode_json, decode_toml, encode_toml,
}
share use lib.json_schema { to_json_schema }
share use lib.versioned { VersionedCodec, versioned_codec, decode_versioned, decode_versioned_json }
share use lib.yaml { parse_yaml, stringify_yaml, decode_yaml, encode_yaml }
share use lib.dotenv { parse_dotenv, stringify_dotenv, decode_env }
