import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub

// Chat list building, filtering and thread opening for ChatsTab.
// Reached through the same-named forwarders on the page.
QtObject {
    function appendPending(n) {
        var rows = chatsNav.pendingRows;
        var end = Math.min(rows.length, chatsNav.pendingPos + n);
        for (var j = chatsNav.pendingPos; j < end; j++) {
            var ff = rows[j];
            friendModel.append(ff);
            var furl = ff.avatar || "";
            var ftid = ff.threadId || ff.uid || "";
            if (furl.length > 0 && ftid.length > 0 && !(chatsNav.pendingRestore && ff.localAvatar))
                AvatarHub.enqueue("chats", ftid, furl);
        }
        chatsNav.pendingPos = end;
        if (AvatarHub.pending("chats") && !avatarPaceTimer.running) avatarPaceTimer.start();
        // The filtered list is built from the model: redo it once the last slice is in.
        if (end >= rows.length && chatsNav.filterMode !== "all") chatsNav.refilter();
    }

    function buildChats(threads, restoreAvatars) {
        friendAppendTimer.stop();
        chatsNav.pendingRows = [];
        chatsNav.pendingPos = 0;
        AvatarHub.reset("chats");
        AvatarHub.invalidate("chats");
        var avatarByTid = {};
        if (restoreAvatars) {
            for (var a = 0; a < friendModel.size(); a++) {
                var ad = friendModel.value(a);
                var atid = ad.threadId || ad.uid || "";
                if (atid.length > 0 && ad.localAvatar) avatarByTid[atid] = ad.localAvatar;
            }
        }
        var pinnedIds = zService.pinnedThreadIds();
        var pinMap = {};
        for (var pn = 0; pn < pinnedIds.length; pn++) pinMap[pinnedIds[pn]] = true;
        friendModel.clear();
        var lastMsgs = zService.getThreadLastMessages();
        var unreadIds = zService.unreadThreadIds();
        var unreadMap = {};
        for (var u = 0; u < unreadIds.length; u++) unreadMap[unreadIds[u]] = true;
        // Build a fresh array: `threads` is a QVariantList from C++ and in-place writes
        // silently no-op on this runtime.
        var outArr = [];
        var needProfile = [];
        for (var i = 0; i < threads.length; i++) {
            var f = threads[i];
            var tid = f.threadId || f.uid || "";
            var lm = lastMsgs[tid];
            if (!lm) continue;   // a conversation is listed only when it has a message
            var out = {};
            for (var key in f) out[key] = f[key];
            out.threadId       = tid;
            out.isGroup        = (f.isGroup === true || f.isGroup === "true");
            out.isPinned       = (pinMap[tid] === true);
            out.hasUnread      = false;
            out.lastMsgIsMine  = false;
            out.lastMsgId      = "";
            out.lastMsgState   = 0;
            out.lastSenderName = "";
            out.lastMessage    = "";
            out.sortTs         = 0;
            if (!out.localAvatar) out.localAvatar = "";
            if (restoreAvatars && avatarByTid[tid]) out.localAvatar = avatarByTid[tid];
            var isMine = (lm.isMine === true || lm.isMine === "true" || lm.isMine === 1);
            var mt = lm.msgType;
            var snippet;
            if (mt === 99 || mt === "99") {
                snippet = isMine ? "You recalled a message" : "This message was recalled";
            } else if (mt === 2 || mt === "2") {
                snippet = "[Photo]";
            } else {
                snippet = chatsNav.msgSnippet(mt, lm.content);
            }
            out.lastMessage    = snippet;
            out.lastMsgIsMine  = isMine;
            out.lastMsgId      = lm.msgId || "";
            out.lastMsgState   = isMine ? (lm.state || 1) : 0;
            out.lastSenderName = lm.dName || "";
            out.lastTime       = lm.ts || "";
            out.hasUnread = (unreadMap[tid] === true);   // also when the last message is mine: "Mark as Unread" can be done on any chat
            if (out.lastTime && out.lastTime !== "") {
                var ts = parseInt(out.lastTime);
                if (!isNaN(ts)) {
                    if (ts > 0 && ts < 100000000000) ts = ts * 1000;   // seconds -> ms so both sort together
                    out.sortTs = ts;
                    out.lastTime = chatsNav.formatTime(ts);
                }
            }
            if (!out.name || out.name.length === 0 || (!out.avatar && !out.localAvatar))
                needProfile.push({ id: tid, isGroup: out.isGroup });
            outArr.push(out);
        }
        // Pinned conversations are listed even without a stored message, at the top. The server's pin list has
        // each id twice: "g123" / "u123" (kind + id) and "123". Only the plain ids are rows; the prefix tells
        // whether the id is a group or a person. A pinned id is listed once it is known (saved name) or once
        // the single request for it has answered (applyProfile / applyGroupInfo -> addPinnedRow), so a stale
        // pin never shows up as "Unknown User".
        var kindOf = {};
        for (var kq = 0; kq < pinnedIds.length; kq++) {
            var kid = pinnedIds[kq];
            if (chatsNav.isPrefixedPin(kid)) kindOf[kid.substring(1)] = kid.charAt(0).toLowerCase();
        }
        var listed = {};
        for (var oi = 0; oi < outArr.length; oi++) listed[outArr[oi].threadId] = true;
        for (var pp = 0; pp < pinnedIds.length; pp++) {
            var pid = pinnedIds[pp];
            if (!pid || pid.length === 0 || chatsNav.isPrefixedPin(pid) || listed[pid] === true || pid === zService.selfUid) continue;
            var kind = kindOf[pid] || "";
            var gi = (kind !== "u") ? zService.cachedGroupInfo(pid) : { name: "" };
            var knownGroup = ((gi.name || "").length > 0);
            var pw = knownGroup ? { name: gi.name, avatar: gi.avatar || "", localAvatar: gi.localAvatar || "" }
                                : (kind === "g" ? { name: "" } : chatsNav.personFor(pid, "", false));
            if ((pw.name || "").length > 0) {
                outArr.push({
                    threadId: pid, uid: pid, isGroup: knownGroup, isPinned: true, hasUnread: (unreadMap[pid] === true),
                    lastMsgIsMine: false, lastMsgId: "", lastMsgState: 0, lastSenderName: "", lastMessage: "",
                    lastTime: "", sortTs: 0, name: pw.name, avatar: pw.avatar || "",
                    localAvatar: (restoreAvatars && avatarByTid[pid]) ? avatarByTid[pid] : (pw.localAvatar || "")
                });
                if (!(pw.avatar || pw.localAvatar)) needProfile.push({ id: pid, isGroup: knownGroup });
            } else {
                // not known yet: ask (person and / or group by the prefix); the row is added when it answers
                if (kind !== "g") needProfile.push({ id: pid, isGroup: false });
                if (kind !== "u") needProfile.push({ id: pid, isGroup: true });
            }
        }
        outArr.sort(function(a, b) {
            var pa = a.isPinned ? 1 : 0, pb = b.isPinned ? 1 : 0;
            if (pa !== pb) return pb - pa;
            return (b.sortTs || 0) - (a.sortTs || 0);
        });
        chatsNav.pendingRows = outArr;
        chatsNav.pendingPos = 0;
        chatsNav.pendingRestore = restoreAvatars;
        chatsNav.appendPending(60);
        if (chatsNav.pendingPos < outArr.length) friendAppendTimer.restart();
        chatsNav.updateEmptyHint(outArr.length === 0);
        for (var np = 0; np < needProfile.length && np < 40; np++)
            chatsNav.queueProfile(needProfile[np].id, needProfile[np].isGroup);
    }

    function isPrefixedPin(id) {
        return id.length > 1 && /^[ugUG][0-9]+$/.test(id);
    }

    // A pinned id that answered a profile / group info request and has no row yet (no stored message): list it.
    function addPinnedRow(id, isGroup, name, avatar) {
        if (!name || name.length === 0 || AvatarHub.find("chats", friendModel, id)) return;
        var pinned = zService.pinnedThreadIds();
        var ok = false;
        for (var i = 0; i < pinned.length; i++) if (pinned[i] === id) { ok = true; break; }
        if (!ok) return;
        var row = {
            threadId: id, uid: id, isGroup: isGroup, isPinned: true, hasUnread: false,
            lastMsgIsMine: false, lastMsgId: "", lastMsgState: 0, lastSenderName: "", lastMessage: "",
            lastTime: "", sortTs: 0, name: name, avatar: avatar || "", localAvatar: ""
        };
        var at = 0;
        while (at < friendModel.size() && friendModel.value(at).isPinned === true) at++;
        friendModel.insert(at, row);
        AvatarHub.invalidate("chats");
        if (avatar && avatar.length > 0) {
            AvatarHub.enqueue("chats", id, avatar);
            if (!avatarPaceTimer.running) avatarPaceTimer.start();
        }
        chatsNav.rowsChanged();
    }

    function applyProfile(uid, profile) {
        var hit = AvatarHub.find("chats", friendModel, uid);
        if (!hit) {
            chatsNav.addPinnedRow(uid, false, profile.zaloName || profile.displayName || "", profile.avatar || "");
            return;
        }
        var row = hit.row;
        var changed = false;
        var nm = profile.zaloName || profile.displayName || "";
        if (nm.length > 0 && (!row.name || row.name.length === 0)) { row.name = nm; changed = true; }
        var av = profile.avatar || "";
        var wantAvatar = (av.length > 0 && !row.avatar && !row.localAvatar);
        if (wantAvatar) { row.avatar = av; changed = true; }
        if (changed) friendModel.replace(hit.i, row);
        if (wantAvatar) {
            AvatarHub.enqueue("chats", uid, av);
            if (!avatarPaceTimer.running) avatarPaceTimer.start();
        }
    }

    // Name / picture of a group, from fetchGroupInfo() of that one group (asked only for rows that lack them).
    function applyGroupInfo(gid, info) {
        var hit = AvatarHub.find("chats", friendModel, gid);
        if (!hit) {
            chatsNav.addPinnedRow(gid, true, info.name || "", info.avatar || "");
            return;
        }
        var row = hit.row;
        var changed = false;
        if (row.isGroup !== true) { row.isGroup = true; changed = true; }   // a pinned id that turned out to be a group
        var nm = info.name || "";
        if (nm.length > 0 && row.name !== nm) { row.name = nm; changed = true; }
        var av = info.avatar || "";
        var wantAvatar = (av.length > 0 && !row.avatar && !row.localAvatar);
        if (wantAvatar) { row.avatar = av; changed = true; }
        if (changed) friendModel.replace(hit.i, row);
        if (wantAvatar) {
            AvatarHub.enqueue("chats", gid, av);
            if (!avatarPaceTimer.running) avatarPaceTimer.start();
        }
        if (changed && chatsNav.listFiltered) chatsNav.refilter();
    }

    function removeThread(tid) {
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if ((d.threadId || d.uid || "") === tid) {
                friendModel.removeAt(i);
                chatsNav.rowsChanged();
                return;
            }
        }
    }

    // Name / picture for a thread that has no row yet (first message of a new chat).
    function personFor(tid, fallbackName, isGroup) {
        if (isGroup === true) {
            var gi = zService.cachedGroupInfo(tid);
            var kg = chatsNav.knownPeople[tid];
            var gname = (kg && kg.name) ? kg.name : (gi.name || "");
            if (gname.length === 0) gname = fallbackName || "";
            return {
                name: gname,
                avatar: gi.avatar || (kg ? kg.avatar : ""),
                localAvatar: gi.localAvatar || (kg ? kg.localAvatar : "")
            };
        }
        var kp = chatsNav.knownPeople[tid];
        var name = (kp && kp.name) ? kp.name : "";
        if (name.length === 0) name = zService.memberDisplayName(tid) || "";
        if (name.length === 0) name = fallbackName || "";
        return {
            name: name,
            avatar: kp ? kp.avatar : "",
            localAvatar: kp ? kp.localAvatar : ""
        };
    }

    // Avatar updates are an O(1) row lookup via AvatarHub instead of a model scan.
    function applyAvatar(tid, localPath) {
        AvatarHub.arrived("chats", tid);
        var hit = AvatarHub.find("chats", friendModel, tid);
        if (hit && hit.row.localAvatar !== localPath) {
            hit.row.localAvatar = localPath;
            friendModel.replace(hit.i, hit.row);
        }
        if (chatsNav.listFiltered) {
            var sh = AvatarHub.find("chatsSearch", searchModel, tid);
            if (sh && sh.row.localAvatar !== localPath) {
                sh.row.localAvatar = localPath;
                searchModel.replace(sh.i, sh.row);
            }
        }
    }

    // The list shown while a search text is typed and / or a filter (Chats, Groups, Unread) is chosen.
    function filterList() {
        var q = chatsNav.searchText.toLowerCase().trim();
        var mode = chatsNav.filterMode;
        searchModel.clear();
        AvatarHub.invalidate("chatsSearch");
        var hits = [];
        for (var i = 0; i < friendModel.size(); i++) {
            var f = friendModel.value(i);
            if (mode === "chats" && f.isGroup === true) continue;
            if (mode === "groups" && f.isGroup !== true) continue;
            if (mode === "unread" && f.hasUnread !== true) continue;
            if (q.length > 0) {
                var name = (f.name || f.displayName || "").toLowerCase();
                if (name.indexOf(q) === -1) continue;
            }
            hits.push(f);
        }
        if (hits.length > 0) searchModel.append(hits);   // one append instead of one per hit
        chatsNav.updateEmptyHint();
    }

    function openRow(item) {
        if (!item) return;
        var page = chatsDef.createObject();
        if (!page) return;
        var tid = item.threadId || item.uid || "";
        page.threadId   = tid;
        var rowIsGroup  = (item.isGroup === true);
        page.threadName = item.name || (rowIsGroup ? "Group" : "Chat");
        page.isGroup    = rowIsGroup;
        var rowAvatar   = item.localAvatar || item.avatar || "";
        if (rowAvatar.length === 0 && rowIsGroup) rowAvatar = "asset:///images/GroupsTab/default_group.png";
        page.avatarUrl  = rowAvatar;
        page.selfName   = chatsNav.selfName;
        var hit = AvatarHub.find("chats", friendModel, tid);
        if (hit && hit.row.hasUnread) { hit.row.hasUnread = false; friendModel.replace(hit.i, hit.row); }
        chatsNav.activeChatPage = page;
        chatPageConn.target = page;
        chatsNav.push(page);
        page.startChat();
    }

    function openThread(threadId, isGroup, nameHint, avatarHint) {
        while (chatsNav.count() > 1) {
            chatsNav.pop();
        }
        var page = chatsDef.createObject();
        if (!page) return;
        var threadName = "";
        var avatarUrl  = "";
        var hit = AvatarHub.find("chats", friendModel, threadId);
        if (hit) {
            threadName = hit.row.name || hit.row.displayName || "";
            avatarUrl  = hit.row.localAvatar || hit.row.avatar || "";
        }
        if (threadName.length === 0 || avatarUrl.length === 0) {
            var pf = chatsNav.personFor(threadId, nameHint || "", isGroup === true);
            if (threadName.length === 0) threadName = pf.name;
            if (avatarUrl.length === 0)  avatarUrl  = pf.localAvatar || pf.avatar || avatarHint || "";
        }
        if (threadName.length === 0) threadName = (isGroup === true) ? "Group" : "Chat";
        if (avatarUrl.length === 0 && isGroup === true) avatarUrl = "asset:///images/GroupsTab/default_group.png";
        page.threadId   = threadId;
        page.threadName = threadName;
        page.isGroup    = isGroup;
        page.avatarUrl  = avatarUrl;
        page.selfName   = chatsNav.selfName;
        chatsNav.activeChatPage = page;
        chatPageConn.target = page;
        chatsNav.push(page);
        page.startChat();
    }

    function msgSnippet(mt, content) {
        if (mt === 4 || mt === "4") {
            var c = content || "";
            var missed = c.indexOf('"callResult":"missed"') >= 0;
            var video  = c.indexOf('"callKind":"video"') >= 0;
            if (missed) return video ? "Missed video call" : "Missed call";
            return video ? "Video call" : "Voice call";
        }
        if (mt === 5 || mt === "5") return "[Sticker]";
        if (mt === 6 || mt === "6") {
            var lc = content || "";
            var lt = "";
            var li = lc.indexOf('"linkTitle":"');
            if (li >= 0) {
                li += 13;
                var le = lc.indexOf('"', li);
                if (le > li) lt = lc.substring(li, le);
            }
            return lt.length > 0 ? lt.substring(0, 60) : "[Link]";
        }
        if (mt !== 3 && mt !== "3") return (content || "").substring(0, 60);
        var fname = chatsNav.extractFileName(content);
        var ext = fname.substring(fname.lastIndexOf('.') + 1).toLowerCase();
        var isVideo = (ext === "mp4" || ext === "mov" || ext === "3gp" || ext === "mkv");
        if (isVideo) return "[Video]";
        return fname.length > 0 ? fname : "[File]";
    }

    // Preview line as a function: block-body bindings on Label.text are invalid in QtQuick1/Cascades
    // (see videoBubble in ChatView.qml).
    function lastMessagePreview(lastMessage, lastMsg, lastMsgIsMine, lastSenderName) {
        var lm = lastMessage || lastMsg || "";
        if (lm.length === 0) return "No messages yet";
        var prefix = "";
        if (lastMsgIsMine === true || lastMsgIsMine === "true") {
            prefix = "Me: ";
        } else if (lastSenderName && lastSenderName.length > 0) {
            prefix = lastSenderName.split(" ")[0] + ": ";
        }
        return prefix + lm;
    }
}
