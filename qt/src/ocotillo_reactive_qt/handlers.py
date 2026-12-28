"""Choose the experimental signal driver only within an opted-in view."""

from contextvars import ContextVar

_driver = ContextVar("reactive_signal_driver", default=None)


def Handler(owner, batch):
    factory = _driver.get()
    if factory is None:
        from ._legacy_handlers import Handler as factory
    return factory(owner, batch)


def wait(future, subscribe, retrieve, *options):
    if _driver.get() is not None:
        # Compiled handlers intercept the Scheme binding before reaching
        # this synchronous fallback. Reject an unadapted stack explicitly.
        def unsupported():
            raise RuntimeError("pending Qt await requires a compiled signal body")
        return retrieve(future, 0, unsupported)
    from ._legacy_handlers import wait as legacy_wait
    return legacy_wait(future, subscribe, retrieve, *options)
