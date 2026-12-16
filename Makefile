.PHONY: test docs

test: export QT_QPA_PLATFORM = offscreen
test:
	@set -e; for suite in tests/test_*.scm; do uv run --locked ocotillo "$$suite"; done
	uv run --locked python -m unittest discover -s tests -p 'test_*.py'

docs:
	uvx --from mkdocs==1.6.1 mkdocs build --strict

.PHONY: release-initial release-patch release-minor release-major
release-initial release-patch release-minor release-major:
	uv run --locked python tools/release_reactive.py --$(@:release-%=%) $(ARGS)

.PHONY: dist check-wheel
dist:
	uv build --package ocotillo-reactive --out-dir "$(CURDIR)/dist/core"
	uv build --package ocotillo-reactive-qt --out-dir "$(CURDIR)/dist/qt"
	uv run --locked python tools/scheme_archive.py

check-wheel: dist
	uv run --locked python tests/check_distributions.py
