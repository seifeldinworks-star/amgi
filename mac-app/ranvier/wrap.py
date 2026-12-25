"""The only way to change parts of Anki, without touching its files.

A part that Anki no longer has is an error, so a new version of Anki cannot
quietly leave a change of ours without effect."""

from __future__ import annotations

from collections.abc import Callable
from typing import Any


def put(owner: Any, name: str, part: Any) -> Any:
    """Puts something else in place of a part, and returns the original."""
    if not hasattr(owner, name):
        raise AttributeError(f"Anki has no {owner.__name__}.{name} any more, which Ranvier changes")
    original = getattr(owner, name)
    setattr(owner, name, part)
    return original


def before(owner: Any, name: str) -> Callable:
    """Runs the function first, with the same arguments."""

    def wrap(function: Callable) -> Callable:
        def both(*args: Any, **kwargs: Any) -> Any:
            function(*args, **kwargs)
            return original(*args, **kwargs)

        original = put(owner, name, both)
        return function

    return wrap


def replace(owner: Any, name: str) -> Callable:
    """Puts the function in place of the original, which it gets as its first argument."""

    def wrap(function: Callable) -> Callable:
        original = put(owner, name, lambda *args, **kwargs: function(original, *args, **kwargs))
        return function

    return wrap
