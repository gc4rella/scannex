# Smart Scan

<p align="center">
  <img src="Assets/logo.svg" alt="Scannex logo" width="120"/>
</p>

Smart Scan is a macOS SwiftUI desktop app that discovers Image Capture scanners, scans from ADF or flatbed, previews pages, exports to PDF or PNG, and uploads directly into a selected Google Drive folder.

## Requirements

- macOS 14 or later
- A scanner exposed through macOS Image Capture
- A Google OAuth desktop client ID with Drive API enabled

## Google Drive Setup

Set a desktop OAuth client ID before launching the app:

```bash
export SMART_SCAN_GOOGLE_CLIENT_ID="your-google-oauth-client-id.apps.googleusercontent.com"
```

The app uses OAuth 2.0 with PKCE and stores the resulting tokens in the macOS Keychain.

## Build

```bash
env SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache" \
swift build --disable-sandbox --scratch-path "$PWD/.build/scratch"
```

## Test

```bash
env SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-module-cache" \
swift test --disable-sandbox --scratch-path "$PWD/.build/scratch"
```

## Notes

- PDF export produces one file per scan job.
- PNG export produces one file per page.
- The app keeps only temporary local working files and cleans exported files after successful upload.
- OCR, page editing, and multiple Google accounts are intentionally out of scope for v1.

## License

Smart Scan is available under the [MIT License](LICENSE).
