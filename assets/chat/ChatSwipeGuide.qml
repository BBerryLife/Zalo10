import bb.cascades 1.4

// One-time hint of the slim chat view, which has no Back button: a dark layer over the chat until it is tapped.
// The swipe itself is the NavigationPane's own peek / pop and works with this layer showing.
Container {
    id: swipeGuide
    signal finished()

    horizontalAlignment: HorizontalAlignment.Fill
    verticalAlignment: VerticalAlignment.Fill
    background: Color.create("#D9000000")
    layout: DockLayout {}
    gestureHandlers: TapHandler {
        onTapped: { swipeGuide.finished(); }
    }

    Container {
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Center
        leftPadding: ui.du(5); rightPadding: ui.du(5)
        ImageView {
            imageSource: "asset:///images/Guide/arrow_up.png"
            rotationZ: 90
            horizontalAlignment: HorizontalAlignment.Center
            preferredWidth: ui.du(7); preferredHeight: ui.du(22)
            scalingMethod: ScalingMethod.AspectFit
        }
        Label {
            text: qsTr("Swipe right to leave the chat.")
            multiline: true
            horizontalAlignment: HorizontalAlignment.Center
            textStyle { color: Color.White; textAlign: TextAlign.Center; fontSize: FontSize.Large }
        }
        Label {
            topMargin: ui.du(3)
            text: qsTr("Tap to continue")
            horizontalAlignment: HorizontalAlignment.Center
            textStyle { color: Color.create("#8a93a3"); textAlign: TextAlign.Center; fontSize: FontSize.Small }
        }
    }
}
