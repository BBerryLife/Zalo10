import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub
import "lists/chatformat.js" as ChatFormat

NavigationPane {
    id: groupsNav
    signal myProfileRequested()
    signal phoneSyncRequested()
    peekEnabled: false

    property string selfName: ""
    property string selfAvatar: ""
    signal onUnreadMessage()
    property variant currentPage: null
    property variant activeQmPage: null
    property variant activeGroupBoardPage: null
    property bool searchVisible: false
    property string searchText: ""
    property variant allGroups: []
    property bool refreshCooldown: false
    property bool isDark: app.getDarkTheme()
    // The group that was just created, opened by openNewGroupTimer.
    property string pendingGroupId: ""
    property string pendingGroupName: ""
    property string pendingGroupAvatar: ""
    // Number of groups, shown as the Groups tab subtitle ("N Groups") by main.qml.
    property int groupCount: 0
    // Groups that still have unread messages (yellow pellet). main.qml shows the tab's red spark
    // while this is above 0, so the spark only goes away once those groups have been read.
    property int unreadCount: 0
    function recountUnread() {
        var n = 0;
        for (var k = 0; k < groupModel.size(); k++) {
            if (groupModel.value(k).hasUnread === true) n++;
        }
        groupsNav.unreadCount = n;
    }

    attachedObjects: [
        GroupsLogic { id: groupsLogic },
        Timer {
            id: groupsRefreshCooldownTimer
            interval: 11000
            repeat: false
            onTriggered: groupsNav.refreshCooldown = false
        },
        // No ChatView warm-up at start-up: the first chat opens a little slower instead of slowing every start.
        Timer {
            id: groupAppendTimer
            interval: 40
            repeat: true
            onTriggered: {
                groupsNav.appendPending(100);
                if (groupsNav.pendingPos >= groupsNav.pendingRows.length) groupAppendTimer.stop();
            }
        },
        Timer {
            // Hands avatar requests to zService at a steady pace (see lists/avatarhub.js).
            id: groupAvatarPaceTimer
            interval: 300   // = AvatarHub.TICK_MS
            repeat: true
            onTriggered: {
                if (AvatarHub.drain("groups", zService, Date.now()) === 0) groupAvatarPaceTimer.stop();
            }
        }
    ]

    property variant lastThreads: []

    // Same slice-by-slice append as the Chats tab.
    property variant pendingRows: []
    property int pendingPos: 0
    property bool pendingRestore: false

    // Forwarders to GroupsLogic.
    function appendPending(n) { return groupsLogic.appendPending(n); }
    function buildGroups(threads, restoreAvatars) { return groupsLogic.buildGroups(threads, restoreAvatars); }
    function applyAvatar(tid, localPath) { return groupsLogic.applyAvatar(tid, localPath); }
    function filterList() { return groupsLogic.filterList(); }
    function formatTime(timestamp) { return ChatFormat.formatTime(timestamp); }
    function extractFileName(content) { return ChatFormat.extractFileName(content); }
    function msgSnippet(mt, content) { return groupsLogic.msgSnippet(mt, content); }
    function lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName) { return groupsLogic.lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName); }
    function openThread(threadId, isGroup, nameOverride, avatarOverride) { return groupsLogic.openThread(threadId, isGroup, nameOverride, avatarOverride); }

    function firstUnpinnedIndex() {
        var n = 0;
        for (var k = 0; k < groupModel.size(); k++) {
            if (groupModel.value(k).isPinned) n++; else break;
        }
        return n;
    }

    onCurrentPageChanged: {
        if (!currentPage) return;
        popWatcher.target = currentPage;
    }

    onPopTransitionEnded: {
        // The group info / profile pages sit on top of a chat that stays active.
        if (page && page.auxPage === true) return;
        zService.clearActiveThread();
    }

    onPushTransitionEnded: {
        if (page && typeof page.flushPendingImages === "function") {
            page.pageVisible = true;
            page.flushPendingImages();
        }
    }

    Page {
        id: groupsPage

        titleBar: ProfileTitleBar {
            selfName:   groupsNav.selfName
            selfAvatar: groupsNav.selfAvatar
            profileHandled: true
            onProfileClicked: groupsNav.myProfileRequested()
            addIcon: "asset:///images/GroupsTab/ic_create_group_disabled.png"
            addDialogTitle: "Create Group"
            addHandled: true
            onAddClicked: groupsNav.openCreateGroup()
        }

        shortcuts: [
            Shortcut {
                key: "s"
                onTriggered: { groupsSearchField.requestFocus(); }
            }
        ]

        actions: [
            ActionItem {
                title: qsTr("Sync Messages")
                imageSource: "asset:///images/GroupsTab/ic_cloud_sync.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: { groupsNav.phoneSyncRequested() }
            },
            ActionItem {
                title: groupsNav.refreshCooldown ? qsTr("Please wait...") : qsTr("Refresh")
                enabled: !groupsNav.refreshCooldown
                imageSource: "asset:///images/GroupsTab/ic_sync.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    if (groupsNav.refreshCooldown) return;
                    groupsNav.refreshCooldown = true;
                    groupsRefreshCooldownTimer.restart();
                    groupAppendTimer.stop();
                    groupModel.clear();
                    AvatarHub.invalidate("groups");
                    zService.fetchConversations();
                    groupsLoading.visible = true;
                }
            }
        ]

        content: Container {
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill

            FocusSink {}

            // Search box under the header, drawn with a visible border. Colours follow the theme
            // (Settings > Dark Theme) live, through groupsNav.isDark.
            Container {
                background: groupsNav.isDark ? Color.create("#000000") : Color.create("#f2f2f2")
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(1.0); bottomPadding: ui.du(1.0)
                leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                Container {
                    background: groupsNav.isDark ? Color.create("#3a3a3a") : Color.create("#9a9a9a")
                    horizontalAlignment: HorizontalAlignment.Fill
                    topPadding: ui.du(0.2); bottomPadding: ui.du(0.2)
                    leftPadding: ui.du(0.2); rightPadding: ui.du(0.2)
                    Container {
                        background: groupsNav.isDark ? Color.create("#1a1a1a") : Color.White
                        horizontalAlignment: HorizontalAlignment.Fill
                        TextField {
                            id: groupsSearchField
                            hintText: qsTr("Search groups...")
                            backgroundVisible: false
                            horizontalAlignment: HorizontalAlignment.Fill
                            textStyle.color: groupsNav.isDark ? Color.White : Color.Black
                            onTextChanging: {
                                groupsNav.searchText = text;
                                groupsNav.searchVisible = (text.trim().length > 0);
                                groupsNav.filterList();
                            }
                            onCreationCompleted: {
                                inputMode.type = TextInputFlag.AutoCapitalizationOff | TextInputFlag.AutoCorrectionOff | TextInputFlag.SpellCheckOff | TextInputFlag.PredictionOff;
                            }
                        }
                    }
                }
            }

            Container {
            layout: DockLayout {}
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill

            ListView {
                id: groupList
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill
                dataModel: groupsNav.searchVisible ? searchModel : groupModel

                property bool isDark: app.getDarkTheme()   // read by rows through ListItem.view
                function itemType(data, indexPath) { return "item"; }

                // Long-press "Mark as Read / Unread": Hub item, pellet and official Zalo all follow (ZaloService).
                function toggleUnread(indexPath) {
                    var d = dataModel.data(indexPath);
                    if (!d) return;
                    var tid = d.threadId || "";
                    if (tid.length === 0) return;
                    if (d.hasUnread === true) zService.markThreadReadUser(tid, true);
                    else zService.markThreadUnreadUser(tid, true, d.name || "", d.lastMessage || "", String(d.sortTs || 0));
                }

                // Proxy: delegates can't resolve groupsNav (ReferenceError); they go through
                // ListItem.view.lastMessagePreview().
                function lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName) {
                    return groupsNav.lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName);
                }

                listItemComponents: [
                    ListItemComponent {
                        type: "item"
                        GroupsListItem {}
                    }
                ]

                onTriggered: {
                    var t0 = Date.now();
                    var item = dataModel.data(indexPath);
                    var page = groupsDef.createObject();
                    if (!page) return;
                    page.threadId   = item.threadId || "";
                    page.threadName = item.name || "Group";
                    page.isGroup    = true;
                    var av = item.localAvatar || item.avatar || "";
                    if (av.length === 0) av = "asset:///images/GroupsTab/default_group.png";
                    page.avatarUrl  = av;
                    page.selfName   = groupsNav.selfName;
                    var t1 = Date.now();
                    groupsNav.push(page);
                    groupsNav.currentPage = page;
                    groupQmTriggerConn.target = page;
                    groupBoardTriggerConn.target = page;
                    page.startChat();
                }
            }

            ActivityIndicator {
                id: groupsLoading
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
                preferredWidth: ui.du(12)
                preferredHeight: ui.du(12)
                running: visible
                visible: false
            }
            }
        }

        attachedObjects: [
            // Create Group (same sheet as Invite More in a one-to-one chat, started with nobody ticked).
            GroupInviteSheet {
                id: groupCreateSheet
                isDark: groupsNav.isDark
                onGroupCreated: {
                    groupsNav.pendingGroupId     = newGroupId;
                    groupsNav.pendingGroupName   = newName;
                    groupsNav.pendingGroupAvatar = newAvatar;
                    zService.fetchConversations();
                    openNewGroupTimer.restart();
                }
            },
            Timer {
                // Opens the new group a moment after the sheet has closed, not from inside its own signal.
                id: openNewGroupTimer
                interval: 200
                repeat: false
                onTriggered: groupsNav.openThread(groupsNav.pendingGroupId, true, groupsNav.pendingGroupName, groupsNav.pendingGroupAvatar)
            },
            ArrayDataModel {
                id: groupModel
                onItemAdded:    { unreadRecountTimer.restart(); }
                onItemRemoved:  { unreadRecountTimer.restart(); }
                onItemUpdated:  { unreadRecountTimer.restart(); }
                onItemsChanged: { unreadRecountTimer.restart(); }
            },
            Timer {
                id: unreadRecountTimer
                interval: 250
                repeat: false
                onTriggered: { groupsNav.recountUnread(); }
            },
            ArrayDataModel { id: searchModel },
            ComponentDefinition {
                id: groupsDef
                source: "asset:///ChatView.qml"
            },
            ComponentDefinition {
                id: qmPageDef
                source: "asset:///QuickMessagesSheet.qml"
            },
            ComponentDefinition {
                id: groupBoardPageDef
                source: "asset:///GroupBoardSheet.qml"
            },
            ComponentDefinition {
                id: profilePageDef
                source: "asset:///ProfileView.qml"
            },
            ComponentDefinition {
                id: groupInfoPageDef
                source: "asset:///GroupInfoPage.qml"
            },
            ComponentDefinition {
                id: stickerShopPageDef
                source: "asset:///sticker/StickerShopPage.qml"
            },
            ComponentDefinition {
                id: stickerSettingsPageDef
                source: "asset:///sticker/StickerSettingsPage.qml"
            },
            Connections {
                target: app
                onDarkThemeChanged: { groupsNav.isDark = dark; groupList.isDark = dark; }
            },
            Connections {
                id: groupBoardTriggerConn
                target: null
                onProfileRequestedChanged: {
                    if (!groupsNav.currentPage || !groupsNav.currentPage.profileRequested) return;
                    var cp = groupsNav.currentPage;
                    cp.profileRequested = false;
                    var pp = profilePageDef.createObject();
                    if (!pp) return;
                    var av = cp.avatarUrl || "";
                    pp.fromChat       = true;
                    pp.contactId      = cp.threadId;
                    pp.contactName    = cp.threadName;
                    if (av.indexOf("http") === 0) pp.avatarUrl = av;
                    else if (av.indexOf("asset:") !== 0) pp.avatarPath = av;
                    pp.selfName       = groupsNav.selfName;
                    pp.navigationPane = groupsNav;
                    groupsNav.push(pp);
                }
                onGroupInfoRequestedChanged: {
                    if (!groupsNav.currentPage || !groupsNav.currentPage.groupInfoRequested) return;
                    var cg = groupsNav.currentPage;
                    cg.groupInfoRequested = false;
                    var gp = groupInfoPageDef.createObject();
                    if (!gp) return;
                    var gav = cg.avatarUrl || "";
                    gp.groupName      = cg.threadName;
                    if (gav.indexOf("http") !== 0) gp.avatarPath = gav;
                    gp.selfName       = groupsNav.selfName;
                    gp.navigationPane = groupsNav;
                    gp.chatPage       = cg;
                    gp.groupId        = cg.threadId;
                    groupsNav.push(gp);
                }
                onGroupBoardRequestedChanged: {
                    if (!groupsNav.currentPage || !groupsNav.currentPage.groupBoardRequested) return;
                    groupsNav.currentPage.groupBoardRequested = false;
                    var boardPage = groupBoardPageDef.createObject();
                    if (!boardPage) return;
                    boardPage.groupId = groupsNav.currentPage.threadId;
                    boardPage.groupName = groupsNav.currentPage.threadName;
                    boardPage.groupsNavRef = groupsNav;
                    groupsNav.activeGroupBoardPage = boardPage;
                    groupsNav.push(boardPage);
                }
            },
            Connections {
                // target starts null and is assigned in openThread(): binding to groupsNav.currentPage warns
                // while it is null.
                id: groupQmTriggerConn
                target: null
                onStickerShopRequestedChanged: {
                    if (!groupsNav.currentPage || !groupsNav.currentPage.stickerShopRequested) return;
                    groupsNav.currentPage.stickerShopRequested = false;
                    var shopPage = stickerShopPageDef.createObject();
                    if (shopPage) groupsNav.push(shopPage);
                }
                onStickerSettingsRequestedChanged: {
                    if (!groupsNav.currentPage || !groupsNav.currentPage.stickerSettingsRequested) return;
                    groupsNav.currentPage.stickerSettingsRequested = false;
                    var stPage = stickerSettingsPageDef.createObject();
                    if (stPage) groupsNav.push(stPage);
                }
                onQmRequestedChanged: {
                    if (!groupsNav.currentPage || !groupsNav.currentPage.qmRequested) return;
                    groupsNav.currentPage.qmRequested = false;
                    var qmPage = qmPageDef.createObject();
                    if (!qmPage) return;
                    groupsNav.activeQmPage = qmPage;
                    groupQmInsertConn.target = qmPage;
                    groupsNav.push(qmPage);
                }
            },
            Connections {
                id: groupQmInsertConn
                target: null
                onUseInChatRequestedChanged: {
                    if (!groupsNav.activeQmPage || !groupsNav.activeQmPage.useInChatRequested) return;
                    var content = groupsNav.activeQmPage.insertRequestedContent;
                    groupsNav.pop();
                    if (groupsNav.currentPage) groupsNav.currentPage.applyQuickMessage(content);
                }
            },
            Connections {
                id: popWatcher
                target: null
                onPopRequestedChanged: {
                    if (target && target.popRequested) {
                        target.popRequested = false;
                        groupsNav.pop();
                    }
                }
            },
            GroupsServiceConnections {}
        ]
    }

    function openCreateGroup() {
        groupCreateSheet.openCreate("", "", "", "");
    }

}
