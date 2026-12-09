import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// First capture (the chat as it is): opens the editor. The editor's own second capture (Done) is ignored here
// because captureRequested is already false by then.
Connections {
    target: app

    onScreenCaptured: {
        if (!chatViewPage.captureRequested) return;
        chatViewPage.captureRequested = false;
        chatViewPage.getCaptureSheet().openWith(path, imgWidth, imgHeight);
    }
    onScreenCaptureFailed: {
        if (!chatViewPage.captureRequested) return;
        chatViewPage.captureRequested = false;
        errorToast.body = qsTr("Could not capture the screen");
        errorToast.show();
    }
}
