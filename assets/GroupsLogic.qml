import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"
import "lists/avatarhub.js" as AvatarHub

// Group list building, filtering and thread opening for GroupsTab.
// Reached through the same-named forwarders on the page.
QtObject {
    function appendPending(n) {
        var rows = groupsNav.pendingRows;
        var end = Math.min(rows.length, groupsNav.pendingPos + n);
        for (var j = groupsNav.pendingPos; j < end; j++) {
            var gg = rows[j];
            groupModel.append(gg);
            var gurl = gg.avatar || "";
            var gtid = gg.threadId || "";
            if (gurl.length > 0 && gtid.length > 0 && !(groupsNav.pendingRestore && gg.localAvatar))
                AvatarHub.enqueue("groups", gtid, gurl);
        }
        groupsNav.pendingPos = end;
        if (AvatarHub.pending("groups") && !groupAvatarPaceTimer.running) groupAvatarPaceTimer.start();
    }

    function buildGroups(threads, restoreAvatars) {
        groupAppendTimer.stop();
        groupsNav.pendingRows = [];
        groupsNav.pendingPos = 0;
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
            g.localAvatar    = (restoreAvatars && avatarByTid[g.threadId || ""]) ? avatarByTid[g.threadId] : "";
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
        groupsNav.pendingRestore = restoreAvatars;
        groupsNav.appendPending(60);
        if (groupsNav.pendingPos < arr.length) groupAppendTimer.restart();
        groupsNav.allGroups = arr;
        groupsNav.groupCount = arr.length;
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
        for (var i = 0; i < groupModel.size(); i++) {
            var g = groupModel.value(i);
            if (q.length === 0) {
                searchModel.append(g);
            } else {
                var name = (g.name || "").toLowerCase();
                if (name.indexOf(q) !== -1) searchModel.append(g);
            }
        }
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
