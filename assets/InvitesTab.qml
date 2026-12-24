import bb.cascades 1.4
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub
import "lists/pager.js" as Pager

NavigationPane {
    id: invitesNav
    signal myProfileRequested()
    // Swipe back (the system peek / pop) only for a chat in slim view, which has no Back button.
    peekEnabled: invitesNav.top ? invitesNav.top.slimChat === true : false

    property string selfName: ""
    property string selfAvatar: ""

    property bool searchVisible: false
    property string searchText: ""
    // Number of pending invites, shown as the Invites tab subtitle ("N New Invites") by main.qml.
    property int inviteCount: 0

    // Built the first time the tab is selected: main.qml's earlier fetch has already been answered, so ask again.
    onCreationCompleted: { if (zService.loggedIn) zService.fetchInvites(); }

    // The whole invite list lives in lists/pager.js ("invites"); the model only holds the pages the user has scrolled
    // to (like the Contacts tab), and search runs over the whole list.
    property int pageSize: 40

    function activeName()  { return invitesNav.searchVisible ? "invitesSearch" : "invites"; }
    function activeModel() { return invitesNav.searchVisible ? searchModel : inviteModel; }
    function updateCount() { invitesNav.inviteCount = Pager.size("invites"); }

    function appendPage(n) {
        var rows = Pager.take(invitesNav.activeName(), n);
        if (rows.length > 0) invitesNav.activeModel().append(rows);
        invitesNav.requestVisibleAvatars();
    }

    function loadMoreIfNeeded() {
        if (Pager.remaining(invitesNav.activeName()) <= 0) return;
        var fv = inviteScroll.firstVisibleItem;
        var idx = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        if (idx + invitesNav.pageSize >= invitesNav.activeModel().size()) invitesNav.appendPage(invitesNav.pageSize);
    }

    // Avatars are asked for only for the rows near the screen, paced by invitesAvatarTimer (lists/avatarhub.js),
    // instead of one download per invite the moment the list arrives.
    function requestVisibleAvatars() {
        var m = invitesNav.activeModel();
        var n = m.size();
        if (n === 0) return;
        var fv = inviteScroll.firstVisibleItem;
        var from = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        from = Math.max(0, from - 2);
        var to = Math.min(n, from + 12);
        for (var i = from; i < to; i++) {
            var r = m.value(i);
            if (!r) continue;
            var url = r.avatar || "";
            var tid = r.uid || "";
            if (url.length > 0 && tid.length > 0 && !r.localAvatar) AvatarHub.enqueueOnce("invites", tid, url);
        }
        if (AvatarHub.pending("invites") && !invitesAvatarTimer.running) invitesAvatarTimer.start();
    }

    function filterList() {
        var q = invitesNav.searchText.toLowerCase().trim();
        searchModel.clear();
        AvatarHub.invalidate("invitesSearch");
        Pager.clear("invitesSearch");
        // Search closed: the search model is not shown, so do not fill it.
        if (invitesNav.searchVisible) {
            var hits = (q.length === 0) ? Pager.all("invites").slice(0) : Pager.filter("invites", q);
            Pager.setShared("invitesSearch", hits);
            var rows = Pager.take("invitesSearch", invitesNav.pageSize);
            if (rows.length > 0) searchModel.append(rows);   // one append instead of one per hit
            invitesNav.requestVisibleAvatars();
        }
        invEmpty.visible = (!invitesNav.searchVisible && Pager.size("invites") === 0);
    }

    // The invite of `uid` is gone (accepted / declined): out of the list and the models.
    function removeInvite(uid) {
        Pager.removeById("invites", uid);
        Pager.removeById("invitesSearch", uid);
        var hit = Pager.findBy("invitesModel", inviteModel, uid, "uid");
        if (hit) { inviteModel.removeAt(hit.i); Pager.invalidateFind("invitesModel"); }
        var sh = Pager.findBy("invitesSearchModel", searchModel, uid, "uid");
        if (sh) { searchModel.removeAt(sh.i); Pager.invalidateFind("invitesSearchModel"); }
        invitesNav.updateCount();
        invitesNav.loadMoreIfNeeded();
        invEmpty.visible = (Pager.size("invites") === 0);
    }

    Page {
        titleBar: ProfileTitleBar {
            id: invitesBar
            selfName:   invitesNav.selfName
            selfAvatar: invitesNav.selfAvatar
            profileHandled: true
            onProfileClicked: invitesNav.myProfileRequested()
            searchHint: "Search requests..."
            searchMode: invitesNav.searchVisible
            onSearchChanged: { invitesNav.searchText = text; invitesNav.filterList(); }
            onSearchClosed: {
                invitesNav.searchText = "";
                invitesNav.searchVisible = false;
                invitesNav.filterList();
            }
        }

        shortcuts: [
            Shortcut {
                key: "t"
                onTriggered: { invitesList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "b"
                onTriggered: { invitesList.scrollToPosition(ScrollPosition.End, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "s"
                onTriggered: {
                    invitesNav.searchVisible = !invitesNav.searchVisible;
                    if (!invitesNav.searchVisible) {
                        invitesBar.clearSearch();
                        invitesNav.searchText = "";
                        invitesNav.filterList();
                    } else {
                        invitesBar.focusSearch();
                    }
                }
            }
        ]

        actions: [
            ActionItem {
                title: qsTr("Refresh")
                imageSource: "asset:///images/InvitesTab/ic_sync.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    inviteModel.clear();
                    searchModel.clear();
                    Pager.clear("invites");
                    Pager.clear("invitesSearch");
                    AvatarHub.reset("invites");
                    invitesNav.updateCount();
                    zService.fetchInvites();
                    invitesLoading.visible = true;
                }
            },
            ActionItem {
                title: qsTr("Search")
                imageSource: "asset:///images/InvitesTab/action_icon_search.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    invitesNav.searchVisible = !invitesNav.searchVisible;
                    if (!invitesNav.searchVisible) {
                        invitesBar.clearSearch();
                        invitesNav.searchText = "";
                        invitesNav.filterList();
                    } else {
                        invitesBar.focusSearch();
                    }
                }
            },
            ActionItem {
                title: qsTr("Accept All")
                imageSource: "asset:///images/InvitesTab/ai_add_task.png"
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: {
                    // Every invite, not just the pages that are loaded into the model.
                    var rows = Pager.all("invites");
                    for (var i = 0; i < rows.length; i++) {
                        var uid = rows[i].uid || "";
                        if (uid.length > 0) zService.acceptFriendRequest(uid);
                    }
                    inviteModel.clear();
                    searchModel.clear();
                    Pager.clear("invites");
                    Pager.clear("invitesSearch");
                    invitesNav.updateCount();
                    invEmpty.visible = true;
                }
            }
        ]

        content: Container {
            layout: DockLayout {}
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill

            FocusSink {}

            ListView {
                id: invitesList
                scrollRole: ScrollRole.Main
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill
                dataModel: invitesNav.searchVisible ? searchModel : inviteModel

                attachedObjects: [
                    ListScrollStateHandler {
                        id: inviteScroll
                        onFirstVisibleItemChanged: {
                            invitesNav.loadMoreIfNeeded();
                            invitesNav.requestVisibleAvatars();
                        }
                    }
                ]

                function itemType(data, indexPath) { return "item"; }

                listItemComponents: [
                    ListItemComponent {
                        type: "item"
                        CustomListItem {
                            id: inviteRoot
                            dividerVisible: true
                            property string friendUid: ListItemData.uid || ""

                            Container {
                                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                                horizontalAlignment: HorizontalAlignment.Fill
                                topPadding: ui.du(1.5)
                                bottomPadding: ui.du(1.5)
                                leftPadding: ui.du(2)
                                rightPadding: ui.du(2)

                                ImageView {
                                    imageSource: ListItemData.localAvatar ? ListItemData.localAvatar : "asset:///images/ChatView/default_caller.png"
                                    preferredWidth: ui.du(9)
                                    preferredHeight: ui.du(9)
                                    scalingMethod: ScalingMethod.AspectFill
                                    verticalAlignment: VerticalAlignment.Center
                                    rightMargin: ui.du(2)
                                }

                                Container {
                                    verticalAlignment: VerticalAlignment.Center
                                    layout: StackLayout { orientation: LayoutOrientation.TopToBottom }
                                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }

                                    Label {
                                        text: ListItemData.name || qsTr("Unknown User")
                                        textStyle {
                                            base: SystemDefaults.TextStyles.PrimaryText
                                            fontWeight: FontWeight.Bold
                                        }
                                        bottomMargin: ui.du(0.3)
                                    }

                                    Label {
                                        text: ListItemData.msg || qsTr("Wants to be your friend")
                                        textStyle {
                                            base: SystemDefaults.TextStyles.SubtitleText
                                            color: Color.DarkGray
                                        }
                                        multiline: false
                                        bottomMargin: ui.du(1)
                                    }

                                    Container {
                                        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                                        Button {
                                            text: qsTr("Accept")
                                            preferredHeight: ui.du(5.5)
                                            preferredWidth: ui.du(18)
                                            rightMargin: ui.du(1.5)
                                            onClicked: {
                                                inviteRoot.ListItem.view.acceptRequest(inviteRoot.friendUid);
                                            }
                                        }
                                        Button {
                                            text: qsTr("Decline")
                                            preferredHeight: ui.du(5.5)
                                            preferredWidth: ui.du(18)
                                            onClicked: {
                                                inviteRoot.ListItem.view.declineRequest(inviteRoot.friendUid);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                ]

                function acceptRequest(uid)  { zService.acceptFriendRequest(uid); }
                function declineRequest(uid) { zService.rejectFriendRequest(uid); }
            }

            ActivityIndicator {
                id: invitesLoading
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
                preferredWidth: ui.du(12)
                preferredHeight: ui.du(12)
                running: visible
                visible: false
            }

            Label {
                id: invEmpty
                text: qsTr("No friend requests")
                visible: false
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
            }
        }

        attachedObjects: [
            ArrayDataModel { id: inviteModel },
            ArrayDataModel { id: searchModel },
            Timer {
                // Paces the avatar downloads of the rows near the screen (AvatarHub.TICK_MS).
                id: invitesAvatarTimer
                interval: 300
                repeat: true
                onTriggered: { if (AvatarHub.drain("invites", zService, Date.now()) === 0) invitesAvatarTimer.stop(); }
            },
            Connections {
                target: zService

                onInvitesReady: {
                    invitesLoading.visible = false;
                    inviteModel.clear();
                    searchModel.clear();
                    AvatarHub.reset("invites");
                    AvatarHub.invalidate("invites");
                    Pager.invalidateFind("invitesModel");
                    var arr = [];
                    for (var i = 0; i < invites.length; i++) {
                        // Copy: writes into a list handed over by a C++ signal can silently no-op on this runtime.
                        var inv = {};
                        for (var k in invites[i]) inv[k] = invites[i][k];
                        inv.localAvatar = "";
                        arr.push(inv);
                    }
                    Pager.set("invites", arr, ["uid"], ["name", "displayName"]);
                    var first = Pager.take("invites", invitesNav.pageSize);
                    if (first.length > 0) inviteModel.append(first);   // one append for the first page
                    invitesNav.updateCount();
                    if (invitesNav.searchVisible) invitesNav.filterList();
                    invitesNav.requestVisibleAvatars();
                    invEmpty.visible = (invites.length === 0);
                }

                onFriendRequestResponded: {
                    if (success) invitesNav.removeInvite(friendId);
                }

                onAvatarReady: {
                    // The stored row too: an invite that is not paged in yet gets its picture when it shows up.
                    Pager.patch("invites", threadId, { localAvatar: localPath });
                    AvatarHub.arrived("invites", threadId);
                    var hit = AvatarHub.find("invites", inviteModel, threadId);
                    if (hit && hit.row.localAvatar !== localPath) {
                        hit.row.localAvatar = localPath;
                        inviteModel.replace(hit.i, hit.row);
                    }
                    if (invitesNav.searchVisible) {
                        var sh = AvatarHub.find("invitesSearch", searchModel, threadId);
                        if (sh && sh.row.localAvatar !== localPath) {
                            sh.row.localAvatar = localPath;
                            searchModel.replace(sh.i, sh.row);
                        }
                    }
                }

                // The login-time fetch is done by main.qml (it counts the invites before this tab exists).
            }
        ]
    }
}
