import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// The pills act on rowRoot.rxMsgId / rxCliMsgId / rxMsgType: the row's own message, or for a merged bubble its last one.
Container {
    id: reactionRow
    horizontalAlignment: HorizontalAlignment.Fill
    visible: rowRoot.kind === "message" && !!(ListItemData.reactions && ListItemData.reactions.length > 0)
    topPadding: 2; bottomPadding: 4
    layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

    Container { preferredWidth: rowRoot.padLeft; minWidth: rowRoot.padLeft; maxWidth: rowRoot.padLeft }

    Container {
        horizontalAlignment: (rowRoot.mine !== rowRoot.swapped) ? HorizontalAlignment.Right : HorizontalAlignment.Left
        maxWidth: rowRoot.bubbleMaxW
        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

        Container {
            visible: !!(ListItemData.reactions && ListItemData.reactions.length > 0)
            rightMargin: 4
            background: (ListItemData.reactions && ListItemData.reactions[0] && ListItemData.reactions[0].mine)
                ? Color.create("#b8c4cc") : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e2e2e2"))
            topPadding: 6; bottomPadding: 6; leftPadding: 12; rightPadding: 12
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            gestureHandlers: [ TapHandler { onTapped: {
                if (ListItemData.reactions && ListItemData.reactions[0])
                    rowRoot.ListItem.view.doSendReaction(rowRoot.rxMsgId, rowRoot.rxCliMsgId, rowRoot.rxMsgType, ListItemData.reactions[0].icon);
            } } ]
            Label { text: (ListItemData.reactions && ListItemData.reactions[0]) ? ListItemData.reactions[0].emoji : ""; textStyle.fontSize: FontSize.Medium; verticalAlignment: VerticalAlignment.Center }
            Label { text: (ListItemData.reactions && ListItemData.reactions[0]) ? ("+" + ListItemData.reactions[0].count) : ""; textStyle { fontSize: FontSize.Small; color: rowRoot.isDark ? Color.create("#FFFFFF") : Color.create("#444444") } leftMargin: 4; verticalAlignment: VerticalAlignment.Center }
        }
        Container {
            visible: !!(ListItemData.reactions && ListItemData.reactions.length > 1)
            rightMargin: 4
            background: (ListItemData.reactions && ListItemData.reactions[1] && ListItemData.reactions[1].mine)
                ? Color.create("#b8c4cc") : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e2e2e2"))
            topPadding: 6; bottomPadding: 6; leftPadding: 12; rightPadding: 12
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            gestureHandlers: [ TapHandler { onTapped: {
                if (ListItemData.reactions && ListItemData.reactions[1])
                    rowRoot.ListItem.view.doSendReaction(rowRoot.rxMsgId, rowRoot.rxCliMsgId, rowRoot.rxMsgType, ListItemData.reactions[1].icon);
            } } ]
            Label { text: (ListItemData.reactions && ListItemData.reactions[1]) ? ListItemData.reactions[1].emoji : ""; textStyle.fontSize: FontSize.Medium; verticalAlignment: VerticalAlignment.Center }
            Label { text: (ListItemData.reactions && ListItemData.reactions[1]) ? ("+" + ListItemData.reactions[1].count) : ""; textStyle { fontSize: FontSize.Small; color: rowRoot.isDark ? Color.create("#FFFFFF") : Color.create("#444444") } leftMargin: 4; verticalAlignment: VerticalAlignment.Center }
        }
        Container {
            visible: !!(ListItemData.reactions && ListItemData.reactions.length > 2)
            rightMargin: 4
            background: (ListItemData.reactions && ListItemData.reactions[2] && ListItemData.reactions[2].mine)
                ? Color.create("#b8c4cc") : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e2e2e2"))
            topPadding: 6; bottomPadding: 6; leftPadding: 12; rightPadding: 12
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            gestureHandlers: [ TapHandler { onTapped: {
                if (ListItemData.reactions && ListItemData.reactions[2])
                    rowRoot.ListItem.view.doSendReaction(rowRoot.rxMsgId, rowRoot.rxCliMsgId, rowRoot.rxMsgType, ListItemData.reactions[2].icon);
            } } ]
            Label { text: (ListItemData.reactions && ListItemData.reactions[2]) ? ListItemData.reactions[2].emoji : ""; textStyle.fontSize: FontSize.Medium; verticalAlignment: VerticalAlignment.Center }
            Label { text: (ListItemData.reactions && ListItemData.reactions[2]) ? ("+" + ListItemData.reactions[2].count) : ""; textStyle { fontSize: FontSize.Small; color: rowRoot.isDark ? Color.create("#FFFFFF") : Color.create("#444444") } leftMargin: 4; verticalAlignment: VerticalAlignment.Center }
        }
        Container {
            visible: !!(ListItemData.reactions && ListItemData.reactions.length > 3)
            rightMargin: 4
            background: (ListItemData.reactions && ListItemData.reactions[3] && ListItemData.reactions[3].mine)
                ? Color.create("#b8c4cc") : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e2e2e2"))
            topPadding: 6; bottomPadding: 6; leftPadding: 12; rightPadding: 12
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            gestureHandlers: [ TapHandler { onTapped: {
                if (ListItemData.reactions && ListItemData.reactions[3])
                    rowRoot.ListItem.view.doSendReaction(rowRoot.rxMsgId, rowRoot.rxCliMsgId, rowRoot.rxMsgType, ListItemData.reactions[3].icon);
            } } ]
            Label { text: (ListItemData.reactions && ListItemData.reactions[3]) ? ListItemData.reactions[3].emoji : ""; textStyle.fontSize: FontSize.Medium; verticalAlignment: VerticalAlignment.Center }
            Label { text: (ListItemData.reactions && ListItemData.reactions[3]) ? ("+" + ListItemData.reactions[3].count) : ""; textStyle { fontSize: FontSize.Small; color: rowRoot.isDark ? Color.create("#FFFFFF") : Color.create("#444444") } leftMargin: 4; verticalAlignment: VerticalAlignment.Center }
        }
        Container {
            visible: !!(ListItemData.reactions && ListItemData.reactions.length > 4)
            rightMargin: 4
            background: (ListItemData.reactions && ListItemData.reactions[4] && ListItemData.reactions[4].mine)
                ? Color.create("#b8c4cc") : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e2e2e2"))
            topPadding: 6; bottomPadding: 6; leftPadding: 12; rightPadding: 12
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            gestureHandlers: [ TapHandler { onTapped: {
                if (ListItemData.reactions && ListItemData.reactions[4])
                    rowRoot.ListItem.view.doSendReaction(rowRoot.rxMsgId, rowRoot.rxCliMsgId, rowRoot.rxMsgType, ListItemData.reactions[4].icon);
            } } ]
            Label { text: (ListItemData.reactions && ListItemData.reactions[4]) ? ListItemData.reactions[4].emoji : ""; textStyle.fontSize: FontSize.Medium; verticalAlignment: VerticalAlignment.Center }
            Label { text: (ListItemData.reactions && ListItemData.reactions[4]) ? ("+" + ListItemData.reactions[4].count) : ""; textStyle { fontSize: FontSize.Small; color: rowRoot.isDark ? Color.create("#FFFFFF") : Color.create("#444444") } leftMargin: 4; verticalAlignment: VerticalAlignment.Center }
        }
        Container {
            visible: !!(ListItemData.reactions && ListItemData.reactions.length > 5)
            background: (ListItemData.reactions && ListItemData.reactions[5] && ListItemData.reactions[5].mine)
                ? Color.create("#b8c4cc") : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e2e2e2"))
            topPadding: 6; bottomPadding: 6; leftPadding: 12; rightPadding: 12
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            gestureHandlers: [ TapHandler { onTapped: {
                if (ListItemData.reactions && ListItemData.reactions[5])
                    rowRoot.ListItem.view.doSendReaction(rowRoot.rxMsgId, rowRoot.rxCliMsgId, rowRoot.rxMsgType, ListItemData.reactions[5].icon);
            } } ]
            Label { text: (ListItemData.reactions && ListItemData.reactions[5]) ? ListItemData.reactions[5].emoji : ""; textStyle.fontSize: FontSize.Medium; verticalAlignment: VerticalAlignment.Center }
            Label { text: (ListItemData.reactions && ListItemData.reactions[5]) ? ("+" + ListItemData.reactions[5].count) : ""; textStyle { fontSize: FontSize.Small; color: rowRoot.isDark ? Color.create("#FFFFFF") : Color.create("#444444") } leftMargin: 4; verticalAlignment: VerticalAlignment.Center }
        }
    }

    Container { preferredWidth: rowRoot.padRight; minWidth: rowRoot.padRight; maxWidth: rowRoot.padRight }
}
