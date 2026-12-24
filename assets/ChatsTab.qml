import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub
import "lists/chatformat.js" as ChatFormat

NavigationPane {
    id: chatsNav
    // The guide is keyed by revision, not by a plain "seen" flag: installing over an older version keeps the old
    // settings, so a key that earlier builds may already have set would hide it from every updating user.
    // Bump the suffix whenever the guide gets new content that existing users should see once.
    property bool guideOn: !app.getFlag("guideShownV2", false)
    signal myProfileRequested()
    signal phoneSyncRequested()
    // Swipe back (the system peek / pop) only for a chat in slim view, which has no Back button.
    peekEnabled: chatsNav.top ? chatsNav.top.slimChat === true : false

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

    property bool searchVisible: false
    // Which conversations the list shows: "all", "chats" (1-1), "groups" or "unread". Chosen in the drop-down
    // above the first row (friendList.leadingVisual).
    property string filterMode: "all"
    // The list shows searchModel (search text and / or a filter applied) instead of the whole friendModel.
    property bool listFiltered: (chatsNav.searchVisible && chatsNav.searchText.trim().length > 0) || chatsNav.filterMode !== "all"
    property bool refreshCooldown: false
    property string searchText: ""
    // Chats whose online dot is lit, shown as the Chats tab subtitle ("N Active Chats") by main.qml.
    // Maintained by friendList.setOnline() / startPresence().
    property int onlineChatCount: 0
    // Chats that still have unread messages (yellow pellet). main.qml shows the tab's red spark
    // while this is above 0, so the spark only goes away once those chats have been read.
    property int unreadCount: 0
    // Of those, the group chats: main.qml lights the Groups tab spark from this (the Groups tab is built lazily).
    property int groupUnreadCount: 0
    function recountUnread() {
        var n = 0, g = 0;
        for (var k = 0; k < friendModel.size(); k++) {
            var rd = friendModel.value(k);
            if (rd.hasUnread === true) { n++; if (rd.isGroup === true) g++; }
        }
        // Conversations that are not shown yet (scroll-driven paging) count too.
        var waiting = chatsNav.pendingRows;
        for (var w = chatsNav.pendingPos; w < waiting.length; w++) {
            if (waiting[w].hasUnread === true) { n++; if (waiting[w].isGroup === true) g++; }
        }
        chatsNav.unreadCount = n;
        chatsNav.groupUnreadCount = g;
        // Keep the Hub (and the app icon spark) in step with what the app shows as unread.
        if (n === 0 || zService.loggedIn) zService.reconcileHubUnread();
    }
    property variant activeChatPage: null
    property variant activeQmPage: null
    property variant activeGroupBoardPage: null

    // No warm-up Timer pre-parsing ChatView.qml via createObject()+destroy(): creating and
    // destroying a parentless Page UIObject caused SIGSEGV on this runtime.

    Page {
        id: chatsPage

        titleBar: ProfileTitleBar {
            selfName:   chatsNav.selfName
            selfAvatar: chatsNav.selfAvatar
            profileHandled: true
            onProfileClicked: chatsNav.myProfileRequested()
            searchHint: "Search chats..."
            searchMode: chatsNav.searchVisible
            showSearchButton: true
            addIcon: "asset:///images/ChatsTab/ic_start_chat.png"
            addDialogTitle: "Start Chat"
            addHandled: true
            onAddClicked: chatsNav.openNewChat()
            onSearchOpened: { chatsNav.searchVisible = true; focusSearch(); }
            onSearchChanged: { chatsNav.searchText = text; chatsNav.filterList(); }
            onSearchClosed: {
                chatsNav.searchText = "";
                chatsNav.searchVisible = false;
                chatsNav.filterList();
            }
        }

        shortcuts: [
            Shortcut {
                key: "t"
                onTriggered: { friendList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "b"
                onTriggered: { friendList.scrollToPosition(ScrollPosition.End, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "s"
                onTriggered: {
                    chatsNav.searchVisible = !chatsNav.searchVisible;
                    if (!chatsNav.searchVisible) {
                        chatsNav.searchText = "";
                        chatsNav.filterList();
                    }
                }
            }
        ]

        actions: [
            ActionItem {
                title: qsTr("Start Chat")
                imageSource: "asset:///images/ChatsTab/ic_bbm.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: { chatsNav.openNewChat() }
            },
            ActionItem {
                title: qsTr("Sync Messages")
                imageSource: "asset:///images/ChatsTab/ic_cloud_sync.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: { chatsNav.phoneSyncRequested() }
            },
            ActionItem {
                title: qsTr("Mark All as Read")
                imageSource: "asset:///images/ChatsTab/ai_add_task.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: { markAllReadDialog.show() }
            },
            ActionItem {
                title: qsTr("Edit Status")
                imageSource: "asset:///images/ChatsTab/edit.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    editStatusDialog.inputField.defaultText = chatsNav.selfBio;
                    editStatusDialog.show();
                }
            },
            ActionItem {
                title: chatsNav.refreshCooldown ? qsTr("Please wait...") : qsTr("Refresh")
                enabled: !chatsNav.refreshCooldown
                imageSource: "asset:///images/ChatsTab/ic_sync.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    if (chatsNav.refreshCooldown) return;
                    chatsNav.refreshCooldown = true;
                    chatsRefreshCooldownTimer.restart();
                    // Rebuilds the list from the stored messages (unread, pins, last message) and
                    // restarts the presence lookups.
                    chatsNav.loadChats(true);
                }
            }
        ]

        content: Container {
            // The first-run guide is drawn in the page, not in a Dialog: a modal dialog blocks the swipe-down menu
            // the guide is explaining.
            layout: DockLayout {}
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill

            Container {
                layout: StackLayout { orientation: LayoutOrientation.TopToBottom }
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill

                FocusSink {}

                Container {
                layout: DockLayout {}
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill

                ListView {
                    id: friendList
                    scrollRole: ScrollRole.Main
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    // Stay on the full list until something is typed: the search model is empty before the
                    // first keystroke, which showed a blank white page on the first search.
                    dataModel: chatsNav.listFiltered ? searchModel : friendModel

                    // Online dot next to the name: lastActionTime of the first few chats, one request every 1.5s.
                    // Read by the delegate through ListItem.view (delegates can't see outer ids).
                    property variant onlineMap: ({})
                    property bool isDark: app.getDarkTheme()   // read by rows through ListItem.view

                    // Filter drop-down, as in BBM: it is part of the scrollable content, above the first row, so the list
                    // itself does the pull, the resistance and the snap. No touch handling or animation of our own.
                    leadingVisual: Container {
                        horizontalAlignment: HorizontalAlignment.Fill
                        background: friendList.isDark ? Color.create("#000000") : Color.create("#f2f2f2")
                        Container {
                            horizontalAlignment: HorizontalAlignment.Fill
                            topPadding: ui.du(1.5); bottomPadding: ui.du(1.5)
                            leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                            DropDown {
                                id: filterDrop
                                title: qsTr("Show")
                                horizontalAlignment: HorizontalAlignment.Fill
                                Option { text: qsTr("All"); value: "all"; selected: true }
                                Option { text: qsTr("Chats"); value: "chats" }
                                Option { text: qsTr("Groups"); value: "groups" }
                                Option { text: qsTr("Unread"); value: "unread" }
                                onSelectedOptionChanged: {
                                    if (selectedOption) chatsNav.setFilter(selectedOption.value);
                                }
                            }
                        }
                        Divider { topMargin: 0; bottomMargin: 0 }
                    }
                    property int     presenceIdx: 0
                    function startPresence() {
                        friendList.onlineMap = ({});
                        chatsNav.onlineChatCount = 0;
                        friendList.presenceIdx = 0;
                        presenceTimer.restart();
                    }
                    function setOnline(uid, lastMs) {
                        lastMs = Number(lastMs);
                        if (lastMs > 0 && lastMs < 100000000000) lastMs = lastMs * 1000;
                        var on = (lastMs > 0) && ((Date.now() - lastMs) < 5 * 60 * 1000);
                        var m = friendList.onlineMap;
                        if ((m[uid] === true) === on) return;
                        var nm = {};
                        for (var k in m) nm[k] = m[k];
                        nm[uid] = on;
                        friendList.onlineMap = nm;
                        var n = 0;
                        for (var ok in nm) { if (nm[ok] === true) n++; }
                        chatsNav.onlineChatCount = n;
                    }

                    function itemType(data, indexPath) { return "item"; }

                    // Long-press "Delete": same as Clear history inside the chat (messages gone, row removed).
                    function deleteChat(indexPath) {
                        var d = dataModel.data(indexPath);
                        if (!d) return;
                        var tid = d.threadId || d.uid || "";
                        if (tid.length === 0) return;
                        chatsNav.pendingDeleteTid = tid;
                        chatsNav.pendingDeleteIsGroup = (d.isGroup === true);
                        deleteChatDialog.body = qsTr("Delete all messages with ") + (d.name || d.displayName || qsTr("this chat")) + qsTr("? This only removes them for you.");
                        deleteChatDialog.show();
                    }

                    // Long-press "Mark as Read / Unread": Hub item, pellet and official Zalo all follow (ZaloService).
                    function toggleUnread(indexPath) {
                        var d = dataModel.data(indexPath);
                        if (!d) return;
                        var tid = d.threadId || d.uid || "";
                        if (tid.length === 0) return;
                        if (d.hasUnread === true) zService.markThreadReadUser(tid, d.isGroup === true);
                        else zService.markThreadUnreadUser(tid, d.isGroup === true, d.name || d.displayName || "", d.lastMessage || "", String(d.sortTs || 0));
                    }

                    // Proxy: ListItemComponent delegates cannot resolve the parent NavigationPane id, so they call
                    // ListItem.view.lastMessagePreview(...) instead.
                    function lastMessagePreview(lastMessage, lastMsg, lastMsgIsMine, lastSenderName) {
                        return chatsNav.lastMessagePreview(lastMessage, lastMsg, lastMsgIsMine, lastSenderName);
                    }

                    listItemComponents: [
                        ListItemComponent {
                            type: "item"
                            ChatsListItem {}
                        }
                    ]

                    onTriggered: {
                        chatsNav.openRow(dataModel.data(indexPath));
                    }

                    attachedObjects: [
                        ListScrollStateHandler {
                            id: friendScroll
                            // Rows added above the first one (new message, rebuild) must not leave the list a bit
                            // scrolled: go back to the first row, which also keeps the drop-down tucked away.
                            onAtBeginningChanged: {
                                if (!friendScroll.atBeginning && !friendScroll.scrolling)
                                    friendList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.None);
                            }
                            onFirstVisibleItemChanged: {
                                chatsNav.loadMoreIfNeeded();
                                chatsNav.requestVisibleAvatars();
                            }
                        }
                    ]
                }

                // Same look as the Feeds tab's "No updates yet": big title, grey sentence under it, a little above centre.
                // The list is hidden meanwhile: with no rows there is nothing to hold its leading drop-down in place,
                // so it could be dragged down to the middle of the screen. A fixed copy of the drop-down sits on top.
                Container {
                    id: chatsEmpty
                    visible: false
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    layout: DockLayout {}

                    Container {
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Center
                        leftPadding: ui.du(5); rightPadding: ui.du(5)
                        bottomPadding: ui.du(14)
                        Label {
                            text: chatsNav.filterMode === "unread" ? qsTr("No unread conversations")
                                : (chatsNav.filterMode === "groups" ? qsTr("No group conversations yet")
                                : (chatsNav.filterMode === "chats" ? qsTr("No chats yet") : qsTr("No conversations yet")))
                            horizontalAlignment: HorizontalAlignment.Center
                            textStyle.base: SystemDefaults.TextStyles.BigText
                        }
                        Label {
                            text: chatsNav.filterMode === "unread" ? qsTr("You're all caught up.")
                                : (chatsNav.filterMode === "groups" ? qsTr("Group messages appear here when they arrive.")
                                : qsTr("Tap the new chat button to start one."))
                            multiline: true
                            horizontalAlignment: HorizontalAlignment.Center
                            textStyle.textAlign: TextAlign.Center
                            textStyle.color: Color.create("#7a7a7a")
                        }
                    }

                    Container {
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Top
                        topPadding: ui.du(1.5); bottomPadding: ui.du(1.5)
                        leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                        DropDown {
                            id: emptyDrop
                            title: qsTr("Show")
                            horizontalAlignment: HorizontalAlignment.Fill
                            Option { text: qsTr("All"); value: "all"; selected: true }
                            Option { text: qsTr("Chats"); value: "chats" }
                            Option { text: qsTr("Groups"); value: "groups" }
                            Option { text: qsTr("Unread"); value: "unread" }
                            onSelectedIndexChanged: {
                                if (chatsEmpty.visible && filterDrop.selectedIndex !== emptyDrop.selectedIndex)
                                    filterDrop.selectedIndex = emptyDrop.selectedIndex;
                            }
                        }
                    }
                }
                }
            }

            GuideOverlay {
                id: guide
                visible: chatsNav.guideOn
                onFinished: { chatsNav.guideOn = false; app.setFlag("guideShownV2", true); chatsNav.syncPullHint(); }
            }

            PullFilterGuide {
                id: pullHint
                visible: false
                onFinished: { pullHint.visible = false; }
            }
        }

        attachedObjects: [
            ArrayDataModel {
                id: friendModel
                // Any change (new message, read, rebuild) re-counts the unread chats, once things settle.
                onItemAdded:    { unreadRecountTimer.restart(); }
                onItemRemoved:  { unreadRecountTimer.restart(); }
                onItemUpdated:  { unreadRecountTimer.restart(); }
                onItemsChanged: { unreadRecountTimer.restart(); }
            },
            Timer {
                id: chatsRefreshCooldownTimer
                interval: 4000
                repeat: false
                onTriggered: chatsNav.refreshCooldown = false
            },
            Timer {
                // Rebuilds the filtered list shortly after the model changed (new message, read, rename).
                id: refilterTimer
                interval: 150
                repeat: false
                onTriggered: { if (chatsNav.listFiltered) chatsNav.filterList(); }
            },
            Timer {
                id: unreadRecountTimer
                interval: 250
                repeat: false
                onTriggered: { chatsNav.recountUnread(); chatsNav.pushCover(); }
            },
            Timer {
                id: presenceTimer
                interval: 1500
                repeat: true
                onTriggered: {
                    // Online dots are for people: group rows are skipped (and do not count towards the first dozen rows).
                    while (true) {
                        if (friendList.presenceIdx >= 12 || friendList.presenceIdx >= friendModel.size()) { presenceTimer.stop(); return; }
                        var d = friendModel.value(friendList.presenceIdx);
                        friendList.presenceIdx++;
                        if (d && d.isGroup === true) continue;
                        var uid = d ? (d.threadId || d.uid || "") : "";
                        if (uid.length > 0) zService.fetchProfileDetails(uid);
                        break;
                    }
                }
            },
            Timer {
                id: friendAppendTimer
                interval: 40
                repeat: true
                onTriggered: {
                    chatsNav.appendPending(100);
                    if (chatsNav.pendingPos >= chatsNav.pendingRows.length) friendAppendTimer.stop();
                }
            },
            Timer {
                // Hands avatar requests to zService at a steady pace (see lists/avatarhub.js).
                id: avatarPaceTimer
                interval: 300   // = AvatarHub.TICK_MS
                repeat: true
                onTriggered: {
                    if (AvatarHub.drain("chats", zService, Date.now()) === 0) avatarPaceTimer.stop();
                }
            },
            Timer {
                // Fills in the name / picture of chats that have none yet (people who are not friends),
                // one profile request at a time.
                id: profileFillTimer
                interval: 1200
                repeat: true
                onTriggered: chatsNav.fillNextProfile()
            },
            NewChatSheet {
                id: newChatSheet
                isDark: friendList.isDark
                onChatRequested: chatsNav.startNewChat(threadId, name, avatar, localAvatar)
            },
            ConfirmDialog {
                id: deleteChatDialog
                title: qsTr("Delete conversation")
                confirmLabel: qsTr("Delete")
                onConfirmed: { zService.clearHistory(chatsNav.pendingDeleteTid, chatsNav.pendingDeleteIsGroup); }
            },
            ConfirmDialog {
                id: markAllReadDialog
                title: qsTr("Mark All as Read")
                body: qsTr("Mark every unread chat and group as read, here and in the official Zalo app?")
                confirmLabel: qsTr("Mark all")
                onConfirmed: { zService.markAllThreadsRead(); }
            },
            SystemPrompt {
                // Own bio (zca-js updateProfileBio). The current text is filled in by the action below.
                id: editStatusDialog
                title: qsTr("Edit Status")
                body: qsTr("Your status is shown on your Zalo profile.")
                confirmButton.label: qsTr("Save")
                cancelButton.label: qsTr("Cancel")
                inputField.emptyText: "Status"
                onFinished: {
                    if (result !== SystemUiResult.ConfirmButtonSelection) return;
                    var t = editStatusDialog.inputFieldTextEntry().replace(/^\s+|\s+$/g, "");
                    chatsNav.pendingBio = t;
                    chatsNav.bioSaving = true;
                    zService.updateProfileBio(t);
                }
            },
            SystemToast { id: statusToast },
            Timer {
                // The new group opens a moment after its sheet has closed, not from inside the sheet's own signal.
                id: openGroupTimer
                interval: 200
                repeat: false
                onTriggered: chatsNav.openThread(chatsNav.pendingGroupId, true, chatsNav.pendingGroupName, chatsNav.pendingGroupAvatar)
            },
            Connections {
                target: zService
                onSelfProfileDetails: { chatsNav.selfBio = (profile.status || "").replace(/\s+/g, " ").replace(/^\s+|\s+$/g, ""); }
                onSelfBioChanged: {
                    if (!chatsNav.bioSaving) return;
                    chatsNav.bioSaving = false;
                    if (ok) {
                        chatsNav.selfBio = chatsNav.pendingBio;
                        statusToast.body = qsTr("Status updated");
                    } else {
                        statusToast.body = qsTr("Could not update status") + (error.length > 0 ? ": " + error : "");
                    }
                    statusToast.show();
                }
            },
            ArrayDataModel { id: searchModel },
            ComponentDefinition {
                id: chatsDef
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
                onDarkThemeChanged: { friendList.isDark = dark; }
            },
            Connections {
                // target starts null and is assigned in openThread(): binding to chatsNav.activeChatPage warns
                // "Cannot assign to non-existent property" while it is null.
                id: chatPageConn
                target: null
                // Leaving a group (or similar) asks its page to close.
                onPopRequestedChanged: {
                    var pg = chatsNav.activeChatPage;
                    if (!pg || !pg.popRequested) return;
                    pg.popRequested = false;
                    chatsNav.pop();
                }
                onGroupBoardRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.groupBoardRequested) return;
                    chatsNav.activeChatPage.groupBoardRequested = false;
                    var boardPage = groupBoardPageDef.createObject();
                    if (!boardPage) return;
                    boardPage.groupId = chatsNav.activeChatPage.threadId;
                    boardPage.groupName = chatsNav.activeChatPage.threadName;
                    boardPage.groupsNavRef = chatsNav;
                    chatsNav.activeGroupBoardPage = boardPage;
                    chatsNav.push(boardPage);
                }
                onProfileRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.profileRequested) return;
                    var cp = chatsNav.activeChatPage;
                    cp.profileRequested = false;
                    var pp = profilePageDef.createObject();
                    if (!pp) return;
                    var av = cp.avatarUrl || "";
                    pp.fromChat       = true;
                    pp.contactId      = cp.threadId;
                    pp.contactName    = cp.threadName;
                    if (av.indexOf("http") === 0) pp.avatarUrl = av;
                    else if (av.indexOf("asset:") !== 0) pp.avatarPath = av;
                    pp.selfName       = chatsNav.selfName;
                    pp.navigationPane = chatsNav;
                    chatsNav.push(pp);
                }
                onGroupInfoRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.groupInfoRequested) return;
                    var cg = chatsNav.activeChatPage;
                    cg.groupInfoRequested = false;
                    var gp = groupInfoPageDef.createObject();
                    if (!gp) return;
                    var gav = cg.avatarUrl || "";
                    gp.groupName      = cg.threadName;
                    if (gav.indexOf("http") !== 0) gp.avatarPath = gav;
                    gp.selfName       = chatsNav.selfName;
                    gp.navigationPane = chatsNav;
                    gp.chatPage       = cg;
                    gp.groupId        = cg.threadId;
                    chatsNav.push(gp);
                }
                onOpenGroupRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.openGroupRequested) return;
                    var cp = chatsNav.activeChatPage;
                    cp.openGroupRequested = false;
                    chatsNav.pendingGroupId     = cp.createdGroupId;
                    chatsNav.pendingGroupName   = cp.createdGroupName;
                    chatsNav.pendingGroupAvatar = cp.createdGroupAvatar;
                    if (chatsNav.pendingGroupId.length > 0) openGroupTimer.restart();
                }
                onStickerShopRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.stickerShopRequested) return;
                    chatsNav.activeChatPage.stickerShopRequested = false;
                    var shopPage = stickerShopPageDef.createObject();
                    if (shopPage) chatsNav.push(shopPage);
                }
                onStickerSettingsRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.stickerSettingsRequested) return;
                    chatsNav.activeChatPage.stickerSettingsRequested = false;
                    var stPage = stickerSettingsPageDef.createObject();
                    if (stPage) chatsNav.push(stPage);
                }
                onQmRequestedChanged: {
                    if (!chatsNav.activeChatPage || !chatsNav.activeChatPage.qmRequested) return;
                    chatsNav.activeChatPage.qmRequested = false;
                    var qmPage = qmPageDef.createObject();
                    if (!qmPage) return;
                    chatsNav.activeQmPage = qmPage;
                    qmPageConn.target = qmPage;
                    chatsNav.push(qmPage);
                }
            },
            Connections {
                id: qmPageConn
                target: null
                onUseInChatRequestedChanged: {
                    if (!chatsNav.activeQmPage || !chatsNav.activeQmPage.useInChatRequested) return;
                    var content = chatsNav.activeQmPage.insertRequestedContent;
                    chatsNav.pop();
                    if (chatsNav.activeChatPage) chatsNav.activeChatPage.applyQuickMessage(content);
                }
            },
            ChatsServiceConnections {}
        ]
    }

    property string selfName: ""
    property string selfAvatar: ""
    signal onUnreadMessage()
    // Own status line, read from the profile; the text being saved while updateProfileBio() is under way.
    property string selfBio: ""
    property string pendingDeleteTid: ""
    property bool   pendingDeleteIsGroup: false
    property string pendingBio: ""
    property bool   bioSaving: false
    // The group that was just created from a chat, opened by openGroupTimer.
    property string pendingGroupId: ""
    property string pendingGroupName: ""
    property string pendingGroupAvatar: ""

    // People opened from the New Chat sheet (or a Hub link) before their first message: the row that
    // the first message creates takes the name / picture from here. threadId -> {name, avatar, localAvatar}.
    property variant knownPeople: ({})
    // uids whose profile (name / picture) still has to be read, and the ones already asked this session.
    property variant profileQueue: []
    property variant profileAsked: ({})

    // Big lists go into the model in slices (first slice at once, the rest every few ms) so the UI
    // thread never stalls on a few thousand appends.
    property variant pendingRows: []
    property int pendingPos: 0
    property bool pendingRestore: false
    // Scroll-driven paging: only the first pageSize conversations go into the list, the next pageSize follow when the
    // user scrolls near the end (the rest waits in pendingRows). false = old behaviour (every row, in timed slices).
    property bool pagedLoad: true
    property int  pageSize: 40

    attachedObjects: [
        ChatsLogic { id: chatsLogic }
    ]

    // Forwarders to ChatsLogic.
    function appendPending(n) { return chatsLogic.appendPending(n); }
    function takePendingRow(tid) { return chatsLogic.takePending(tid); }
    function patchPendingRow(tid, fn) { return chatsLogic.patchPending(tid, fn); }
    function loadMoreIfNeeded() { return chatsLogic.loadMoreIfNeeded(); }
    function requestVisibleAvatars() { return chatsLogic.requestVisibleAvatars(); }
    function buildChats(threads, restoreAvatars) { return chatsLogic.buildChats(threads, restoreAvatars); }
    function applyProfile(uid, profile) { return chatsLogic.applyProfile(uid, profile); }
    function isPrefixedPin(id) { return chatsLogic.isPrefixedPin(id); }
    function addPinnedRow(id, isGroup, name, avatar) { return chatsLogic.addPinnedRow(id, isGroup, name, avatar); }
    function applyGroupInfo(gid, info) { return chatsLogic.applyGroupInfo(gid, info); }
    function removeThread(tid) { return chatsLogic.removeThread(tid); }
    function personFor(tid, fallbackName, isGroup) { return chatsLogic.personFor(tid, fallbackName, isGroup); }
    function applyAvatar(tid, localPath) { return chatsLogic.applyAvatar(tid, localPath); }
    function filterList() { return chatsLogic.filterList(); }
    function openRow(item) { return chatsLogic.openRow(item); }
    function openThread(threadId, isGroup, nameHint, avatarHint) { return chatsLogic.openThread(threadId, isGroup, nameHint, avatarHint); }
    function formatTime(timestamp) { return ChatFormat.formatTime(timestamp); }
    function extractFileName(content) { return ChatFormat.extractFileName(content); }
    function msgSnippet(mt, content) { return chatsLogic.msgSnippet(mt, content); }
    function lastMessagePreview(lastMessage, lastMsg, lastMsgIsMine, lastSenderName) { return chatsLogic.lastMessagePreview(lastMessage, lastMsg, lastMsgIsMine, lastSenderName); }

    // Chats are the threads (1-1 and group) that have stored messages (zService.cachedChatThreads(), local
    // database only). Nobody is listed just for being a friend or a member, and no friend or group list is fetched.
    function loadChats(restoreAvatars) {
        chatsNav.buildChats(zService.cachedChatThreads(), restoreAvatars);
        friendList.startPresence();
    }

    // Names / pictures of people who are not in a friend list
    // isGroup: a group row asks for that one group's info (name, picture) instead of a person's profile.
    function queueProfile(uid, isGroup) {
        var akey = (isGroup === true ? "g:" : "u:") + uid;   // a pinned id of unknown kind is asked both ways
        if (!uid || uid.length === 0 || chatsNav.profileAsked[akey] === true) return;
        var asked = {};
        for (var k in chatsNav.profileAsked) asked[k] = true;
        asked[akey] = true;
        chatsNav.profileAsked = asked;
        chatsNav.profileQueue = chatsNav.profileQueue.concat([(isGroup === true ? "g:" : "u:") + uid]);
        if (!profileFillTimer.running) profileFillTimer.start();
    }
    function fillNextProfile() {
        var q = chatsNav.profileQueue;
        if (q.length === 0) { profileFillTimer.stop(); return; }
        chatsNav.profileQueue = q.slice(1);
        var id = q[0].substring(2);
        if (q[0].indexOf("g:") === 0) zService.fetchGroupInfo(id);
        else zService.fetchProfileDetails(id);
    }
    function requestAvatar(tid, url) {
        AvatarHub.enqueue("chats", tid, url);
        if (!avatarPaceTimer.running) avatarPaceTimer.start();
    }
    // The model's membership changed (row added / removed): the avatar index and the empty hint follow.
    function rowsChanged() {
        AvatarHub.invalidate("chats");
        chatsNav.requestVisibleAvatars();
        chatsNav.updateEmptyHint();
        if (chatsNav.listFiltered) chatsNav.filterList();
    }
    function refilter() { if (chatsNav.listFiltered) refilterTimer.restart(); }
    // The "nothing here" hint: no conversations at all, or none that pass the chosen filter.
    function updateEmptyHint(baseEmpty) {
        var empty = (baseEmpty === undefined) ? (friendModel.size() === 0) : baseEmpty;
        var noneForFilter = (!empty && chatsNav.filterMode !== "all"
                             && chatsNav.searchText.trim().length === 0 && searchModel.size() === 0);
        var show = empty || noneForFilter;
        if (show) emptyDrop.selectedIndex = filterDrop.selectedIndex;
        var wasShown = chatsEmpty.visible;
        chatsEmpty.visible = show;
        friendList.visible = !show;
        if (wasShown && !show) friendList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.None);
        chatsNav.syncPullHint();
    }
    // Tell the user once that the filter is pulled down from above the list; after the first-run guide, and only
    // when there is a list to pull.
    function syncPullHint() {
        if (chatsNav.guideOn || chatsEmpty.visible || friendModel.size() === 0) return;
        if (app.getFlag("filterHintShown", false)) return;
        app.setFlag("filterHintShown", true);
        pullHint.visible = true;
    }
    function setFilter(mode) {
        if (mode === chatsNav.filterMode) return;
        chatsNav.filterMode = mode;
        chatsNav.filterList();
        if (mode === "all") friendList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default);
    }
    function rememberPerson(tid, name, avatar, localAvatar) {
        if (!tid || tid.length === 0) return;
        var m = {};
        for (var k in chatsNav.knownPeople) m[k] = chatsNav.knownPeople[k];
        m[tid] = { name: name || "", avatar: avatar || "", localAvatar: localAvatar || "" };
        chatsNav.knownPeople = m;
    }
    function firstUnpinnedIndex() {
        var n = 0;
        for (var k = 0; k < friendModel.size(); k++) {
            if (friendModel.value(k).isPinned) n++; else break;
        }
        return n;
    }

    // A pinned chat that just got a message goes to the top of the pinned block.
    function firstPinnedSlot(tid) { return 0; }

    // The three newest conversations (pinned or not) for the active frame.
    function pushCover() {
        var top = [];
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if (!(d.sortTs > 0)) continue;
            var at = 0;
            while (at < top.length && top[at].sortTs >= d.sortTs) at++;
            if (at < 3) { top.splice(at, 0, d); if (top.length > 3) top.pop(); }
        }
        var out = [];
        for (var k = 0; k < top.length; k++) {
            var r = top[k];
            var tid = r.threadId || r.uid || "";
            out.push({ name: r.name || r.displayName || "",
                       text: chatsNav.lastMessagePreview(r.lastMessage, r.lastMsg, r.lastMsgIsMine, r.lastSenderName),
                       avatar: r.localAvatar || "",
                       count: r.hasUnread === true ? Math.max(1, app.unreadCount(tid)) : 0 });
        }
        app.updateCover(out, chatsNav.unreadCount);
    }

    function openNewChat() {
        newChatSheet.openSheet();
    }

    // A person picked in the New Chat sheet: open an empty chat. She is listed in Chats only once the
    // first message exists (the new-message handler creates the row).
    function startNewChat(threadId, name, avatar, localAvatar) {
        chatsNav.rememberPerson(threadId, name, avatar, localAvatar);
        newChatSheet.close();
        chatsNav.openThread(threadId, false, name, localAvatar || avatar);
    }

}
