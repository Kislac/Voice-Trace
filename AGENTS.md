# Project Instructions

## Language

- Write all source code, identifiers, and code comments in English.
- Project documentation may be written in Hungarian. Mark Hungarian Markdown filenames with the `.hu.md` suffix, for example `requirements.hu.md`.
- Keep each document in one language. When an English version is added, use a separate English filename without the `.hu` suffix.

## Requirements and Decisions

- Treat `requirements/requirements-v0.7.hu.md` as the current requirements baseline.
- Do not turn proposals or open questions in the requirements into approved decisions. Ask for clarification when an unresolved decision is necessary to proceed.
- Do not introduce a mandatory Voice Archive server or backend. The initial project direction is serverless.
- Preserve original recordings. Transcription failures or reprocessing must not overwrite or endanger them.
- Keep speech-to-text integrations provider- and model-independent; declare engine capabilities rather than assuming every engine supports every feature.
- Never commit recordings, personal data, API keys, or access tokens.
- Do not create a development schedule unless explicitly requested.

## UI Theming

- Support light and dark themes across the user interface, and keep the theme system extensible for additional themes.
- For new or changed UI elements and their states, use centrally defined semantic theme colors instead of hardcoded colors in components. Add missing semantic colors to the shared theme rather than embedding fixed values.
- Check that text, controls, and status indicators remain readable and distinguishable in both light and dark themes.

## Development Environment Documentation

- Document the development environment needed to build, test, and run the project so another developer can reproduce it on a separate machine.
- Record required tools, tested versions, platform-specific prerequisites, installation/configuration steps, and validation commands.
- Clearly distinguish required tools from optional tools for other target platforms.
- Update the relevant setup documentation whenever toolchain requirements or verified baseline versions change.