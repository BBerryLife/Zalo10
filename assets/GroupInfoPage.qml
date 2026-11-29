import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Group information, opened by tapping the group name / picture in a group chat's header. Laid out like My Profile
// (picture flush in the top-left corner, name beside it, then label/value rows) but without a cover or a black
// layer, since groups have no cover; the title bar is the plain blue one of the sticker pages. The member list follows.
// One ListView with a row kind per block (hero / section / field / member / more / status) so the whole
// page scrolls as one list. Data: zService.fetchGroupInfo / fetchGroupMemberProfiles / fetchGroupLink.
Page {
    id: infoPage

    // Pages pushed on top of a chat must not clear the active thread when they are popped (see the tabs'
    // onPopTransitionEnded).
    property bool   auxPage: true
    property string groupId:   ""
    property string groupName: ""
    property string avatarPath: ""            // picture from the chat header (local file or asset), may be empty
    property string selfName:  ""
    property variant navigationPane: null
    property variant chatPage: null           // the chat this page was opened from: told about a new name / picture
    property bool   isDark: app.getDarkTheme()

    property bool   loaded: false
    property string errorText: ""
    property string heroAvatar: ""
    property string linkText: ""
    property bool   muted: false
    property int    shownMembers: 40
    property variant info: null
    property variant allMembers: []           // [{id, name, avatar, localAvatar, role}]
    property variant avatarQueue: []          // [{id, url}] downloaded one by one (avatarTimer)
    property int    memberBase: -1            // model index of the first member row
    property bool   detailsRequested: false
    property string lastImage: ""

    function pad(n) { return (n < 10 ? "0" : "") + n }
    function fmtDate(ms) {
        var t = Number(ms);
        if (!(t > 0)) return "";
        var d = new Date(t < 100000000000 ? t * 1000 : t);
        return pad(d.getDate()) + "/" + pad(d.getMonth() + 1) + "/" + d.getFullYear();
    }

    function showImage(path) {
        if (!path || path.length === 0 || path.indexOf("asset:") === 0) return;
        imgSheet.imageSource = path;
        imgSheet.open();
    }

    function loadDetails() {
        if (detailsRequested || groupId.length === 0) return;
        detailsRequested = true;
        infoPage.muted = zService.isMutedThread(groupId);
        if (heroAvatar.length === 0 && avatarPath.length > 0) heroAvatar = avatarPath;
        rebuild();
        zService.fetchGroupInfo(groupId);
        zService.fetchGroupLink(groupId);
    }

    onGroupIdChanged: loadTimer.restart()
    onCreationCompleted: loadTimer.restart()

    // ---- rows ----
    function field(label, value, copy) {
        return { kind: "field", label: label, value: value, copy: copy === true };
    }

    function settingText(map, key, onText, offText) {
        return (Number(map[key]) === 1) ? onText : offText;
    }

    function rebuild() {
        infoModel.clear();
        var name = (info && info.name) ? info.name : groupName;
        var count = (info && info.totalMember) ? info.totalMember : 0;
        infoModel.append({
            kind: "hero",
            title: name.length > 0 ? name : qsTr("Group"),
            subtitle: count > 0 ? (count + " " + qsTr("members")) : "",
            created: (info && fmtDate(info.createdTime).length > 0) ? (qsTr("Created") + " " + fmtDate(info.createdTime)) : "",
            avatar: heroAvatar.length > 0 ? heroAvatar : "asset:///images/GroupsTab/default_group.png"
        });

        if (!loaded) {
            infoModel.append({ kind: "status", text: errorText.length > 0 ? errorText : qsTr("Loading...") });
            memberBase = -1;
            return;
        }

        var desc = (info.desc || "").replace(/^\s+|\s+$/g, "");
        if (desc.length > 0) infoModel.append(field(qsTr("Description"), desc));
        if (info.maxMember > 0) infoModel.append(field(qsTr("Member limit"), String(info.maxMember)));
        if (linkText.length > 0) infoModel.append(field(qsTr("Group link"), linkText, true));

        var s = info.setting || {};
        var rows = [];
        if (s.lockSendMsg !== undefined)       rows.push(field(qsTr("Send messages"), settingText(s, "lockSendMsg", qsTr("Admins only"), qsTr("Everyone"))));
        if (s.blockName !== undefined)         rows.push(field(qsTr("Change name and picture"), settingText(s, "blockName", qsTr("Admins only"), qsTr("Everyone"))));
        if (s.lockCreatePost !== undefined)    rows.push(field(qsTr("Create notes and reminders"), settingText(s, "lockCreatePost", qsTr("Admins only"), qsTr("Everyone"))));
        if (s.lockCreatePoll !== undefined)    rows.push(field(qsTr("Create polls"), settingText(s, "lockCreatePoll", qsTr("Admins only"), qsTr("Everyone"))));
        if (s.joinAppr !== undefined)          rows.push(field(qsTr("Membership approval"), settingText(s, "joinAppr", qsTr("On"), qsTr("Off"))));
        if (s.enableMsgHistory !== undefined)  rows.push(field(qsTr("New members see recent messages"), settingText(s, "enableMsgHistory", qsTr("Yes"), qsTr("No"))));
        if (s.signAdminMsg !== undefined)      rows.push(field(qsTr("Highlight admin messages"), settingText(s, "signAdminMsg", qsTr("On"), qsTr("Off"))));
        if (rows.length > 0) {
            infoModel.append({ kind: "section", title: qsTr("Group settings") });
            for (var r = 0; r < rows.length; r++) infoModel.append(rows[r]);
        }

        var total = info.totalMember > 0 ? info.totalMember : allMembers.length;
        infoModel.append({ kind: "section", title: qsTr("Members") + " (" + total + ")" });
        memberBase = infoModel.size();
        var shown = Math.min(shownMembers, allMembers.length);
        for (var i = 0; i < shown; i++) infoModel.append(memberRow(allMembers[i]));
        if (shown < allMembers.length)
            infoModel.append({ kind: "more", text: qsTr("Show more") + " (" + (allMembers.length - shown) + ")" });
    }

    function roleText(role) {
        return role === "owner" ? qsTr("Owner") : (role === "admin" ? qsTr("Admin") : "");
    }

    function memberRow(m) {
        return {
            kind: "member",
            id: m.id,
            name: m.name.length > 0 ? m.name : qsTr("Zalo user"),
            rawName: m.name,
            avatar: m.avatar,
            localAvatar: m.localAvatar,
            role: m.role,
            roleText: roleText(m.role)
        };
    }

    // Rewrites the member rows in place (no scroll jump) after names / pictures arrived.
    function refreshMemberRows() {
        if (memberBase < 0) return;
        var shown = Math.min(shownMembers, allMembers.length);
        for (var i = 0; i < shown; i++) {
            var idx = memberBase + i;
            if (idx >= infoModel.size()) break;
            var cur = infoModel.value(idx);
            if (!cur || cur.kind !== "member") break;
            var m = allMembers[i];
            if (cur.rawName !== m.name || cur.localAvatar !== m.localAvatar || cur.avatar !== m.avatar)
                infoModel.replace(idx, memberRow(m));
        }
    }

    // Asks Zalo for the names / pictures of visible members that are still unknown, and queues their pictures.
    function requestMissing() {
        var shown = Math.min(shownMembers, allMembers.length);
        var ids = [];
        var q = avatarQueue.slice(0);
        for (var i = 0; i < shown; i++) {
            var m = allMembers[i];
            if (m.name.length === 0 || (m.avatar.length === 0 && m.localAvatar.length === 0)) ids.push(m.id);
            if (m.localAvatar.length === 0) {
                var cached = zService.localAvatarFor(m.id);
                if (cached.length > 0) m.localAvatar = cached;
                else if (m.avatar.length > 0) {
                    var queued = false;
                    for (var k = 0; k < q.length; k++) if (q[k].id === m.id) { queued = true; break; }
                    if (!queued) q.push({ id: m.id, url: m.avatar });
                }
            }
        }
        avatarQueue = q;
        if (q.length > 0 && !avatarTimer.running) avatarTimer.start();
        if (ids.length > 0) zService.fetchGroupMemberProfiles(groupId, ids.slice(0, 60));
        refreshMemberRows();
    }

    function memberIndex(id) {
        for (var i = 0; i < allMembers.length; i++) if (allMembers[i].id === id) return i;
        return -1;
    }

    function openMember(d) {
        if (!navigationPane) return;
        var page = profileDef.createObject();
        if (!page) return;
        var i = memberIndex(d.id);
        var m = i >= 0 ? allMembers[i] : null;
        page.contactId      = d.id;
        page.contactName    = (m && m.name.length > 0) ? m.name : d.name;
        page.avatarPath     = (m && m.localAvatar.length > 0) ? m.localAvatar : "";
        page.avatarUrl      = m ? m.avatar : "";
        page.selfName       = infoPage.selfName;
        page.navigationPane = infoPage.navigationPane;
        navigationPane.push(page);
    }

    titleBar: TitleBar {
        kind: TitleBarKind.FreeForm
        kindProperties: FreeFormTitleBarKindProperties {
            content: Container {
                background: Color.create("#2575fc")
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                layout: DockLayout {}
                leftPadding: ui.du(2.5)

                Label {
                    text: qsTr("Group info")
                    verticalAlignment: VerticalAlignment.Center
                    horizontalAlignment: HorizontalAlignment.Left
                    textStyle { color: Color.White; base: SystemDefaults.TextStyles.TitleText; fontWeight: FontWeight.Bold }
                    topMargin: 0; bottomMargin: 0
                }
            }
        }
    }

    actions: [
        ActionItem {
            title: qsTr("Invite More")
            imageSource: "asset:///images/ChatView/ic_invite_to_bbm.png"
            ActionBar.placement: ActionBarPlacement.OnBar
            onTriggered: { groupInviteSheet.openInvite(infoPage.groupId, infoPage.groupName, infoPage.heroAvatar); }
        },
        ActionItem {
            title: infoPage.muted ? qsTr("Unmute") : qsTr("Mute notifications")
            imageSource: "asset:///images/ChatView/ic_notifications_off.png"
            ActionBar.placement: ActionBarPlacement.InOverflow
            onTriggered: { zService.setMute(infoPage.groupId, true, !infoPage.muted); }
        },
        ActionItem {
            title: qsTr("Copy group link")
            imageSource: "asset:///images/ChatView/ic_sb_notes.png"
            enabled: infoPage.linkText.length > 0
            ActionBar.placement: ActionBarPlacement.InOverflow
            onTriggered: { app.copyToClipboard(infoPage.linkText); copiedToast.show(); }
        },
        ActionItem {
            title: qsTr("Leave group")
            imageSource: "asset:///images/ChatView/ic_chat_leave.png"
            ActionBar.placement: ActionBarPlacement.InOverflow
            onTriggered: { leaveDialog.show(); }
        }
    ]

    ListView {
        id: infoList
        dataModel: infoModel
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment: VerticalAlignment.Fill

        function itemType(data, indexPath) { return data.kind; }

        listItemComponents: [
            ListItemComponent {
                type: "hero"
                Container {
                    horizontalAlignment: HorizontalAlignment.Fill

                    // Picture flush in the top-left corner, name and details beside it (plain background).
                    Container {
                        horizontalAlignment: HorizontalAlignment.Fill
                        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                        Container {
                            preferredWidth: ui.du(26)
                            preferredHeight: ui.du(26)
                            minWidth: ui.du(26)
                            background: Color.create("#2575fc")
                            layout: DockLayout {}
                            ImageView {
                                imageSource: ListItemData.avatar
                                horizontalAlignment: HorizontalAlignment.Fill
                                verticalAlignment: VerticalAlignment.Fill
                                scalingMethod: ScalingMethod.AspectFill
                            }
                        }

                        Container {
                            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                            verticalAlignment: VerticalAlignment.Fill
                            leftPadding: ui.du(2)
                            rightPadding: ui.du(2)
                            topPadding: ui.du(2)
                            Label {
                                text: ListItemData.title
                                multiline: false
                                textStyle { base: SystemDefaults.TextStyles.BigText }
                            }
                            Label {
                                visible: ListItemData.subtitle.length > 0
                                text: ListItemData.subtitle
                                textStyle { base: SystemDefaults.TextStyles.BodyText; color: Color.Gray }
                            }
                            Label {
                                visible: ListItemData.created.length > 0
                                text: ListItemData.created
                                textStyle { base: SystemDefaults.TextStyles.SmallText; color: Color.Gray }
                            }
                        }
                    }
                }
            },
            ListItemComponent {
                type: "field"
                Container {
                    horizontalAlignment: HorizontalAlignment.Fill
                    leftPadding: ui.du(3)
                    rightPadding: ui.du(3)
                    topPadding: ui.du(1)
                    Label {
                        text: ListItemData.label
                        textStyle { base: SystemDefaults.TextStyles.SmallText; color: Color.Gray }
                    }
                    Label {
                        text: ListItemData.value
                        multiline: true
                        textStyle { base: SystemDefaults.TextStyles.BodyText }
                        topMargin: ui.du(0.3)
                        bottomMargin: ui.du(1)
                    }
                }
            },
            ListItemComponent {
                type: "section"
                Container {
                    horizontalAlignment: HorizontalAlignment.Fill
                    leftPadding: ui.du(3)
                    rightPadding: ui.du(3)
                    topPadding: ui.du(2)
                    Divider { bottomMargin: ui.du(1) }
                    Label {
                        text: ListItemData.title
                        textStyle { base: SystemDefaults.TextStyles.SmallText; color: Color.create("#2575fc"); fontWeight: FontWeight.Bold }
                        bottomMargin: ui.du(0.5)
                    }
                }
            },
            ListItemComponent {
                type: "member"
                Container {
                    horizontalAlignment: HorizontalAlignment.Fill
                    layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                    leftPadding: ui.du(3)
                    rightPadding: ui.du(3)
                    topPadding: ui.du(0.8)
                    bottomPadding: ui.du(0.8)

                    ImageView {
                        preferredWidth: ui.du(8)
                        preferredHeight: ui.du(8)
                        minWidth: ui.du(8)
                        verticalAlignment: VerticalAlignment.Center
                        scalingMethod: ScalingMethod.AspectFill
                        imageSource: ListItemData.localAvatar.length > 0
                            ? ListItemData.localAvatar
                            : "asset:///images/ContactsTab/avatar_default.png"
                    }
                    Label {
                        text: ListItemData.name
                        multiline: false
                        verticalAlignment: VerticalAlignment.Center
                        leftMargin: ui.du(2)
                        layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                    }
                    Label {
                        visible: ListItemData.roleText.length > 0
                        text: ListItemData.roleText
                        verticalAlignment: VerticalAlignment.Center
                        textStyle {
                            base: SystemDefaults.TextStyles.SmallText
                            color: ListItemData.role === "owner" ? Color.create("#e6a100") : Color.create("#2575fc")
                        }
                    }
                }
            },
            ListItemComponent {
                type: "more"
                Container {
                    horizontalAlignment: HorizontalAlignment.Fill
                    topPadding: ui.du(2)
                    bottomPadding: ui.du(2)
                    Label {
                        text: ListItemData.text
                        horizontalAlignment: HorizontalAlignment.Center
                        textStyle { base: SystemDefaults.TextStyles.BodyText; color: Color.create("#2575fc"); textAlign: TextAlign.Center }
                    }
                }
            },
            ListItemComponent {
                type: "status"
                Container {
                    horizontalAlignment: HorizontalAlignment.Fill
                    topPadding: ui.du(3)
                    bottomPadding: ui.du(3)
                    Label {
                        text: ListItemData.text
                        multiline: true
                        horizontalAlignment: HorizontalAlignment.Center
                        textStyle { base: SystemDefaults.TextStyles.SmallText; color: Color.Gray; textAlign: TextAlign.Center }
                    }
                }
            }
        ]

        onTriggered: {
            var d = infoModel.data(indexPath);
            if (!d) return;
            if (d.kind === "member") {
                infoPage.openMember(d);
            } else if (d.kind === "more") {
                infoPage.shownMembers += 40;
                infoPage.rebuild();
                infoPage.requestMissing();
            } else if (d.kind === "hero") {
                infoPage.showImage(infoPage.heroAvatar);
            } else if (d.kind === "field" && d.copy) {
                app.copyToClipboard(d.value);
                copiedToast.show();
            }
        }
    }

    attachedObjects: [
        ArrayDataModel { id: infoModel },
        Timer {
            id: loadTimer
            interval: 50
            repeat: false
            onTriggered: infoPage.loadDetails()
        },
        Timer {
            // One picture request every 350 ms, like the contact lists (lists/avatarhub.js).
            id: avatarTimer
            interval: 350
            repeat: true
            onTriggered: {
                var q = infoPage.avatarQueue;
                if (q.length === 0) { avatarTimer.stop(); return; }
                var it = q.shift();
                infoPage.avatarQueue = q;
                zService.downloadAvatar(it.id, it.url);
            }
        },
        ComponentDefinition { id: profileDef; source: "asset:///ProfileView.qml" },
        SystemToast {
            id: copiedToast
            body: qsTr("Copied")
            position: SystemUiPosition.MiddleCenter
        },
        ConfirmDialog {
            id: leaveDialog
            title: qsTr("Leave group")
            body: qsTr("Leave ") + infoPage.groupName + qsTr("? You won't be able to receive messages from this group.")
            confirmLabel: qsTr("Leave")
            onConfirmed: zService.leaveGroup(infoPage.groupId)
        },
        GroupInviteSheet {
            id: groupInviteSheet
            isDark: infoPage.isDark
            onGroupRenamed: {
                infoPage.groupName = newName;
                if (infoPage.chatPage) infoPage.chatPage.threadName = newName;
            }
            onGroupAvatarUpdated: {
                if (infoPage.chatPage) infoPage.chatPage.avatarUrl = newAvatar;
            }
            onClosed: {
                // Members may have been added, the name or picture changed.
                zService.fetchGroupInfo(infoPage.groupId);
            }
        },
        Sheet {
            id: imgSheet
            property string imageSource: ""
            Page {
                actions: [
                    ActionItem {
                        title: qsTr("Close")
                        imageSource: "asset:///images/SettingsSheet/ic_close_white.png"
                        ActionBar.placement: ActionBarPlacement.Signature
                        onTriggered: imgSheet.close()
                    }
                ]
                Container {
                    background: Color.Black
                    layout: DockLayout {}
                    ScrollView {
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scrollViewProperties {
                            scrollMode: ScrollMode.Both
                            pinchToZoomEnabled: true
                            minContentScale: 1.0
                            maxContentScale: 5.0
                        }
                        ImageView {
                            imageSource: imgSheet.imageSource
                            scalingMethod: ScalingMethod.AspectFit
                            horizontalAlignment: HorizontalAlignment.Fill
                            verticalAlignment: VerticalAlignment.Fill
                        }
                    }
                }
            }
        },
        Connections {
            target: zService
            onGroupInfoReady: {
                if (groupId !== infoPage.groupId) return;
                if (error.length > 0) {
                    if (!infoPage.loaded) { infoPage.errorText = error; infoPage.rebuild(); }
                    return;
                }
                var old = infoPage.allMembers;
                var list = [];
                var mm = info.members || [];
                for (var i = 0; i < mm.length; i++) {
                    var prev = null;
                    for (var j = 0; j < old.length; j++) if (old[j].id === mm[i].id) { prev = old[j]; break; }
                    list.push({
                        id: mm[i].id,
                        name: (mm[i].name && mm[i].name.length > 0) ? mm[i].name : (prev ? prev.name : ""),
                        avatar: (mm[i].avatar && mm[i].avatar.length > 0) ? mm[i].avatar : (prev ? prev.avatar : ""),
                        localAvatar: prev ? prev.localAvatar : "",
                        role: mm[i].role
                    });
                }
                infoPage.info = info;
                infoPage.allMembers = list;
                infoPage.loaded = true;
                infoPage.errorText = "";
                if (info.name && info.name.length > 0) {
                    infoPage.groupName = info.name;
                    if (infoPage.chatPage && infoPage.chatPage.threadName !== info.name) infoPage.chatPage.threadName = info.name;
                }
                if (info.avatar && info.avatar.length > 0) zService.downloadAvatar("full_" + infoPage.groupId, info.avatar);
                infoPage.rebuild();
                infoPage.requestMissing();
            }
            onGroupMembersReady: {
                if (groupId !== infoPage.groupId) return;
                var list = infoPage.allMembers.slice(0);
                for (var i = 0; i < members.length; i++) {
                    var k = infoPage.memberIndex(members[i].id);
                    if (k < 0) continue;
                    if (members[i].name && members[i].name.length > 0) list[k].name = members[i].name;
                    if (members[i].avatar && members[i].avatar.length > 0) list[k].avatar = members[i].avatar;
                }
                infoPage.allMembers = list;
                infoPage.requestMissing();
            }
            onGroupLinkReady: {
                if (groupId !== infoPage.groupId) return;
                var l = enabled ? link : "";
                if (l === infoPage.linkText) return;
                infoPage.linkText = l;
                if (infoPage.loaded) infoPage.rebuild();
            }
            onAvatarReady: {
                if (threadId === ("full_" + infoPage.groupId)) {
                    infoPage.heroAvatar = localPath;
                    if (infoModel.size() > 0 && infoModel.value(0).kind === "hero") {
                        var h = infoModel.value(0);
                        h.avatar = localPath;
                        infoModel.replace(0, h);
                    }
                    return;
                }
                var i = infoPage.memberIndex(threadId);
                if (i < 0) return;
                var list = infoPage.allMembers.slice(0);
                list[i].localAvatar = localPath;
                infoPage.allMembers = list;
                infoPage.refreshMemberRows();
            }
            onMuteDone: {
                if (tid === infoPage.groupId && ok) infoPage.muted = muting;
            }
            onLeaveGroupDone: {
                if (groupId !== infoPage.groupId || !success) return;
                if (infoPage.navigationPane) infoPage.navigationPane.pop();
            }
        }
    ]
}
