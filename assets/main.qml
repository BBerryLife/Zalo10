import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "sticker"

TabbedPane {
    id: root
    // Tabs go on the action bar (like CrackBerry): the system fits as many as the screen allows,
    // the rest stay in the overflow. Pages only keep their own actions (Refresh, Search...) in overflow.
    showTabsOnActionBar: true
    sidebarState: SidebarState.VisibleCompact
    
    property string selfName: "Me"
    property string selfAvatar: ""
    property int feedsUnreadCount: 0
    property bool feedsOn: app.getFlag("feedsEnabled", true)

    // Files shared from another app wait here until the session is up, then ShareSheet asks where to send them.
    property variant pendingShare: null
    property bool sessionReady: false
    function openShare() {
        if (!root.pendingShare || !root.sessionReady) return;
        var files = root.pendingShare;
        root.pendingShare = null;
        shareSheet.isDark = app.getDarkTheme();
        shareSheet.openSheet(files);
    }

    // Disabled Feeds sits just above Shop; enabled it is back under Chats.
    function placeFeedsTab() {
        var want = root.feedsOn ? 1 : 4;
        if (root.indexOf(feedsTab) === want) return;
        if (root.activeTab === feedsTab) root.activeTab = chatsTab;
        root.remove(feedsTab);
        root.insert(want, feedsTab);
    }


    // Counts shown as tab subtitles. -1 = the tab has not been built yet (nothing known), so no subtitle.
    property int contactCount: -1
    property int groupCount: -1
    property int inviteCount: 0
    // Tabs other than Chats are built the first time they are selected (Delegate, see the Tab items below), so
    // start-up does not pay for their lists, timers and network fetches.
    property bool feedsWired: false
    property bool contactsWired: false
    property bool groupsWired: false
    property bool invitesWired: false

    onActiveTabChanged: {
        zService.setFeedsViewing(activeTab === feedsTab);
        // The delegate is created by the tab switch; the poll below wires it as soon as the object exists.
        tabWireTimer.restart();
    }

    onSelfNameChanged:   { root.pushSelf(); }
    onSelfAvatarChanged: { root.pushSelf(); }

    // Hands the own name / picture to every tab that is built (they cannot see this file's ids).
    function pushTabSelf(obj) {
        if (!obj) return;
        obj.selfName   = root.selfName;
        obj.selfAvatar = root.selfAvatar;
    }
    function pushSelf() {
        if (root.feedsWired)    root.pushTabSelf(feedsConn.target);
        if (root.contactsWired) root.pushTabSelf(contactsConn.target);
        if (root.groupsWired)   root.pushTabSelf(groupsConn.target);
        if (root.invitesWired)  root.pushTabSelf(invitesConn.target);
    }
    // Connects a freshly built tab to main.qml (profile tap, counts, own name). Returns true once done.
    function wireTabs() {
        var pending = false;
        if (!root.feedsWired && feedsDelegate.object) {
            feedsConn.target = feedsDelegate.object;
            root.feedsWired = true;
            root.pushTabSelf(feedsDelegate.object);
        } else if (!root.feedsWired && activeTab === feedsTab) pending = true;
        if (!root.contactsWired && contactsDelegate.object) {
            contactsConn.target = contactsDelegate.object;
            root.contactsWired = true;
            root.contactCount = contactsDelegate.object.contactCount;
            root.pushTabSelf(contactsDelegate.object);
        } else if (!root.contactsWired && activeTab === contactsTab) pending = true;
        if (!root.groupsWired && groupsDelegate.object) {
            groupsConn.target = groupsDelegate.object;
            root.groupsWired = true;
            root.groupCount = groupsDelegate.object.groupCount;
            root.pushTabSelf(groupsDelegate.object);
        } else if (!root.groupsWired && activeTab === groupsTab) pending = true;
        if (!root.invitesWired && invitesDelegate.object) {
            invitesConn.target = invitesDelegate.object;
            root.invitesWired = true;
            root.pushTabSelf(invitesDelegate.object);
        } else if (!root.invitesWired && activeTab === invitesTab) pending = true;
        return !pending;
    }

    // Settings and About are built the first time they are opened.
    property variant settingsRef: null
    property variant aboutRef: null
    function getSettings() {
        if (!root.settingsRef) root.settingsRef = settingsDef.createObject();
        return root.settingsRef;
    }
    function getAbout() {
        if (!root.aboutRef) {
            var ab = aboutDef.createObject();
            if (ab) ab.zService = zService;
            root.aboutRef = ab;
        }
        return root.aboutRef;
    }
    function openSettings()  { var sh = root.getSettings(); if (sh) sh.open(); }
    function openAbout()     { var ab = root.getAbout();    if (ab) ab.open(); }
    function openPhoneSync() { var sh = root.getSettings(); if (sh) sh.openPhoneSync(); }
    
    Menu.definition: MenuDefinition {
        actions: [
            ActionItem {
                title: qsTr("About")
                imageSource: "asset:///images/ic_info.png"
                onTriggered: { root.openAbout(); }
            },
            ActionItem {
                title: qsTr("Settings")
                imageSource: "asset:///images/ic_settings.png"
                onTriggered: { root.openSettings(); }
            },
            ActionItem {
                title: qsTr("Feedback")
                imageSource: "asset:///images/ic_mail.png"
                onTriggered: { app.invokeEmail("Berrylife2025@gmail.com", "Zalo10 Feedback"); }
            }
        ]
    }
    
    function formatTime(timestamp) {
        if (!timestamp || timestamp === "") return "";
        var date = new Date(timestamp * 1);
        var now  = new Date();
        if (date.toDateString() === now.toDateString()) {
            var h = date.getHours(), m = date.getMinutes();
            var ampm = h >= 12 ? "PM" : "AM";
            h = h % 12 || 12;
            return h + ":" + (m < 10 ? "0" : "") + m + " " + ampm;
        }
        if ((now - date) < 7 * 24 * 60 * 60 * 1000) {
            return ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][date.getDay()];
        }
        var mon = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][date.getMonth()];
        return mon + " " + date.getDate();
    }
    
    function startLogin() {
        if (!zService.loadSession()) {
            loginSheet.open();
        }
    }

    // Opens a conversation in its tab (what a Hub tap did before the quick-view sheet).
    function openConversation(threadId, isGroup) {
        // Group conversations are in the Chats tab too.
        root.activeTab = chatsTab;
        chatsTabContent.openThread(threadId, isGroup);
    }

    // My Profile goes on the NavigationPane of the tab whose title bar was tapped.
    function openMyProfile(nav) {
        var page = myProfileDef.createObject();
        if (!page) return;
        page.navigationPane = nav;
        page.selfName   = root.selfName;
        page.selfAvatar = root.selfAvatar;
        nav.push(page);
    }

    onCreationCompleted: {
        root.placeFeedsTab();
        if (app.getTosAccepted()) {
            startLogin();
        } else {
            tosTimer.start();
        }
    }
    
    Tab {
        id: chatsTab
        title: qsTr("Chats")
        // Subtitle: "N Active Chats" (singular for 1).
        description: chatsTabContent.onlineChatCount + (chatsTabContent.onlineChatCount === 1 ? qsTr(" Active Chat") : qsTr(" Active Chats"))
        imageSource: "asset:///images/ic_bbm.png"
        // Native red spark on the tab: right in the menu AND on the navigation bar (a custom icon
        // with a baked-in spark got tinted dark there). Chats stay lit while any chat is unread.
        newContentAvailable: chatsTabContent.unreadCount > 0
        ChatsTab {
            id: chatsTabContent
            onMyProfileRequested: root.openMyProfile(chatsTabContent)
            onPhoneSyncRequested: root.openPhoneSync()
            selfAvatar: root.selfAvatar
        }
    }
    
    Tab {
        id: feedsTab
        title: qsTr("Feeds")
        description: !root.feedsOn ? qsTr("Disabled") : root.feedsUnreadCount + (root.feedsUnreadCount === 1 ? qsTr(" New Update") : qsTr(" New Updates"))
        imageSource: "asset:///images/updates.png"
        newContentAvailable: root.feedsOn && root.feedsUnreadCount > 0
        delegateActivationPolicy: TabDelegateActivationPolicy.ActivateWhenSelected
        delegate: Delegate { id: feedsDelegate; source: "asset:///FeedsTab.qml" }
    }

    Tab {
        id: contactsTab
        title: qsTr("Contacts")
        description: root.contactCount < 0 ? "" : (root.contactCount + (root.contactCount === 1 ? qsTr(" Contact") : qsTr(" Contacts")))
        imageSource: "asset:///images/ic_contact.png"
        delegateActivationPolicy: TabDelegateActivationPolicy.ActivateWhenSelected
        delegate: Delegate { id: contactsDelegate; source: "asset:///ContactsTab.qml" }
    }
    
    Tab {
        id: groupsTab
        title: qsTr("Groups")
        description: root.groupCount < 0 ? "" : (root.groupCount + (root.groupCount === 1 ? qsTr(" Group") : qsTr(" Groups")))
        imageSource: "asset:///images/ic_groups_white.png"
        // Counted from the Chats list (groups are in it too), so the spark works before the Groups tab is built.
        newContentAvailable: chatsTabContent.groupUnreadCount > 0
        delegateActivationPolicy: TabDelegateActivationPolicy.ActivateWhenSelected
        delegate: Delegate { id: groupsDelegate; source: "asset:///GroupsTab.qml" }
    }
    
    Tab {
        id: invitesTab
        title: qsTr("Invites")
        description: root.inviteCount + (root.inviteCount === 1 ? qsTr(" New Invite") : qsTr(" New Invites"))
        imageSource: "asset:///images/ic_add_contact.png"
        newContentAvailable: root.inviteCount > 0
        delegateActivationPolicy: TabDelegateActivationPolicy.ActivateWhenSelected
        delegate: Delegate { id: invitesDelegate; source: "asset:///InvitesTab.qml" }
    }
    
    // Sticker Shop (free sticker packs from BBerryLife.github.io).
    Tab {
        id: shopTab
        title: qsTr("Shop")
        description: qsTr("Store")
        imageSource: "asset:///images/ic_buy.png"
        delegateActivationPolicy: TabDelegateActivationPolicy.ActivateWhenSelected
        delegate: Delegate { id: shopDelegate; source: "asset:///sticker/StickerShopPage.qml" }
    }

    attachedObjects: [
        Sheet {
            id: loginSheet
            property bool needsQR: false
            property bool onScreen: false
            onClosed: { loginSheet.onScreen = false; }
            onOpened: {
                loginSheet.onScreen = true;
                if (needsQR || !zService.loggedIn) {
                    needsQR = false;
                    zService.startQRLogin();
                }
            }
            LoginView {
                onLoginSuccessful: { loginSheet.close(); }
            }
        },
        
        // Built on first use (getSettings / getAbout), not at start-up.
        ComponentDefinition { id: settingsDef; source: "asset:///SettingsSheet.qml" },
        ComponentDefinition { id: aboutDef;    source: "asset:///AboutSheet.qml" },
        ComponentDefinition {
            id: myProfileDef
            source: "asset:///MyProfilePage.qml"
        },
        Timer {
            // A tab's delegate object appears a moment after the tab is selected: poll until it is wired.
            id: tabWireTimer
            interval: 60
            repeat: true
            onTriggered: { if (root.wireTabs()) tabWireTimer.stop(); }
        },
        Connections { id: feedsConn; target: null
            onMyProfileRequested: root.openMyProfile(feedsConn.target)
        },
        Connections { id: contactsConn; target: null
            onMyProfileRequested: root.openMyProfile(contactsConn.target)
            onContactCountChanged: { root.contactCount = contactsConn.target.contactCount; }
        },
        Connections { id: groupsConn; target: null
            onMyProfileRequested: root.openMyProfile(groupsConn.target)
            onPhoneSyncRequested: root.openPhoneSync()
            onGroupCountChanged: { root.groupCount = groupsConn.target.groupCount; }
        },
        Connections { id: invitesConn; target: null
            onMyProfileRequested: root.openMyProfile(invitesConn.target)
            onInviteCountChanged: { root.inviteCount = invitesConn.target.inviteCount; }
        },
        CallScreen    { id: callScreen },
        
        Connections {
            target: zService
            onSessionExpired: { loginSheet.needsQR = true; loginSheet.open(); }
            onLoginFailed:    { loginSheet.needsQR = true; loginSheet.open(); }
            onLoginSuccess: {
                if (typeof displayName !== "undefined" && displayName.length > 0) {
                    root.selfName = displayName;
                    chatsTabContent.selfName    = displayName;
                }
                zService.fetchSelfProfile();
                zService.startFeedsWatch();
                root.feedsUnreadCount = zService.unseenFeedCount();
                // Friend requests: counted here so the Invites tab shows its spark before it is ever opened.
                zService.fetchInvites();
                // The group list is fetched now, not when the Groups tab is first opened. Only the list (names, ids) is
                // saved; the pictures are queued by the Groups tab itself once it is built.
                groupsPrefetchTimer.restart();
                root.sessionReady = true;
                root.openShare();
            }
            onInvitesReady: { if (!root.invitesWired) root.inviteCount = invites.length; }
            onFriendRequestResponded: {
                if (success && !root.invitesWired && root.inviteCount > 0) root.inviteCount = root.inviteCount - 1;
            }
            onFeedEventsChanged: { root.feedsUnreadCount = unseen; }
            // Own avatar: me-v2 gives the link, the normal avatar downloader caches it under the id "self".
            onSelfProfileReady: {
                if (displayName.length > 0) {
                    root.selfName = displayName;
                    chatsTabContent.selfName    = displayName;
                }
                if (avatarUrl.length > 0) zService.downloadAvatar("self", avatarUrl);
            }
            // Fallback path (getprofiles/v2 for our own uid) when me-v2 is refused.
            onProfileDetailsReady: {
                if (uid === zService.selfUid && profile.avatar && profile.avatar.length > 0)
                    zService.downloadAvatar("self", profile.avatar);
            }
            onAvatarReady: {
                if (threadId === "self") root.selfAvatar = localPath;
            }
        },

        Connections {
            target: app
            onFlagChanged: {
                if (key !== "feedsEnabled") return;
                root.feedsOn = value;
                root.placeFeedsTab();
            }
            onOpenFeedsRequested: { root.activeTab = feedsTab; }
            onShareRequested: { root.pendingShare = paths; root.openShare(); }
            onOpenThreadRequested: {
                // A Hub "Zalo10 Feeds" item must open the Feeds tab, never a chat (its id is
                // "feed:updates"; some invoke paths only deliver the part after the colon).
                if (threadId.indexOf("feed") === 0 || threadId === "updates") {
                    root.activeTab = feedsTab;
                    return;
                }
                root.openConversation(threadId, isGroup);
            }
            onEventCreated: {
                eventResultDialog.body = success
                    ? "Added event to today's calendar"
                    : ("Cannot create event: " + error);
                eventResultDialog.show();
            }
        },

        ShareSheet {
            id: shareSheet
            onPicked: {
                app.sendSharedMedia(shareSheet.paths, threadId, isGroup);
                shareSheet.closeSheet();
                root.openConversation(threadId, isGroup);
            }
        },

        Timer {
            // A moment after login so the first requests (profile, feeds, invites) go out first.
            id: groupsPrefetchTimer
            interval: 1500
            repeat: false
            onTriggered: { zService.fetchConversations(); }
        },

        Timer {
            id: tosTimer
            interval: 600
            repeat: false
            onTriggered: { tosDialog.show(); }
        },

        SystemDialog {
            id: tosDialog
            title: qsTr("Terms of Service")
            body: "Informal Disclaimer:\nZalo10 is an independent, non-profit personal project. It has no official affiliation or connection with Zalo (VNG).\n\nAccount Risks:\nUsing a third-party application based on an emulation library may violate Zalo's terms of service. Please consider using a secondary account. The author takes no responsibility if your Zalo account is suspended or banned.\n\nData Policy:\nThe application runs directly on your device and serves strictly as a display interface. It does not store or forward your personal data or login credentials to any third party.\n\nMaintenance and Issues:\nThe application is provided \"As-Is\". Features and functionality may be interrupted at any time if Zalo updates or changes their system."
            confirmButton.label: qsTr("OK")
            cancelButton.label: qsTr("Cancel")
            onFinished: {
                if (value === SystemUiResult.ConfirmButtonSelection) {
                    app.setTosAccepted(true);
                    root.startLogin();
                } else {
                    app.quitApp();
                }
            }
        },

        InfoDialog {
            id: eventResultDialog
            title: "Zalo10"
        }
    ]
}