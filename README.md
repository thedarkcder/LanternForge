# LanternForge AI Agent Local macOS Build Server

 Built for vibe coders running AI dev teams. Your agents ship code in Docker, hit one local endpoint, and get fast iOS build feedback back. No Jenkins. No Fastlane maze. Just push a build and get a response.

A local-only macOS menu bar app that runs iOS builds on webhook requests and posts results to a callback URL.

## What is implemented

- Menu bar app (`LanternForge`) with:
  - Start/Stop listener
  - Port display + change
  - Working directory display + change
  - Queue depth + clear queue
  - Reveal logs directory
- Embedded HTTP server with:
  - `POST /build` -> validates + enqueues, returns `202` and `build_id`
  - `GET /health` -> `200`
  - `GET /status` -> listener status, active build, queue depth
- Build queue:
  - FIFO queue, max depth configurable (default `20`)
  - Exactly one active build at a time
  - Explicit state machine transitions (`idle` <-> `running`)
- Build execution per request:
  - Per-build workspace under `${working_root}/codex-builds/{build_id}`
  - `git clone --branch ...`
  - Optional commit checkout
  - Optional submodule update
  - `xcodebuild` invocation with request or default config
  - Captured combined stdout/stderr and exit code
- Callback delivery:
  - `POST` to `callback_url`
  - JSON payload with status/timing/log/xcode metadata
  - Optional `X-LanternForge-Callback-Token`
- Retention and artifacts:
  - Log + metadata persistence under `${working_root}`
  - Retention modes: `none`, `time_based`, `count_based`

## Build and run

```bash
swift run LanternForge
```

## Request payload

```json
{
  "repo_url": "https://example.com/org/repo.git",
  "branch": "feature/my-branch",
  "commit_sha": "abc123optional",
  "callback_url": "http://localhost:9000/build-callback",
  "callback_secret": "optional-secret",
  "build": {
    "workspace": "MyApp.xcworkspace",
    "project": null,
    "scheme": "MyApp",
    "configuration": "Debug",
    "sdk": "iphonesimulator",
    "destination": "platform=iOS Simulator,name=iPhone 15",
    "clean_before_build": false,
    "test_after_build": false
  }
}
```

## Status response

```json
{
  "listener": "running",
  "active_build_id": "...",
  "queue_depth": 1
}
```

## Security notes

- Listener defaults to localhost-only (`127.0.0.1`); non-loopback clients are rejected unless LAN mode is enabled in config.
- Inbound requests are validated (URL schemes, branch presence, basic path-safety checks).
- Callback secret is echoed only in callback payload/header and not logged.

## Tests

```bash
swift test
```

Includes unit tests for:

- Queue state machine transitions
- Build request validation
