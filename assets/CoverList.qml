import bb.cascades 1.3

// Active frame list: "Chats", the unread total and up to three newest conversations.
Container {
    id: list
    property variant items: []
    property int unread: 0
    property bool dark: false
    property bool compact: false

    horizontalAlignment: HorizontalAlignment.Fill
    verticalAlignment: VerticalAlignment.Fill
    background: list.dark ? Color.create("#16233a") : Color.White
    leftPadding: 14; rightPadding: 14; topPadding: 12

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
        Label {
            text: qsTr("Chats")
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            verticalAlignment: VerticalAlignment.Center
            textStyle { color: Color.create("#2575fc"); fontWeight: FontWeight.Bold; fontSize: FontSize.Large }
        }
        Container {
            visible: list.unread > 0
            minWidth: 44; minHeight: 40
            background: Color.create("#2575fc")
            layout: DockLayout {}
            Label {
                text: "" + list.unread
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
                textStyle { color: Color.White; fontSize: FontSize.Small }
            }
        }
    }
    CoverRow { dark: list.dark; item: list.items.length > 0 ? list.items[0] : null }
    CoverRow { dark: list.dark; item: list.items.length > 1 ? list.items[1] : null }
    CoverRow { dark: list.dark; item: (!list.compact && list.items.length > 2) ? list.items[2] : null }
}
