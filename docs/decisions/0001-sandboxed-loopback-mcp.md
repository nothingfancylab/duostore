# 0001: Sandboxed loopback MCP

- Status: Accepted
- Date: 2026-12-03

## Context

Duostore is a sandboxed macOS app. It exposes a local MCP server so AI clients can read the
dashboard's metrics. Two things had to be true before building on that design:

1. A sandboxed app can serve MCP over HTTP on `127.0.0.1`, and unsandboxed clients (curl,
   Claude Code) can reach it.
2. A sandboxed stdio bridge binary inside the app bundle can be launched by an outside process
   and can reach that server. Stdio-only clients such as Claude desktop need this bridge.

A throwaway spike answered both. The spike code was not committed. Only this record was.

## What was tested

Environment: macOS 27.2, Xcode 27.2, Swift 6.4.2, MCP Swift SDK 0.12.1, Hummingbird 2.29.0,
Claude Code 2.1.335.

- **Spike app.** A SwiftPM executable wrapped by hand into `Spike.app`, with bundle ID
  `app.duostore.spike`. Entitlements: `com.apple.security.app-sandbox`,
  `com.apple.security.network.server` and `com.apple.security.network.client`.
  - It hosts the SDK's `StatelessHTTPServerTransport` on `127.0.0.1:8765` at path `/mcp`,
    with one tool, `ping`, which returns `"pong"`.
  - Requests without `Authorization: Bearer spike-token` get HTTP 401 before they reach the
    SDK.
  - It was launched with `open Spike.app`.
- **HTTP host.** Hummingbird 2 was tried first and worked, so no `NWListener` adapter was
  written.
- **Stdio bridge.** A command-line tool at `Spike.app/Contents/MacOS/spike-bridge`.
  - It reads one JSON-RPC message per stdin line and POSTs each one to the server. The bearer
    token comes from `DUOSTORE_MCP_TOKEN`. It writes response bodies to stdout and skips the
    202 replies to notifications.
  - It is signed with `app-sandbox` and `network.client` only.
  - An Info.plist with bundle ID `app.duostore.spike.bridge` is embedded through the linker
    (`-sectcreate __TEXT __info_plist`).
- **Signing.** Both binaries were ad-hoc signed (`codesign -s -`) with hardened runtime and
  their entitlements. The bridge was signed first, then the app, without `--deep`. An Apple
  Development identity was not needed, because ad-hoc signing enforced the sandbox (see the
  evidence below).

## Result

- **Sandbox is active: works.**
  - `codesign -d --entitlements -` lists `app-sandbox`, `network.server` and `network.client`
    for the app, and `app-sandbox` and `network.client` for the bridge.
  - `sandbox_check(pid, NULL, 0)` returns `1` for the running app, against `0` for an
    unsandboxed shell process.
  - Inside the app, `NSHomeDirectory()` is `~/Library/Containers/app.duostore.spike/Data`.
  - Inside the bridge, it is `~/Library/Containers/app.duostore.spike.bridge/Data`.
  - Both container directories were created.
- **Loopback from an unsandboxed process (curl `initialize`): works.** HTTP 200 with
  `{"id":1,"jsonrpc":"2.0","result":{"capabilities":{"tools":{"listChanged":false}},"protocolVersion":"2025-06-18","serverInfo":{"name":"duostore-spike","version":"0.0.1"}}}`.
  A curl `tools/call ping` returned `"pong"`.
- **No or wrong bearer token gives 401: works.** curl got HTTP 401 for both.
- **Bound to loopback only: works.** `lsof -nP -iTCP:8765 -sTCP:LISTEN` shows
  `TCP 127.0.0.1:8765 (LISTEN)`, not `*:8765`. A connection to the machine's LAN address on
  that port did not succeed (curl timed out).
- **DNS-rebinding guard: works, after an adapter fix.** A request with `Host: evil.example:8765`
  got HTTP 421 with "Misdirected Request: Host header not allowed".
  - With the `Host` forwarding line removed from the adapter, the same request got HTTP 200 and
    `pong`.
  - The header names that reached the SDK were `accept`, `authorization`, `content-length`,
    `content-type` and `user-agent`. There was no `host`.
- **Claude Code over HTTP: works.** The command was
  `claude -p "Call the ping tool and print its result" --mcp-config <file> --strict-mcp-config --allowedTools "mcp__spike__ping"`,
  with a scratch config that sets `"type":"http"`, the URL and the bearer header.
  - The answer was `` `pong` ``.
  - The stream-json transcript shows the server `connected` and a real `mcp__spike__ping` tool
    call, which returned `pong`.
- **Stdio bridge launched from a plain shell: works.** An `initialize`,
  `notifications/initialized` and `tools/call ping` were piped into the bridge.
  - Both responses appeared on stdout, the `initialize` result and then
    `{"content":[{"text":"pong","type":"text"}],"isError":false}`, and the bridge exited 0.
  - With no token, it exits 2 with "DUOSTORE_MCP_TOKEN is not set".
  - With a wrong token, it logs "HTTP 401".
  - The sandbox did not deny anything: the bridge started and connected.
- **Extra check, Claude Code launching the bundled bridge as a stdio server: works.** The
  config used `"type":"stdio"`, the bridge path as `command`, and `DUOSTORE_MCP_TOKEN` in
  `env`.
  - Claude Code started the sandboxed bridge itself, called `mcp__spike__ping` and got `pong`.
  - This is the closest test to how Claude desktop would use it.

## Consequences

- The design stands: the sandboxed app serves MCP over HTTP on `127.0.0.1`. Neither spec
  fallback is needed.
  - The loopback check works, so there is no need to return to the owner.
  - The bridge check works, so the bundled `duostore-mcp` stdio bridge target stays.
- **Entitlements.**
  - The app needs `app-sandbox`, `network.server` and `network.client`.
  - The bridge needs `app-sandbox` and `network.client`, plus an embedded Info.plist with its
    own bundle ID. The bridge gets its own container.
  - Do not give the bridge `com.apple.security.inherit`. It is launched by outside clients,
    not by the app, and `inherit` expects a sandboxed parent. The spike did not test `inherit`.
  - Sign nested binaries first, then the app, without `--deep`. This order worked. Combining
    `--deep` with `--entitlements` was not tried, but it is expected to put the app's
    entitlements on the bridge.
- **Use one `Server` per request with `StatelessHTTPServerTransport`.**
  - The SDK's `Server` rejects a second `initialize` with "Server is already initialized". This
    was read in the SDK source, not observed.
  - So one long-lived `Server` cannot serve several stateless clients. The spike created a fresh
    `Server` and transport for each HTTP request.
  - This works because the default `Server.Configuration` is non-strict, so `tools/call` runs
    without a prior `initialize` on that instance.
- **The adapter must forward `Host`.**
  - On HTTP/1, Hummingbird 2 (through swift-http-types) moves `Host` into
    `request.head.authority`. It does not stay in `request.headers`. This was observed.
  - The SDK's `OriginValidator` accepts a request that has no `Host`.
  - So a plain header copy silently turns off the DNS-rebinding guard. The A/B test above
    showed this. The adapter must set `Host` from `head.authority`.
  - `HTTPField` needs an explicit `swift-http-types` dependency and `import HTTPTypes`. Only
    `HTTPFields` is re-exported by Hummingbird.
- **Hummingbird 2 is the host.**
  - The adapter between Hummingbird `Request`/`Response` and the SDK's
    `HTTPRequest`/`HTTPResponse` is about 35 lines. The whole spike server is under 90 lines.
  - Cost: Hummingbird plus the SDK resolve to about 25 packages, and the first release build
    took several minutes.
  - A `Network.framework` `NWListener` adapter was not tried. It stays an option if the
    dependency weight matters later.
- Bearer-token checking belongs in the adapter, before the SDK is called. Later work should use
  a random per-install token rather than a fixed string.
- Ad-hoc signing is enough for local development and tests of sandbox behaviour. Distribution
  still needs real signing and notarization.

## Not tested

- **App Review acceptance.** It is unknown whether App Review accepts a sandboxed app that
  listens on loopback and ships a sandboxed helper tool in `Contents/MacOS`.
- **A real Claude desktop launch.** The owner can try this by hand.
  - The path below is where the shipped bridge will live. For the spike build, point `command`
    at `Spike.app/Contents/MacOS/spike-bridge` and use the token `spike-token`.
  - The app must be running so the bridge has a server to reach.
  - Add this to the `mcpServers` object of the Claude desktop config:

  ```json
  "duostore": {
    "command": "/Applications/Duostore.app/Contents/MacOS/duostore-mcp",
    "env": { "DUOSTORE_MCP_TOKEN": "<token>" }
  }
  ```
- Signing with an Apple Development or Developer ID identity. Only ad-hoc signing was used.
- HTTP/2, TLS, SSE streaming and server-initiated messages. The stateless transport drops
  server-initiated messages.
