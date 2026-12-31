import bb.cascades 1.4
import bb.system 1.2

Page {
    id: page
    property variant sheet
    titleBar: SettingsTitleBar { heading: qsTr("Notifications") }

    ScrollView {
        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            SettingsToggleRow {
                id: feedsRow
                title: qsTr("Feeds Notifications")
                description: qsTr("Show a \"Zalo10 Feeds\" notification in BlackBerry Hub when a contact changes their profile picture, cover photo, bio or birthday. Changes still appear in the Feeds tab when this is off.")
                onUserToggled: { zService.setFeedsNotifyEnabled(value); }
            }
            SettingsButtonRow {
                id: soundRow
                text: qsTr("Message Sound")
                onClicked: { page.pickSound(); }
            }
        }
    }

    // Index N of the dialog = sounds[N]; "" keeps the BBM "present" tone.
    property variant sounds: ["", "confidence", "confident", "facebook", "pop", "zalo"]
    property variant soundNames: [qsTr("Default (BBM Present)"), "Confidence", "Confident", "Facebook", "Pop", "Zalo"]

    function showSound() {
        var i = sounds.indexOf(app.getNotifySound());
        soundRow.description = soundNames[i < 0 ? 0 : i];
    }

    function pickSound() {
        var cur = app.getNotifySound();
        soundDialog.clearList();
        for (var i = 0; i < sounds.length; i++)
            soundDialog.appendItem(soundNames[i] + (sounds[i] === cur ? "  \u2713" : ""), true, false);
        soundDialog.show();
    }

    attachedObjects: [
        SystemListDialog {
            id: soundDialog
            title: qsTr("Message Sound")
            selectionMode: ListSelectionMode.Single
            dismissOnSelection: true
            confirmButton.label: ""
            onFinished: {
                if (!soundDialog.selectedIndices || soundDialog.selectedIndices.length === 0) return;
                var idx = soundDialog.selectedIndices[0];
                if (idx >= 0 && idx < page.sounds.length) {
                    app.setNotifySound(page.sounds[idx]);
                    page.showSound();
                }
            }
        }
    ]

    onCreationCompleted: {
        showSound();
        feedsRow.checked = zService.feedsNotifyEnabled();
    }
}
