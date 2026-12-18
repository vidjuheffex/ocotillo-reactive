"""Keep the live-development control anchored over a Qt host's content."""

from PySide6.QtCore import QEvent, QObject, QPoint, QTimer


class DevToolsAnchor(QObject):
    """Position one small child control over the host's central-widget corner.

    The button is a direct child of the persistent host window, so it stays
    above replaceable content and only its own 32px square accepts input. The
    event filter watches both the host and whichever central widget is current;
    a deferred update lets QMainWindow finish its layout before measuring.
    """

    _GEOMETRY_EVENTS = {
        QEvent.Type.Resize,
        QEvent.Type.Move,
        QEvent.Type.Show,
        QEvent.Type.LayoutRequest,
        QEvent.Type.ChildAdded,
        QEvent.Type.ChildRemoved,
    }

    def __init__(self, window, button, margin=12):
        super().__init__(window)
        self.window = window
        self.button = button
        self.margin = margin
        self._watched = set()
        self._timer = QTimer(self)
        self._timer.setSingleShot(True)
        self._timer.timeout.connect(self._reposition)
        self._watch(window)
        self.refresh()

    def _watch(self, widget):
        if widget is not None and widget not in self._watched:
            widget.installEventFilter(self)
            self._watched.add(widget)

    def eventFilter(self, watched, event):
        if event.type() in self._GEOMETRY_EVENTS:
            self.refresh()
        return False

    def refresh(self):
        if not self._timer.isActive():
            self._timer.start(0)

    def _reposition(self):
        central = self.window.centralWidget()
        self._watch(central)
        if central is None or not self.button:
            return
        # centralWidget geometry is in host coordinates. Its lower-right is
        # the edge of the usable content area (above a status bar, if any).
        rect = central.rect()
        origin = central.mapTo(self.window, QPoint(rect.right() + 1, rect.bottom() + 1))
        x = max(0, origin.x() - self.button.width() - self.margin)
        y = max(0, origin.y() - self.button.height() - self.margin)
        self.button.move(x, y)
        self.button.raise_()
