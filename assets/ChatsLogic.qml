import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub

// Chat list building, filtering and thread opening for ChatsTab.
// Reached through the same-named forwarders on the page.
QtObject {
    // Moves the next n not-yet-shown rows into the model (one batch append). Avatars are NOT requested here:
    // only the rows near the screen ask for theirs (requestVisibleAvatars), so a long list does not start
    // hundreds of downloads for rows nobody has scrolled to.
    function appendPending(n) {
        var rows = chatsNav.pendingRows;
        var end = Math.min(rows.length, chatsNav.pendingPos + n);
        if (end > chatsNav.pendingPos) friendModel.append(rows.slice(chatsNav.pendingPos, end));
        chatsNav.pendingPos = end;
        chatsNav.requestVisibleAvatars();
        // The filtered list is built from the model: redo it once the last slice is in.
        if (end >= rows.length && chatsNav.filterMode !== "all") chatsNav.refilter();
    }

    // The rest of the list goes into the model at once (search / filter work on the model).
    function appendAllPending() {
        if (chatsNav.pendingPos >= chatsNav.pendingRows.length) return;
        friendAppendTimer.stop();
        var rows = chatsNav.pendingRows;
        friendModel.append(rows.slice(chatsNav.pendingPos));
        chatsNav.pendingPos = rows.length;
        chatsNav.requestVisibleAvatars();
    }

    // Scroll-driven paging: the next slice goes in when the user gets near the end of what is loaded.
    function loadMoreIfNeeded() {
        if (chatsNav.listFiltered || chatsNav.pendingPos >= chatsNav.pendingRows.length) return;
        var fv = friendScroll.firstVisibleItem;
        var idx = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        if (idx + chatsNav.pageSize >= friendModel.size()) chatsNav.appendPending(chatsNav.pageSize);
    }

    // Avatar requests for the rows around the first visible one (the model that the list shows).
    function requestVisibleAvatars() {
        var m = friendList.dataModel;
        var n = m.size();
        if (n === 0) return;
        var fv = friendScroll.firstVisibleItem;
        var from = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        from = Math.max(0, from - 3);
        var to = Math.min(n, from + 20);
        for (var i = from; i < to; i++) {
            var r = m.value(i);
            if (!r) continue;
            var url = r.avatar || "";
            var tid = r.threadId || r.uid || "";
            if (url.length > 0 && tid.length > 0 && !r.localAvatar) AvatarHub.enqueueOnce("chats", tid, url);
        }
        if (AvatarHub.pending("chats") && !avatarPaceTimer.running) avatarPaceTimer.start();
    }

    // Rows that are not in the model yet (scroll-driven paging) still have to follow service events. These look up
    // / patch / take one of them by thread id. `pendingRows` is a copy on every read, so each call reads it once.
    function pendingIndexIn(rows, tid) {
        for (var i = chatsNav.pendingPos; i < rows.length; i++) {
            var r = rows[i];
            if ((r.threadId || r.uid || "") === tid) return i;
        }
        return -1;
    }
    function pendingRow(tid) {
        var rows = chatsNav.pendingRows;
        var i = chatsLogic.pendingIndexIn(rows, tid);
        return i >= 0 ? rows[i] : null;
    }
    // patchFn(row) edits the row in place; true when the row was waiting.
    function patchPending(tid, patchFn) {
        var rows = chatsNav.pendingRows;
        var i = chatsLogic.pendingIndexIn(rows, tid);
        if (i < 0) return false;
        patchFn(rows[i]);
        chatsNav.pendingRows = rows;
        unreadRecountTimer.restart();
        return true;
    }
    // Removes the waiting row and returns it (null when it was not waiting).
    function takePending(tid) {
        var rows = chatsNav.pendingRows;
        var i = chatsLogic.pendingIndexIn(rows, tid);
        if (i < 0) return null;
        var row = rows.splice(i, 1)[0];
        chatsNav.pendingRows = rows;
        return row;
    }
    // Row of a thread, from the model or from the rows still waiting (read only).
    function rowFor(tid) {
        var hit = AvatarHub.find("chats", friendModel, tid);
        if (hit) return hit.row;
        return chatsLogic.pendingRow(tid);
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
        if (chatsNav.pagedLoad) {
            // First page only (at least every pinned row, so new messages land under the pinned block); the rest
            // follows when the user scrolls (loadMoreIfNeeded).
            var pinnedRows = 0;
            for (var pr = 0; pr < outArr.length && outArr[pr].isPinned; pr++) pinnedRows++;
            chatsNav.appendPending(Math.max(chatsNav.pageSize, pinnedRows + 10));
        } else {
            chatsNav.appendPending(60);
            if (chatsNav.pendingPos < outArr.length) friendAppendTimer.restart();
        }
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
            var pnm = profile.zaloName || profile.displayName || "";
            var pav = profile.avatar || "";
            // A row that is still waiting to be shown gets the name / picture too.
            if (chatsLogic.patchPending(uid, function(r) {
                    if (pnm.length > 0 && (!r.name || r.name.length === 0)) r.name = pnm;
                    if (pav.length > 0 && !r.avatar && !r.localAvatar) r.avatar = pav;
                })) return;
            chatsNav.addPinnedRow(uid, false, pnm, pav);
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
            var gnm = info.name || "";
            var gav = info.avatar || "";
            if (chatsLogic.patchPending(gid, function(r) {
                    r.isGroup = true;
                    if (gnm.length > 0) r.name = gnm;
                    if (gav.length > 0 && !r.avatar && !r.localAvatar) r.avatar = gav;
                })) return;
            chatsNav.addPinnedRow(gid, true, gnm, gav);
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
        chatsLogic.takePending(tid);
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
        } else if (!hit) {
            chatsLogic.patchPending(tid, function(r) { r.localAvatar = localPath; });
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
        // Search and filters look at every conversation: load the rest of the list into the model first.
        if (q.length > 0 || mode !== "all") chatsLogic.appendAllPending();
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
        var known = chatsLogic.rowFor(threadId);
        if (known) {
            threadName = known.name || known.displayName || "";
            avatarUrl  = known.localAvatar || known.avatar || "";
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
        if (mt !== 3 && mt !== "3") {
            var plain = content || "";
            // A media type the app does not know yet arrives as raw JSON: never show it as the last message.
            if (plain.charAt(0) === "{" && (plain.indexOf('"href"') >= 0 || plain.indexOf('"thumb"') >= 0)) return "[Attachment]";
            return plain.substring(0, 60);
        }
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
