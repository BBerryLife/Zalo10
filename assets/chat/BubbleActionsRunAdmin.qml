// Context menu of a merged bubble (ChatBubbleRun2..8): same actions as BubbleActionsAdmin, but they act on the
// message that was pressed (rowRoot.selData) instead of the row's own data.
import bb.cascades 1.4

ActionSet {
    title: qsTr("Message")
    // Which message of the bubble the menu acts on (the one the finger went down on).
    subtitle: rowRoot.selPreview
    ActionItem {
        title: qsTr("Copy")
        imageSource: "asset:///images/ChatView/ic_copy.png"
        onTriggered: { rowRoot.ListItem.view.doCopy(rowRoot.selData.content, (rowRoot.selData.msgType === 2 || rowRoot.selData.msgType === "2"), rowRoot.selData.localImage); }
    }
    ActionItem {
        title: qsTr("Reply")
        imageSource: "asset:///images/ChatView/ic_quote_message.png"
        onTriggered: {
            rowRoot.ListItem.view.doReply(rowRoot.selData.msgId, rowRoot.selData.cliMsgId,
                rowRoot.selData.senderId, rowRoot.mine, rowRoot.selData.dName,
                rowRoot.selData.content, rowRoot.selData.msgType, rowRoot.selData.ts);
        }
    }
    ActionItem {
        title: qsTr("Reaction")
        imageSource: "asset:///images/ChatView/ic_emoticon_enabled_white.png"
        onTriggered: { rowRoot.ListItem.view.doReaction(rowRoot.selData.msgId); }
    }
    ActionItem {
        title: qsTr("Recall")
        imageSource: "asset:///images/ChatView/ic_retract_message.png"
        enabled: rowRoot.canRecall(rowRoot.selData.ts)
        onTriggered: { rowRoot.ListItem.view.doRecallMsg(rowRoot.selData.msgId, rowRoot.selData.cliMsgId, rowRoot.mine); }
    }
    ActionItem {
        title: qsTr("Forward")
        imageSource: "asset:///images/ChatView/ic_forward_message.png"
        onTriggered: { rowRoot.ListItem.view.doForward(rowRoot.selData.msgId, rowRoot.selData.content, rowRoot.selData.msgType, rowRoot.selData.ts); }
    }
    ActionItem {
        title: qsTr("Pin message")
        imageSource: "asset:///images/ChatView/ic_pin.png"
        onTriggered: {
            rowRoot.ListItem.view.doPin(rowRoot.selData.msgId, rowRoot.selData.cliMsgId,
                rowRoot.selData.senderId, rowRoot.mine, rowRoot.selData.dName,
                rowRoot.selData.content, rowRoot.selData.msgType);
        }
    }
    ActionItem {
        title: qsTr("Download")
        imageSource: "asset:///images/ChatView/ic_download.png"
        onTriggered: {
            if (rowRoot.selData.msgType === 3 || rowRoot.selData.msgType === "3") {
                var c = rowRoot.selData.content || "";
                var hKey = '"href":"';
                var hi = c.indexOf(hKey);
                var href = "";
                if (hi >= 0) {
                    hi += hKey.length;
                    var he = hi;
                    while (he < c.length && c.charAt(he) !== '"') he++;
                    href = c.substring(hi, he);
                }
                var nKey = '"fileName":"';
                var ni = c.indexOf(nKey);
                var fname = "video.mp4";
                if (ni >= 0) {
                    ni += nKey.length;
                    var ne = ni;
                    while (ne < c.length && c.charAt(ne) !== '"') ne++;
                    fname = c.substring(ni, ne) || "video.mp4";
                }
                rowRoot.ListItem.view.doDownloadVideo(rowRoot.selData.msgId, href, fname);
            } else {
                rowRoot.ListItem.view.doDownload(rowRoot.selData.msgId, rowRoot.selData.localImage);
            }
        }
    }
    ActionItem {
        title: qsTr("Share")
        imageSource: "asset:///images/ChatView/ic_share.png"
        onTriggered: { rowRoot.ListItem.view.doShare(rowRoot.selData.content, (rowRoot.selData.msgType === 2 || rowRoot.selData.msgType === "2"), rowRoot.selData.localImage); }
    }
    ActionItem {
        title: qsTr("Delete for me only")
        imageSource: "asset:///images/ChatView/action_delete.png"
        onTriggered: { rowRoot.ListItem.view.doDeleteForMe(rowRoot.selData.msgId, rowRoot.selData.cliMsgId, rowRoot.selData.senderId); }
    }
    DeleteActionItem {
        title: qsTr("Delete")
        imageSource: "asset:///images/ChatView/action_delete.png"
        onTriggered: { rowRoot.ListItem.view.doDeleteMsg(rowRoot.selData.msgId); }
    }
}
