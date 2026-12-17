import bb.cascades 1.4

// First-run guide, two dark pages drawn over the Chats page. A tap anywhere moves on; the second tap ends it.
// It is not a Dialog so the real swipe-down menu still works while page 1 is showing.
Container {
    id: guide
    property int step: 0
    signal finished()

    horizontalAlignment: HorizontalAlignment.Fill
    verticalAlignment: VerticalAlignment.Fill
    background: Color.create("#F2000000")
    layout: DockLayout {}
    gestureHandlers: TapHandler {
        onTapped: {
            if (guide.step === 0) guide.step = 1;
            else guide.finished();
        }
    }

    Container {
        visible: guide.step === 0
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Top
        topPadding: ui.du(5)
        leftPadding: ui.du(5); rightPadding: ui.du(5)
        ImageView {
            imageSource: "asset:///images/Guide/arrow_up.png"
            horizontalAlignment: HorizontalAlignment.Center
            preferredWidth: ui.du(10); preferredHeight: ui.du(34)
            scalingMethod: ScalingMethod.AspectFit
        }
        Label {
            topMargin: ui.du(4)
            text: qsTr("Swipe down from the top of the screen to show Info / Feedback / Settings.")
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

    Container {
        visible: guide.step === 1
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Center
        leftPadding: ui.du(5); rightPadding: ui.du(5)
        bottomPadding: ui.du(5)   // lifts the QR and its sentence a little off the tab bar
        Container {
            horizontalAlignment: HorizontalAlignment.Center
            preferredWidth: ui.du(40); preferredHeight: ui.du(40)
            background: Color.White
            leftPadding: 10; rightPadding: 10; topPadding: 10; bottomPadding: 10
            ImageView {
                imageSource: "asset:///images/AboutSheet/barcode.png"
                scalingMethod: ScalingMethod.AspectFit
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill
            }
        }
        Label {
            topMargin: ui.du(4)
            text: qsTr("If you're feeling generous, please support the developer.")
            multiline: true
            horizontalAlignment: HorizontalAlignment.Center
            textStyle { color: Color.White; textAlign: TextAlign.Center; fontSize: FontSize.Large }
        }
    }
}
