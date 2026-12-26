# IDGAF Gym Trainer — Agent Instructions (`AGENTS.md`)

This repository contains **IDGAF**, a 100% self-contained Flutter/Dart + Android Kotlin weight-training app with on-device Coach AI progression, science-backed warm-ups, body-composition tracking, InBody QR scanning, FitNotes CSV import/export, and an audited Agentic Copy-Paste Bridge.

## Interacting With the App (Agentic Copy-Paste Bridge)
- Read **[docs/AGENT_PROTOCOL.md](docs/AGENT_PROTOCOL.md)** for the complete **42-command** copy-paste JSON protocol specification (reading full snapshots/history/predictions, modifying routines/days/exercises/body metrics/settings, and approving/reverting via the Coach AI Inbox & Audit Log).

## Tech Stack & Engineering Rules
- **No Node.js or npm.** Use Flutter/Dart, Kotlin/Gradle, and Python (for E2E Playwright/Bombadil tests) only.
- Use `import 'package:material_ui/material_ui.dart';` in Flutter UI files (avoid deprecated `package:flutter/material.dart`).
- Keep `AgentController.getToolSchemas()` as the single source of truth for `AgentController.allowedCommands` and `AgentPasteProtocol`.
- Every mutating command pasted through `AgentPasteProtocol` MUST queue for explicit user approval in the Coach AI Inbox (never mutate silently).

## Verification & Release Build Commands
```bash
flutter analyze --no-pub
flutter test
./android/gradlew -p android :app:testDebugUnitTest
flutter build web --release
flutter build apk --release --split-per-abi --tree-shake-icons
```
