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

.PHONY: check-wheel
check-wheel:
	@set -e; venv=$$(mktemp -d); \
	trap 'chmod -R u+w "$$venv" && rm -rf "$$venv"' EXIT; \
	uv venv "$$venv"; \
	uv pip install --link-mode copy --python "$$venv/bin/python" dist/*.whl; \
	chmod -R a-w "$$venv/lib"; \
	"$$venv/bin/python" tests/check_wheel.py
