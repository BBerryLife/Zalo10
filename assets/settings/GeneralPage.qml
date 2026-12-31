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
            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(2); leftPadding: ui.du(2); rightPadding: ui.du(2)
                DropDown {
                    id: lookDrop
                    title: qsTr("Bubble style")
                    property bool ready: false
                    Option { text: qsTr("Default"); value: "default" }
                    Option { text: qsTr("Better"); description: qsTr("Rounded bubbles with a small tail"); value: "better" }
                    Option { text: qsTr("Old"); description: qsTr("The classic BBM speech bubbles"); value: "old" }
                    onSelectedOptionChanged: {
                        if (!ready || !selectedOption) return;
                        app.setFlag("bubbleBetter", selectedOption.value === "better");
                        app.setFlag("bubbleOld", selectedOption.value === "old");
                    }
                }
            }
            SettingsToggleRow {
                id: blueRow
                title: qsTr("My Bubbles in Colour")
                description: qsTr("Give your own bubbles a light sea-blue colour.")
                onUserToggled: { app.setFlag("blueBubbles", value); }
            }
            SettingsToggleRow {
                id: compactRow
                title: qsTr("Compact Mode")
                description: qsTr("Text messages without bubbles, in smaller type with tighter spacing. Pictures, files, links and stickers keep their usual look.")
                onUserToggled: { app.setCompactMode(value); }
            }
            SettingsToggleRow {
                id: frameRow
                title: qsTr("Active Frame Messages")
                description: qsTr("Show the newest messages on the minimized app. Off shows the Zalo10 picture.")
                onUserToggled: { app.setFlag("activeFrameMessages", value); }
            }
            SettingsToggleRow {
                id: feedsRow
                title: qsTr("Feeds")
                description: qsTr("Off stops all Feeds activity and moves the tab down above Shop.")
                onUserToggled: { app.setFlag("feedsEnabled", value); }
            }
            SettingsToggleRow {
                id: swapRow
                title: qsTr("My Messages on the Right")
                description: qsTr("Move your bubbles to the right side.")
                onUserToggled: { app.setFlag("swapBubbles", value); }
            }
            SettingsToggleRow {
                id: pinRow
                title: qsTr("Pinboard")
                description: qsTr("The pinned items bar at the top of group chats.")
                onUserToggled: { app.setFlag("showPinboard", value); }
            }
            SettingsToggleRow {
                id: slimRow
                title: qsTr("Slim Chat View")
                description: qsTr("Hide the action bar in chats. Actions move to a menu button in the header.")
                onUserToggled: { app.setFlag("slimChat", value); }
            }
            SettingsToggleRow {
                id: recalledRow
                title: qsTr("Show Recalled Messages")
                description: qsTr("Zalo10 exclusive: when someone recalls a message, keep showing what they originally sent with a \"(This message was recalled)\" tag instead of hiding it.")
                onUserToggled: { app.setShowRecalledMessages(value); }
            }
            SettingsToggleRow {
                id: speakerAnswerRow
                title: qsTr("Speaker on Answer")
                description: qsTr("Turn the loudspeaker on as soon as a call you accept connects, so you do not have to open the app to do it.")
                onUserToggled: { app.setFlag("callSpeakerOnAnswer", value); }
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
        blueRow.checked = app.getFlag("blueBubbles", false);
        lookDrop.selectedIndex = app.getFlag("bubbleOld", false) ? 2 : (app.getFlag("bubbleBetter", false) ? 1 : 0);
        lookDrop.ready = true;
        frameRow.checked = app.getFlag("activeFrameMessages", true);
        feedsRow.checked = app.getFlag("feedsEnabled", true);
        swapRow.checked = app.getFlag("swapBubbles", false);
        pinRow.checked = app.getFlag("showPinboard", true);
        slimRow.checked = app.getFlag("slimChat", false);
        recalledRow.checked = app.getShowRecalledMessages();
        speakerAnswerRow.checked = app.getFlag("callSpeakerOnAnswer", false);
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
