import bb.cascades 1.4
import bb.cascades.pickers 1.0
import bb.system 1.0
import QtQuick 1.0

// "Invite More" of ChatView.
//  mode "create": opened from a one-to-one chat. Header like My Profile: group picture (default_group until a
//                 photo is picked) and a text box for the group name. The person of the chat is already ticked;
//                 the sheet creates the group with everyone ticked.
//  mode "invite": opened from a group. Same list, ticked people are added to the group. The group picture can
//                 be changed (tap it) and the name changed with the checkbox under the header.
// The people list is NewChatSheet's: ten suggestions, search as you type, but with a checkbox per row.
Sheet {
    id: giSheet

    property bool    isDark: false
    property string  sheetMode: "create"          // "create" | "invite"
    property string  groupId: ""
    property string  groupName: ""
    property string  groupAvatar: ""         // picture of the group (invite mode), may be a link
    property string  groupAvatarLocal: ""    // the same picture on disk once downloaded
    property string  seedId: ""              // create mode: the person of the chat, ticked from the start
    property string  seedName: ""
    property string  seedAvatar: ""
    property string  seedLocalAvatar: ""

    property bool    sheetShown: false
    property bool    busy: false
    property bool    loading: false
    property bool    searching: false
    property string  queryText: ""
    property string  statusText: ""
    property string  nameText: ""            // create mode: typed group name
    property string  renameText: ""          // invite mode: typed new name
    property bool    renameChecked: false
    property string  pendingAvatar: ""       // picked picture, applied when the sheet is confirmed
    property bool    wantCamera: false
    property variant people: []              // every friend: { threadId, name, key, avatar, localAvatar }
    property variant avatarMap: ({})         // threadId -> picture file already on disk
    property variant selectedMap: ({})       // threadId -> name of every ticked person
    property int     selectedCount: 0

    // invite mode: the calls run one after the other
    property variant steps: []
    property int     stepPos: 0
    property string  failText: ""
    property string  okText: ""
    property int     askedCount: 0
    property string  createdId: ""
    property string  createdName: ""

    property string  foldFrom: "\u00e0\u00e1\u1ea1\u1ea3\u00e3\u00e2\u1ea7\u1ea5\u1ead\u1ea9\u1eab\u0103\u1eb1\u1eaf\u1eb7\u1eb3\u1eb5\u00e8\u00e9\u1eb9\u1ebb\u1ebd\u00ea\u1ec1\u1ebf\u1ec7\u1ec3\u1ec5\u00ec\u00ed\u1ecb\u1ec9\u0129\u00f2\u00f3\u1ecd\u1ecf\u00f5\u00f4\u1ed3\u1ed1\u1ed9\u1ed5\u1ed7\u01a1\u1edd\u1edb\u1ee3\u1edf\u1ee1\u00f9\u00fa\u1ee5\u1ee7\u0169\u01b0\u1eeb\u1ee9\u1ef1\u1eed\u1eef\u1ef3\u00fd\u1ef5\u1ef7\u1ef9\u0111"
    property string  foldTo:   "aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd"

    signal groupCreated(string newGroupId, string newName, string newAvatar)
    signal groupRenamed(string changedGroupId, string newName)
    signal groupAvatarUpdated(string changedGroupId, string newAvatar)

    // Forwarders to GroupInviteLogic.
    function fold(s) { return inviteLogic.fold(s); }
    function resetState() { return inviteLogic.resetState(); }
    function startList() { return inviteLogic.startList(); }
    function openCreate(personId, personName, personAvatar, personLocalAvatar) { return inviteLogic.openCreate(personId, personName, personAvatar, personLocalAvatar); }
    function openInvite(gid, gname, gavatar) { return inviteLogic.openInvite(gid, gname, gavatar); }
    function loadPeople(list) { return inviteLogic.loadPeople(list); }
    function showSuggested() { return inviteLogic.showSuggested(); }
    function runSearch() { return inviteLogic.runSearch(); }
    function setRows(rows) { return inviteLogic.setRows(rows); }
    function applyAvatar(tid, path) { return inviteLogic.applyAvatar(tid, path); }
    function toggleRow(idx) { return inviteLogic.toggleRow(idx); }
    function updateAccept() { return inviteLogic.updateAccept(); }
    function confirm() { return inviteLogic.confirm(); }
    function runStep() { return inviteLogic.runStep(); }
    function stepDone(what, ok, errText, note) { return inviteLogic.stepDone(what, ok, errText, note); }
    function finishSteps() { return inviteLogic.finishSteps(); }
    function finishCreate(avatarOk, errText) { return inviteLogic.finishCreate(avatarOk, errText); }

    function trimmed(s) { return (s || "").replace(/^\s+|\s+$/g, ""); }

    // opening

    function closeSheet() {
        giSheet.loading = false;
        loadTimeout.stop();
        giSheet.close();
    }

    // people list (NewChatSheet)

    function loadFailed() {
        giSheet.loading = false;
        loadTimeout.stop();
        giSheet.statusText = "Could not load your contacts. Close this sheet and try again.";
    }

    function selectedIds() {
        var ids = [];
        for (var k in giSheet.selectedMap) ids.push(k);
        return ids;
    }

    // "Alice, Bob, Carol" when the group got no name.
    function autoName() {
        var names = [];
        for (var k in giSheet.selectedMap) {
            names.push(giSheet.selectedMap[k]);
            if (names.length >= 3) break;
        }
        return names.join(", ");
    }

    // picture

    function usePhoto(path) {
        if (!path || path.length === 0) return;
        giSheet.pendingAvatar = path;
        giSheet.updateAccept();
    }

    // confirm

    onClosed: {
        giSheet.sheetShown = false;
        giSheet.busy = false;
        giSheet.wantCamera = false;
        loadTimeout.stop();
    }

    attachedObjects: [
        GroupInviteLogic { id: inviteLogic },
        Timer {
            id: searchTimer
            interval: 200
            repeat: false
            onTriggered: giSheet.runSearch()
        },
        Timer {
            // fetchFriends() can be refused silently (cooldown / 429), so a load cannot wait forever.
            id: loadTimeout
            interval: 15000
            repeat: false
            onTriggered: { if (giSheet.loading) giSheet.loadFailed(); }
        },
        SystemToast { id: resultToast },
        SystemDialog {
            id: avatarDialog
            title: qsTr("Group Picture")
            body: qsTr("Where should the picture come from?")
            confirmButton.label: qsTr("Choose Photo")
            confirmButton.enabled: true
            cancelButton.label: qsTr("Cancel")
            cancelButton.enabled: true
            buttons: [ SystemUiButton { label: qsTr("Open Camera"); enabled: true } ]
            onFinished: {
                if (result === SystemUiResult.ConfirmButtonSelection) {
                    photoPicker.open();
                } else if (result === SystemUiResult.ButtonSelection) {
                    giSheet.wantCamera = true;
                    app.captureCameraPhoto();
                }
            }
        },
        FilePicker {
            id: photoPicker
            type: FileType.Picture
            mode: FilePickerMode.Picker
            title: qsTr("Select Picture")
            onFileSelected: giSheet.usePhoto(selectedFiles[0])
        },
        Connections {
            target: app
            onCameraPhotoCaptured: {
                if (!giSheet.sheetShown || !giSheet.wantCamera) return;
                giSheet.wantCamera = false;
                giSheet.usePhoto(path);
            }
        },
        Connections {
            target: zService
            onFriendsReady: {
                if (!giSheet.sheetShown || !giSheet.loading) return;
                giSheet.loading = false;
                loadTimeout.stop();
                giSheet.statusText = "";
                giSheet.loadPeople(friends);
                giSheet.runSearch();
            }
            onFriendsFetchFailed: {
                if (giSheet.sheetShown && giSheet.loading) giSheet.loadFailed();
            }
            onAvatarReady: {
                if (!giSheet.sheetShown) return;
                if (threadId === "grp_" + giSheet.groupId) giSheet.groupAvatarLocal = localPath;
                else giSheet.applyAvatar(threadId, localPath);
            }
            onCreateGroupDone: {
                if (!giSheet.sheetShown || !giSheet.busy || giSheet.sheetMode !== "create") return;
                if (!ok) {
                    giSheet.busy = false;
                    giSheet.updateAccept();
                    resultToast.body = qsTr("Could not create the group") + (error.length > 0 ? ": " + error : "");
                    resultToast.show();
                    return;
                }
                giSheet.createdId = groupId;
                if (giSheet.pendingAvatar.length > 0) zService.changeGroupAvatar(groupId, giSheet.pendingAvatar);
                else giSheet.finishCreate(true, "");
            }
            onAddGroupMembersDone: {
                if (!giSheet.sheetShown || !giSheet.busy || giSheet.sheetMode !== "invite") return;
                if (giSheet.steps[giSheet.stepPos] !== "add" || groupId !== giSheet.groupId) return;
                if (!ok) { giSheet.stepDone("add", false, error, ""); return; }
                if (failedCount >= giSheet.askedCount) {
                    giSheet.stepDone("add", false, "they could not be added (already members, or their privacy settings)", "");
                    return;
                }
                giSheet.stepDone("add", true, "", failedCount > 0 ? (failedCount + " could not be added") : "");
            }
            onChangeGroupNameDone: {
                if (!giSheet.sheetShown || !giSheet.busy || giSheet.sheetMode !== "invite") return;
                if (giSheet.steps[giSheet.stepPos] !== "rename" || groupId !== giSheet.groupId) return;
                giSheet.stepDone("rename", ok, error, "");
            }
            onChangeGroupAvatarDone: {
                if (!giSheet.sheetShown || !giSheet.busy) return;
                if (giSheet.sheetMode === "create") {
                    if (groupId !== giSheet.createdId) return;
                    giSheet.finishCreate(ok, error);
                } else {
                    if (giSheet.steps[giSheet.stepPos] !== "avatar" || groupId !== giSheet.groupId) return;
                    giSheet.stepDone("avatar", ok, error, "");
                }
            }
        },
        ArrayDataModel { id: listModel }
    ]

    content: Page {
        titleBar: TitleBar {
            title: giSheet.sheetMode === "create" ? qsTr("Create Group") : qsTr("Invite More")
            dismissAction: ActionItem {
                title: qsTr("Cancel")
                onTriggered: { giSheet.closeSheet(); }
            }
            acceptAction: ActionItem {
                id: confirmAction
                title: giSheet.sheetMode === "create" ? qsTr("Create") : qsTr("Add")
                enabled: false
                onTriggered: { giSheet.confirm(); }
            }
        }

        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill
            background: giSheet.isDark ? Color.create("#1a1a1a") : Color.White

            // Header laid out like the My Profile view, but without a cover: the group picture sits flush in
            // the top-left corner, the name (a text box when creating) beside it, all on the plain page colour.
            Container {
                preferredHeight: ui.du(26)
                horizontalAlignment: HorizontalAlignment.Fill
                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                // Group picture: tap to pick one. The translucent strip carries the hint.
                Container {
                    preferredWidth: ui.du(26)
                    preferredHeight: ui.du(26)
                    minWidth: ui.du(26)
                    background: Color.create("#2575fc")
                    layout: DockLayout {}
                    gestureHandlers: TapHandler {
                        onTapped: { if (!giSheet.busy) avatarDialog.show(); }
                    }

                    ImageView {
                        imageSource: giSheet.pendingAvatar.length > 0 ? giSheet.pendingAvatar
                                   : ((giSheet.sheetMode === "invite" && giSheet.groupAvatarLocal.length > 0)
                                      ? giSheet.groupAvatarLocal
                                      : "asset:///images/GroupsTab/default_group.png")
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFill
                    }
                    Container {
                        verticalAlignment: VerticalAlignment.Bottom
                        horizontalAlignment: HorizontalAlignment.Fill
                        preferredHeight: ui.du(4.5)
                        background: Color.create("#99000000")
                        layout: DockLayout {}
                        Label {
                            text: qsTr("Change")
                            horizontalAlignment: HorizontalAlignment.Center
                            verticalAlignment: VerticalAlignment.Center
                            textStyle { base: SystemDefaults.TextStyles.SmallText; color: Color.White }
                        }
                    }
                    ActivityIndicator {
                        running: giSheet.busy
                        visible: giSheet.busy
                        preferredWidth: ui.du(9)
                        preferredHeight: ui.du(9)
                        horizontalAlignment: HorizontalAlignment.Center
                        verticalAlignment: VerticalAlignment.Center
                    }
                }

                // Name from the very top of the header, like the name in My Profile. Create: a text box.
                Container {
                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                    verticalAlignment: VerticalAlignment.Fill
                    leftPadding: ui.du(2)
                    rightPadding: ui.du(2)
                    topPadding: ui.du(2)
                    TextField {
                        id: nameField
                        visible: giSheet.sheetMode === "create"
                        hintText: qsTr("Group name")
                        horizontalAlignment: HorizontalAlignment.Fill
                        maximumLength: 100
                        input {
                            flags: TextInputFlag.AutoCorrectionOff | TextInputFlag.SpellCheckOff | TextInputFlag.PredictionOff
                        }
                        onTextChanging: giSheet.nameText = text
                    }
                    Label {
                        visible: giSheet.sheetMode === "invite"
                        text: giSheet.groupName.length > 0 ? giSheet.groupName : qsTr("Group")
                        multiline: false
                        textStyle { base: SystemDefaults.TextStyles.BigText; color: giSheet.isDark ? Color.White : Color.Black }
                    }
                    Label {
                        text: giSheet.selectedCount > 0
                            ? (giSheet.selectedCount + (giSheet.selectedCount === 1 ? " person selected" : " people selected"))
                            : "Pick people below"
                        textStyle {
                            base: SystemDefaults.TextStyles.BodyText
                            color: giSheet.isDark ? Color.create("#b0b0b0") : Color.create("#7a7a7a")
                        }
                    }
                }
            }

            // invite mode: change the group name too
            Container {
                visible: giSheet.sheetMode === "invite"
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(0.8); bottomPadding: ui.du(0.8)
                leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                CheckBox {
                    id: renameBox
                    text: qsTr("Change group name")
                    onCheckedChanged: {
                        giSheet.renameChecked = checked;
                        giSheet.updateAccept();
                    }
                }
                TextField {
                    id: renameField
                    visible: giSheet.renameChecked
                    hintText: qsTr("New group name")
                    horizontalAlignment: HorizontalAlignment.Fill
                    maximumLength: 100
                    input {
                        flags: TextInputFlag.AutoCorrectionOff | TextInputFlag.SpellCheckOff | TextInputFlag.PredictionOff
                    }
                    onTextChanging: {
                        giSheet.renameText = text;
                        giSheet.updateAccept();
                    }
                }
            }

            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(1); bottomPadding: ui.du(1)
                leftPadding: ui.du(1.2); rightPadding: ui.du(1.2)
                TextField {
                    id: searchField
                    hintText: qsTr("Search name...")
                    horizontalAlignment: HorizontalAlignment.Fill
                    input {
                        flags: TextInputFlag.AutoCapitalizationOff | TextInputFlag.AutoCorrectionOff
                               | TextInputFlag.SpellCheckOff | TextInputFlag.PredictionOff
                    }
                    onTextChanging: {
                        giSheet.queryText = text;
                        searchTimer.restart();
                    }
                }
            }

            Container {
                visible: !giSheet.searching && listModel.size() > 0
                horizontalAlignment: HorizontalAlignment.Fill
                background: giSheet.isDark ? Color.create("#2a2a2a") : Color.create("#eeeeee")
                topPadding: ui.du(0.8); bottomPadding: ui.du(0.8)
                leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                Label {
                    text: qsTr("Suggested")
                    textStyle {
                        base: SystemDefaults.TextStyles.SmallText
                        fontWeight: FontWeight.Bold
                        color: giSheet.isDark ? Color.create("#b0b0b0") : Color.create("#555555")
                    }
                }
            }

            Label {
                visible: giSheet.statusText.length > 0
                text: giSheet.statusText
                multiline: true
                horizontalAlignment: HorizontalAlignment.Center
                topMargin: ui.du(4)
                textStyle {
                    textAlign: TextAlign.Center
                    color: giSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666")
                }
            }

            ListView {
                id: personList
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                horizontalAlignment: HorizontalAlignment.Fill
                dataModel: listModel
                property bool isDarkProxy: giSheet.isDark

                listItemComponents: [
                    ListItemComponent {
                        CustomListItem {
                            id: rowRoot
                            dividerVisible: true
                            Container {
                                background: rowRoot.ListItem.view.isDarkProxy ? Color.create("#1a1a1a") : Color.White
                                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                                horizontalAlignment: HorizontalAlignment.Fill
                                verticalAlignment: VerticalAlignment.Center
                                topPadding: ui.du(1); bottomPadding: ui.du(1)
                                leftPadding: ui.du(1.2); rightPadding: ui.du(1.2)

                                ImageView {
                                    preferredWidth: ui.du(8)
                                    preferredHeight: ui.du(8)
                                    minWidth: ui.du(8)
                                    verticalAlignment: VerticalAlignment.Center
                                    scalingMethod: ScalingMethod.AspectFill
                                    imageSource: ListItemData.localAvatar ? ListItemData.localAvatar : "asset:///images/ChatsTab/default_avt.png"
                                }
                                Label {
                                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                                    verticalAlignment: VerticalAlignment.Center
                                    leftMargin: ui.du(1.2)
                                    text: ListItemData.name || qsTr("Unknown")
                                    textStyle {
                                        color: rowRoot.ListItem.view.isDarkProxy ? Color.White : Color.Black
                                        fontSize: FontSize.Medium
                                    }
                                }
                                CheckBox {
                                    verticalAlignment: VerticalAlignment.Center
                                    checked: ListItemData.checked === true
                                    // enabled must stay true or Cascades greys out the checkbox. PassThrough lets taps reach the
                                    // ListItem's onTriggered; otherwise the checkbox flips but the selection never updates.
                                    touchPropagationMode: TouchPropagationMode.PassThrough
                                }
                            }
                        }
                    }
                ]

                onTriggered: { giSheet.toggleRow(indexPath[0]); }
            }
        }
    }
}
