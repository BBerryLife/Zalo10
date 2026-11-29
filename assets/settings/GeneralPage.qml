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
                description: qsTr("The emoji panel shows BBM emoticons only. Turn this on to add the other (Android 4.3 style) emoji the system has.")
                onUserToggled: { app.setMoreEmoji(value); }
            }
            SettingsToggleRow {
                id: emojiExplorerRow
                title: qsTr("Emoji Explorer")
                description: qsTr("Developer tool: the emoji panel lists ranges of characters with their codes, to find the hidden ones that have BBM glyphs. Leave off.")
                onUserToggled: { app.setEmojiExplorer(value); }
            }
        }
    }

    onCreationCompleted: {
        recalledRow.checked = app.getShowRecalledMessages();
        moreEmojiRow.checked = app.getMoreEmoji();
        emojiExplorerRow.checked = app.getEmojiExplorer();
        var lang = app.getLanguage();
        for (var i = 0; i < languageDrop.count(); i++) {
            if (languageDrop.at(i).value === lang) { languageDrop.selectedIndex = i; break; }
        }
        languageDrop.ready = true;
    }
}
