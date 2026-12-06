import bb.cascades 1.4
import bb.cascades.pickers 1.0
import bb.system 1.0
import QtQuick 1.0

FilePicker {
    type: FileType.Video
    mode: FilePickerMode.Picker
    title: qsTr("Select Video")
    onFileSelected: {
        var path = selectedFiles[0];
        var ext  = path.substring(path.lastIndexOf('.') + 1).toLowerCase();
        if (ext !== "mp4") {
            errorToast.body = qsTr("Only .mp4 videos are supported");
            errorToast.show();
            return;
        }
        var fname = path.substring(path.lastIndexOf('/') + 1);
        var mf = {
            msgId:    "local_video_" + new Date().getTime(),
            content:  JSON.stringify({ fileName: fname, href: "", fileSize: 0 }),
            msgType:  3,
            isMine:   true,
            isGroup:  chatViewPage.isGroup,
            senderId: "self",
            dName:    chatViewPage.selfName,
            ts:       String(new Date().getTime()),
            selfName: chatViewPage.selfName
        };
        chatViewPage.seedRow(mf);
        msgModel.append(mf);
        chatViewPage.rebuildGroups(true, null, msgModel.size() - 1);
        msgList.uploadVideoActive = true;
        msgList.uploadVideoPercent = 0;
        zService.sendVideo(chatViewPage.threadId, path, chatViewPage.isGroup);
    }
}
