"""The colors and shapes of the phone app, from the same theme file."""

from __future__ import annotations

import json
from functools import cache
from pathlib import Path
from typing import Any

HERE = Path(__file__).parent
MODES = ("light", "dark")
# The round letters of the phone. A page cannot ask for them by name, so the
# font file of the Mac itself is handed to it.
FONT_FILE = Path("/System/Library/Fonts/SFNSRounded.ttf")
FONT_REQUEST = "ranvierFont"
FONT = '"Ranvier Rounded", -apple-system, BlinkMacSystemFont, sans-serif'


@cache
def theme() -> dict[str, Any]:
    return json.loads((HERE / "data" / "Playful.json").read_text(encoding="utf-8"))


@cache
def icon(name: str) -> str:
    return (HERE / "data" / "icons" / f"{name}.svg").read_text(encoding="utf-8")


def deck_color(index: int) -> str:
    colors = theme()["light"]["deckColors"]
    return colors[index % len(colors)]


def anki_colors(mode: str) -> dict[str, str]:
    """Anki's names for colors, with ours. The others stay, like those of flags
    and suspended cards in the browser."""
    ours = theme()[mode]
    fills, dark = ours["fills"], mode == "dark"
    accent, raised = fills["accent"], ours["surfaceElevated"]
    return {
        "FG": ours["textPrimary"],
        "FG_SUBTLE": ours["textSecondary"],
        "FG_DISABLED": ours["textTertiary"],
        "FG_LINK": ours["link"],
        "CANVAS": ours["background"],
        "CANVAS_ELEVATED": ours["surface"],
        "CANVAS_INSET": ours["surface"],
        "CANVAS_OVERLAY": raised,
        "CANVAS_CODE": ours["surface"],
        "CANVAS_GLASS": "rgba(26, 42, 49, 0.6)" if dark else "rgba(255, 255, 255, 0.6)",
        "BORDER": ours["border"],
        "BORDER_SUBTLE": ours["separator"],
        "BORDER_STRONG": ours["textTertiary"],
        "BORDER_FOCUS": fills["info"],
        "BUTTON_BG": raised,
        "BUTTON_GRADIENT_START": raised,
        "BUTTON_GRADIENT_END": raised,
        "BUTTON_HOVER_BORDER": ours["textTertiary"],
        "BUTTON_PRIMARY_BG": accent,
        "BUTTON_PRIMARY_GRADIENT_START": accent,
        "BUTTON_PRIMARY_GRADIENT_END": accent,
        "BUTTON_PRIMARY_DISABLED": ours["textTertiary"],
        "SCROLLBAR_BG": ours["border"],
        "SCROLLBAR_BG_HOVER": ours["textTertiary"],
        "SCROLLBAR_BG_ACTIVE": ours["textSecondary"],
        "SHADOW": ours["border"],
        "SHADOW_SUBTLE": ours["border"],
        "SHADOW_FOCUS": fills["info"],
        "ACCENT_CARD": ours["info"],
        "ACCENT_NOTE": ours["positive"],
        "ACCENT_DANGER": ours["danger"],
        "STATE_NEW": ours["cardStateNew"],
        "STATE_LEARN": ours["cardStateLearning"],
        "STATE_REVIEW": ours["cardStateReview"],
        "HIGHLIGHT_BG": "rgba(24, 153, 214, 0.35)",
        "SELECTED_BG": "rgba(24, 153, 214, 0.25)",
    }


def variables(mode: str) -> str:
    """The same colors for web pages, and those that only our pages use."""
    ours = theme()[mode]
    values = {name.lower().replace("_", "-"): color for name, color in anki_colors(mode).items()}
    for name in ("accent", "positive", "warning", "danger", "info", "banner", "separator", "surface"):
        values[f"rv-{name}"] = ours[name]
    values |= {f"rv-fill-{name}": color for name, color in ours["fills"].items()}
    return "".join(f"--{name}:{color};" for name, color in values.items())


@cache
def css(*names: str) -> str:
    """The colors, then the named files."""
    sheets = [
        f"@font-face{{font-family:'Ranvier Rounded';src:url(/_anki/{FONT_REQUEST});font-weight:100 900}}",
        f":root{{{variables('light')}--rv-font:{FONT};--border-radius:12px;--border-radius-medium:18px;}}",
        f":root[class*=night-mode]{{{variables('dark')}}}",
    ]
    return "\n".join(sheets + [(HERE / "css" / f"{name}.css").read_text(encoding="utf-8") for name in names])


def apply() -> None:
    from aqt import colors, gui_hooks, mediasrv
    from aqt.ranvier.wrap import replace

    @replace(mediasrv, "_extract_dynamic_get_request")
    def give_font(original: Any, path: str) -> Any:
        return _font if path == FONT_REQUEST else original(path)

    for mode in MODES:
        for name, color in anki_colors(mode).items():
            getattr(colors, name)[mode] = color
    gui_hooks.webview_will_set_content.append(_style_page)
    gui_hooks.webview_did_inject_style_into_page.append(_style_svelte_page)


def _font() -> Any:
    from flask import make_response

    response = make_response(FONT_FILE.read_bytes())
    response.headers["Content-Type"] = "font/ttf"
    response.headers["Cache-Control"] = "max-age=31536000"
    return response


def _style_page(content: Any, context: Any) -> None:
    from aqt import deckbrowser, overview, reviewer, toolbar

    if isinstance(context, (deckbrowser.DeckBrowser, overview.Overview)):
        names = ["base", "page"]
    elif isinstance(context, toolbar.TopToolbar):
        names = ["base", "toolbar"]
    elif isinstance(context, reviewer.ReviewerBottomBar):
        names = ["base", "bottom", "review"]
    elif isinstance(
        context, (toolbar.BottomToolbar, deckbrowser.DeckBrowserBottomBar, overview.OverviewBottomBar)
    ):
        names = ["base", "bottom"]
    elif isinstance(context, reviewer.Reviewer):
        names = ["card"]
    else:
        # Pages of add-ons and the editor only get the colors.
        names = []
    # In front, so that add-ons can still change it.
    content.head = f"<style>{css(*names)}</style>{content.head}"


def _style_svelte_page(web: Any) -> None:
    """Statistics, deck options and the like."""
    sheet = json.dumps(css("page", "svelte"))
    web.eval(
        "(() => { const style = document.createElement('style');"
        f"style.textContent = {sheet}; document.head.appendChild(style); }})()"
    )


def script(text: str) -> str:
    """The text as JavaScript, for a page that is already there."""
    return json.dumps(text)


_GLYPH = '<svg class="rv-glyph" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">'
CHEVRON = f'{_GLYPH}<path d="M9 5l7 7-7 7"/></svg>'
CHECK = f'{_GLYPH}<path d="M4.5 12.5l5 5 10-11"/></svg>'
GEAR = (
    f'{_GLYPH}<circle cx="5" cy="12" r="1.2"/><circle cx="12" cy="12" r="1.2"/><circle cx="19" cy="12" r="1.2"/></svg>'
)
