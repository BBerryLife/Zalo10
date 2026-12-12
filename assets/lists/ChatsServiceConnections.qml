import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

Connections {
    target: zService

    onProfileDetailsReady: {
        friendList.setOnline(uid, profile.lastActionTime);
        chatsNav.applyProfile(uid, profile);
    }

    // One group's name / picture, asked for a row that had none (never for the whole group list).
    onGroupInfoReady: {
        if (!info || !info.name) return;
        chatsNav.applyGroupInfo(groupId, info);
    }

    onHistorySynced: {
        chatsNav.loadChats(true);
    }
    onPinnedChanged: {
        chatsNav.loadChats(true);
    }

    onAvatarReady: {
        // O(1) row lookup (see lists/avatarhub.js) instead of scanning the whole list.
        chatsNav.applyAvatar(threadId, localPath);
    }

    onLoginSuccess: {
        if (typeof displayName !== "undefined" && displayName.length > 0)
            chatsNav.selfName = displayName;
        // The list comes from the stored messages: no friend list is fetched for this tab.
        if (friendModel.size() === 0) chatsNav.loadChats(false);
    }

    onNewMessage: {
        // Group messages show up here too: a group is listed from its first message on, nothing is fetched for it.
        var isGrp = (message.isGroup === true || message.isGroup === "true");
        var tid = threadId;
        var snippet = (message.msgType === 2 || message.msgType === "2")
            ? "[Photo]" : chatsNav.msgSnippet(message.msgType, message.content);
        var isMine = (message.isMine === true || message.isMine === "true" || message.isMine === 1);
        var senderName = message.dName || "";
        var tsNum = Number(message.ts);
        if (!(tsNum > 0)) tsNum = Date.now();
        else if (tsNum < 100000000000) tsNum = tsNum * 1000;
        if (!isMine) chatsNav.onUnreadMessage();
        var unread = !isMine && !zService.isActiveThread(tid);
        zService.setThreadUnread(tid, unread);
        app.noteUnread(tid, unread);

        var found = false;
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if ((d.threadId || d.uid || "") === tid) {
                d.lastMessage    = snippet;
                d.lastMsgIsMine  = isMine;
                d.lastMsgId      = message.msgId || "";
                d.lastMsgState   = isMine ? 1 : 0;
                d.lastSenderName = senderName;
                d.hasUnread      = unread;
                d.sortTs         = tsNum;
                d.lastTime       = chatsNav.formatTime(tsNum);
                friendModel.removeAt(i);
                // Newest on top, right under the pinned chats (pinned ones stay first).
                friendModel.insert(d.isPinned ? chatsNav.firstPinnedSlot(tid) : chatsNav.firstUnpinnedIndex(), d);
                found = true;
                break;
            }
        }

        // A conversation that is in the list but not shown yet (scroll-driven paging): bring it to the top now.
        if (!found && tid.length > 0) {
            var waiting = chatsNav.takePendingRow(tid);
            if (waiting) {
                waiting.lastMessage    = snippet;
                waiting.lastMsgIsMine  = isMine;
                waiting.lastMsgId      = message.msgId || "";
                waiting.lastMsgState   = isMine ? 1 : 0;
                waiting.lastSenderName = senderName;
                waiting.hasUnread      = unread;
                waiting.sortTs         = tsNum;
                waiting.lastTime       = chatsNav.formatTime(tsNum);
                friendModel.insert(waiting.isPinned ? chatsNav.firstPinnedSlot(tid) : chatsNav.firstUnpinnedIndex(), waiting);
                chatsNav.rowsChanged();
                found = true;
            }
        }

        // A thread is listed only once it has a message, so the first message of a new chat (sent by us
        // from the New Chat sheet, or received from a stranger / opened from the Hub) creates its row.
        if (!found && tid.length > 0) {
            // For a group the sender of the message is not the group's name: unknown names are asked for below.
            var who = chatsNav.personFor(tid, (isMine || isGrp) ? "" : senderName, isGrp);
            var nr = {
                threadId: tid, uid: tid, isGroup: isGrp,
                name: who.name,
                avatar: who.avatar, localAvatar: who.localAvatar,
                isPinned: false, hasUnread: unread,
                lastMessage: snippet, lastMsgIsMine: isMine,
                lastMsgId: message.msgId || "", lastMsgState: isMine ? 1 : 0,
                lastSenderName: senderName,
                sortTs: tsNum, lastTime: chatsNav.formatTime(tsNum)
            };
            friendModel.insert(chatsNav.firstUnpinnedIndex(), nr);
            chatsNav.rowsChanged();
            if (who.avatar.length > 0 && who.localAvatar.length === 0)
                chatsNav.requestAvatar(tid, who.avatar);
            if (who.name.length === 0 || (who.avatar.length === 0 && who.localAvatar.length === 0))
                chatsNav.queueProfile(tid, isGrp);
        }

        // Search results show their own copy of the row: keep it in step.
        for (var j = 0; j < searchModel.size(); j++) {
            var sd = searchModel.value(j);
            if ((sd.threadId || sd.uid || "") === tid) {
                sd.lastMessage = snippet; sd.lastMsgIsMine = isMine; sd.lastMsgId = message.msgId || "";
                sd.lastMsgState = isMine ? 1 : 0; sd.lastSenderName = senderName; sd.hasUnread = unread;
                sd.lastTime = chatsNav.formatTime(tsNum);
                searchModel.replace(j, sd);
                break;
            }
        }
        chatsNav.refilter();
    }

    onThreadRead: {
        app.noteUnread(threadId, false);
        var readShown = false;
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if ((d.threadId || d.uid || "") === threadId) {
                if (d.hasUnread) { d.hasUnread = false; friendModel.replace(i, d); }
                readShown = true;
                break;
            }
        }
        if (!readShown) chatsNav.patchPendingRow(threadId, function(r) { r.hasUnread = false; });
        for (var j = 0; j < searchModel.size(); j++) {
            var sd = searchModel.value(j);
            if ((sd.threadId || sd.uid || "") === threadId) {
                if (sd.hasUnread) { sd.hasUnread = false; searchModel.replace(j, sd); }
                break;
            }
        }
        chatsNav.refilter();
    }

    onThreadMarkedUnread: {
        var unreadShown = false;
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if ((d.threadId || d.uid || "") === threadId) {
                if (!d.hasUnread) { d.hasUnread = true; friendModel.replace(i, d); }
                unreadShown = true;
                break;
            }
        }
        if (!unreadShown) chatsNav.patchPendingRow(threadId, function(r) { r.hasUnread = true; });
        for (var j = 0; j < searchModel.size(); j++) {
            var sd = searchModel.value(j);
            if ((sd.threadId || sd.uid || "") === threadId) {
                if (!sd.hasUnread) { sd.hasUnread = true; searchModel.replace(j, sd); }
                break;
            }
        }
        chatsNav.refilter();
    }

    onMessageStatesChanged: {
        var states = zService.getThreadMessageStates(threadId) || {};
        var stateShown = false;
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if ((d.threadId || d.uid || "") === threadId) {
                if (d.lastMsgIsMine === true && d.lastMsgId) {
                    var st = states[d.lastMsgId] || 1;
                    if (st !== d.lastMsgState) { d.lastMsgState = st; friendModel.replace(i, d); }
                }
                stateShown = true;
                break;
            }
        }
        if (!stateShown) chatsNav.patchPendingRow(threadId, function(r) {
            if (r.lastMsgIsMine === true && r.lastMsgId) r.lastMsgState = states[r.lastMsgId] || 1;
        });
        for (var j = 0; j < searchModel.size(); j++) {
            var sd = searchModel.value(j);
            if ((sd.threadId || sd.uid || "") === threadId) {
                if (sd.lastMsgIsMine === true && sd.lastMsgId) {
                    var sst = states[sd.lastMsgId] || 1;
                    if (sst !== sd.lastMsgState) { sd.lastMsgState = sst; searchModel.replace(j, sd); }
                }
                break;
            }
        }
    }

    onMessageSent: {
        if (success) return;
        var failShown = false;
        for (var i = 0; i < friendModel.size(); i++) {
            var d = friendModel.value(i);
            if ((d.threadId || d.uid || "") === threadId) {
                d.lastMessage   = "Message not sent";
                d.lastMsgIsMine = true;
                d.lastMsgId     = "";
                d.lastMsgState  = 4;
                friendModel.replace(i, d);
                failShown = true;
                break;
            }
        }
        if (!failShown) chatsNav.patchPendingRow(threadId, function(r) {
            r.lastMessage = "Message not sent"; r.lastMsgIsMine = true; r.lastMsgId = ""; r.lastMsgState = 4;
        });
    }

    onClearHistoryDone: {
        if (!success) return;
        zService.setThreadUnread(threadId, false);
        chatsNav.removeThread(threadId);
    }

    // Left a group: its row goes (the chat page closes itself through popRequested).
    onLeaveGroupDone: {
        if (!success) return;
        chatsNav.removeThread(groupId);
    }
}
