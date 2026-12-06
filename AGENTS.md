# Project Instructions

## Language

- Write all source code, identifiers, and code comments in English.
- Project documentation may be written in Hungarian. Mark Hungarian Markdown filenames with the `.hu.md` suffix, for example `requirements.hu.md`.
- Keep each document in one language. When an English version is added, use a separate English filename without the `.hu` suffix.

## Requirements and Decisions

- Treat `requirements/requirements-v0.7.hu.md` as the current requirements baseline.
- Do not turn proposals or open questions in the requirements into approved decisions. Ask for clarification when an unresolved decision is necessary to proceed.
- Do not introduce a mandatory Voice Trace server or backend. The initial project direction is serverless.
- Preserve original recordings. Transcription failures or reprocessing must not overwrite or endanger them.
- Keep speech-to-text integrations provider- and model-independent; declare engine capabilities rather than assuming every engine supports every feature.
- Never commit recordings, personal data, API keys, or access tokens.
- Do not create a development schedule unless explicitly requested.
- In all project documentation, use `VAR (Voice Activated Recording)` for voice-activated recording. `VAC` is an earlier typo; do not use it as the feature name. Keep the distinction between recording and dictation explicit.

## Platform Scope and Architecture

- Windows desktop is the only platform currently under active development. Treat Android, iOS, Linux, macOS, and web as not started until the project explicitly begins work on them.
- Do not add platform-specific app code, generated scaffolding, configuration, or duplicate assets for platforms that have not started. Existing Flutter template folders do not mean those platforms are active.
- Use the approved reusable branding in `apps/desktop/assets/branding`. When another platform is officially started, use its existing `app-icons/<platform>` assets and shared brand sources rather than creating replacement artwork or duplicate copies.
- Implement current Windows features so shared domain and application behavior remains platform-independent. Keep operating-system-specific behavior behind platform adapters or capability contracts, and avoid Windows APIs or assumptions in shared packages.
- Before adding a cross-platform abstraction, base it on a current Windows need and keep it extensible for the other planned platforms; do not generate speculative implementations for platforms that have not started.

## UI Theming

- Support light and dark themes across the user interface, and keep the theme system extensible for additional themes.
- For new or changed UI elements and their states, use centrally defined semantic theme colors instead of hardcoded colors in components. Add missing semantic colors to the shared theme rather than embedding fixed values.
- Check that text, controls, and status indicators remain readable and distinguishable in both light and dark themes.

## UI Localization

- Use English as the default UI language, support Hungarian translations alongside it, and keep additional languages easy to add through translation files without rewriting UI components.
- For new or changed user-facing application text, including labels, errors, and accessibility text, use localization resources instead of hardcoded strings in UI elements. Keep non-user-facing identifiers and source code in English.
- Use localization-aware placeholders, plural forms, and date, time, and number formatting where applicable. Keep the UI language independent of recording and speech-to-text languages.

## Development Environment Documentation

- Document the development environment needed to build, test, and run the project so another developer can reproduce it on a separate machine.
- Record required tools, tested versions, platform-specific prerequisites, installation/configuration steps, and validation commands.
- Clearly distinguish required tools from optional tools for other target platforms.
- Update the relevant setup documentation whenever toolchain requirements or verified baseline versions change.