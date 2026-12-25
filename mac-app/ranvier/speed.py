"""The same browser, quicker on a big collection.

Medical decks bring more than 40,000 tags. Anki visits every one of them through
Qt each time a letter is typed or a tag changes. Here the rows are visited in
Python once, and Qt only hears about those that open.
"""

from __future__ import annotations

import gc
from collections.abc import Iterable
from typing import Any

from anki.collection import Config, SearchNode
from aqt import gui_hooks
from aqt.browser.sidebar.item import SidebarItem, SidebarItemType
from aqt.browser.sidebar.model import SidebarModel
from aqt.browser.sidebar.searchbar import SidebarSearchBar
from aqt.browser.sidebar.tree import SidebarTreeView
from aqt.main import AnkiQt
from aqt.operations.tag import set_tag_collapsed
from aqt.qt import QAbstractItemView, QItemSelectionModel, QModelIndex, QSignalBlocker, Qt
from aqt.ranvier.wrap import replace
from aqt.utils import tr

# Anki keeps 40 MB of the collection in memory, and reads a bigger one from disk
# again with every search.
CACHE_MB = 128
FILTER_DELAY = 150  # ms after the last letter; Anki waits 600 after the first
SECTIONS = set(SidebarItemType.section_roots())
FLAGS = {
    kind: Qt.ItemFlag.ItemIsEnabled
    | Qt.ItemFlag.ItemIsSelectable
    | Qt.ItemFlag.ItemIsDragEnabled
    | (Qt.ItemFlag.ItemIsEditable if kind.is_editable() else Qt.ItemFlag.NoItemFlags)
    for kind in SidebarItemType
}


class TagItem(SidebarItem):
    """Makes its search and its callback when they are first asked for."""

    def __init__(self, name: str, head: str, icon: str, expanded: bool, sidebar: SidebarTreeView) -> None:
        super().__init__(name, icon, expanded=expanded, item_type=SidebarItemType.TAG, name_prefix=head)
        self.sidebar = sidebar
        del self.search_node, self.on_expanded

    def __getattr__(self, name: str) -> Any:
        if name == "search_node":
            value: Any = SearchNode(tag=self.full_name)
        elif name == "on_expanded":
            value = lambda expanded: set_tag_collapsed(  # noqa: E731
                parent=self.sidebar, tag=self.full_name, collapsed=not expanded
            ).run_in_background(initiator=self.sidebar)
        else:
            raise AttributeError(name)
        setattr(self, name, value)
        return value


def tag_tree(sidebar: SidebarTreeView, root: SidebarItem) -> None:
    icon = "icons:tag-outline.svg"

    def render(parent: SidebarItem, nodes: Iterable[Any], head: str) -> None:
        for node in nodes:
            item = TagItem(node.name, head, icon, not node.collapsed, sidebar)
            parent.add_child(item)
            if node.children:
                render(item, node.children, f"{item.full_name}::")

    tree = sidebar.col.tags.tree()
    top = sidebar._section_root(
        root=root,
        name=tr.browsing_sidebar_tags(),
        icon=icon,
        collapse_key=Config.Bool.COLLAPSE_TAGS,
        type=SidebarItemType.TAG_ROOT,
    )
    top.search_node = SearchNode(tag="_*")
    top.add_simple(
        name=tr.browsing_sidebar_untagged(),
        icon="icons:tag-off-outline.svg",
        type=SidebarItemType.TAG_NONE,
        search_node=SearchNode(negated=SearchNode(tag="_*")),
    )
    render(top, tree.children, "")


def cache_rows(model: SidebarModel, root: SidebarItem) -> None:
    """Also keeps every row in one list, children before their parent."""
    rows: list[SidebarItem] = []

    def visit(node: SidebarItem) -> None:
        for row, item in enumerate(node.children):
            item._row_in_parent = row
            if item.children:
                visit(item)
            rows.append(item)

    visit(root)
    model.rows = rows  # type: ignore[attr-defined]


def search(model: SidebarModel, text: str) -> bool:
    text = text.lower()
    found = False
    for item in model.rows:  # type: ignore[attr-defined]
        item._search_matches_child = False
        item._search_matches_self = text in item.name.lower()
        found = found or item._search_matches_self
    for item in model.rows if found else ():  # type: ignore[attr-defined]
        if item._search_matches_self:
            parent = item._parent_item
            while parent and not parent._search_matches_child:
                parent._search_matches_child = True
                parent = parent._parent_item
    return found


def expand_where_necessary(
    sidebar: SidebarTreeView, model: SidebarModel, parent: QModelIndex | None = None, searching: bool = False
) -> None:
    rows: list[SidebarItem] = model.rows  # type: ignore[attr-defined]
    with QSignalBlocker(sidebar):
        for item in rows:
            if (item._search_matches_child or item._search_matches_self) if searching else item._expanded:
                if item.show_expanded(searching):
                    sidebar.setExpanded(model.index_for_item(item), True)
    first = next((item for item in rows if item._search_matches_self), None) if searching else None
    if first:
        index = model.index_for_item(first)
        sidebar._selection_model().setCurrentIndex(index, QItemSelectionModel.SelectionFlag.SelectCurrent)
        sidebar.scrollTo(index, QAbstractItemView.ScrollHint.PositionAtCenter)


def index(model: SidebarModel, row: int, column: int, parent: QModelIndex = QModelIndex()) -> QModelIndex:
    children = (parent.internalPointer() if parent.isValid() else model.root).children
    if column != 0 or not 0 <= row < len(children):
        return QModelIndex()
    return model.createIndex(row, 0, children[row])


def flags(model: SidebarModel, index: QModelIndex) -> Qt.ItemFlag:
    if not index.isValid():
        return Qt.ItemFlag.ItemIsEnabled
    kind = index.internalPointer().item_type
    if kind in model.sidebar.valid_drop_types:
        return FLAGS[kind] | Qt.ItemFlag.ItemIsDropEnabled
    return FLAGS[kind]


def install() -> None:
    gui_hooks.collection_did_load.append(lambda col: col.db.execute(f"pragma cache_size = -{CACHE_MB * 1024}"))

    SidebarTreeView._tag_tree = tag_tree  # type: ignore
    SidebarTreeView._expand_where_necessary = expand_where_necessary  # type: ignore
    SidebarModel._cache_rows = cache_rows  # type: ignore
    SidebarModel.search = search  # type: ignore
    SidebarModel.index = index  # type: ignore
    SidebarModel.flags = flags  # type: ignore
    SidebarItemType.is_section_root = lambda kind: kind in SECTIONS  # type: ignore

    @replace(SidebarSearchBar, "__init__")
    def answer_sooner(original: Any, bar: SidebarSearchBar, *args: Any) -> None:
        original(bar, *args)
        bar.timer.setInterval(FILTER_DELAY)
        bar.textChanged.connect(lambda _: bar.timer.start())

    @replace(AnkiQt, "disable_automatic_garbage_collection")
    def leave_the_program_out(original: Any, mw: AnkiQt) -> None:
        """What is loaded by now stays until the end. Looking through it again
        after each closed window is a freeze for nothing."""
        original(mw)
        gc.freeze()
