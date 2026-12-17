"""Generate the standard (reactive qt) constructors from installed Qt metadata."""

import argparse
import re
import textwrap
from dataclasses import dataclass
from pathlib import Path
from typing import Literal

from PySide6 import QtWidgets
from PySide6.QtCore import QMetaMethod

ROOT = Path(__file__).resolve().parents[1]
LIBRARY = ROOT / "qt/src/ocotillo_reactive_qt/scheme/reactive/qt.sld"
CATALOG = ROOT / "docs/widgets.md"

# These constructors have their own child grammar, click shorthand, or model.
HANDWRITTEN = {
    "QGroupBox": "group-box",
    "QPushButton": "button",
    "QScrollArea": "scroll-area",
    "QSplitter": "splitter",
    "QStackedWidget": "stack",
    "QTabWidget": "tabs",
    "QTableView": "table-view",
}
# A QRhiWidget needs a renderer implementation supplied by a subclass.
SKIP = {"QRhiWidget"}


@dataclass(frozen=True)
class Widget:
    """Describe the parts of a constructor that need a deliberate API choice."""

    name: str = ""
    args: str = ""
    make: str = ""
    default: tuple[str, str] | None = None
    specialized: str = ""
    bind: tuple[str, str] | Literal["user"] | None = None


# Use the Qt USER property only for controls whose default editing semantics
# match it. For example, QLineEdit advertises textChanged, including changes
# made by the program, and QCalendarWidget advertises no USER property.
POLICIES = {
    "QCalendarWidget": Widget("calendar", bind=("selectedDate", "selectionChanged")),
    "QCheckBox": Widget("checkbox", "title", "QCheckBox (text title)", bind="user"),
    "QComboBox": Widget(
        args="choices state",
        specialized="Pairs bind `currentData`, labels bind `currentIndex` via `currentIndexChanged`",
    ),
    "QCommandLinkButton": Widget(args="title", make="QCommandLinkButton (text title)"),
    "QDateEdit": Widget(bind=("date", "dateChanged")),
    "QDateTimeEdit": Widget(bind="user"),
    "QDial": Widget(bind="user"),
    "QDoubleSpinBox": Widget(bind="user"),
    "QFontComboBox": Widget(bind=("currentFont", "currentFontChanged")),
    "QHeaderView": Widget(args="orientation", make="QHeaderView orientation"),
    "QKeySequenceEdit": Widget(bind="user"),
    "QLCDNumber": Widget(args="expression", default=("value", "expression")),
    "QLabel": Widget(args="expression", default=("text", "(text expression)")),
    "QLineEdit": Widget("text-field", bind=("text", "textEdited")),
    "QListView": Widget(specialized="Optional `rows`, `key`, `selection` and `value`"),
    "QListWidget": Widget(args="choices", make="make-list-widget choices", bind="user"),
    "QPlainTextEdit": Widget("text-area", bind="user"),
    "QProgressBar": Widget(args="expression", default=("value", "expression")),
    "QRadioButton": Widget(args="title", make="QRadioButton (text title)", bind="user"),
    "QRubberBand": Widget(args="shape", make="QRubberBand shape"),
    "QScrollBar": Widget(bind="user"),
    "QSizeGrip": Widget(args="parent", make="QSizeGrip parent"),
    "QSlider": Widget(make="QSlider Qt.Horizontal", bind="user"),
    "QSpinBox": Widget(bind="user"),
    "QSplitterHandle": Widget(
        args="orientation parent", make="QSplitterHandle orientation parent"
    ),
    "QTabBar": Widget(specialized="Optional `(selection page)` binds `currentIndex`"),
    "QToolBox": Widget(specialized="Optional `(selection page)` binds `currentIndex`"),
    "QTextBrowser": Widget(args="expression", default=("html", "expression")),
    "QTextEdit": Widget(bind="user"),
    "QTimeEdit": Widget(bind=("time", "timeChanged")),
    "QToolButton": Widget(args="title", default=("text", "(text title)")),
    "QWidget": Widget("panel"),
}


def scheme_name(cls: str) -> str:
    """Convert a native class name to Scheme, keeping acronyms together."""
    words = re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1-\2", cls[1:])
    return re.sub(r"([a-z0-9])([A-Z])", r"\1-\2", words).lower()


def declaration(cls: type, policy: Widget) -> tuple[str, str, str]:
    """Render a constructor after validating its defaults against Qt.

    Args:
        cls: Native widget class discovered in PySide6.QtWidgets.
        policy: Public naming, constructor arguments and binding choices.

    Returns:
        The public Scheme form, a catalog description and the Scheme definition.

    Raises:
        ValueError: A selected property or signal is unavailable.
    """
    meta = cls.staticMetaObject
    name = policy.name or scheme_name(cls.__name__)
    args = [name, *policy.args.split()]
    if policy.specialized:
        # The library supplies the constructor when its grammar or binding
        # depends on the arguments. Keep the export, import and catalog here.
        return f"({' '.join(args)})", policy.specialized, ""
    clauses = []
    behavior = ""
    signals = {
        bytes(meta.method(i).name()).decode()
        for i in range(meta.methodCount())
        if meta.method(i).methodType() == QMetaMethod.Signal
    }

    def check_property(key: str) -> None:
        index = meta.indexOfProperty(key)
        if index < 0 or not meta.property(index).isWritable():
            raise ValueError(f"{cls.__name__} has no writable {key} property")

    if policy.default:
        key, value = policy.default
        check_property(key)
        clauses.append(f"(properties ({key} {value}))")
        behavior = f"Displays `{key}`"
    if policy.bind:
        if policy.bind == "user":
            prop = meta.userProperty()
            if not prop.isValid() or not prop.hasNotifySignal():
                raise ValueError(f"{cls.__name__} needs an explicit binding")
            key, signal = prop.name(), bytes(prop.notifySignal().name()).decode()
        else:
            key, signal = policy.bind
        check_property(key)
        grouped = issubclass(cls, QtWidgets.QAbstractSlider)
        events = [signal, "sliderPressed", "sliderReleased"] if grouped else [signal]
        for event in events:
            if event not in signals:
                raise ValueError(f"{cls.__name__} has no {event} signal")
        group = " (group sliderPressed sliderReleased)" if grouped else ""
        args.append("state")
        clauses.append(f"(bind {key} {signal} state{group})")
        behavior = f"`{key}` via `{signal}`" + (", grouped drag" if grouped else "")
    form = f"({' '.join(args)})"
    body = "".join(f"\n      {clause}" for clause in clauses)
    return form, behavior, f"    (define-widget {form} ({policy.make or cls.__name__}){body})"


def regions() -> dict[str, str]:
    """Discover concrete QtWidgets classes and render stable, sorted output."""
    classes = {}
    for name in sorted(dir(QtWidgets)):
        cls = getattr(QtWidgets, name)
        if (
            isinstance(cls, type)
            and issubclass(cls, QtWidgets.QWidget)
            and not name.startswith("QAbstract")
            and name not in SKIP
        ):
            classes[name] = cls
    missing = (POLICIES.keys() | HANDWRITTEN.keys()) - classes.keys()
    if missing:
        raise ValueError(f"Missing Qt widgets: {sorted(missing)}")
    names, imports, definitions = [], [], []
    catalog = [
        "<!-- Generated by tools/generate_widgets.py -->",
        "# Qt widget constructors",
        "",
        "Import `(reactive qt)`. Each form below returns the native object. Append",
        "`properties`, `bind` or `on` clauses after its positional arguments.",
        "See [bindings and overrides](controls.md#controls-and-bindings).",
        "An empty default behavior column leaves configuration to the caller.",
        "",
        "| Constructor | Native type | Default behavior |",
        "| --- | --- | --- |",
    ]
    for name, cls in classes.items():
        if name in HANDWRITTEN:
            continue
        form, behavior, source = declaration(cls, POLICIES.get(name, Widget()))
        names.append(form[1:-1].split()[0])
        imports.append(name)
        if source:
            definitions.append(source)
        catalog.append(f"| `{form}` | `{name}` | {behavior} |")
    if len(set(names)) != len(names):
        raise ValueError("Duplicate Scheme constructor")
    catalog.extend(["", "## Specialized constructors", ""])
    for name, form in HANDWRITTEN.items():
        catalog.append(f"- `{form}` uses `{name}` from `(reactive qt)`.")
    catalog.extend([
        "",
        "The library also provides `image`, `password-field`, `separator`, `action`",
        "and the [layout forms](controls.md#containers-and-painting).",
        "Abstract base classes and the custom renderer QRhiWidget are omitted.",
    ])

    def wrapped(words: list[str], indent: int) -> str:
        body = textwrap.fill(" ".join(words), 92 - indent, break_on_hyphens=False)
        return textwrap.indent(body, " " * indent)

    return {
        "exports": wrapped(names, 10),
        "imports": wrapped(imports, 16),
        "constructors": "\n".join(definitions),
        "catalog": "\n".join(catalog) + "\n",
    }


def main() -> int:
    """Update the generated sections or check them without writing files."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Fail if generated files differ")
    args = parser.parse_args()
    output = regions()
    library = LIBRARY.read_text(encoding="utf-8")
    catalog = output.pop("catalog")
    for label, body in output.items():
        start, end = f";; BEGIN generated {label}\n", f";; END generated {label}"
        if library.count(start) != 1 or library.count(end) != 1:
            raise ValueError(f"Expected one pair of {label} markers")
        prefix, rest = library.split(start)
        _, suffix = rest.split(end)
        indent = prefix.rsplit("\n", 1)[-1]
        library = prefix + start + body + "\n" + indent + end + suffix
    changed = False
    for path, content in [(LIBRARY, library), (CATALOG, catalog)]:
        if not path.exists() or path.read_text(encoding="utf-8") != content:
            print(f"{'Stale' if args.check else 'Updating'} {path.relative_to(ROOT)}")
            changed = True
            if not args.check:
                path.write_text(content, encoding="utf-8")
    return int(args.check and changed)


if __name__ == "__main__":
    raise SystemExit(main())
