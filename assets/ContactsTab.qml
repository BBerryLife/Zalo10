import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub
import "lists/pager.js" as Pager

NavigationPane {
    id: contactsNav
    signal myProfileRequested()
    // Swipe back (the system peek / pop) only for a chat in slim view, which has no Back button.
    peekEnabled: contactsNav.top ? contactsNav.top.slimChat === true : false

    // A chat page opened from here stays alive after it is popped (the pane does not delete it): empty it so it stops
    // reacting to every service signal and gives its rows back.
    onPopTransitionEnded: {
        if (page && page.auxPage !== true && typeof page.flushPendingImages === "function") page.threadId = "";
    }

    property string selfName: ""
    property string selfAvatar: ""
    onSelfNameChanged: contactsPage.selfName = selfName

    property bool searchVisible: false
    property string searchText: ""
    property bool refreshCooldown: false
    property int  friendsRetries: 0
    property bool isDark: app.getDarkTheme()
    // Number of contacts, shown as the Contacts tab subtitle ("N Contacts") by main.qml.
    property int contactCount: 0
    // Grid (default) or list view, and how many tiles per row the grid has (Settings > Appearance).
    property bool listMode: app.getViewMode("contacts") === "list"
    property int  gridColumns: app.getGridColumns()
    property int  nameMax: gridColumns === 4 ? 9 : (gridColumns === 3 ? 13 : 22)
    property variant nameFontSize: gridColumns === 2 ? FontSize.Small : (gridColumns === 3 ? FontSize.XSmall : FontSize.XXSmall)

    // The whole friend list lives in lists/pager.js ("contacts"); the model only holds the pages the user has scrolled
    // to: the first pageSize contacts, and the next pageSize each time the list gets near the end of what is loaded
    // (loadMoreIfNeeded). So a few thousand friends cost a few dozen rows, and search (which runs over the whole
    // list) still finds the ones that are not paged in yet.
    property int pageSize: 60
    onListModeChanged: { contactsNav.loadMoreIfNeeded(); contactsNav.requestVisibleAvatars(); }

    function activeName()  { return contactsNav.searchVisible ? "contactsSearch" : "contacts"; }
    function activeModel() { return contactsNav.searchVisible ? searchModel : contactModel; }
    function activeScroll() { return contactsNav.listMode ? listScroll : gridScroll; }

    // Moves the next n not-yet-shown contacts into the model that is shown (one batch append). Avatars are NOT
    // requested here: only the rows near the screen ask for theirs (requestVisibleAvatars).
    function appendPage(n) {
        var rows = Pager.take(contactsNav.activeName(), n);
        if (rows.length > 0) contactsNav.activeModel().append(rows);
        contactsNav.requestVisibleAvatars();
    }

    // Scroll-driven paging: the next page goes in when the user gets near the end of what is loaded.
    function loadMoreIfNeeded() {
        if (Pager.remaining(contactsNav.activeName()) <= 0) return;
        var fv = contactsNav.activeScroll().firstVisibleItem;
        var idx = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        if (idx + contactsNav.pageSize >= contactsNav.activeModel().size()) contactsNav.appendPage(contactsNav.pageSize);
    }

    // Avatar requests for the rows around the first visible one (paced, see lists/avatarhub.js): a long list does
    // not start hundreds of downloads for rows nobody has scrolled to.
    function requestVisibleAvatars() {
        var m = contactsNav.activeModel();
        var n = m.size();
        if (n === 0) return;
        var fv = contactsNav.activeScroll().firstVisibleItem;
        var from = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        from = Math.max(0, from - 3);
        var to = Math.min(n, from + (contactsNav.listMode ? 20 : contactsNav.gridColumns * 7));
        for (var i = from; i < to; i++) {
            var r = m.value(i);
            if (!r) continue;
            var curl = r.avatar || "";
            var cid  = r.threadId || r.uid || "";
            if (curl.length > 0 && cid.length > 0 && !r.localAvatar) AvatarHub.enqueueOnce("contacts", cid, curl);
        }
        if (AvatarHub.pending("contacts") && !contactsAvatarTimer.running) contactsAvatarTimer.start();
    }

    // Fills the grid / list from a friend list (first fetch, or the one already cached when the tab is built).
    function showFriends(friends) {
        contactsLoading.visible = false;
        contactsPage.populated = true;
        contactsNav.contactCount = friends.length;
        contactsNav.resetPending();
        contactModel.clear();
        AvatarHub.invalidate("contacts");
        Pager.set("contacts", friends, ["threadId", "uid"], ["name", "displayName"]);
        var first = Pager.take("contacts", contactsNav.pageSize);
        if (first.length > 0) contactModel.append(first);
        if (contactsNav.searchVisible) contactsNav.filterList();
        contactsNav.requestVisibleAvatars();
        contactsEmpty.visible = (friends.length === 0);
    }

    // The tab is built the first time it is selected (main.qml), after the login signal has gone by: load now.
    onCreationCompleted: {
        if (!zService.loggedIn) return;
        var cf = zService.cachedFriends();
        if (cf && cf.length > 0) {
            contactsNav.showFriends(cf);
        } else {
            contactsLoading.visible = true;
            zService.fetchFriends();
        }
    }

    // Reloads the friend list from the server (Refresh action; also after a friend request is accepted).
    function refreshFriends() {
        contactsNav.resetPending();
        contactsPage.populated = false;
        contactModel.clear();
        AvatarHub.invalidate("contacts");
        zService.fetchFriends();
        contactsLoading.visible = true;
    }

    // A person picked in the Add Contact sheet: open a chat with her (a profile page sits under it
    // when the chat header is tapped, like the Chats tab does).
    function openChatWith(threadId, name, avatar, localAvatar) {
        addContactSheet.close();
        var page = contactsChatDef.createObject();
        if (!page) return;
        page.threadId   = threadId;
        page.threadName = name;
        page.isGroup    = false;
        page.avatarUrl  = (localAvatar && localAvatar.length > 0) ? localAvatar : avatar;
        page.selfName   = contactsNav.selfName;
        page.startChat();
        addContactChatConn.target = page;
        contactsNav.push(page);
    }

    // A contact picked in the list view (the grid tiles do the same from their own touch handler).
    function openProfileFor(item) {
        if (!item) return;
        var page = contactsProfileDef.createObject();
        if (!page) return;
        page.contactId      = item.threadId || item.uid || "";
        page.contactName    = item.name || item.displayName || "?";
        page.avatarPath     = item.localAvatar || "";
        page.bgAvatarPath   = item.localBgAvatar || "";
        page.avatarUrl      = item.avatar || "";
        page.bgAvatarUrl    = item.bgavatar || "";
        page.selfName       = contactsPage.selfName;
        page.navigationPane = contactsNav;
        contactsNav.push(page);
    }

    function resetPending() {
        AvatarHub.reset("contacts");
        Pager.clear("contacts");
        Pager.clear("contactsSearch");
    }

    // Search runs over the whole list (Pager), not over the model, which only holds the pages shown so far.
    function filterList() {
        var q = contactsNav.searchText.toLowerCase().trim();
        searchModel.clear();
        AvatarHub.invalidate("contactsSearch");
        Pager.clear("contactsSearch");
        // Empty query: the search model is not shown (searchVisible is false), so do not copy every contact into it.
        if (q.length > 0) {
            Pager.setShared("contactsSearch", Pager.filter("contacts", q));
            var rows = Pager.take("contactsSearch", contactsNav.pageSize);
            if (rows.length > 0) searchModel.append(rows);   // one append instead of one per hit
            contactsNav.requestVisibleAvatars();
        }
        contactsEmpty.visible = (Pager.size("contacts") === 0);
    }

    // Avatar requests are paced by this tab's own queue (contactsAvatarTimer); avatarReady lands here with an O(1)
    // row lookup. Cover images ("bg_<id>") are downloaded by ProfileView when a profile is opened.
    function applyAvatar(threadId, localPath) {
        var isBg = (threadId.indexOf("bg_") === 0);
        var id   = isBg ? threadId.substring(3) : threadId;
        if (!isBg) AvatarHub.arrived("contacts", id);   // frees its download slot
        // The stored row too: a contact that is not paged in yet (or a search hit) gets its picture when it shows up.
        Pager.patch("contacts", id, isBg ? { localBgAvatar: localPath } : { localAvatar: localPath });
        var hit = AvatarHub.find("contacts", contactModel, id);
        if (hit) {
            if (isBg) {
                if (hit.row.localBgAvatar !== localPath) { hit.row.localBgAvatar = localPath; contactModel.replace(hit.i, hit.row); }
            } else {
                if (hit.row.localAvatar !== localPath)   { hit.row.localAvatar   = localPath; contactModel.replace(hit.i, hit.row); }
            }
        }
        if (contactsNav.searchVisible) {
            var sh = AvatarHub.find("contactsSearch", searchModel, id);
            if (sh) {
                if (isBg) {
                    if (sh.row.localBgAvatar !== localPath) { sh.row.localBgAvatar = localPath; searchModel.replace(sh.i, sh.row); }
                } else {
                    if (sh.row.localAvatar !== localPath)   { sh.row.localAvatar   = localPath; searchModel.replace(sh.i, sh.row); }
                }
            }
        }
    }

    attachedObjects: [
        Timer {
            id: refreshCooldownTimer
            interval: 11000
            repeat: false
            onTriggered: contactsNav.refreshCooldown = false
        },
        Timer {
            // This tab fetches its own friend list and retries a few times when the fetch ends without a usable list.
            id: friendsRetryTimer
            interval: 20000
            repeat: false
            onTriggered: {
                if (contactsPage.populated || contactsNav.friendsRetries >= 3) return;
                contactsNav.friendsRetries++;
                contactsLoading.visible = true;
                zService.fetchFriends();
            }
        }
    ]

    Page {
        id: contactsPage
        property bool populated: false
        property string selfName: contactsNav.selfName

        titleBar: ProfileTitleBar {
            selfName:   contactsNav.selfName
            selfAvatar: contactsNav.selfAvatar
            profileHandled: true
            onProfileClicked: contactsNav.myProfileRequested()
            addIcon: "asset:///images/ContactsTab/ic_add_contact.png"
            addDialogTitle: "Add Contact"
            addHandled: true
            onAddClicked: addContactSheet.openSheet()
        }

        shortcuts: [
            Shortcut {
                key: "t"
                onTriggered: { (contactsNav.listMode ? contactsList : contactsGrid).scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "b"
                onTriggered: { (contactsNav.listMode ? contactsList : contactsGrid).scrollToPosition(ScrollPosition.End, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "s"
                onTriggered: { contactsSearchField.requestFocus(); }
            }
        ]

        actions: [
            // One action that turns into the other: shows the view it will switch to.
            ActionItem {
                id: contactsViewAction
                title: contactsNav.listMode ? qsTr("Grid View") : qsTr("List View")
                imageSource: contactsNav.listMode ? "asset:///images/ContactsTab/ic_view_grid.png"
                                                  : "asset:///images/ContactsTab/ic_view_list.png"
                ActionBar.placement: ActionBarPlacement.OnBar
                onTriggered: {
                    contactsNav.listMode = !contactsNav.listMode;
                    app.setViewMode("contacts", contactsNav.listMode ? "list" : "grid");
                }
            },
            ActionItem {
                id: contactsRefreshAction
                title: contactsNav.refreshCooldown ? qsTr("Please wait...") : qsTr("Refresh")
                enabled: !contactsNav.refreshCooldown
                imageSource: "asset:///images/ContactsTab/ic_sync.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    if (contactsNav.refreshCooldown) return;
                    contactsNav.refreshCooldown = true;
                    refreshCooldownTimer.restart();
                    contactsNav.refreshFriends();
                }
            }
        ]

        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill

            FocusSink {}

            // Search box under the header, drawn with a visible border. Colours follow the theme
            // (Settings > Dark Theme) live, through contactsNav.isDark.
            Container {
                background: contactsNav.isDark ? Color.create("#000000") : Color.create("#f2f2f2")
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(1.0); bottomPadding: ui.du(1.0)
                leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                Container {
                    background: contactsNav.isDark ? Color.create("#3a3a3a") : Color.create("#9a9a9a")
                    horizontalAlignment: HorizontalAlignment.Fill
                    topPadding: ui.du(0.2); bottomPadding: ui.du(0.2)
                    leftPadding: ui.du(0.2); rightPadding: ui.du(0.2)
                    Container {
                        background: contactsNav.isDark ? Color.create("#1a1a1a") : Color.White
                        horizontalAlignment: HorizontalAlignment.Fill
                        TextField {
                            id: contactsSearchField
                            hintText: qsTr("Search contacts...")
                            backgroundVisible: false
                            horizontalAlignment: HorizontalAlignment.Fill
                            textStyle.color: contactsNav.isDark ? Color.White : Color.Black
                            onTextChanging: {
                                contactsNav.searchText = text;
                                contactsNav.searchVisible = (text.trim().length > 0);
                                // Typing: filter once the user pauses; clearing the box shows the list at once.
                                if (contactsNav.searchVisible) contactsSearchTimer.restart();
                                else { contactsSearchTimer.stop(); contactsNav.filterList(); }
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
            verticalAlignment:   VerticalAlignment.Fill
            // Outer margin = half the gap between tiles, like the BBM contacts grid.
            leftPadding: ui.du(1.0); rightPadding: ui.du(1.0)

            ListView {
                id: contactsGrid
                scrollRole: contactsNav.listMode ? ScrollRole.None : ScrollRole.Main
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill

                // Still exactly 4 tiles per row: the layout divides (width - 3 gaps) by 4. The gap is
                // thicker (was 0.1 du) to match the BBM contacts grid.
                visible: !contactsNav.listMode
                layout: GridListLayout {
                    columnCount: contactsNav.gridColumns
                    cellAspectRatio: contactsNav.gridColumns === 2 ? 1.6 : 1.0
                    headerMode: ListHeaderMode.None
                    horizontalCellSpacing: ui.du(2.0)
                    verticalCellSpacing:   ui.du(2.0)
                }

                property variant profileDef: contactsProfileDef
                property variant navPane:    contactsNav
                property string  selfNameProp: contactsPage.selfName
                property int     nameMax: contactsNav.nameMax
                property variant nameFontSize: contactsNav.nameFontSize

                // The view that is not shown gets an empty model, so it builds no items.
                dataModel: contactsNav.listMode ? emptyModel : (contactsNav.searchVisible ? searchModel : contactModel)

                attachedObjects: [
                    ListScrollStateHandler {
                        id: gridScroll
                        onFirstVisibleItemChanged: {
                            contactsNav.loadMoreIfNeeded();
                            contactsNav.requestVisibleAvatars();
                        }
                    }
                ]

                listItemComponents: [
                    ListItemComponent {
                        type: ""
                        Container {
                            id: gridCell
                            horizontalAlignment: HorizontalAlignment.Fill
                            verticalAlignment:   VerticalAlignment.Fill
                            layout: DockLayout {}

                            ImageView {
                                imageSource: (ListItemData.localAvatar && ListItemData.localAvatar.length > 0)
                                    ? ListItemData.localAvatar
                                    : "asset:///images/ContactsTab/avatar_default.png"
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
                                        var n = ListItemData.name || ListItemData.displayName || "?"
                                        var mx = gridCell.ListItem.view.nameMax
                                        return n.length > mx ? n.substring(0, mx - 1) + "…" : n
                                    }
                                    textStyle { fontSize: gridCell.ListItem.view.nameFontSize; color: Color.White }
                                    horizontalAlignment: HorizontalAlignment.Center
                                    verticalAlignment:   VerticalAlignment.Center
                                    multiline: false
                                }
                            }

                            onTouch: {
                                if (event.isUp()) {
                                    var item = ListItemData
                                    var lv   = gridCell.ListItem.view
                                    var page = lv.profileDef.createObject()
                                    if (!page) return
                                    page.contactId      = item.threadId || item.uid || ""
                                    page.contactName    = item.name || item.displayName || "?"
                                    page.avatarPath     = item.localAvatar || ""
                                    page.bgAvatarPath   = item.localBgAvatar || ""
                                    page.avatarUrl      = item.avatar || ""
                                    page.bgAvatarUrl    = item.bgavatar || ""
                                    page.selfName       = lv.selfNameProp
                                    page.navigationPane = lv.navPane
                                    lv.navPane.push(page)
                                }
                            }
                        }
                    }
                ]
            }

            // List view of the same contacts (the grid is the default).
            ListView {
                id: contactsList
                scrollRole: contactsNav.listMode ? ScrollRole.Main : ScrollRole.None
                visible: contactsNav.listMode
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                dataModel: !contactsNav.listMode ? emptyModel : (contactsNav.searchVisible ? searchModel : contactModel)

                attachedObjects: [
                    ListScrollStateHandler {
                        id: listScroll
                        onFirstVisibleItemChanged: {
                            contactsNav.loadMoreIfNeeded();
                            contactsNav.requestVisibleAvatars();
                        }
                    }
                ]

                listItemComponents: [
                    ListItemComponent {
                        type: ""
                        CustomListItem {
                            dividerVisible: true
                            Container {
                                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                                horizontalAlignment: HorizontalAlignment.Fill
                                verticalAlignment: VerticalAlignment.Center
                                topPadding: ui.du(1.0); bottomPadding: ui.du(1.0)
                                leftPadding: ui.du(1.0); rightPadding: ui.du(2.0)
                                ImageView {
                                    imageSource: (ListItemData.localAvatar && ListItemData.localAvatar.length > 0)
                                        ? ListItemData.localAvatar
                                        : "asset:///images/ContactsTab/avatar_default.png"
                                    preferredWidth: ui.du(10.0)
                                    preferredHeight: ui.du(10.0)
                                    minWidth: ui.du(10.0)
                                    minHeight: ui.du(10.0)
                                    verticalAlignment: VerticalAlignment.Center
                                    scalingMethod: ScalingMethod.AspectFill
                                }
                                Label {
                                    text: ListItemData.name || ListItemData.displayName || "?"
                                    leftMargin: ui.du(2.0)
                                    verticalAlignment: VerticalAlignment.Center
                                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                                    textStyle.base: SystemDefaults.TextStyles.TitleText
                                }
                            }
                        }
                    }
                ]

                onTriggered: { contactsNav.openProfileFor(dataModel.data(indexPath)); }
            }

            ActivityIndicator {
                id: contactsLoading
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment:   VerticalAlignment.Center
                preferredWidth: ui.du(12)
                preferredHeight: ui.du(12)
                running: visible
                visible: false
            }

            Label {
                id: contactsEmpty
                text: qsTr("No contacts found")
                visible: false
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment:   VerticalAlignment.Center
            }
            }
        }

        attachedObjects: [
            Timer {
                // Hands avatar requests to zService at a steady pace (see lists/avatarhub.js).
                id: contactsAvatarTimer
                interval: 300   // = AvatarHub.TICK_MS
                repeat: true
                onTriggered: {
                    if (AvatarHub.drain("contacts", zService, Date.now()) === 0) contactsAvatarTimer.stop();
                }
            },
            ArrayDataModel { id: contactModel },
            ArrayDataModel { id: searchModel },
            ArrayDataModel { id: emptyModel },
            Timer {
                // Search runs when the user pauses typing (see filterList).
                id: contactsSearchTimer
                interval: 220
                repeat: false
                onTriggered: contactsNav.filterList()
            },
            ComponentDefinition {
                id: contactsProfileDef
                source: "asset:///ProfileView.qml"
            },
            ComponentDefinition {
                id: contactsChatDef
                source: "asset:///ChatView.qml"
            },
            AddContactSheet {
                id: addContactSheet
                isDark: contactsNav.isDark
                onChatRequested: contactsNav.openChatWith(threadId, name, avatar, localAvatar)
                onFriendsChanged: { if (!contactsNav.refreshCooldown) contactsNav.refreshFriends(); }
            },
            Connections {
                // The chat opened from the Add Contact sheet: tapping its header shows that person's profile.
                id: addContactChatConn
                target: null
                onPopRequestedChanged: {
                    var pg = addContactChatConn.target;
                    if (!pg || !pg.popRequested) return;
                    pg.popRequested = false;
                    contactsNav.pop();
                }
                onProfileRequestedChanged: {
                    var cp = addContactChatConn.target;
                    if (!cp || !cp.profileRequested) return;
                    cp.profileRequested = false;
                    var pp = contactsProfileDef.createObject();
                    if (!pp) return;
                    var av = cp.avatarUrl || "";
                    pp.fromChat       = true;
                    pp.contactId      = cp.threadId;
                    pp.contactName    = cp.threadName;
                    if (av.indexOf("http") === 0) pp.avatarUrl = av;
                    else if (av.indexOf("asset:") !== 0) pp.avatarPath = av;
                    pp.selfName       = contactsNav.selfName;
                    pp.navigationPane = contactsNav;
                    contactsNav.push(pp);
                }
            },
            Connections {
                target: app
                onDarkThemeChanged: { contactsNav.isDark = dark; }
                onGridColumnsChanged: { contactsNav.gridColumns = columns; }
            },
            Connections {
                target: zService

                onFriendsFetchFailed: {
                    contactsLoading.visible = false
                    if (!contactsPage.populated) friendsRetryTimer.restart()
                }

                onFriendsReady: {
                    contactsLoading.visible = false
                    if (contactsPage.populated && contactModel.size() > 0)
                        return
                    contactsNav.showFriends(friends)
                }

                onAvatarReady: {
                    contactsNav.applyAvatar(threadId, localPath)
                }

                onLoginSuccess: {
                    contactsNav.contactCount = 0
                    contactsNav.resetPending()
                    contactsPage.populated = false
                    contactModel.clear()
                    AvatarHub.invalidate("contacts")
                    contactsNav.friendsRetries = 0
                    contactsLoading.visible = true
                    zService.fetchFriends()
                }
            }
        ]
    }
}
