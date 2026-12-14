import bb.cascades 1.4

// BBM message bubble background: the nine-slice image of a whole bubble. A merged run of messages is ONE list item
// (ChatBubbleRun2..8) with one "full" bubble, so the top / middle / bottom pieces are gone and only two ImageViews are
// built per row (one per direction, fixed source, toggled by visible, because rebinding imageSource on a recycled row
// is unreliable, see applyImageUpdate). `pos` is kept so existing users still compile; it no longer changes the image.
Container {
    id: bg
    property bool   mine: false
    property string pos: "full"
    property string dir: "bright/"
    property bool   shown: true
    horizontalAlignment: HorizontalAlignment.Fill
    verticalAlignment:   VerticalAlignment.Fill
    layout: DockLayout {}

    ImageView {
        visible: bg.shown && !bg.mine
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "incoming/full.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && bg.mine
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "outgoing/full.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }
}
