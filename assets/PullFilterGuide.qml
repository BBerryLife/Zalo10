import bb.cascades 1.4

// One-time hint on the Chats page: the filter drop-down sits above the first row and is pulled into view.
Container {
    id: pullGuide
    signal finished()

    horizontalAlignment: HorizontalAlignment.Fill
    verticalAlignment: VerticalAlignment.Fill
    background: Color.create("#D9000000")
    layout: DockLayout {}
    gestureHandlers: TapHandler {
        onTapped: { pullGuide.finished(); }
    }

    Container {
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Top
        topPadding: ui.du(5)
        leftPadding: ui.du(5); rightPadding: ui.du(5)
        ImageView {
            imageSource: "asset:///images/Guide/arrow_up.png"
            rotationZ: 180
            horizontalAlignment: HorizontalAlignment.Center
            preferredWidth: ui.du(10); preferredHeight: ui.du(30)
            scalingMethod: ScalingMethod.AspectFit
        }
        Label {
            topMargin: ui.du(4)
            text: qsTr("Pull the list down to filter your chats.")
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
