import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Chat start-up, tail actions and emoji panel handling for ChatView.
// Functions here are reached through the same-named forwarders on chatViewPage.
QtObject {
    function openInviteMore() {
        chatViewPage.cameraRequested = false;
        if (chatViewPage.isGroup) {
            chatViewPage.getInviteSheet().openInvite(chatViewPage.threadId, chatViewPage.threadName, chatViewPage.avatarUrl);
        } else {
            var av = chatViewPage.avatarUrl;
            var isLink = (av.indexOf("http") === 0);
            chatViewPage.getInviteSheet().openCreate(chatViewPage.threadId, chatViewPage.threadName,
                                        isLink ? av : "", (!isLink && av.indexOf("asset:") !== 0) ? av : "");
        }
    }

    function startChat() {
        if (chatViewPage.initialized) return;
        if (chatViewPage.threadId === "") return;
        chatViewPage.pageVisible = false;
        chatViewPage.pendingImageUpdates = [];
        if (chatViewPage.selfName === "") chatViewPage.selfName = "Me";
        chatViewPage.initialized = true;

        chatViewPage.isBlocked = zService.isBlocked(chatViewPage.threadId);
        chatViewPage.isMuted   = zService.isMutedThread(chatViewPage.threadId);
        blockedBanner.visible  = chatViewPage.isBlocked;

        // Cancel any deferred rebuild flush from the previous thread: applying it would leak the old
        // thread's messages into this model.
        rebuildFlushTimer.stop();
        rebuildFlushTimer.pendingItems = null;
        rebuildFlushTimer.pendingScroll = false;
        rebuildFlushTimer.pendingScrollInstant = false;
        rebuildFlushTimer.pendingKeep = -1;
        rebuildFlushTimer.pendingAnchor = -1;

        chatViewPage.cancelMediaDownloads();
        msgModel.clear();
        zService.setActiveThread(chatViewPage.threadId, chatViewPage.isGroup);

        msgList.reactionsByMsg = zService.dbLoadThreadReactions(chatViewPage.threadId) || {};

        chatViewPage.msgStates = zService.getThreadMessageStates(chatViewPage.threadId) || {};
        chatViewPage.loadingOlder = false;
        chatViewPage.cloudOlderExhausted = false;
        chatViewPage.olderArmed   = false;
        olderArmTimer.restart();
        var cached = zService.dbLoadMessagesPage(chatViewPage.threadId, "", chatViewPage.historyPageSize);
        chatViewPage.hasMoreOlder = !!(cached && cached.length >= chatViewPage.historyPageSize);
        if (cached && cached.length > 0) {
            var newCache = {};
            var openRows = [];
            var allReactions = msgList.reactionsByMsg;   // one read: the property returns a copy each time
            var openStates = chatViewPage.msgStates;     // likewise
            for (var i = 0; i < cached.length; i++) {
                var c = cached[i];
                c.selfName = chatViewPage.selfName || "Me";
                c.isMine = (c.isMine === "true" || c.isMine === 1 || c.isMine === true);
                if (c.msgId) newCache[c.msgId] = c.isMine;
                c.reactions = c.msgId ? msgList.summarizePills(c.msgId, allReactions) : [];
                // Final derived fields from the start: the page is built once instead of being appended and then
                // cleared and appended again by rebuildGroups().
                chatViewPage.seedRow(c, openStates);
                openRows.push(c);

                var isPhoto = (c.msgType === 2 || c.msgType === "2");
                var hasLocal = (c.localImage && c.localImage.length > 0);
                if (isPhoto && !hasLocal && c.msgId) {
                    var photoUrl1 = chatViewPage.extractPhotoUrl(c.content || "");
                    if (photoUrl1.length > 0)
                        chatViewPage.queueMediaDownload(c.msgId, photoUrl1);
                }
                var isLink = (c.msgType === 6 || c.msgType === "6");
                if (isLink && !hasLocal && c.msgId) {
                    // The link thumbnail is a remote https:// URL that ImageView can't load: use the
                    // download-to-local-file pipeline, as for photos.
                    var linkThumbUrl1 = chatViewPage.extractJsonField(c.content || "", "linkThumb");
                    if (linkThumbUrl1.length > 0)
                        chatViewPage.queueMediaDownload(c.msgId, linkThumbUrl1);
                }
            }
            chatViewPage.dbIsMineCache = newCache;
            // Real run grouping (top/middle/bottom) before the one append, so no row has to be rebuilt afterwards.
            chatViewPage.computeGroups(openRows, 0, openRows.length, 0, openStates);
            msgModel.append(openRows);
            // Jump to the newest message without the long animated scroll from the top; the zero-interval timer scrolls
            // once the list has laid out (and arms the "no load older right after a rebuild" guard).
            rebuildFlushTimer.pendingScroll = true;
            rebuildFlushTimer.pendingScrollInstant = true;
            rebuildFlushTimer.start();
        }

        zService.fetchMessages(chatViewPage.threadId, chatViewPage.isGroup);
        chatViewPage.loadBoardItems();
        chatViewPage.presenceText = "";
        chatViewPage.presenceOnline = false;
        if (!chatViewPage.isGroup) presenceFetchTimer.restart();
    }

    function syncTailActions() {
        if (chatViewPage.tailBuilt && chatViewPage.tailForGroup === chatViewPage.isGroup) return;
        var cur = chatViewPage.tailList;
        for (var i = 0; i < cur.length; i++) chatViewPage.removeAction(cur[i]);
        var want = chatViewPage.isGroup
            ? [groupBoardAction, createEventAction, captureAction, clearHistoryAction, leaveGroupAction]
            : [blockAction, clearHistoryAction, createEventAction, captureAction];
        for (var j = 0; j < want.length; j++) chatViewPage.addAction(want[j], ActionBarPlacement.InOverflow);
        chatViewPage.tailList = want;
        chatViewPage.tailBuilt = true;
        chatViewPage.tailForGroup = chatViewPage.isGroup;
    }

    // Opens/closes the emoji + sticker panel below the input bar. Opening drops the keyboard, closing brings it
    // back; the layout change is animated by Cascades' implicit animations.
    // The attach panel takes the place of the input bar; it and the emoji panel are never open together.
    function setAttachPanel(open) {
        if (open && chatViewPage.emojiPanelOpen) setEmojiPanel(false);
        if (open && !chatViewPage.attachPanelRef) {
            var ap = attachPanelDef.createObject();
            ap.isDark = chatViewPage.isDark;
            attachPanelSlot.add(ap);
            attachPanelCon.target = ap;
            chatViewPage.attachPanelRef = ap;
        }
        if (!open && chatViewPage.attachPanelRef) chatViewPage.attachPanelRef.reset();
        if (open && !chatViewPage.attachPanelOpen) chatViewPage.attachPanelRef.slideIn();
        chatViewPage.attachPanelOpen = open;
        attachPanelSlot.visible = open;
        inputBar.visible = !open;
        if (open) inputField.loseFocus();
    }

    function setEmojiPanel(open) {
        if (open && chatViewPage.attachPanelOpen) setAttachPanel(false);
        if (open && !chatViewPage.emojiPanelRef) {
            var ep = emojiPanelDef.createObject();
            ep.isDark = chatViewPage.isDark;
            ep.horizontalAlignment = HorizontalAlignment.Fill;
            // Emoji grid + the 7.5 du sticker bar.
            ep.preferredHeight = ui.du(31);
            ep.minHeight = ui.du(24);
            emojiPanelSlot.add(ep);
            emojiSignalCon.target = ep;
            chatViewPage.emojiPanelRef = ep;
        }
        chatViewPage.emojiPanelOpen = open;
        emojiPanelSlot.visible = open;
        if (open) inputField.loseFocus(); else inputField.requestFocus();
    }
}
