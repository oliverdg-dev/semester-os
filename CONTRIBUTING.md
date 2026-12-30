# Contributing

Setup and prerequisites are in [README.md](README.md#getting-started).

## Bootstrap and check

```bash
./tool/bootstrap.sh
```

```bash
./tool/check.sh
```

Run the check before every commit. It must end with `All checks passed.`

## Generated code

Drift code is generated and not committed. Run this after you change the tables:

```bash
./tool/gen.sh
```

A schema change also needs a new version, a migration and a saved snapshot. Follow [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#15-how-to).

## Golden images

Goldens run on macOS only and are not part of the check. On your machine the comparison is exact. CI runs them too and, because GitHub's Mac rasterises slightly differently, accepts up to 0.05% differing pixels there; a failed CI run uploads the differences as the `golden-failures` artifact.

```bash
flutter test --tags golden
```

Refresh them only on purpose, when a visual change is intended. Look at every changed image before you commit it.

```bash
flutter test --tags golden --update-goldens
```

## Device test

> **Warning:** this test replaces the installed SemesterOS on the device and deletes its data. Use a dedicated simulator or emulator, never one with data you want to keep.

```bash
./tool/test_integration.sh <device-id>
```

## Layer rules

- Screens (`presentation/`) never import `data/` or Drift.
- `packages/semester_scheduler` never imports Flutter or Drift.
- Ranges and limits go in `lib/core/config/app_limits.dart`.
- Colours, spacing and type come from `lib/app/theme/`.

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#3-component-diagram), [docs/DESIGN_SYSTEM.md](docs/DESIGN_SYSTEM.md) and [docs/ERRORS.md](docs/ERRORS.md).

## Changes

- Include tests: limits, bad input, time zones and daylight saving where time matters, and both platforms for screens.
- Do not add a dependency without checking its license, publisher and pub.dev score. Record it in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md#4-stack-and-versions).
- The app makes no network calls and needs no paid service.

## Commits

- Small, focused commits.
- Subject in the form `type(area): summary`, for example `fix(ui): room around long button labels`. Common types are `feat`, `fix`, `test` and `docs`.
- No co-author trailers or "generated with" lines.

The project has no open-source license, see [README.md](README.md#license).
