import bb.cascades 1.4

// One round dot of a freehand stroke on a screen capture (created by ScreenCaptureSheet; a stroke is a dense row of
// dots). The colour is set with filterColor, the size with preferredWidth/Height.
ImageView {
    id: dot
    property alias px: dotPos.positionX
    property alias py: dotPos.positionY
    imageSource: "asset:///images/ChatView/color_dot.png"
    scalingMethod: ScalingMethod.AspectFit
    touchPropagationMode: TouchPropagationMode.None
    layoutProperties: AbsoluteLayoutProperties { id: dotPos; positionX: 0; positionY: 0 }
}
