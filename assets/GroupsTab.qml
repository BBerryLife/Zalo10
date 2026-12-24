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
    // Swipe back (the system peek / pop) only for a chat in slim view, which has no Back button.
    peekEnabled: groupsNav.top ? groupsNav.top.slimChat === true : false

    property string selfName: ""
    property string selfAvatar: ""
    signal onUnreadMessage()
    property variant currentPage: null
    property variant activeQmPage: null
    property variant activeGroupBoardPage: null
    property bool searchVisible: false
    property string searchText: ""
    property bool refreshCooldown: false
    property bool isDark: app.getDarkTheme()
    // The group that was just created, opened by openNewGroupTimer.
    property string pendingGroupId: ""
    property string pendingGroupName: ""
    property string pendingGroupAvatar: ""
    // Number of groups, shown as the Groups tab subtitle ("N Groups") by main.qml.
    property int groupCount: 0
    // Grid (default) or list view, and how many tiles per row the grid has (Settings > Appearance).
    property bool listMode: app.getViewMode("groups") === "list"
    property int  gridColumns: app.getGridColumns()
    property int  nameMax: gridColumns === 4 ? 9 : (gridColumns === 3 ? 13 : 22)
    property variant nameFontSize: gridColumns === 2 ? FontSize.Small : (gridColumns === 3 ? FontSize.XSmall : FontSize.XXSmall)
    // The group list is fetched by this tab (fetchConversations) and saved; the groups that have messages and the
    // pinned ones are added to it, and a pinned group (or one without a name) that the list lacks is asked for
    // on its own through fetchGroupInfo(). extraGroups: groups resolved that way ({ id: { threadId, name, avatar } });
    // infoQueue / infoAsked pace it.
    property variant extraGroups: ({})
    property variant infoQueue: []
    property variant infoAsked: ({})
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
                if (groupsNav.pendingPos >= groupsNav.pendingTotal) groupAppendTimer.stop();
            }
        },
        Timer {
            // Rebuilds the list shortly after something changed (new group, name, pin), once for a burst.
            id: groupsReloadTimer
            interval: 400
            repeat: false
            onTriggered: groupsNav.reloadGroups()
        },
        Timer {
            // One fetchGroupInfo() at a time for the groups that need it (paced, see askGroupInfo).
            id: groupInfoTimer
            interval: 1200
            repeat: true
            onTriggered: {
                var q = groupsNav.infoQueue;
                if (q.length === 0) { groupInfoTimer.stop(); return; }
                groupsNav.infoQueue = q.slice(1);
                zService.fetchGroupInfo(q[0]);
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
    property int pendingTotal: 0   // pendingRows.length (reading pendingRows copies the whole array)
    property bool pendingRestore: false

    // Forwarders to GroupsLogic.
    function appendPending(n) { return groupsLogic.appendPending(n); }
    function requestVisibleAvatars() { return groupsLogic.requestVisibleAvatars(); }
    onListModeChanged: { groupsNav.requestVisibleAvatars(); }
    function buildGroups(threads, restoreAvatars) { return groupsLogic.buildGroups(threads, restoreAvatars); }
    function applyAvatar(tid, localPath) { return groupsLogic.applyAvatar(tid, localPath); }
    function filterList() { return groupsLogic.filterList(); }
    function formatTime(timestamp) { return ChatFormat.formatTime(timestamp); }
    function extractFileName(content) { return ChatFormat.extractFileName(content); }
    function msgSnippet(mt, content) { return groupsLogic.msgSnippet(mt, content); }
    function lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName) { return groupsLogic.lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName); }
    function openThread(threadId, isGroup, nameOverride, avatarOverride) { return groupsLogic.openThread(threadId, isGroup, nameOverride, avatarOverride); }

    function localThreads() { return groupsLogic.localThreads(); }
    function reloadGroups() { return groupsLogic.reloadGroups(); }
    function askGroupInfo(gid) { return groupsLogic.askGroupInfo(gid); }
    function rememberGroup(gid, name, avatar) { return groupsLogic.rememberGroup(gid, name, avatar); }

    // A group picked in the grid or the list.
    function openGroupRow(item) {
        if (!item) return;
        var page = groupsDef.createObject();
        if (!page) return;
        page.threadId   = item.threadId || "";
        page.threadName = item.name || "Group";
        page.isGroup    = true;
        var av = item.localAvatar || item.avatar || "";
        if (av.length === 0) av = "asset:///images/GroupsTab/default_group.png";
        page.avatarUrl  = av;
        page.selfName   = groupsNav.selfName;
        groupsNav.push(page);
        groupsNav.currentPage = page;
        groupQmTriggerConn.target = page;
        groupBoardTriggerConn.target = page;
        page.startChat();
    }

    // The tab is built the first time it is selected (main.qml), after the login signal has gone by: show the saved
    // list at once, then fetch the group list (what the login handler of GroupsServiceConnections does).
    onCreationCompleted: {
        groupsNav.reloadGroups();
        if (zService.loggedIn) {
            groupsNav.refreshCooldown = true;
            groupsRefreshCooldownTimer.restart();
            if (zService.groupsFetchedThisSession()) {
                // The list was fetched and saved at login (main.qml): it is already what reloadGroups() showed.
            } else if (zService.isFetchingGroups()) {
                // The login fetch is still running: onConversationsReady fills the list when it ends.
                if (groupModel.size() === 0) groupsLoading.visible = true;
            } else {
                if (groupModel.size() === 0) groupsLoading.visible = true;
                zService.fetchConversations();
            }
        }
    }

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
        // The navigation pane does not delete a page it popped, so every chat ever opened stayed alive with all its rows
        // and kept reacting to every service signal. Empty the left chat page: it then ignores all signals (they are
        // filtered by threadId) and gives its rows and caches back.
        if (page && typeof page.flushPendingImages === "function") page.threadId = "";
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
                key: "t"
                onTriggered: { (groupsNav.listMode ? groupList : groupGrid).scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "b"
                onTriggered: { (groupsNav.listMode ? groupList : groupGrid).scrollToPosition(ScrollPosition.End, ScrollAnimation.Default); }
            },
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
                    groupsNav.infoAsked = {};
                    groupsLoading.visible = true;
                    zService.fetchConversations();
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
                                // Typing: filter once the user pauses; clearing the box shows the list at once.
                                if (groupsNav.searchVisible) groupsSearchTimer.restart();
                                else { groupsSearchTimer.stop(); groupsNav.filterList(); }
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

            // Grid view (default): square tiles like the Contacts tab, avatar with the name over it. No pin icon yet.
            ListView {
                id: groupGrid
                scrollRole: groupsNav.listMode ? ScrollRole.None : ScrollRole.Main
                visible: !groupsNav.listMode
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                layout: GridListLayout {
                    columnCount: groupsNav.gridColumns
                    cellAspectRatio: groupsNav.gridColumns === 2 ? 1.6 : 1.0
                    headerMode: ListHeaderMode.None
                    horizontalCellSpacing: ui.du(2.0)
                    verticalCellSpacing:   ui.du(2.0)
                }

                property variant navPane: groupsNav
                property int     nameMax: groupsNav.nameMax
                property variant nameFontSize: groupsNav.nameFontSize

                // The view that is not shown gets an empty model, so it builds no items.
                dataModel: groupsNav.listMode ? emptyGroupsModel : (groupsNav.searchVisible ? searchModel : groupModel)

                attachedObjects: [
                    ListScrollStateHandler {
                        id: groupGridScroll
                        onFirstVisibleItemChanged: groupsNav.requestVisibleAvatars()
                    }
                ]

                listItemComponents: [
                    ListItemComponent {
                        type: ""
                        Container {
                            id: groupCell
                            horizontalAlignment: HorizontalAlignment.Fill
                            verticalAlignment:   VerticalAlignment.Fill
                            layout: DockLayout {}

                            ImageView {
                                imageSource: (ListItemData.localAvatar && ListItemData.localAvatar.length > 0)
                                    ? ListItemData.localAvatar
                                    : "asset:///images/GroupsTab/default_group.png"
                                horizontalAlignment: HorizontalAlignment.Fill
                                verticalAlignment:   VerticalAlignment.Fill
                                scalingMethod: ScalingMethod.AspectFill
                            }

                            Container {
                                preferredHeight: ui.du(5)
                                background: Color.create("#99000000")
                                verticalAlignment:   VerticalAlignment.Bottom
                                horizontalAlignment: HorizontalAlignment.Fill
                                layout: DockLayout {}
                                Label {
                                    text: {
                                        var n = ListItemData.name || "Group"
                                        var mx = groupCell.ListItem.view.nameMax
                                        return n.length > mx ? n.substring(0, mx - 1) + "…" : n
                                    }
                                    textStyle { fontSize: groupCell.ListItem.view.nameFontSize; color: Color.White }
                                    horizontalAlignment: HorizontalAlignment.Center
                                    verticalAlignment:   VerticalAlignment.Center
                                    multiline: false
                                }
                            }

                            onTouch: {
                                if (event.isUp()) groupCell.ListItem.view.navPane.openGroupRow(ListItemData);
                            }
                        }
                    }
                ]
            }

            ListView {
                id: groupList
                scrollRole: groupsNav.listMode ? ScrollRole.Main : ScrollRole.None
                visible: groupsNav.listMode
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill
                dataModel: !groupsNav.listMode ? emptyGroupsModel : (groupsNav.searchVisible ? searchModel : groupModel)

                attachedObjects: [
                    ListScrollStateHandler {
                        id: groupListScroll
                        onFirstVisibleItemChanged: groupsNav.requestVisibleAvatars()
                    }
                ]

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

                onTriggered: { groupsNav.openGroupRow(dataModel.data(indexPath)); }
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
                    groupsNav.rememberGroup(newGroupId, newName, newAvatar);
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
            ArrayDataModel { id: emptyGroupsModel },
            Timer {
                // Search runs when the user pauses typing (see filterList).
                id: groupsSearchTimer
                interval: 220
                repeat: false
                onTriggered: groupsNav.filterList()
            },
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
                onGridColumnsChanged: { groupsNav.gridColumns = columns; }
                // Settings > Appearance > Groups view (Grid / List).
                onViewModeChanged: { if (tab === "groups") groupsNav.listMode = (mode === "list"); }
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
