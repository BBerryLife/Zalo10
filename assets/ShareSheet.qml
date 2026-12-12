import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// "Share to" sheet: opened when another app shares pictures, videos or audio with Zalo10. Contacts and groups are
// mixed in one list: ten suggestions (recent chats first), and the matching names as you type. Picking one emits
// picked(); main.qml sends the files there and opens the chat.
Sheet {
    id: shSheet

    property bool    isDark: false
    property bool    loading: false
    property bool    searching: false
    property string  queryText: ""
    property string  statusText: ""
    property variant people: []       // every friend: { threadId, name, key (folded name), avatar, localAvatar }
    property variant avatarMap: ({})  // threadId -> picture file already on disk
    property string  foldFrom: "\u00e0\u00e1\u1ea1\u1ea3\u00e3\u00e2\u1ea7\u1ea5\u1ead\u1ea9\u1eab\u0103\u1eb1\u1eaf\u1eb7\u1eb3\u1eb5\u00e8\u00e9\u1eb9\u1ebb\u1ebd\u00ea\u1ec1\u1ebf\u1ec7\u1ec3\u1ec5\u00ec\u00ed\u1ecb\u1ec9\u0129\u00f2\u00f3\u1ecd\u1ecf\u00f5\u00f4\u1ed3\u1ed1\u1ed9\u1ed5\u1ed7\u01a1\u1edd\u1edb\u1ee3\u1edf\u1ee1\u00f9\u00fa\u1ee5\u1ee7\u0169\u01b0\u1eeb\u1ee9\u1ef1\u1eed\u1eef\u1ef3\u00fd\u1ef5\u1ef7\u1ef9\u0111"
    property string  foldTo:   "aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd"

    property variant paths: []          // local files being shared
    signal picked(string threadId, string name, bool isGroup, string avatar, string localAvatar)

    // Lower case, no Vietnamese accents: typing "nguyen" finds "Nguyễn".
    function fold(s) {
        var t = (s || "").toLowerCase();
        var out = "";
        for (var i = 0; i < t.length; i++) {
            var c = t.charAt(i);
            var code = t.charCodeAt(i);
            if (code >= 0x300 && code <= 0x36f) continue;   // combining accent
            var k = shSheet.foldFrom.indexOf(c);
            out += (k >= 0) ? shSheet.foldTo.charAt(k) : c;
        }
        return out;
    }

    function openSheet(files) {
        shSheet.paths = files || [];
        searchField.text = "";
        shSheet.queryText = "";
        shSheet.searching = false;
        shSheet.statusText = "";
        listModel.clear();
        var cached = zService.cachedFriends();
        if (cached.length > 0) {
            shSheet.loading = false;
            shSheet.loadPeople(cached);
            shSheet.showSuggested();
        } else {
            // First time: the friend list is read once, only to be searched here.
            shSheet.people = [];
            shSheet.loading = true;
            shSheet.statusText = "Loading contacts...";
            loadTimeout.restart();
            zService.fetchFriends();
        }
        shSheet.open();
        focusTimer.restart();
    }

    function closeSheet() {
        shSheet.loading = false;
        loadTimeout.stop();
        shSheet.close();
    }

    function loadPeople(list) {
        var arr = [];
        for (var i = 0; i < list.length; i++) {
            var f = list[i];
            var tid = f.threadId || f.uid || "";
            var name = f.name || f.displayName || "";
            if (tid.length === 0 || name.length === 0) continue;
            arr.push({
                threadId: tid, name: name, key: shSheet.fold(name), isGroup: false,
                avatar: f.avatar || "", localAvatar: f.localAvatar || ""
            });
        }
        // Groups come from the saved group list, mixed into the same list.
        var groups = zService.cachedConversations();
        for (var g = 0; g < groups.length; g++) {
            var gr = groups[g];
            if (!gr.threadId || !gr.name) continue;
            arr.push({
                threadId: gr.threadId, name: gr.name, key: shSheet.fold(gr.name), isGroup: true,
                avatar: gr.avatar || "", localAvatar: gr.localAvatar || ""
            });
        }
        shSheet.people = arr;
    }

    // Ten suggestions mixing contacts and groups: the latest conversations first, then random others.
    function showSuggested() {
        var ppl = shSheet.people;
        var pick = [];
        var used = {};
        var recent = zService.cachedChatThreads();
        for (var r = 0; r < recent.length && pick.length < 10; r++) {
            var rt = recent[r];
            for (var p = 0; p < ppl.length; p++) {
                if (ppl[p].threadId === rt.threadId && !used[rt.threadId]) { used[rt.threadId] = true; pick.push(ppl[p]); break; }
            }
        }
        var rest = [];
        for (var i = 0; i < ppl.length; i++) if (!used[ppl[i].threadId]) rest.push(ppl[i]);
        while (pick.length < 10 && rest.length > 0) {
            var j = Math.floor(Math.random() * rest.length);
            pick.push(rest[j]);
            rest.splice(j, 1);
        }
        shSheet.searching = false;
        shSheet.setRows(pick);
        shSheet.statusText = (ppl.length === 0 && !shSheet.loading) ? "You have no contacts or groups yet." : "";
    }

    function runSearch() {
        var q = shSheet.fold(shSheet.queryText).replace(/^\s+|\s+$/g, "");
        if (q.length === 0) { shSheet.showSuggested(); return; }
        if (shSheet.loading) return;   // the answer to the pending load shows the results
        var ppl = shSheet.people;
        var strong = [];   // name or one of its words starts with the text
        var weak = [];     // the text is somewhere inside
        for (var i = 0; i < ppl.length; i++) {
            var key = ppl[i].key;
            var at = key.indexOf(q);
            if (at < 0) continue;
            if (at === 0 || key.charAt(at - 1) === " ") strong.push(ppl[i]);
            else if (weak.length < 40) weak.push(ppl[i]);
            if (strong.length >= 40) break;
        }
        shSheet.searching = true;
        shSheet.setRows(strong.concat(weak).slice(0, 40));
        shSheet.statusText = (listModel.size() === 0) ? "No one found" : "";
    }

    function setRows(rows) {
        listModel.clear();
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var local = shSheet.avatarMap[r.threadId] || r.localAvatar || "";
            listModel.append({ threadId: r.threadId, name: r.name, avatar: r.avatar, localAvatar: local, isGroup: r.isGroup === true });
            if (local.length === 0 && r.avatar.length > 0) zService.downloadAvatar(r.threadId, r.avatar);
        }
    }

    function applyAvatar(tid, path) {
        var m = {};
        for (var k in shSheet.avatarMap) m[k] = shSheet.avatarMap[k];
        if (m[tid] === path) return;
        m[tid] = path;
        shSheet.avatarMap = m;
        for (var i = 0; i < listModel.size(); i++) {
            var d = listModel.value(i);
            if (d.threadId === tid) { d.localAvatar = path; listModel.replace(i, d); break; }
        }
    }

    function loadFailed() {
        shSheet.loading = false;
        loadTimeout.stop();
        shSheet.statusText = "Could not load your contacts. Close this sheet and try again.";
    }

    attachedObjects: [
        Timer {
            id: focusTimer
            interval: 350
            repeat: false
            onTriggered: searchField.requestFocus()
        },
        Timer {
            id: searchTimer
            interval: 200
            repeat: false
            onTriggered: shSheet.runSearch()
        },
        Timer {
            // fetchFriends() can be refused silently (cooldown / 429), so a load cannot wait forever.
            id: loadTimeout
            interval: 15000
            repeat: false
            onTriggered: { if (shSheet.loading) shSheet.loadFailed(); }
        },
        Connections {
            target: zService
            onFriendsReady: {
                if (!shSheet.loading) return;
                shSheet.loading = false;
                loadTimeout.stop();
                shSheet.statusText = "";
                shSheet.loadPeople(friends);
                shSheet.runSearch();
            }
            onFriendsFetchFailed: {
                if (shSheet.loading) shSheet.loadFailed();
            }
            onAvatarReady: {
                shSheet.applyAvatar(threadId, localPath);
            }
        },
        ArrayDataModel { id: listModel }
    ]

    content: Page {
        titleBar: TitleBar {
            title: qsTr("Share to")
            dismissAction: ActionItem {
                title: qsTr("Cancel")
                onTriggered: { shSheet.closeSheet(); }
            }
        }

        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill
            background: shSheet.isDark ? Color.create("#1a1a1a") : Color.White

            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(1); bottomPadding: ui.du(1)
                leftPadding: ui.du(1.2); rightPadding: ui.du(1.2)
                TextField {
                    id: searchField
                    hintText: qsTr("Search contacts and groups...")
                    horizontalAlignment: HorizontalAlignment.Fill
                    input {
                        flags: TextInputFlag.AutoCapitalizationOff | TextInputFlag.AutoCorrectionOff
                               | TextInputFlag.SpellCheckOff | TextInputFlag.PredictionOff
                    }
                    onTextChanging: {
                        shSheet.queryText = text;
                        searchTimer.restart();
                    }
                }
            }

            Label {
                text: shSheet.paths.length === 1 ? qsTr("Sending 1 file") : (qsTr("Sending ") + shSheet.paths.length + qsTr(" files"))
                horizontalAlignment: HorizontalAlignment.Center
                textStyle { fontSize: FontSize.Small; color: shSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666") }
            }

            // "Suggested" header: part of the content, not the sheet's title bar.
            Container {
                visible: !shSheet.searching && listModel.size() > 0
                horizontalAlignment: HorizontalAlignment.Fill
                background: shSheet.isDark ? Color.create("#2a2a2a") : Color.create("#eeeeee")
                topPadding: ui.du(0.8); bottomPadding: ui.du(0.8)
                leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                Label {
                    text: qsTr("Suggested")
                    textStyle {
                        base: SystemDefaults.TextStyles.SmallText
                        fontWeight: FontWeight.Bold
                        color: shSheet.isDark ? Color.create("#b0b0b0") : Color.create("#555555")
                    }
                }
            }

            Label {
                visible: shSheet.statusText.length > 0
                text: shSheet.statusText
                multiline: true
                horizontalAlignment: HorizontalAlignment.Center
                topMargin: ui.du(4)
                textStyle {
                    textAlign: TextAlign.Center
                    color: shSheet.isDark ? Color.create("#b0b0b0") : Color.create("#666666")
                }
            }

            ListView {
                id: personList
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                horizontalAlignment: HorizontalAlignment.Fill
                dataModel: listModel
                property bool isDarkProxy: shSheet.isDark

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
                                    imageSource: ListItemData.localAvatar ? ListItemData.localAvatar
                                        : (ListItemData.isGroup === true ? "asset:///images/GroupsTab/default_group.png" : "asset:///images/ChatsTab/default_avt.png")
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
                            }
                        }
                    }
                ]

                onTriggered: {
                    var item = dataModel.data(indexPath);
                    if (!item) return;
                    shSheet.picked(item.threadId || "", item.name || "", item.isGroup === true, item.avatar || "", item.localAvatar || "");
                }
            }
        }
    }
}
