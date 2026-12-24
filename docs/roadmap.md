# Roadmap

codec checks data that comes from outside an olang program. The current version is 0.1.1, and the [changelog](../CHANGELOG.md) says what it has.

## Releases

| Release | Theme | Needs olang | Done when |
|---|---|---|---|
| 0.2, 31 January 2027 | Encoding is the reverse of decoding | 1.2.0 | what a shape decodes, it can write back |

## 0.2

| Item | Evidence | Done when |
|---|---|---|
| Encode the values inside a plain `t_union` | renamed keys and bytes under a union are written as they are | the branch that accepts the value encodes it | <!-- CODEC-2 -->
| A way back for `transform` | encoding sends the changed value | a transform can name its reverse, and one without a reverse is documented | <!-- CODEC-3 -->
| Edit YAML and keep its comments | `stringify_yaml` writes a new document | one key of a YAML text can be set with the other lines left as they were | <!-- CODEC-4 -->
