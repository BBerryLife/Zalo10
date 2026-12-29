import bb.cascades 1.4

// One button of the attach panel's top row. Black (white on dark) at rest; blue while pressed or selected.
Container {
    id: tab
    property url icon
    property url blueIcon
    property bool active: false

    signal picked()

    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
    verticalAlignment: VerticalAlignment.Fill
    layout: DockLayout {}

    ImageButton {
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Center
        preferredWidth: ui.du(8); preferredHeight: ui.du(8)
        defaultImageSource: tab.active ? tab.blueIcon : tab.icon
        pressedImageSource: tab.blueIcon
        onClicked: { tab.picked(); }
    }
}
