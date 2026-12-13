# Chime

A minimal macOS menu bar app that monitors unread Chatwork rooms every minute and opens them in your browser.

## Features

- Lives in the menu bar only (`LSUIElement`), showing unread counts and a mention indicator (`!`) when you have `To` mentions.
- Lists unread rooms sorted by mentions first, then most recently updated.
- Clicking a room opens it directly in your default web browser and closes the popover.
- Refreshes automatically on launch, every 60 seconds, and on wake from sleep.
- Stores your Chatwork API token in the macOS Keychain and validates it via `GET /v2/me`.
- Supports switching the menu bar badge between total unread messages (default) and unread room count, plus Open at Login.

## Build & Install

```sh
./build.sh --install
open ~/Applications/Chime.app
```

Requires macOS 26 or later and Swift 6.2.
