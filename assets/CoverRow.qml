import bb.cascades 1.3

Container {
    id: row
    property variant item: null
    property bool dark: false

    visible: row.item ? true : false
    horizontalAlignment: HorizontalAlignment.Fill
    topMargin: 10
    layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

    ImageView {
        preferredWidth: 60; preferredHeight: 60; minWidth: 60; minHeight: 60
        verticalAlignment: VerticalAlignment.Center
        scalingMethod: ScalingMethod.AspectFill
        imageSource: (row.item && row.item.avatar) ? row.item.avatar : "asset:///images/ChatsTab/default_avt.png"
    }
    Container {
        leftMargin: 10
        verticalAlignment: VerticalAlignment.Center
        layoutProperties: StackLayoutProperties { spaceQuota: 1 }
        Label {
            text: row.item ? row.item.name : ""
            bottomMargin: 0
            textStyle { color: row.dark ? Color.White : Color.Black; fontWeight: FontWeight.Bold; fontSize: FontSize.Small }
        }
        Label {
            text: row.item ? row.item.text : ""
            topMargin: 0
            textStyle { color: Color.create("#8a93a3"); fontSize: FontSize.XSmall }
        }
    }
    Container {
        visible: (row.item && row.item.count > 0) ? true : false
        leftMargin: 8
        minWidth: 44; minHeight: 40
        verticalAlignment: VerticalAlignment.Center
        background: Color.create("#2575fc")
        layout: DockLayout {}
        Label {
            text: row.item ? "" + row.item.count : ""
            horizontalAlignment: HorizontalAlignment.Center
            verticalAlignment: VerticalAlignment.Center
            textStyle { color: Color.White; fontSize: FontSize.Small }
        }
    }
}
