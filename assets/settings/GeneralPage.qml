import bb.cascades 1.4

Page {
    id: page
    property variant sheet
    titleBar: SettingsTitleBar { heading: qsTr("General") }

    ScrollView {
        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            // Language names stay in their own language; only "System default" is translated.
            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(2); leftPadding: ui.du(2); rightPadding: ui.du(2)
                DropDown {
                    id: languageDrop
                    title: qsTr("Language")
                    property bool ready: false
                    Option { text: qsTr("System default"); value: "system" }
                    Option { text: "English"; value: "en" }
                    Option { text: "Ti\u1EBFng Vi\u1EC7t"; value: "vi" }
                    Option { text: "\u4E2D\u6587\uFF08\u7B80\u4F53\uFF09"; value: "zh" }
                    Option { text: "\uD55C\uAD6D\uC5B4"; value: "ko" }
                    Option { text: "\u65E5\u672C\u8A9E"; value: "ja" }
                    onSelectedOptionChanged: {
                        if (ready && selectedOption) app.setLanguage(selectedOption.value);
                    }
                }
            }
            SettingsToggleRow {
                id: recalledRow
                title: qsTr("Show Recalled Messages")
                description: qsTr("Zalo10 exclusive: when someone recalls a message, keep showing what they originally sent with a \"(This message was recalled)\" tag instead of hiding it.")
                onUserToggled: { app.setShowRecalledMessages(value); }
            }
            SettingsToggleRow {
                id: moreEmojiRow
                title: qsTr("More Emoji")
                description: qsTr("The emoji panel shows BBM emoticons, hand gestures and the heart only. Turn this on to add the other (Android 4.3 style) emoji the system has.")
                onUserToggled: { app.setMoreEmoji(value); }
            }
        }
    }

    onCreationCompleted: {
        recalledRow.checked = app.getShowRecalledMessages();
        moreEmojiRow.checked = app.getMoreEmoji();
        var lang = app.getLanguage();
        for (var i = 0; i < languageDrop.count(); i++) {
            if (languageDrop.at(i).value === lang) { languageDrop.selectedIndex = i; break; }
        }
        languageDrop.ready = true;
    }
}
