# Security policy

Report vulnerabilities privately: use the repository's Security tab → Report a vulnerability. Please do not open a public issue.

Scope note: this preview stores no store credentials. From the release that connects to stores, Duostore will store credentials only in the macOS Keychain; any path that writes them elsewhere is in scope.

There is no bug bounty.

## MCP server

- Off by default; when on it listens on `127.0.0.1` only and refuses other `Host` and `Origin` values, so a web page cannot call it.
- Every request needs a bearer token. A token is 32 random bytes, shown once; only its SHA-256 hash is stored, compared in constant time, and the token is never logged or put on the pasteboard unless you press "Copy".
- Revoking, switching a tool off and turning the server off take effect even if saving fails; creating a token or switching something on does not.
- Tools read through the app's repositories and never see store keys. `reply_to_review` is off by default and never sends on live data. Review text is untrusted input and is labelled so in the replies.
- Threat model: a program running as you on this Mac that has a token can use the tools you enabled; one without a token cannot. A malicious program running as you can read the app's files, which hold only hashes. Treat a token like a password and revoke any you no longer use.
