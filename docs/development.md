# Testing and releases

## Run the test suite

Use Python 3.12, 3.13, 3.14 or 3.15 and uv. From the repository root, run
`make test` for all Scheme and Python tests. Qt runs offscreen.
To run a single suite, use a command like
`QT_QPA_PLATFORM=offscreen uv run --locked ocotillo tests/test_qt.scm`.

With Chibi-Scheme 0.12 on your path, run `make test-chibi` to exercise the
same state and flow suites without Python or Qt. SRFI 64 writes the logs to
`dist/chibi-tests/`. The compiler diagnostics in `tests/test_syntax.scm` are
specific to Ocotillo and run with `make test`.

Run `make dist` to build a wheel and source distribution for each package
under `dist/core` and `dist/qt`, plus `dist/ocotillo-reactive-scheme.tar.gz`.
`make check-wheel` builds these files and tests them outside the checkout.
It exercises the extracted Scheme sources and the core wheel without
PySide6, then installs the Qt wheel and tests widgets and undo with
read-only libraries.

The repository is a uv workspace. The root project supplies the core.
The `qt/` member depends on that exact version of the core. It belongs
to the root development group so `uv run` can launch demos directly.
Use `uv run --isolated --no-dev ocotillo tests/test_reactive.scm` for a core-only run.

## Regenerate widget constructors

After changing the locked Qt version or the defaults in
[`tools/generate_widgets.py`](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/tools/generate_widgets.py),
run both commands.

```sh
uv run --locked python tools/generate_widgets.py
uv run --locked python tools/generate_widgets.py --check
```

Review the generated section in `qt/src/ocotillo_reactive_qt/scheme/reactive/qt.sld` and the
[widget catalog](widgets.md) together. Applications load the checked-in
Scheme definitions directly. The test suite checks for stale files and
instantiates each documented constructor.

## Preview the documentation

Run `make docs` to build the manual in `web/dist` with strict validation.
Run `make docs-serve` for live preview. After editing Scheme source, run
`make reference` to regenerate the [API reference](api-reference.md).
Put `;;>` comments immediately above definitions. The reference uses the
same Ocotillo version as the project. Run `uv lock --upgrade-package ocotillo-scheme`
to upgrade both, then run `make docs` to verify the manual.

The CI and Pages workflow deploys the manual from `main` after the test
matrix, documentation build and wheel check pass.

## Configure publishing once

Enable GitHub Pages with GitHub Actions as the source and create the GitHub
environment `pypi`. In the [PyPI publishing settings](https://pypi.org/manage/account/publishing/),
register a [pending trusted publisher](https://docs.pypi.org/trusted-publishers/creating-a-project-through-oidc/)
for each project before its first release.

| Field | Value |
| --- | --- |
| Projects | `ocotillo-reactive` and `ocotillo-reactive-qt` |
| Owner | `vidjuheffex` |
| Repository | `ocotillo-reactive` |
| Workflow | `release.yml` |
| Environment | `pypi` |

## Cut a release

Maintain the Unreleased section of the
[changelog](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/CHANGELOG.md).
Start from a clean, up-to-date `main` with passing CI. Preview a patch release
with the following command.

```sh
make release-patch ARGS=--dry-run
```

Use `make release-patch`, `make release-minor` or `make release-major` to
update both project versions, the Qt dependency pin and `uv.lock`, date the changelog entry, commit, tag
and push `main` and the tag together. Use `ARGS=--no-push` to keep the commit
and tag local.

A pushed `vX.Y.Z` tag triggers the release workflow. It verifies the tag,
changelog and packages, runs tests and creates a GitHub Release with the
changelog notes and standalone Scheme archive. Separate trusted publishing
jobs upload the core and then Qt. A failed upload can be retried without
changing the tag.
