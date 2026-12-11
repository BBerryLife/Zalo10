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
            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(2); leftPadding: ui.du(2); rightPadding: ui.du(2)
                DropDown {
                    id: bubbleDrop
                    title: qsTr("Chat bubbles")
                    property bool ready: false
                    Option { text: qsTr("Merged"); description: qsTr("Consecutive messages from the same sender share one bubble, as in BBM"); value: "merged" }
                    Option { text: qsTr("Separate"); description: qsTr("One bubble for every message"); value: "separate" }
                    onSelectedOptionChanged: {
                        if (ready && selectedOption) app.setBubbleStyle(selectedOption.value);
                    }
                }
            }
            SettingsToggleRow {
                id: compactRow
                title: qsTr("Compact Mode")
                description: qsTr("Chat view without message bubbles: text, pictures, files and links are drawn straight on the background with tighter spacing.")
                onUserToggled: { app.setCompactMode(value); }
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
        compactRow.checked = app.getCompactMode();
        recalledRow.checked = app.getShowRecalledMessages();
        moreEmojiRow.checked = app.getMoreEmoji();
        var lang = app.getLanguage();
        for (var i = 0; i < languageDrop.count(); i++) {
            if (languageDrop.at(i).value === lang) { languageDrop.selectedIndex = i; break; }
        }
        languageDrop.ready = true;
        var bs = app.getBubbleStyle();
        for (var j = 0; j < bubbleDrop.count(); j++) {
            if (bubbleDrop.at(j).value === bs) { bubbleDrop.selectedIndex = j; break; }
        }
        bubbleDrop.ready = true;
    }
}
