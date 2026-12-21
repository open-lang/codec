use index {
    codec, t_int, t_string, t_bool, t_default, t_list, t_enum,
    describe, decode_value, decode_yaml, decode_env, to_json_schema,
}

@codec
share let SERVER = {
    model: "ServerConfig",
    strict: true,
    fields: {
        host: t_default(t_string({ min: 1 }), "127.0.0.1") |> describe("Bind host"),
        port: t_int({ min: 1, max: 65535 }) |> describe("Listen port"),
        mode: t_enum(["dev", "prod"]),
        debug: t_default(t_bool(), false),
        origins: t_default(t_list(t_string()), []),
    },
}

let yaml_src = "
port: 8080
mode: prod
origins:
  - https://app.example.com
"

let cfg = unwrap(decode_yaml(SERVER, yaml_src))
println(`YAML config: ${cfg.host}:${cfg.port} (${cfg.mode}), origins=${len(cfg.origins)}`)

let env_cfg = unwrap(decode_env(SERVER, #{ "port": "3000", "mode": "dev", "debug": "true" }))
println(`ENV config:  ${env_cfg.host}:${env_cfg.port} (${env_cfg.mode}), debug=${env_cfg.debug}`)

let js = to_json_schema(SERVER)
println(`JSON Schema required: ${join(js.required, ", ")}`)
