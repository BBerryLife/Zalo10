import bb.cascades 1.4
import bb.cascades.pickers 1.0
import bb.system 1.0
import QtQuick 1.0

FilePicker {
    type: FileType.Picture
    mode: FilePickerMode.Picker
    title: qsTr("Select Picture")
    onFileSelected: {
        var path = selectedFiles[0];
        var cachedPath = zService.cacheLocalImage(path);
        var fname = path.substring(path.lastIndexOf('/') + 1);
        chatViewPage.pendingReplyMsgId      = "";
        chatViewPage.pendingReplyCliMsgId   = "";
        chatViewPage.pendingReplyOwnerId    = "";
        chatViewPage.pendingReplySenderName = "";
        chatViewPage.pendingReplyContent    = "";
        chatViewPage.pendingReplyMsgType    = 0;
        chatViewPage.pendingReplyTs         = "";
        chatViewPage.pendingAttachPath = cachedPath;
        chatViewPage.pendingAttachName = fname;
        inputField.requestFocus();
        sendAction.enabled = true;
    }
}
