import bb.cascades 1.4
import QtQuick 1.0

// Full-screen picture preview: pinch to zoom, drag to pan, Save puts a copy in the gallery.
Sheet {
    id: photoSheet

    property string photoPath: ""
    property string photoMsgId: ""
    signal saveRequested(string msgId, string path)

    function openFor(msgId, path) {
        photoSheet.photoMsgId = msgId || "";
        photoSheet.photoPath  = path || "";
        photoSheet.open();
    }

    // Release the picture when the sheet is gone.
    onClosed: { photoSheet.photoPath = ""; }

    Page {
        titleBar: TitleBar {
            scrollBehavior: TitleBarScrollBehavior.Sticky
            kind: TitleBarKind.FreeForm
            kindProperties: FreeFormTitleBarKindProperties {
                content: Container {
                    background: Color.create("#2575fc")
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment:   VerticalAlignment.Fill
                    layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                    leftPadding: ui.du(1)

                    ImageButton {
                        verticalAlignment: VerticalAlignment.Center
                        preferredWidth:  ui.du(6); preferredHeight: ui.du(6)
                        defaultImageSource: "asset:///images/AboutSheet/ic_close_white.png"
                        pressedImageSource: "asset:///images/AboutSheet/ic_close_white.png"
                        rightMargin: ui.du(0.5)
                        onClicked: { photoSheet.close(); }
                    }

                    Label {
                        text: qsTr("Photo")
                        layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                        verticalAlignment: VerticalAlignment.Center
                        textStyle { color: Color.White; base: SystemDefaults.TextStyles.TitleText; fontWeight: FontWeight.Bold }
                        topMargin: 0; bottomMargin: 0
                    }
                }
            }
        }

        actions: [
            ActionItem {
                title: qsTr("Save")
                ActionBar.placement: ActionBarPlacement.OnBar
                imageSource: "asset:///images/ChatView/ic_save_image.png"
                onTriggered: { photoSheet.saveRequested(photoSheet.photoMsgId, photoSheet.photoPath); }
            }
        ]

        Container {
            background: Color.Black
            layout: DockLayout {}
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill

            ScrollView {
                id: zoomView
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                scrollViewProperties {
                    scrollMode: ScrollMode.Both
                    pinchToZoomEnabled: true
                    minContentScale: 1.0
                    maxContentScale: 5.0
                }
                attachedObjects: [ LayoutUpdateHandler { id: zoomLUH } ]

                ImageView {
                    imageSource: photoSheet.photoPath
                    scalingMethod: ScalingMethod.AspectFit
                    preferredWidth:  zoomLUH.layoutFrame.width
                    preferredHeight: zoomLUH.layoutFrame.height
                    horizontalAlignment: HorizontalAlignment.Center
                    verticalAlignment:   VerticalAlignment.Center
                }
            }
        }
    }
}
