import bb.cascades 1.4

// One-time hints: a dark layer with a curved arrow and one sentence per page. A tap goes to the next page; the
// tap on the last page emits finished() and the owner hides it and saves its flag.
Container {
    id: hint
    property variant texts: []
    property variant angles: []     // arrow rotation per page, clockwise; 0 points up
    property int step: 0
    signal finished()

    horizontalAlignment: HorizontalAlignment.Fill
    verticalAlignment: VerticalAlignment.Fill
    background: Color.create("#D9000000")
    layout: DockLayout {}
    gestureHandlers: TapHandler {
        onTapped: {
            if (hint.step + 1 < hint.texts.length) hint.step = hint.step + 1;
            else hint.finished();
        }
    }

    Container {
        horizontalAlignment: HorizontalAlignment.Center
        verticalAlignment: VerticalAlignment.Center
        leftPadding: ui.du(5); rightPadding: ui.du(5)
        ImageView {
            imageSource: "asset:///images/Guide/arrow_curve.png"
            rotationZ: hint.angles.length > hint.step ? hint.angles[hint.step] : 0
            horizontalAlignment: HorizontalAlignment.Center
            preferredWidth: ui.du(18); preferredHeight: ui.du(18)
            scalingMethod: ScalingMethod.AspectFit
        }
        Label {
            topMargin: ui.du(3)
            text: hint.texts.length > hint.step ? hint.texts[hint.step] : ""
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
