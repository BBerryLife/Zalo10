import bb.cascades 1.4

// BBM message bubble background: the nine-slice image for this row's place in a run of messages (full / top / middle /
// bottom, as in BBM). One ImageView per direction and segment with a fixed source, toggled by visible, because
// rebinding imageSource on a recycled row is unreliable (see applyImageUpdate).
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
        visible: bg.shown && !bg.mine && bg.pos === "full"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "incoming/full.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && !bg.mine && bg.pos === "top"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "incoming/top.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && !bg.mine && bg.pos === "middle"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "incoming/middle.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && !bg.mine && bg.pos === "bottom"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "incoming/bottom.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && bg.mine && bg.pos === "full"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "outgoing/full.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && bg.mine && bg.pos === "top"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "outgoing/top.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && bg.mine && bg.pos === "middle"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "outgoing/middle.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }

    ImageView {
        visible: bg.shown && bg.mine && bg.pos === "bottom"
        imageSource: "asset:///images/ChatView/bubble/bbm/" + bg.dir + "outgoing/bottom.png.amd"
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment:   VerticalAlignment.Fill
    }
}
