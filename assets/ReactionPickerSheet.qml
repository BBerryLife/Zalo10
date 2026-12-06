import bb.cascades 1.4
import bb.system 1.2
import QtQuick 1.0

// Backed by bb::system::SystemListDialog. The root is a QtObject because the dialog's default property is
// "buttons", so it cannot host a Timer or other children. Rows are text-only, so each starts with its system
// emoji. Needs "import bb.system 1.3" for dismissOnSelection.
QtObject {
    id: root

    property string pendingMsgId: ""
    property string pendingCliMsgId: ""
    property int    pendingMsgType: 0

    // Order must match the appendItem() calls in openFor(): index N is what selectedIndices[0] reports.
    property variant reactionIcons: ["like", "heart", "haha", "wow", "cry", "angry"]

    signal reacted(string msgId, string cliMsgId, int msgType, string icon)

    // When the dialog was last shown (ms). A finish that arrives right after show() is not a tap (see onFinished).
    property double shownAt: 0

    // existingIcon is only marked with a check in its label. It is NOT pre-selected: a pre-selected row in a
    // dismissOnSelection list dialog made the dialog finish by itself with that row selected, which doSendReaction()
    // read as "tapped the same reaction again" and removed the reaction just given (the second reaction on a message
    // closed the dialog and undid the first one).
    function openFor(msgId, cliMsgId, msgType, existingIcon) {
        root.pendingMsgId    = msgId || "";
        root.pendingCliMsgId = cliMsgId || "";
        root.pendingMsgType  = msgType || 0;

        dlg.clearList();
        var cur = existingIcon || "";
        var tick = "  \u2713";
        dlg.appendItem("\ud83d\udc4d  " + qsTr("Like")      + (cur === "like"  ? tick : ""), true, false);
        dlg.appendItem("\u2764\ufe0f  " + qsTr("Heart")     + (cur === "heart" ? tick : ""), true, false);
        dlg.appendItem("\ud83d\ude04  " + qsTr("Haha")      + (cur === "haha"  ? tick : ""), true, false);
        dlg.appendItem("\ud83d\ude31  " + qsTr("Surprised") + (cur === "wow"   ? tick : ""), true, false);
        dlg.appendItem("\ud83d\ude2d  " + qsTr("Sad")       + (cur === "cry"   ? tick : ""), true, false);
        dlg.appendItem("\ud83d\ude21  " + qsTr("Angry")     + (cur === "angry" ? tick : ""), true, false);

        root.shownAt = new Date().getTime();
        dlg.show();
    }

    property SystemListDialog dlgObj: SystemListDialog {
        id: dlg

        title: qsTr("Reactions")
        selectionMode: ListSelectionMode.Single
        dismissOnSelection: true
        confirmButton.label: ""

        onFinished: {
            // Nobody taps a row within 300 ms of the dialog appearing: that is the dialog closing itself.
            if (new Date().getTime() - root.shownAt < 300) return;
            if (dlg.selectedIndices && dlg.selectedIndices.length > 0) {
                var idx = dlg.selectedIndices[0];
                if (idx >= 0 && idx < root.reactionIcons.length) {
                    var iconId = root.reactionIcons[idx];
                    root.reacted(root.pendingMsgId, root.pendingCliMsgId,
                                 root.pendingMsgType, iconId);
                }
            }
        }
    }
}
