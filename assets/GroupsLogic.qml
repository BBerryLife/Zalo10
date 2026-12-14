import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub

// Group list building, filtering and thread opening for GroupsTab.
// Reached through the same-named forwarders on the page.
QtObject {
    // Moves the next n not-yet-shown groups into the model (one batch append). Avatars are NOT requested here: only the
    // rows near the screen ask for theirs (requestVisibleAvatars), so a long list does not queue hundreds of
    // downloads for rows nobody has scrolled to.
    function appendPending(n) {
        var rows = groupsNav.pendingRows;   // a copy on every read: read once
        var end = Math.min(rows.length, groupsNav.pendingPos + n);
        if (end > groupsNav.pendingPos) groupModel.append(rows.slice(groupsNav.pendingPos, end));
        groupsNav.pendingPos = end;
        groupsNav.requestVisibleAvatars();
    }

    // Avatar requests for the rows around the first visible one (paced, see lists/avatarhub.js).
    function requestVisibleAvatars() {
        var m = groupsNav.searchVisible ? searchModel : groupModel;
        var n = m.size();
        if (n === 0) return;
        var sc = groupsNav.listMode ? groupListScroll : groupGridScroll;
        var fv = sc.firstVisibleItem;
        var from = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : 0;
        from = Math.max(0, from - 3);
        var to = Math.min(n, from + (groupsNav.listMode ? 20 : groupsNav.gridColumns * 7));
        for (var i = from; i < to; i++) {
            var r = m.value(i);
            if (!r) continue;
            var gurl = r.avatar || "";
            var gtid = r.threadId || "";
            if (gurl.length > 0 && gtid.length > 0 && !r.localAvatar) AvatarHub.enqueueOnce("groups", gtid, gurl);
        }
        if (AvatarHub.pending("groups") && !groupAvatarPaceTimer.running) groupAvatarPaceTimer.start();
    }

    function buildGroups(threads, restoreAvatars) {
        groupAppendTimer.stop();
        groupsNav.pendingRows = [];
        groupsNav.pendingPos = 0;
        groupsNav.pendingTotal = 0;
        groupsLoading.visible = false;
        AvatarHub.reset("groups");
        AvatarHub.invalidate("groups");
        var avatarByTid = {};
        if (restoreAvatars) {
            for (var a = 0; a < groupModel.size(); a++) {
                var ad = groupModel.value(a);
                if (ad.threadId && ad.localAvatar) avatarByTid[ad.threadId] = ad.localAvatar;
            }
        }
        var pinnedIds = zService.pinnedThreadIds();
        var pinMap = {};
        for (var pn = 0; pn < pinnedIds.length; pn++) pinMap[pinnedIds[pn]] = true;
        groupModel.clear();
        var arr = [];
        // Restore last messages from local history: the server's group list has none.
        var lastMsgs = zService.getThreadLastMessages();
        var unreadIds = zService.unreadThreadIds();
        var unreadMap = {};
        for (var u = 0; u < unreadIds.length; u++) unreadMap[unreadIds[u]] = true;
        for (var i = 0; i < threads.length; i++) {
            if (!threads[i].isGroup) continue;
            // Copy: writes into a list handed over by a C++ signal can silently no-op on this runtime.
            var g = {};
            for (var gk in threads[i]) g[gk] = threads[i][gk];
            g.localAvatar    = (restoreAvatars && avatarByTid[g.threadId || ""]) ? avatarByTid[g.threadId] : (threads[i].localAvatar || "");
            g.isPinned       = (pinMap[g.threadId || ""] === true);
            g.lastMsgIsMine  = false;
            g.lastMsgId      = "";
            g.lastMsgState   = 0;
            g.lastSenderName = "";
            g.sortTs         = 0;
            var lm = lastMsgs[g.threadId || ""];
            if (lm) {
                var isMine = (lm.isMine === true || lm.isMine === "true" || lm.isMine === 1);
                var mt = lm.msgType;
                var snippet;
                if (mt === 99 || mt === "99") {
                    snippet = isMine ? "You recalled a message" : "This message was recalled";
                } else if (mt === 2 || mt === "2") {
                    snippet = "[Photo]";
                } else {
                    snippet = groupsNav.msgSnippet(mt, lm.content);
                }
                g.lastMessage    = snippet;
                g.lastMsgIsMine  = isMine;
                g.lastMsgId      = lm.msgId || "";
                g.lastMsgState   = isMine ? (lm.state || 1) : 0;
                g.lastSenderName = lm.dName || "";
                g.lastTime       = lm.ts || "";
            }
            g.hasUnread = (unreadMap[g.threadId || ""] === true)
                          && (g.lastMessage || "").length > 0;
            if (g.lastTime && g.lastTime !== "") {
                var ts = parseInt(g.lastTime);
                if (!isNaN(ts)) {
                    g.sortTs = ts;
                    g.lastTime = groupsNav.formatTime(ts);
                }
            }
            arr.push(g);
        }
        arr.sort(function(a, b) {
            var pa = a.isPinned ? 1 : 0, pb = b.isPinned ? 1 : 0;
            if (pa !== pb) return pb - pa;
            return (b.sortTs || 0) - (a.sortTs || 0);
        });
        groupsNav.pendingRows = arr;
        groupsNav.pendingPos = 0;
        groupsNav.pendingTotal = arr.length;
        groupsNav.pendingRestore = restoreAvatars;
        groupsNav.appendPending(60);
        if (groupsNav.pendingPos < arr.length) groupAppendTimer.restart();
        groupsNav.groupCount = arr.length;
    }

    // The groups to list: the group list (fetched by this tab, or the saved one), plus the groups that have
    // messages, the groups resolved one by one (extraGroups) and the pinned ones. A pinned group or one without
    // a name that the list lacks is asked for alone (askGroupInfo).
    function localThreads() {
        var out = [];
        var seen = {};
        // The group list: the last one fetched (Groups tab), else the saved one.
        var cached = (groupsNav.lastThreads && groupsNav.lastThreads.length > 0) ? groupsNav.lastThreads : zService.cachedConversations();
        for (var c = 0; c < cached.length; c++) {
            if (cached[c].isGroup === false) continue;
            var cid = cached[c].threadId || "";
            if (cid.length === 0 || seen[cid] === true) continue;
            seen[cid] = true;
            out.push({ threadId: cid, name: cached[c].name || "", avatar: cached[c].avatar || "", isGroup: true });
        }
        var known = zService.cachedChatThreads();
        for (var k = 0; k < known.length; k++) {
            if (known[k].isGroup !== true) continue;
            var kid = known[k].threadId || "";
            if (kid.length === 0 || seen[kid] === true) continue;
            seen[kid] = true;
            var kname = known[k].name || "";
            if (kname.length === 0) groupsNav.askGroupInfo(kid);
            out.push({ threadId: kid, name: kname, avatar: known[k].avatar || "",
                       localAvatar: known[k].localAvatar || "", isGroup: true });
        }
        var extra = groupsNav.extraGroups;
        for (var ek in extra) {
            if (seen[ek] === true) continue;
            seen[ek] = true;
            out.push({ threadId: ek, name: extra[ek].name || "", avatar: extra[ek].avatar || "", isGroup: true });
        }
        var pinned = zService.pinnedThreadIds();
        for (var p = 0; p < pinned.length; p++) {
            var pid = pinned[p];
            // "g123" / "u123" are the server's own form of the plain id "123", which is also in the list.
            if (/^[uU][0-9]+$/.test(pid) || /^[gG][0-9]+$/.test(pid) || seen[pid] === true) continue;
            var gi = zService.cachedGroupInfo(pid);
            if ((gi.name || "").length > 0) {
                seen[pid] = true;
                out.push({ threadId: pid, name: gi.name, avatar: gi.avatar || "", localAvatar: gi.localAvatar || "", isGroup: true });
            } else {
                groupsNav.askGroupInfo(pid);   // listed once it turns out to be a group
            }
        }
        return out;
    }

    function reloadGroups() {
        groupsNav.buildGroups(groupsNav.localThreads(), groupModel.size() > 0);
    }


    // One fetchGroupInfo() per group id and session, paced by groupInfoTimer.
    function askGroupInfo(gid) {
        if (!gid || gid.length === 0 || groupsNav.infoAsked[gid] === true) return;
        var asked = {};
        for (var k in groupsNav.infoAsked) asked[k] = true;
        asked[gid] = true;
        groupsNav.infoAsked = asked;
        groupsNav.infoQueue = groupsNav.infoQueue.concat([gid]);
        if (!groupInfoTimer.running) groupInfoTimer.start();
    }

    // A group that is not in the saved list (just created, or resolved by fetchGroupInfo): keep it listed.
    function rememberGroup(gid, name, avatar) {
        if (!gid || gid.length === 0) return;
        var extra = {};
        for (var k in groupsNav.extraGroups) extra[k] = groupsNav.extraGroups[k];
        extra[gid] = { threadId: gid, name: name || "", avatar: avatar || "" };
        groupsNav.extraGroups = extra;
        groupsReloadTimer.restart();
    }

    // Avatar updates are an O(1) row lookup via AvatarHub instead of a model scan.
    function applyAvatar(tid, localPath) {
        AvatarHub.arrived("groups", tid);
        var hit = AvatarHub.find("groups", groupModel, tid);
        if (hit && hit.row.localAvatar !== localPath) {
            hit.row.localAvatar = localPath;
            groupModel.replace(hit.i, hit.row);
        }
        if (groupsNav.searchVisible) {
            var sh = AvatarHub.find("groupsSearch", searchModel, tid);
            if (sh && sh.row.localAvatar !== localPath) {
                sh.row.localAvatar = localPath;
                searchModel.replace(sh.i, sh.row);
            }
        }
    }

    function filterList() {
        var q = groupsNav.searchText.toLowerCase().trim();
        searchModel.clear();
        AvatarHub.invalidate("groupsSearch");
        // Empty query: searchVisible is false and the search model is not shown, so skip copying every group into it.
        if (q.length === 0) return;
        var hits = [];
        for (var i = 0; i < groupModel.size(); i++) {
            var g = groupModel.value(i);
            var name = (g.name || "").toLowerCase();
            if (name.indexOf(q) !== -1) hits.push(g);
        }
        if (hits.length > 0) searchModel.append(hits);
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
        if (mt !== 3 && mt !== "3") return (content || "").substring(0, 60);
        var fname = groupsNav.extractFileName(content);
        var ext = fname.substring(fname.lastIndexOf('.') + 1).toLowerCase();
        var isVideo = (ext === "mp4" || ext === "mov" || ext === "3gp" || ext === "mkv");
        if (isVideo) return "[Video]";
        return fname.length > 0 ? fname : "[File]";
    }

    // Preview line as a function (no block-body binding on Label.text, see videoBubble in
    // ChatView.qml). The prefix is "You: " here but "Me: " in ChatsTab.qml; intentional.
    function lastMessagePreview(lastMessage, lastMsgIsMine, lastSenderName) {
        var lm = lastMessage || "";
        if (lm.length === 0) return "No messages yet";
        var prefix = "";
        if (lastMsgIsMine === true || lastMsgIsMine === "true") {
            prefix = "You: ";
        } else if (lastSenderName && lastSenderName.length > 0) {
            prefix = lastSenderName.split(" ")[0] + ": ";
        }
        return prefix + lm;
    }

    // nameOverride / avatarOverride: a group that was just created is not in groupModel yet.
    function openThread(threadId, isGroup, nameOverride, avatarOverride) {
        while (groupsNav.count() > 1) {
            groupsNav.pop();
        }
        var page = groupsDef.createObject();
        if (!page) return;
        var threadName = "Group";
        var avatarUrl  = "asset:///images/GroupsTab/default_group.png";
        for (var i = 0; i < groupModel.size(); i++) {
            var d = groupModel.value(i);
            if ((d.threadId || "") === threadId) {
                threadName = d.name || "Group";
                var av = d.localAvatar || d.avatar || "";
                if (av.length > 0) avatarUrl = av;
                break;
            }
        }
        if (threadName === "Group" && nameOverride && nameOverride.length > 0) threadName = nameOverride;
        if (avatarOverride && avatarOverride.length > 0 && avatarUrl.indexOf("asset:") === 0) avatarUrl = avatarOverride;
        page.threadId   = threadId;
        page.threadName = threadName;
        page.isGroup    = true;
        page.avatarUrl  = avatarUrl;
        page.selfName   = groupsNav.selfName;
        groupsNav.push(page);
        groupsNav.currentPage = page;
        groupQmTriggerConn.target = page;
        groupBoardTriggerConn.target = page;
        page.startChat();
    }
}
