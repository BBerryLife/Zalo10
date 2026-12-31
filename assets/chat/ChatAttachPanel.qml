import bb.cascades 1.4
import bb.multimedia 1.0
import bb.system 1.0
import QtQuick 1.0

// BBM-style attach panel that takes the place of the input bar: a row of tabs (keyboard, camera, voice note, location, +)
// over either the attach grid or the voice note recorder.
Container {
    id: panel

    property bool isDark: false
    property string tab: ""              // "" (grid, nothing selected yet), "plus" (grid) or "mic"
    property bool recording: false
    property bool cancelling: false
    property double startedMs: 0
    property int seconds: 0
    property string recordPath: ""

    // Slides the panel up from the bottom edge (native Cascades transition, runs off the UI thread).
    animations: [
        TranslateTransition {
            id: slideUp
            toY: 0
            duration: 250
            easingCurve: StockCurve.CubicOut
        }
    ]
    function slideIn() {
        slideUp.stop();
        panel.translationY = ui.du(50);
        slideUp.fromY = ui.du(50);
        slideUp.play();
    }

    signal keyboardRequested()
    signal cameraRequested()
    signal locationRequested()
    signal itemPicked(string key)
    signal voiceRecorded(string path)

    horizontalAlignment: HorizontalAlignment.Fill
    background: panel.isDark ? Color.create("#1f1f1f") : Color.create("#f5f5f5")

    function reset() {
        if (panel.recording) panel.stopRecording(true);
        panel.tab = "";
    }

    function startRecording() {
        if (panel.recording) return;
        var now = new Date().getTime();
        panel.recordPath = "/tmp/Voice_" + now + ".m4a";
        panel.startedMs = now;
        panel.seconds = 0;
        panel.cancelling = false;
        panel.recording = true;
        recorder.outputUrl = "file://" + panel.recordPath;
        recorder.record();
        clock.start();
    }

    // Safe to call twice: the touch events of the button also bubble up to the recorder area.
    function stopRecording(discard) {
        if (!panel.recording) return;
        panel.recording = false;
        panel.cancelling = false;
        clock.stop();
        recorder.reset();
        var tooShort = (new Date().getTime() - panel.startedMs) < 800;
        if (discard || tooShort) {
            zService.deleteLocalFile(panel.recordPath);
            if (!discard) {
                hint.body = qsTr("Touch and hold to record, release when done");
                hint.show();
            }
            return;
        }
        panel.voiceRecorded(panel.recordPath);
    }

    function touched(event) {
        if (event.isUp()) panel.stopRecording(panel.cancelling);
        else if (event.isCancel()) panel.stopRecording(true);
    }

    function clockText(s) {
        var r = s % 60;
        return Math.floor(s / 60) + ":" + (r < 10 ? "0" : "") + r;
    }

    attachedObjects: [
        AudioRecorder {
            id: recorder
            onError: {
                if (!panel.recording) return;
                panel.stopRecording(true);
                hint.body = qsTr("Recording error");
                hint.show();
            }
        },
        Timer {
            id: clock
            interval: 500
            repeat: true
            onTriggered: {
                panel.seconds = Math.floor((new Date().getTime() - panel.startedMs) / 1000);
                if (panel.seconds >= 120) panel.stopRecording(false);
            }
        },
        SystemToast {
            id: hint
            position: SystemUiPosition.MiddleCenter
        }
    ]

    Divider { topMargin: 0; bottomMargin: 0 }

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        preferredHeight: ui.du(9.5); minHeight: ui.du(9.5)
        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

        ChatAttachTab {
            icon: panel.isDark ? "asset:///images/ChatView/attach_panel/keyboard_white.png"
                               : "asset:///images/ChatView/attach_panel/keyboard_black.png"
            blueIcon: "asset:///images/ChatView/attach_panel/keyboard_blue.png"
            onPicked: { panel.keyboardRequested(); }
        }
        ChatAttachTab {
            icon: panel.isDark ? "asset:///images/ChatView/attach_panel/camera_white.png"
                               : "asset:///images/ChatView/attach_panel/camera_black.png"
            blueIcon: "asset:///images/ChatView/attach_panel/camera_blue.png"
            onPicked: { panel.stopRecording(true); panel.cameraRequested(); }
        }
        ChatAttachTab {
            icon: panel.isDark ? "asset:///images/ChatView/attach_panel/mic_white.png"
                               : "asset:///images/ChatView/attach_panel/mic_black.png"
            blueIcon: "asset:///images/ChatView/attach_panel/mic_blue.png"
            active: panel.tab === "mic"
            onPicked: { panel.tab = "mic"; }
        }
        ChatAttachTab {
            icon: panel.isDark ? "asset:///images/ChatView/attach_panel/location_white.png"
                               : "asset:///images/ChatView/attach_panel/location_black.png"
            blueIcon: "asset:///images/ChatView/attach_panel/location_blue.png"
            onPicked: { panel.stopRecording(true); panel.locationRequested(); }
        }
        ChatAttachTab {
            icon: panel.isDark ? "asset:///images/ChatView/attach_panel/plus_white.png"
                               : "asset:///images/ChatView/attach_panel/plus_black.png"
            blueIcon: "asset:///images/ChatView/attach_panel/plus_blue.png"
            active: panel.tab === "plus"
            onPicked: { panel.stopRecording(true); panel.tab = "plus"; }
        }
    }

    Divider { topMargin: 0; bottomMargin: 0 }

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        preferredHeight: ui.du(40); minHeight: ui.du(36)
        layout: DockLayout {}

        // Attach grid
        Container {
            visible: panel.tab !== "mic"
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill

            Container {
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                horizontalAlignment: HorizontalAlignment.Fill
                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                ChatAttachCell {
                    isDark: panel.isDark
                    title: qsTr("Picture")
                    icon: "asset:///images/ChatView/attach_panel/grid_pic.png"
                    onPicked: { panel.itemPicked("picture"); }
                }
                ChatAttachCell {
                    isDark: panel.isDark
                    title: qsTr("Video")
                    icon: "asset:///images/ChatView/attach_panel/grid_video.png"
                    onPicked: { panel.itemPicked("video"); }
                }
                ChatAttachCell {
                    isDark: panel.isDark
                    title: qsTr("Contact")
                    icon: "asset:///images/ChatView/attach_panel/grid_vcf.png"
                    onPicked: { panel.itemPicked("contact"); }
                }
            }
            Container {
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                horizontalAlignment: HorizontalAlignment.Fill
                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                ChatAttachCell {
                    isDark: panel.isDark
                    title: qsTr("Location")
                    icon: "asset:///images/ChatView/attach_panel/grid_location.png"
                    onPicked: { panel.locationRequested(); }
                }
                ChatAttachCell {
                    isDark: panel.isDark
                    title: qsTr("Music")
                    icon: "asset:///images/ChatView/attach_panel/grid_music.png"
                    onPicked: { panel.itemPicked("music"); }
                }
                ChatAttachCell {
                    isDark: panel.isDark
                    title: qsTr("File")
                    icon: "asset:///images/ChatView/attach_panel/grid_generic.png"
                    onPicked: { panel.itemPicked("file"); }
                }
            }
        }

        // Voice note recorder: hold the button, release to keep, slide off to cancel.
        Container {
            visible: panel.tab === "mic"
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill
            layout: DockLayout {}
            onTouch: { panel.touched(event); }

            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Top
                topPadding: ui.du(1.5)
                Label {
                    horizontalAlignment: HorizontalAlignment.Center
                    text: !panel.recording ? qsTr("Record a voice note")
                          : (panel.cancelling ? qsTr("Release to delete")
                                              : qsTr("Recording. Slide to cancel"))
                    textStyle {
                        fontSize: FontSize.Large
                        color: panel.cancelling ? Color.create("#ff3333")
                               : (panel.isDark ? Color.create("#eeeeee") : Color.create("#000000"))
                    }
                }
                Label {
                    visible: panel.recording
                    horizontalAlignment: HorizontalAlignment.Center
                    text: panel.clockText(panel.seconds)
                    textStyle.color: panel.isDark ? Color.create("#aaaaaa") : Color.create("#666666")
                }
            }

            ImageView {
                visible: !panel.recording
                horizontalAlignment: HorizontalAlignment.Right
                verticalAlignment: VerticalAlignment.Top
                translationX: -ui.du(2)
                translationY: ui.du(2)
                imageSource: "asset:///images/ChatView/attach_panel/rec_off.png"
            }
            ImageView {
                visible: panel.recording
                horizontalAlignment: HorizontalAlignment.Right
                verticalAlignment: VerticalAlignment.Top
                translationX: -ui.du(2)
                translationY: ui.du(2)
                imageSource: "asset:///images/ChatView/attach_panel/rec_on.png"
            }

            ImageView {
                visible: panel.recording
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
                translationY: ui.du(3)
                preferredWidth: ui.du(25); preferredHeight: ui.du(25)
                scalingMethod: ScalingMethod.AspectFit
                touchPropagationMode: TouchPropagationMode.None
                imageSource: "asset:///images/ChatView/attach_panel/rec_rings.png"
            }
            ImageView {
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
                translationY: ui.du(3)
                preferredWidth: ui.du(16); preferredHeight: ui.du(16)
                scalingMethod: ScalingMethod.AspectFit
                imageSource: "asset:///images/ChatView/attach_panel/rec_button.png"
                onTouch: {
                    if (event.isDown()) panel.startRecording();
                    else panel.touched(event);
                }
                onTouchExit: { if (panel.recording) panel.cancelling = true; }
                onTouchEnter: { panel.cancelling = false; }
            }
        }
    }
}
