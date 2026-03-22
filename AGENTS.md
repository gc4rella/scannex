# AGENTS.md — Scannex (Smart Scan)

Guidelines for AI coding agents (Claude Code, Codex, etc.) working in this repository.

## Project Overview

**Scannex** (package name `SmartScan`) is a macOS 14+ SwiftUI desktop application built with Swift Package Manager. It:

- Discovers scanners via **ImageCaptureCore**
- Scans from ADF or flatbed
- Previews scanned pages in-app
- Exports scans as **PDF** (one file per job) or **PNG** (one file per page)
- Uploads results directly to a user-selected **Google Drive** folder via OAuth 2.0 + PKCE

## Repository Layout

```
Sources/SmartScanApp/   # All production Swift source files
Tests/                  # XCTest-based unit tests
Package.swift           # SPM manifest (Swift tools version 6.1, macOS 14+)
Makefile                # Convenience build/test targets
```

## Key Source Files

| File | Responsibility |
|------|----------------|
| `SmartScanApp.swift` | App entry point, `@main`, bootstraps `AppViewModel` |
| `ScannerCapabilityModels.swift` | Domain models for scanner capabilities |
| `PKCE.swift` | PKCE code-verifier/challenge generation |
| `LoopbackRedirectServer.swift` | Local HTTP server for OAuth redirect |
| `KeychainTokenStore.swift` | Persist OAuth tokens in macOS Keychain |
| `GoogleDriveAuthService.swift` | OAuth 2.0 sign-in, token refresh, sign-out |
| `GoogleDriveFolderService.swift` | List/create Google Drive folders |
| `GoogleDriveUploadService.swift` | Multipart upload to Google Drive |
| `ExportService.swift` | PDF and PNG export from scanned images |

## Build & Test

```bash
# Build
env SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache" \
swift build --disable-sandbox --scratch-path "$PWD/.build/scratch"

# Test
env SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache" \
swift test --disable-sandbox --scratch-path "$PWD/.build/scratch"
```

Or use `make build` / `make test` via the Makefile.

## Coding Conventions

- **Swift 6 strict concurrency** is in effect. All `@MainActor` isolation must be respected; avoid introducing data races.
- Follow existing naming patterns: `Service` suffix for service types, `Protocol`/`Providing` suffix for protocols.
- Do not add third-party dependencies — the project intentionally uses only Apple frameworks.
- Keep Google OAuth client ID out of source code; it is injected via the `SMART_SCAN_GOOGLE_CLIENT_ID` environment variable at runtime.
- PDF export produces one file per scan job; PNG export produces one file per page. Preserve this invariant.
- Temporary local files are cleaned up after successful upload. Do not leave orphaned files.

## Out of Scope (v1)

The following are intentionally **not** implemented and should not be added without a new spec:

- OCR / text recognition
- Page editing (rotation, reorder, crop)
- Multiple Google accounts

## Pull Request Checklist

- [ ] `swift build` succeeds with no warnings
- [ ] `swift test` passes
- [ ] No secrets or credentials committed
- [ ] New public types have doc comments
- [ ] Changes respect Swift 6 concurrency rules
