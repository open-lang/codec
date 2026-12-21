use index {
    t_int, t_float, t_string, t_bool, t_list, t_record,
    decode_json, encode_json, parse_yaml, stringify_yaml, parse_dotenv, stringify_dotenv,
}

fn next_rand(seed: Int) -> Int =
    (seed * 1103515245 + 12345) % 2147483648

test "fuzz JSON, YAML, and dotenv round-trips stay consistent" {
    let rec_schema = t_record({
        name: t_string({ min: 1 }),
        count: t_int({ min: 0, max: 10000 }),
        score: t_float({ min: 0.0, max: 1000.0 }),
        enabled: t_bool(),
        tags: t_list(t_string()),
    })
    let mut seed = 101
    for i in range(0, 40) {
        seed = next_rand(seed)
        let sample = #{
            "name": `svc_${i}_${seed % 99}`,
            "count": seed % 10000,
            "score": to_float(seed % 500) + 0.5,
            "enabled": seed % 2 == 0,
            "tags": [`t${i % 5}`, `g${seed % 7}`],
        }
        let j = unwrap(encode_json(rec_schema, sample))
        let dj = unwrap(decode_json(rec_schema, j))
        assert_eq(dj.count, sample.count)
        assert_eq(dj.enabled, sample.enabled)

        let y = stringify_yaml(sample)
        let dy = unwrap(parse_yaml(y))
        assert_eq(dy.name, sample.name)
        assert_eq(dy.count, sample.count)
        assert_eq(dy.tags, sample.tags)

        let e = stringify_dotenv(#{ "NAME": sample.name, "VAL": `v ${i}` })
        let de = unwrap(parse_dotenv(e))
        assert_eq(de.NAME, sample.name)
        assert_eq(de.VAL, `v ${i}`)
    }
}
