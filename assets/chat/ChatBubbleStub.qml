// An empty list item for every message row of a merged bubble except the first one: the whole bubble is drawn by the
// first row (ChatBubbleRun2 .. ChatBubbleRun8, from ListItemData.runItems). The model keeps one row per message, so
// message indexes, search and jump-to-message are unchanged. A plain Container with no children takes zero height.
import bb.cascades 1.4

Container {
    id: rowRoot
    horizontalAlignment: HorizontalAlignment.Fill
    preferredHeight: 0
    minHeight: 0
    maxHeight: 0
}
