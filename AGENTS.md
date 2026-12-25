# IDGAF Gym Trainer — Agent Instructions (`AGENTS.md`)

This repository contains **IDGAF**, a 100% self-contained Flutter/Dart + Android Kotlin weight-training app with on-device Coach AI progression, science-backed warm-ups, body-composition tracking, InBody QR scanning, FitNotes CSV import/export, and an audited deep-link agent interface.

## Interacting With the App (Deeplink MCP)
- Read **[docs/DEEPLINK_MCP.md](docs/DEEPLINK_MCP.md)** for the complete **26-command** `idgaf://agent/<command>` deep-link & Android Intent MCP specification (reading state/history/predictions, modifying routines & settings, proposing/applying safety-bounded adjustments, and reverting via the Audit Log).

## Tech Stack & Engineering Rules
- **No Node.js or npm.** Use Flutter/Dart, Kotlin/Gradle, and Python (for E2E Playwright/Bombadil tests) only.
- Use `import 'package:material_ui/material_ui.dart';` in Flutter UI files (avoid deprecated `package:flutter/material.dart`).
- Keep `AgentController.getToolSchemas()`, `AgentDeepLinkParser.allowedCommands`, and `android/app/src/main/kotlin/com/ironiq/ironiq_gym_app/AgentIntentValidator.kt` (`allowedCommands`) 100% synchronized whenever adding or updating agent commands.
- Maintain strict `idgaf://` scheme enforcement (no legacy schemes).

## Verification & Release Build Commands
```bash
flutter analyze --no-pub
flutter test
./android/gradlew -p android :app:testDebugUnitTest
flutter build web --release
flutter build apk --release --split-per-abi --tree-shake-icons
```
