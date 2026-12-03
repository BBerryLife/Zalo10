import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// "Add Contact" sheet of the Contacts tab. The user types a phone number; the person is looked up
// (zca-js findUser) and shown with two choices: send a friend request (zca-js sendFriendRequest) or
// start a chat straight away. The friend-request state is read first (zca-js getFriendRequestStatus),
// so the first button adapts: already friends -> hidden, they asked you first -> Accept
// (acceptFriendRequest), you already asked -> Cancel request (undoFriendRequest).
Sheet {
    id: acSheet

    property bool    isDark: false
    property string  phase: "idle"          // idle | searching | found | failed
    property string  searchedPhone: ""
    property string  statusText: ""         // result of the search (or why it failed)
    property string  actionText: ""         // result of the last button press
    property bool    hasUser: false         // user is only valid when this is true
    property variant user: null             // { uid, name, zaloName, avatar, cover, status, gender, sdob, globalId }
    property string  localAvatar: ""
    property bool    statusChecked: false
    property bool    isFriend: false
    property bool    isRequested: false     // we already sent a request
    property bool    isRequesting: false    // they sent one to us
    property bool    busy: false
    property bool    isSelf: acSheet.hasUser && acSheet.user.uid === zService.selfUid

    signal chatRequested(string threadId, string name, string avatar, string localAvatar)
    // Somebody just became a friend (accepted): the Contacts tab reloads its list.
    signal friendsChanged()

    function openSheet() {
        phoneField.text = "";
        acSheet.resetResult();
        acSheet.phase = "idle";
        acSheet.statusText = "";
        acSheet.searchedPhone = "";
        acSheet.open();
        focusTimer.restart();
    }

    function closeSheet() {
        searchTimeout.stop();
        acSheet.busy = false;
        acSheet.close();
    }

    function resetResult() {
        acSheet.hasUser = false;
        acSheet.user = null;
        acSheet.localAvatar = "";
        acSheet.statusChecked = false;
        acSheet.isFriend = false;
        acSheet.isRequested = false;
        acSheet.isRequesting = false;
        acSheet.busy = false;
        acSheet.actionText = "";
    }

    function search() {
        var digits = phoneField.text.replace(/[^0-9]/g, "");
        if (digits.length === 0 || acSheet.phase === "searching") return;
        acSheet.resetResult();
        acSheet.searchedPhone = phoneField.text;
        acSheet.phase = "searching";
        acSheet.statusText = qsTr("Searching...");
        searchTimeout.restart();
        zService.findUserByPhone(phoneField.text);
    }

    function genderText(g) {
        if (g === 0) return qsTr("Male");
        if (g === 1) return qsTr("Female");
        return "";
    }

    // "Male · 12/03/1990" (either part may be missing)
    function detailText() {
        if (!acSheet.hasUser) return "";
        var parts = [];
        var g = acSheet.genderText(acSheet.user.gender);
        if (g.length > 0) parts.push(g);
        if ((acSheet.user.sdob || "").length > 0) parts.push(acSheet.user.sdob);
        return parts.join("  \u00b7  ");
    }

    function friendButtonText() {
        if (acSheet.isRequesting) return qsTr("Accept Friend Request");
        if (acSheet.isRequested) return qsTr("Cancel Friend Request");
        return qsTr("Send Friend Request");
    }

    function friendButtonPressed() {
        if (!acSheet.hasUser || acSheet.busy || !acSheet.statusChecked) return;
        acSheet.actionText = "";
        acSheet.busy = true;
        if (acSheet.isRequesting)      zService.acceptFriendRequest(acSheet.user.uid);
        else if (acSheet.isRequested)  zService.undoFriendRequest(acSheet.user.uid);
        else                           zService.sendFriendRequest(acSheet.user.uid, messageField.text);
    }

    attachedObjects: [
        Timer {
            id: focusTimer
            interval: 350
            repeat: false
            onTriggered: phoneField.requestFocus()
        },
        Timer {
            // A lookup that never answers must not leave the sheet spinning.
            id: searchTimeout
            interval: 20000
            repeat: false
            onTriggered: {
                if (acSheet.phase !== "searching") return;
                acSheet.phase = "failed";
                acSheet.statusText = qsTr("Zalo did not answer. Check your connection and try again.");
            }
        },
        Connections {
            target: zService

            onAddContactFound: {
                if (acSheet.phase !== "searching" || phone !== acSheet.searchedPhone) return;
                searchTimeout.stop();
                if (found) {
                    acSheet.user = user;
                    acSheet.hasUser = true;
                    acSheet.phase = "found";
                    acSheet.statusText = "";
                    if ((user.avatar || "").length > 0) zService.downloadAvatar(user.uid, user.avatar);
                    if (user.uid !== zService.selfUid) zService.fetchFriendRequestStatus(user.uid);
                } else {
                    acSheet.phase = "failed";
                    if (code === 216)
                        acSheet.statusText = qsTr("No Zalo account was found for this phone number, or its owner does not allow being found by phone.");
                    else if (error.length > 0)
                        acSheet.statusText = error;
                    else
                        acSheet.statusText = qsTr("Could not look up this number. Try again later.");
                }
            }

            onAvatarReady: {
                if (acSheet.hasUser && threadId === acSheet.user.uid) acSheet.localAvatar = localPath;
            }

            onFriendStatusReady: {
                if (!acSheet.hasUser || userId !== acSheet.user.uid) return;
                // When the status cannot be read the button still works as "Send Friend Request".
                acSheet.statusChecked = true;
                if (!ok) return;
                acSheet.isFriend = isFriend;
                acSheet.isRequested = isRequested;
                acSheet.isRequesting = isRequesting;
            }

            onFriendRequestSent: {
                if (!acSheet.hasUser || userId !== acSheet.user.uid) return;
                acSheet.busy = false;
                if (ok) {
                    acSheet.isRequested = true;
                    acSheet.actionText = qsTr("Friend request sent.");
                } else if (code === 225) {
                    acSheet.isFriend = true;
                    acSheet.isRequested = false;
                    acSheet.actionText = qsTr("You are already friends.");
                } else if (code === 222) {
                    // They had asked first: Zalo treats ours as accepting theirs.
                    acSheet.isFriend = true;
                    acSheet.isRequested = false;
                    acSheet.isRequesting = false;
                    acSheet.actionText = qsTr("You are now friends.");
                    acSheet.friendsChanged();
                } else if (code === 215) {
                    acSheet.actionText = qsTr("Zalo does not allow you to send a friend request to this person.");
                } else {
                    acSheet.actionText = error.length > 0 ? error : qsTr("Could not send the friend request.");
                }
            }

            onFriendRequestUndone: {
                if (!acSheet.hasUser || userId !== acSheet.user.uid) return;
                acSheet.busy = false;
                if (ok) {
                    acSheet.isRequested = false;
                    acSheet.actionText = qsTr("Friend request cancelled.");
                } else {
                    acSheet.actionText = error.length > 0 ? error : qsTr("Could not cancel the friend request.");
                }
            }

            onFriendRequestResponded: {
                if (!acSheet.hasUser || friendId !== acSheet.user.uid || !acSheet.busy) return;
                acSheet.busy = false;
                if (success && accepted) {
                    acSheet.isFriend = true;
                    acSheet.isRequesting = false;
                    acSheet.actionText = qsTr("You are now friends.");
                    acSheet.friendsChanged();
                } else {
                    acSheet.actionText = qsTr("Could not accept the friend request.");
                }
            }
        }
    ]

    content: Page {
        titleBar: TitleBar {
            title: qsTr("Add Contact")
            dismissAction: ActionItem {
                title: qsTr("Cancel")
                onTriggered: { acSheet.closeSheet(); }
            }
        }

        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill
            background: acSheet.isDark ? Color.create("#1a1a1a") : Color.White

            ScrollView {
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill
                scrollViewProperties { scrollMode: ScrollMode.Vertical }

                Container {
                    horizontalAlignment: HorizontalAlignment.Fill
                    topPadding: ui.du(1.5); bottomPadding: ui.du(2)
                    leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)

                    Label {
                        text: qsTr("Enter the phone number of the person you want to add.")
                        multiline: true
                        textStyle {
                            base: SystemDefaults.TextStyles.SmallText
                            color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#555555")
                        }
                    }

                    TextField {
                        id: phoneField
                        hintText: qsTr("Phone number")
                        horizontalAlignment: HorizontalAlignment.Fill
                        inputMode: TextFieldInputMode.PhoneNumber
                        input {
                            submitKey: SubmitKey.Search
                            onSubmitted: { acSheet.search(); }
                        }
                    }

                    Button {
                        text: qsTr("Find")
                        horizontalAlignment: HorizontalAlignment.Fill
                        enabled: acSheet.phase !== "searching"
                        onClicked: { acSheet.search(); }
                    }

                    // Searching / not found / error
                    Container {
                        visible: acSheet.phase === "searching" || acSheet.phase === "failed"
                        horizontalAlignment: HorizontalAlignment.Fill
                        topMargin: ui.du(2)
                        ActivityIndicator {
                            visible: acSheet.phase === "searching"
                            running: visible
                            horizontalAlignment: HorizontalAlignment.Center
                            preferredWidth: ui.du(8)
                            preferredHeight: ui.du(8)
                        }
                        Label {
                            text: acSheet.statusText
                            multiline: true
                            horizontalAlignment: HorizontalAlignment.Center
                            textStyle {
                                textAlign: TextAlign.Center
                                color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666")
                            }
                        }
                    }

                    // The person found
                    Container {
                        visible: acSheet.phase === "found"
                        horizontalAlignment: HorizontalAlignment.Fill
                        topMargin: ui.du(2)

                        Container {
                            horizontalAlignment: HorizontalAlignment.Fill
                            background: acSheet.isDark ? Color.create("#2a2a2a") : Color.create("#f2f2f2")
                            topPadding: ui.du(1.5); bottomPadding: ui.du(1.5)
                            leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                            ImageView {
                                preferredWidth: ui.du(14)
                                preferredHeight: ui.du(14)
                                minWidth: ui.du(14)
                                verticalAlignment: VerticalAlignment.Center
                                scalingMethod: ScalingMethod.AspectFill
                                imageSource: acSheet.localAvatar.length > 0
                                    ? acSheet.localAvatar : "asset:///images/ChatsTab/default_avt.png"
                            }

                            Container {
                                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                                verticalAlignment: VerticalAlignment.Center
                                leftMargin: ui.du(1.5)

                                Label {
                                    text: acSheet.hasUser ? acSheet.user.name : ""
                                    multiline: true
                                    topMargin: 0; bottomMargin: 0
                                    textStyle {
                                        base: SystemDefaults.TextStyles.TitleText
                                        fontWeight: FontWeight.Bold
                                        color: acSheet.isDark ? Color.White : Color.Black
                                    }
                                }
                                Label {
                                    visible: acSheet.detailText().length > 0
                                    text: acSheet.detailText()
                                    topMargin: ui.du(0.3); bottomMargin: 0
                                    textStyle {
                                        base: SystemDefaults.TextStyles.SmallText
                                        color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#555555")
                                    }
                                }
                                Label {
                                    visible: acSheet.hasUser && (acSheet.user.status || "").length > 0
                                    text: acSheet.hasUser ? acSheet.user.status : ""
                                    multiline: true
                                    topMargin: ui.du(0.3); bottomMargin: 0
                                    textStyle {
                                        base: SystemDefaults.TextStyles.SmallText
                                        color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#555555")
                                    }
                                }
                            }
                        }

                        Label {
                            visible: acSheet.isSelf
                            text: qsTr("This is your own account.")
                            multiline: true
                            topMargin: ui.du(1.5)
                            textStyle {
                                color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666")
                            }
                        }

                        Label {
                            visible: !acSheet.isSelf && acSheet.isFriend
                            text: qsTr("Already in your contacts.")
                            topMargin: ui.du(1.5)
                            textStyle {
                                color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666")
                            }
                        }

                        // Optional greeting sent with the friend request
                        TextField {
                            id: messageField
                            visible: !acSheet.isSelf && !acSheet.isFriend && !acSheet.isRequested && !acSheet.isRequesting
                            text: qsTr("Hi, I'd like to add you on Zalo.")
                            hintText: qsTr("Message")
                            horizontalAlignment: HorizontalAlignment.Fill
                            topMargin: ui.du(1.5)
                        }

                        Button {
                            visible: !acSheet.isSelf && !acSheet.isFriend
                            text: acSheet.friendButtonText()
                            enabled: acSheet.statusChecked && !acSheet.busy
                            horizontalAlignment: HorizontalAlignment.Fill
                            topMargin: ui.du(1.5)
                            onClicked: { acSheet.friendButtonPressed(); }
                        }

                        Button {
                            visible: !acSheet.isSelf
                            text: qsTr("Send Message")
                            horizontalAlignment: HorizontalAlignment.Fill
                            topMargin: ui.du(1)
                            onClicked: {
                                if (!acSheet.hasUser) return;
                                acSheet.chatRequested(acSheet.user.uid, acSheet.user.name,
                                                      acSheet.user.avatar || "", acSheet.localAvatar);
                            }
                        }

                        ActivityIndicator {
                            visible: acSheet.busy || !acSheet.statusChecked && !acSheet.isSelf
                            running: visible
                            horizontalAlignment: HorizontalAlignment.Center
                            preferredWidth: ui.du(6)
                            preferredHeight: ui.du(6)
                            topMargin: ui.du(1.5)
                        }

                        Label {
                            visible: acSheet.actionText.length > 0
                            text: acSheet.actionText
                            multiline: true
                            horizontalAlignment: HorizontalAlignment.Center
                            topMargin: ui.du(1.5)
                            textStyle {
                                textAlign: TextAlign.Center
                                color: acSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666")
                            }
                        }
                    }
                }
            }
        }
    }
}
