import bb.cascades 1.4

// One icon + caption of the attach grid.
Container {
    id: cell
    property alias title: caption.text
    property alias icon: picture.imageSource
    property bool isDark: false

    signal picked()

    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
    verticalAlignment: VerticalAlignment.Fill
    layout: DockLayout {}
    gestureHandlers: TapHandler { onTapped: { cell.picked(); } }

    Container {
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Center
        ImageView {
            id: picture
            horizontalAlignment: HorizontalAlignment.Center
            preferredWidth: ui.du(12); preferredHeight: ui.du(12)
            scalingMethod: ScalingMethod.AspectFit
        }
        Label {
            id: caption
            horizontalAlignment: HorizontalAlignment.Center
            textStyle {
                fontSize: FontSize.XSmall
                color: cell.isDark ? Color.create("#eeeeee") : Color.create("#111111")
            }
        }
    }
}
