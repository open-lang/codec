//! Closed CodecError enum and path-accurate validation issue helpers.

share type CodecIssue = {
    path: String,
    code: String,
    expected: String,
    got: String,
    message: String,
}

share type CodecError = enum {
    Issues([CodecIssue]),
    ParseFailed(String, String),
    VersionUnsupported(Int, Int),
}

share fn issue(path: String, code: String, expected: String, got: String, message: String) -> CodecIssue =
    { path: path, code: code, expected: expected, got: got, message: message }

share fn format_issue(item: CodecIssue) -> String =
    if item.path == "" => item.message else => `${item.path}: ${item.message}`

share fn format_codec_error(error: CodecError) -> String = match error {
    Issues(items) => join(map(items, format_issue), "; "),
    ParseFailed(format_name, detail) => `${format_name} parse error: ${detail}`,
    VersionUnsupported(got_ver, max_ver) => `unsupported schema version ${got_ver} (latest is ${max_ver})`,
}

share fn issues_of(error: CodecError) -> [CodecIssue] = match error {
    Issues(items) => items,
    ParseFailed(_, _) => [],
    VersionUnsupported(_, _) => [],
}
