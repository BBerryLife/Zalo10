import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Reaction, upload, download and contact-card signals for ChatView.
Connections {
    target: zService

    // Realtime reaction from the server (another member, or the WS echo of ours, which is a harmless re-apply).
    // icon === "" means removed. Filtered by threadId so a stale push cannot touch this screen.
    onReactionUpdated: {
        if (threadId !== chatViewPage.threadId) return;
        msgList.applyReactionRecord(msgId, uid, icon);
    }

    onVideoUploadProgress: {
        if (threadId !== chatViewPage.threadId) return;
        msgList.uploadVideoActive = (percent < 100);
        msgList.uploadVideoPercent = percent;
    }

    // Own signal so a file upload's % doesn't drive the video bubble's UI.
    onFileUploadProgress: {
        if (threadId !== chatViewPage.threadId) return;
        msgList.uploadFileActive = (percent < 100);
        msgList.uploadFilePercent = percent;
    }

    onVideoDownloadProgress: {
        msgList.updateVideoBubbleProgress(msgId, percent);
    }

    onVideoDownloadFinished: {
        msgList.updateVideoBubbleProgress(msgId, 100, true);
        if (msgList.pendingVideoOpenMsgId === msgId && msgId.length > 0) {
            app.openLocalFile(localPath);
        } else {
            downloadToast.show();
        }
        msgList.pendingVideoOpenMsgId = "";
    }

    onVideoDownloadFailed: {
        msgList.updateVideoBubbleProgress(msgId, 0, true);
        msgList.pendingVideoOpenMsgId = "";
        errorToast.body = qsTr("Video download failed") + (errorMsg && errorMsg.length > 0 ? (": " + errorMsg) : "");
        errorToast.show();
    }

    // pickContact() result: the built .vcf is sent via sendFile(). No toast on cancel, only for "error". Both
    // handlers must filter by threadId: zService is a singleton and every live ChatView page would send the file.
    onContactVcfReady: {
        if (threadId !== chatViewPage.threadId) return;
        chatViewPage.stageAttachment(path, "contact");
    }
    onContactPickError: {
        if (threadId !== chatViewPage.threadId) return;
        if (reason !== "canceled") {
            errorToast.body = qsTr("Could not get contact");
            errorToast.show();
        }
    }
}
