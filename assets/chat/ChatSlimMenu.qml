import bb.cascades 1.4

// Slim Chat View: the page actions as a small bordered list under the header's menu button.
Dialog {
    id: menu

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment: VerticalAlignment.Fill
        background: Color.create("#66000000")
        layout: DockLayout {}
        topPadding: ui.du(12); rightPadding: ui.du(1); bottomPadding: ui.du(2)
        gestureHandlers: TapHandler { onTapped: menu.close() }

        Container {
            horizontalAlignment: HorizontalAlignment.Right
            verticalAlignment: VerticalAlignment.Top
            preferredWidth: ui.du(44)
            background: Color.create("#2575fc")
            topPadding: 3; bottomPadding: 3; leftPadding: 3; rightPadding: 3   // the #2575fc border

            ScrollView {
                Container {
                    background: Color.create("#262626")
                    ChatMenuRow {
                        title: qsTr("Invite More")
                        icon: "asset:///images/ChatView/ic_invite_to_bbm.png"
                        onPicked: { menu.close(); chatViewPage.openInviteMore(); }
                    }
                    ChatMenuRow {
                        title: qsTr("Search")
                        icon: "asset:///images/ChatView/action_icon_search.png"
                        onPicked: { menu.close(); searchAction.triggered(); }
                    }
                    ChatMenuRow {
                        title: muteAction.title
                        icon: chatViewPage.isMuted ? "asset:///images/ChatView/ic_notifications_on.png" : "asset:///images/ChatView/ic_notifications_off.png"
                        onPicked: { menu.close(); muteAction.triggered(); }
                    }
                    ChatMenuRow {
                        visible: chatViewPage.isGroup
                        title: qsTr("Group board")
                        icon: "asset:///images/ChatView/ic_sb_notes.png"
                        onPicked: { menu.close(); groupBoardAction.triggered(); }
                    }
                    ChatMenuRow {
                        visible: !chatViewPage.isGroup
                        title: blockAction.title
                        icon: "asset:///images/ChatView/ic_block.png"
                        onPicked: { menu.close(); blockAction.triggered(); }
                    }
                    ChatMenuRow {
                        title: qsTr("Create today's event")
                        icon: "asset:///images/ChatView/ic_create_event.png"
                        onPicked: { menu.close(); createEventAction.triggered(); }
                    }
                    ChatMenuRow {
                        title: qsTr("Capture Screen")
                        icon: "asset:///images/ChatView/ic_camera.png"
                        onPicked: { menu.close(); captureAction.triggered(); }
                    }
                    ChatMenuRow {
                        title: qsTr("Clear history")
                        icon: "asset:///images/ChatView/clear_chat.png"
                        onPicked: { menu.close(); clearHistoryAction.triggered(); }
                    }
                    ChatMenuRow {
                        visible: chatViewPage.isGroup
                        title: qsTr("Leave group")
                        icon: "asset:///images/ChatView/ic_chat_leave.png"
                        onPicked: { menu.close(); leaveGroupAction.triggered(); }
                    }
                }
            }
        }
    }
}
