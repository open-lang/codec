use index {
    t_int, t_string, t_record,
    versioned_codec, decode_versioned, decode_versioned_json, VersionUnsupported,
}

let V1 = t_record({ v: t_int(), name: t_string() })
let V2 = t_record({ v: t_int(), first_name: t_string(), last_name: t_string() })
let V3 = t_record({ v: t_int(), first_name: t_string(), last_name: t_string(), role: t_string() })

let USER_VC = versioned_codec({
    version_field: "v",
    latest: 3,
    decoders: #{ "1": V1, "2": V2, "3": V3 },
    upcasters: [
        (1, (d) => {
            let parts = str.split(d.name, " ")
            #{ "v": 2, "first_name": parts[0], "last_name": if len(parts) > 1 => parts[1] else => "" }
        }),
        (2, (d) => #{ "v": 3, "first_name": d.first_name, "last_name": d.last_name, "role": "member" }),
    ],
})

test "versioned_codec chains upcasters from v1 to latest" {
    let from_v1 = unwrap(decode_versioned_json(USER_VC, "{\"v\":1,\"name\":\"Ada Lovelace\"}"))
    assert_eq(from_v1.v, 3)
    assert_eq(from_v1.first_name, "Ada")
    assert_eq(from_v1.last_name, "Lovelace")
    assert_eq(from_v1.role, "member")

    let from_v3 = unwrap(decode_versioned(USER_VC, #{ "v": 3, "first_name": "Bob", "last_name": "Smith", "role": "admin" }))
    assert_eq(from_v3.role, "admin")
}

test "versioned_codec rejects future versions with VersionUnsupported" {
    match decode_versioned(USER_VC, #{ "v": 9, "name": "Future" }) {
        Err(VersionUnsupported(got_v, max_v)) => {
            assert_eq(got_v, 9)
            assert_eq(max_v, 3)
        },
        _ => assert_true(false),
    }
}

test "regression: versioned_codec accepts struct returned by upcaster and rejects latest < 1" {
    type LatestDoc = struct { v: Int, name: String }
    let vc_struct = versioned_codec({
        latest: 2,
        decoders: #{ "1": t_record({ v: t_int(), name: t_string() }), "2": t_record({ v: t_int(), name: t_string() }) },
        upcasters: [(1, (d) => LatestDoc { v: 2, name: str.to_upper(d.name) })],
    })
    let out = unwrap(decode_versioned(vc_struct, #{ "v": 1, "name": "ada" }))
    assert_eq(out.name, "ADA")

    let bad_vc = versioned_codec({ latest: 0, decoders: #{}, upcasters: [] })
    match decode_versioned(bad_vc, #{ "v": 1 }) {
        Err(VersionUnsupported(_, max_v)) => assert_eq(max_v, 0),
        _ => assert_true(false),
    }
}
