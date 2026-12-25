"""To change parts of Anki without touching its files."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any


def before(owner: Any, name: str) -> Callable:
    """Runs the function first, with the same arguments."""

    def wrap(function: Callable) -> Callable:
        original = getattr(owner, name)

        def both(*args: Any, **kwargs: Any) -> Any:
            function(*args, **kwargs)
            return original(*args, **kwargs)

        setattr(owner, name, both)
        return function

    return wrap


def replace(owner: Any, name: str) -> Callable:
    """Puts the function in place of the original, which it gets as its first argument."""

    def wrap(function: Callable) -> Callable:
        original = getattr(owner, name)
        setattr(owner, name, lambda *args, **kwargs: function(original, *args, **kwargs))
        return function

    return wrap
