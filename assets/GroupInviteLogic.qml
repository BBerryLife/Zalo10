import bb.cascades 1.4
import bb.cascades.pickers 1.0
import bb.system 1.0
import QtQuick 1.0

// Member list, selection and the create / invite / rename steps of GroupInviteSheet.
// Reached through the same-named forwarders on the page.
QtObject {
    function fold(s) {
        var t = (s || "").toLowerCase();
        var out = "";
        for (var i = 0; i < t.length; i++) {
            var c = t.charAt(i);
            var code = t.charCodeAt(i);
            if (code >= 0x300 && code <= 0x36f) continue;   // combining accent
            var k = giSheet.foldFrom.indexOf(c);
            out += (k >= 0) ? giSheet.foldTo.charAt(k) : c;
        }
        return out;
    }

    function resetState() {
        giSheet.busy = false;
        giSheet.nameText = "";
        giSheet.renameText = "";
        giSheet.renameChecked = false;
        renameBox.checked = false;
        giSheet.pendingAvatar = "";
        giSheet.wantCamera = false;
        giSheet.selectedMap = ({});
        giSheet.selectedCount = 0;
        giSheet.steps = [];
        giSheet.stepPos = 0;
        giSheet.failText = "";
        giSheet.okText = "";
        giSheet.createdId = "";
        giSheet.queryText = "";
        giSheet.searching = false;
        giSheet.statusText = "";
        searchField.text = "";
        nameField.text = "";
        renameField.text = "";
        listModel.clear();
    }

    function startList() {
        var cached = zService.cachedFriends();
        if (cached.length > 0) {
            giSheet.loading = false;
            giSheet.loadPeople(cached);
            giSheet.showSuggested();
        } else {
            giSheet.people = [];
            giSheet.loading = true;
            giSheet.statusText = "Loading contacts...";
            loadTimeout.restart();
            zService.fetchFriends();
        }
        giSheet.open();
    }

    function openCreate(personId, personName, personAvatar, personLocalAvatar) {
        giSheet.resetState();
        giSheet.sheetMode = "create";
        giSheet.groupId = "";
        giSheet.seedId = personId || "";
        giSheet.seedName = personName || "";
        giSheet.seedAvatar = personAvatar || "";
        giSheet.seedLocalAvatar = personLocalAvatar || "";
        if (giSheet.seedId.length > 0) {
            var m = {};
            m[giSheet.seedId] = giSheet.seedName.length > 0 ? giSheet.seedName : "Chat";
            giSheet.selectedMap = m;
            giSheet.selectedCount = 1;
        }
        giSheet.sheetShown = true;
        giSheet.startList();
        giSheet.updateAccept();
    }

    function openInvite(gid, gname, gavatar) {
        giSheet.resetState();
        giSheet.sheetMode = "invite";
        giSheet.groupId = gid || "";
        giSheet.groupName = gname || "";
        giSheet.renameText = giSheet.groupName;
        renameField.text = giSheet.groupName;
        giSheet.seedId = "";
        giSheet.groupAvatar = gavatar || "";
        giSheet.groupAvatarLocal = "";
        if (giSheet.groupAvatar.length > 0 && giSheet.groupAvatar.indexOf("http") === 0) {
            zService.downloadAvatar("grp_" + giSheet.groupId, giSheet.groupAvatar);
        } else if (giSheet.groupAvatar.length > 0 && giSheet.groupAvatar.indexOf("asset:") !== 0) {
            giSheet.groupAvatarLocal = giSheet.groupAvatar;
        }
        giSheet.sheetShown = true;
        giSheet.startList();
        giSheet.updateAccept();
    }

    function loadPeople(list) {
        var arr = [];
        for (var i = 0; i < list.length; i++) {
            var f = list[i];
            var tid = f.threadId || f.uid || "";
            var name = f.name || f.displayName || "";
            if (tid.length === 0 || name.length === 0) continue;
            arr.push({
                threadId: tid, name: name, key: giSheet.fold(name),
                avatar: f.avatar || "", localAvatar: f.localAvatar || ""
            });
        }
        giSheet.people = arr;
    }

    // Ten people, any ten. In create mode the person of the chat comes first.
    function showSuggested() {
        var ppl = giSheet.people;
        var idx = [];
        for (var i = 0; i < ppl.length; i++) {
            if (ppl[i].threadId === giSheet.seedId) continue;
            idx.push(i);
        }
        var pick = [];
        if (giSheet.seedId.length > 0) {
            pick.push({ threadId: giSheet.seedId, name: giSheet.seedName.length > 0 ? giSheet.seedName : "Chat",
                        key: "", avatar: giSheet.seedAvatar, localAvatar: giSheet.seedLocalAvatar });
        }
        var want = Math.min(10, idx.length);
        for (var n = 0; n < want; n++) {
            var j = n + Math.floor(Math.random() * (idx.length - n));
            var tmp = idx[n]; idx[n] = idx[j]; idx[j] = tmp;
            pick.push(ppl[idx[n]]);
        }
        giSheet.searching = false;
        giSheet.setRows(pick);
        giSheet.statusText = (ppl.length === 0 && !giSheet.loading && pick.length === 0) ? "You have no contacts yet." : "";
    }

    function runSearch() {
        var q = giSheet.fold(giSheet.queryText).replace(/^\s+|\s+$/g, "");
        if (q.length === 0) { giSheet.showSuggested(); return; }
        if (giSheet.loading) return;
        var ppl = giSheet.people;
        var strong = [];
        var weak = [];
        for (var i = 0; i < ppl.length; i++) {
            var key = ppl[i].key;
            var at = key.indexOf(q);
            if (at < 0) continue;
            if (at === 0 || key.charAt(at - 1) === " ") strong.push(ppl[i]);
            else if (weak.length < 40) weak.push(ppl[i]);
            if (strong.length >= 40) break;
        }
        giSheet.searching = true;
        giSheet.setRows(strong.concat(weak).slice(0, 40));
        giSheet.statusText = (listModel.size() === 0) ? "No one found" : "";
    }

    function setRows(rows) {
        listModel.clear();
        for (var i = 0; i < rows.length; i++) {
            var r = rows[i];
            var local = giSheet.avatarMap[r.threadId] || r.localAvatar || "";
            listModel.append({
                threadId: r.threadId, name: r.name, avatar: r.avatar, localAvatar: local,
                checked: giSheet.selectedMap[r.threadId] !== undefined
            });
            if (local.length === 0 && r.avatar.length > 0) zService.downloadAvatar(r.threadId, r.avatar);
        }
    }

    function applyAvatar(tid, path) {
        var m = {};
        for (var k in giSheet.avatarMap) m[k] = giSheet.avatarMap[k];
        if (m[tid] === path) return;
        m[tid] = path;
        giSheet.avatarMap = m;
        for (var i = 0; i < listModel.size(); i++) {
            var d = listModel.value(i);
            if (d.threadId === tid) { d.localAvatar = path; listModel.replace(i, d); break; }
        }
    }

    function toggleRow(idx) {
        var item = listModel.value(idx);
        if (!item || giSheet.busy) return;
        item.checked = !item.checked;
        listModel.replace(idx, item);
        var m = {};
        var n = 0;
        for (var k in giSheet.selectedMap) { m[k] = giSheet.selectedMap[k]; n++; }
        if (item.checked) {
            if (m[item.threadId] === undefined) n++;
            m[item.threadId] = item.name;
        } else if (m[item.threadId] !== undefined) {
            delete m[item.threadId];
            n--;
        }
        giSheet.selectedMap = m;
        giSheet.selectedCount = n;
        giSheet.updateAccept();
    }

    function updateAccept() {
        var can = false;
        if (!giSheet.busy) {
            if (giSheet.sheetMode === "create") {
                can = giSheet.selectedCount >= 1;
            } else {
                can = giSheet.selectedCount >= 1
                   || (giSheet.renameChecked && giSheet.trimmed(giSheet.renameText).length > 0)
                   || giSheet.pendingAvatar.length > 0;
            }
        }
        confirmAction.enabled = can;
    }

    function confirm() {
        if (giSheet.busy) return;
        if (giSheet.sheetMode === "create") {
            if (giSheet.selectedCount < 1) return;
            var nm = giSheet.trimmed(giSheet.nameText);
            if (nm.length === 0) nm = giSheet.autoName();
            giSheet.createdName = nm;
            giSheet.createdId = "";
            giSheet.busy = true;
            giSheet.updateAccept();
            zService.createGroup(nm, giSheet.selectedIds());
        } else {
            var st = [];
            if (giSheet.selectedCount >= 1) st.push("add");
            if (giSheet.renameChecked && giSheet.trimmed(giSheet.renameText).length > 0) st.push("rename");
            if (giSheet.pendingAvatar.length > 0) st.push("avatar");
            if (st.length === 0) return;
            giSheet.steps = st;
            giSheet.stepPos = 0;
            giSheet.failText = "";
            giSheet.okText = "";
            giSheet.busy = true;
            giSheet.updateAccept();
            giSheet.runStep();
        }
    }

    function runStep() {
        if (giSheet.stepPos >= giSheet.steps.length) { giSheet.finishSteps(); return; }
        var s = giSheet.steps[giSheet.stepPos];
        if (s === "add") {
            giSheet.askedCount = giSheet.selectedCount;
            zService.addGroupMembers(giSheet.groupId, giSheet.selectedIds());
        } else if (s === "rename") {
            zService.changeGroupName(giSheet.groupId, giSheet.trimmed(giSheet.renameText));
        } else {
            zService.changeGroupAvatar(giSheet.groupId, giSheet.pendingAvatar);
        }
    }

    // A step ended. Steps that worked are cleared, so pressing the button again only repeats the failed ones.
    function stepDone(what, ok, errText, note) {
        if (ok) {
            if (what === "add") {
                for (var i = 0; i < listModel.size(); i++) {
                    var d = listModel.value(i);
                    if (d.checked) { d.checked = false; listModel.replace(i, d); }
                }
                giSheet.selectedMap = ({});
                giSheet.selectedCount = 0;
                giSheet.okText += (giSheet.okText.length > 0 ? ", " : "") + "members added" + (note.length > 0 ? " (" + note + ")" : "");
            } else if (what === "rename") {
                var newName = giSheet.trimmed(giSheet.renameText);
                giSheet.groupName = newName;
                giSheet.renameChecked = false;
                renameBox.checked = false;
                giSheet.groupRenamed(giSheet.groupId, newName);
                giSheet.okText += (giSheet.okText.length > 0 ? ", " : "") + "name changed";
            } else {
                var shown = giSheet.pendingAvatar;
                giSheet.groupAvatarLocal = shown;
                giSheet.pendingAvatar = "";
                giSheet.groupAvatarUpdated(giSheet.groupId, shown);
                giSheet.okText += (giSheet.okText.length > 0 ? ", " : "") + "picture changed";
            }
        } else {
            var label = (what === "add") ? "Add members" : ((what === "rename") ? "Rename" : "Picture");
            giSheet.failText += (giSheet.failText.length > 0 ? "\n" : "") + label + ": " + errText;
        }
        giSheet.stepPos = giSheet.stepPos + 1;
        giSheet.runStep();
    }

    function finishSteps() {
        giSheet.busy = false;
        giSheet.updateAccept();
        if (giSheet.failText.length > 0) {
            resultToast.body = giSheet.failText;
            resultToast.show();
            return;
        }
        var t = giSheet.okText;
        if (t.length > 0) t = t.charAt(0).toUpperCase() + t.substring(1);
        resultToast.body = t;
        resultToast.show();
        giSheet.closeSheet();
    }

    function finishCreate(avatarOk, errText) {
        giSheet.busy = false;
        var av = (avatarOk && giSheet.pendingAvatar.length > 0) ? giSheet.pendingAvatar : "";
        resultToast.body = avatarOk ? qsTr("Group created") : qsTr("Group created, but the picture could not be set: ") + errText;
        resultToast.show();
        var gid = giSheet.createdId;
        var gname = giSheet.createdName;
        giSheet.closeSheet();
        giSheet.groupCreated(gid, gname, av);
    }
}
