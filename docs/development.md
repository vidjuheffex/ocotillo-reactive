# Testing and releases

## Run the test suite

Use Python 3.12, 3.13 or 3.14 and uv. From the repository root, run
`make test` for all Scheme and Python tests. Qt runs offscreen.
To run a single suite, use a command like
`QT_QPA_PLATFORM=offscreen uv run --locked ocotillo tests/test_qt.scm`.

CI also builds the source distribution and wheel with `uv build`. It installs
the wheel in a separate environment, makes its libraries read-only and runs
`tests/check_wheel.py` with that environment's Python. This checks library
discovery and Qt bindings outside the checkout.

## Regenerate widget constructors

After changing the locked Qt version or the defaults in
[`tools/generate_widgets.py`](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/tools/generate_widgets.py),
run both commands.

```sh
uv run --locked python tools/generate_widgets.py
uv run --locked python tools/generate_widgets.py --check
```

Review the generated section in `scheme/reactive/qt.sld` and the
[widget catalog](widgets.md) together. Applications load the checked-in
Scheme definitions directly. The test suite checks for stale files and
instantiates each documented constructor.

## Preview the documentation

Run `make docs` to build the manual in `web/dist` with strict validation.
For live preview, run `uvx --from mkdocs==1.6.1 mkdocs serve`.
The CI and Pages workflow deploys the manual from `main` after the test
matrix, documentation build and wheel check pass.

## Configure publishing once

Enable GitHub Pages with GitHub Actions as the source and create the GitHub
environment `pypi`. In the [PyPI publishing settings](https://pypi.org/manage/account/publishing/),
register a [pending trusted publisher](https://docs.pypi.org/trusted-publishers/creating-a-project-through-oidc/)
for the first release.

| Field | Value |
| --- | --- |
| Project | `ocotillo-reactive` |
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
update `pyproject.toml` and `uv.lock`, date the changelog entry, commit, tag
and push `main` and the tag together. Use `ARGS=--no-push` to keep the commit
and tag local. The first release alone uses `make release-initial` to tag
the version already in `pyproject.toml`.

A pushed `vX.Y.Z` tag triggers the release workflow. It verifies the tag,
changelog and built wheel, runs tests, creates a GitHub Release with the
changelog notes and publishes the distributions to PyPI using trusted publishing.
