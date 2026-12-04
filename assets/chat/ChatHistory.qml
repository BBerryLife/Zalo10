import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Message list window, paging, row patching and group layout for ChatView.
// Functions here are reached through the same-named forwarders on chatViewPage.
QtObject {
    // Rows use per-kind delegates (msgList.rowTypeFor). If a replace changes the kind, remove and re-insert so the
    // ListView builds the matching delegate.
    function safeReplaceRow(idx, row) {
        var old = msgModel.value(idx);
        if (old && msgList.rowTypeFor(old) !== msgList.rowTypeFor(row)) {
            msgModel.removeAt(idx);
            msgModel.insert(idx, row);
        } else {
            msgModel.replace(idx, row);
        }
    }

    // clear() + deferred re-append of `items`, keeping the reading position: at the bottom -> back to the bottom,
    // otherwise back to the row that was first on screen (clear() alone resets the scroll to the top).
    function rebuildKeepingScroll(items) {
        var atEnd = !!msgScrollState.atEnd;
        var fv = msgScrollState.firstVisibleItem;
        var keep = (!atEnd && fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : -1;
        msgModel.clear();
        rebuildFlushTimer.pendingItems = items;
        rebuildFlushTimer.pendingScroll = atEnd;
        rebuildFlushTimer.pendingScrollInstant = atEnd;
        rebuildFlushTimer.pendingKeep = keep;
        rebuildFlushTimer.start();
    }

    function applyImageUpdate(msgId, localPath, imgWidth, imgHeight) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        if (size === 0) return;
        var items = [];
        var found = false;
        for (var j = 0; j < size; j++) {
            var d = msgModel.value(j);
            if (!found && (d.msgId || "") === msgId) {
                d.localImage = localPath;
                if (imgWidth  > 0) d.imgWidth  = imgWidth;
                if (imgHeight > 0) d.imgHeight = imgHeight;
                found = true;
            }
            items.push(d);
        }
        if (!found) return;
        // msgModel.replace() does not make the ImageView delegate re-bind imageSource. clear() + deferred re-append
        // (rebuildFlushTimer) forces an empty layout pass that drops the stale pooled Controls.
        chatViewPage.rebuildKeepingScroll(items);
    }

    // Sticker counterpart of applyImageUpdate: patch the rows (a sticker can appear several times), then rebuild.
    // stickerBubble reads ListItemData.stickerLocalPath as a plain property.
    function applyStickerUpdate(stickerId, localPath) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        if (size === 0) return;
        var items = [];
        var found = false;
        var needle = '"stickerId":' + stickerId;
        for (var j = 0; j < size; j++) {
            var d = msgModel.value(j);
            if ((d.msgType === 5 || d.msgType === "5") && (d.content || "").indexOf(needle) >= 0) {
                d.stickerLocalPath = localPath;
                found = true;
            }
            items.push(d);
        }
        if (!found) return;
        chatViewPage.rebuildKeepingScroll(items);
    }

    function updateClockOffset(cliMsgId, serverTs) {
        var cli = parseInt(cliMsgId || "0", 10);
        var srv = parseInt(serverTs || "0", 10);
        if (srv > 0 && srv < 1e12) srv *= 1000;
        if (cli <= 0 || srv <= 0) return;
        var diff = srv - cli;
        if (Math.abs(diff) < 60000) return;
        chatViewPage.clockOffsetMs = diff;
        chatViewPage.clockOffsetSet = true;
    }

    function applyLocalDelete(msgId) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        for (var j = 0; j < size; j++) {
            var d = msgModel.value(j);
            if ((d.msgId || "") === msgId) {
                msgModel.removeAt(j);
                // Re-run grouping: removing a row changes bubblePos of its neighbors.
                rebuildGroups();
                return;
            }
        }
    }

    function applyTsCorrection(msgId, newTs) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        for (var j = 0; j < size; j++) {
            var d = msgModel.value(j);
            if ((d.msgId || "") === msgId) {
                if (d.ts === newTs) return;
                d.ts = newTs;
                chatViewPage.safeReplaceRow(j, d);
                chatViewPage.rebuildGroups();
                return;
            }
        }
    }

    function applyRecall(msgId) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        for (var j = 0; j < size; j++) {
            var d = msgModel.value(j);
            if ((d.msgId || "") === msgId) {
                // Keep the original content for "Show Recalled Messages". Idempotent: the server can redeliver
                // the recall, so capture the text only the first time or a second call overwrites it with "".
                if (!d.recalledOriginalContent || d.recalledOriginalContent.length === 0) {
                    d.recalledOriginalContent = d.content || "";
                }
                d.content    = "";
                d.msgType    = 99;
                chatViewPage.safeReplaceRow(j, d);
                return;
            }
        }
    }

    function flushPendingImages() {
        var pending = chatViewPage.pendingImageUpdates;
        if (!pending || pending.length === 0) return;
        for (var i = 0; i < pending.length; i++) {
            chatViewPage.applyImageUpdate(pending[i].msgId, pending[i].localPath,
                                           pending[i].imgWidth, pending[i].imgHeight);
        }
        chatViewPage.pendingImageUpdates = [];
    }

    // Photo / link-thumbnail downloads for a page of messages are queued and handed to zService a few at a time,
    // newest first (the bottom of the chat is on screen). Dropped when the thread changes.
    function queueMediaDownload(msgId, url) {
        if (!msgId || !url || url.length === 0) return;
        mediaDlModel.append({ mid: String(msgId), url: url, tid: chatViewPage.threadId });
        if (!mediaDlTimer.running) mediaDlTimer.start();
    }

    function cancelMediaDownloads() {
        mediaDlTimer.stop();
        mediaDlModel.clear();
    }

    function normMine(v) {
        if (v === true  || v === 1)  return true;
        if (v === false || v === 0)  return false;
        if (typeof v === "string")   return (v === "true" || v === "1");
        return false;
    }

    // Call before any direct msgModel.append()/clear() so a pending deferred flush from
    // rebuildGroups() lands first; otherwise new data can end up out of order or overwritten.
    function flushPendingRebuild() {
        if (rebuildFlushTimer.running || rebuildFlushTimer.pendingItems) {
            rebuildFlushTimer.stop();
            if (rebuildFlushTimer.pendingItems) {
                msgModel.append(rebuildFlushTimer.pendingItems);
                rebuildFlushTimer.pendingItems = null;
            }
            rebuildFlushTimer.pendingScroll = false;
        rebuildFlushTimer.pendingScrollInstant = false;
        rebuildFlushTimer.pendingKeep = -1;
            rebuildFlushTimer.pendingAnchor = -1;
        }
    }

    function msgTsMs(ts) {
        var n = (ts || 0) * 1;
        if (n > 0 && n < 1e12) n *= 1000;
        return n;
    }

    function windowOldestRow() {
        var size = msgModel.size();
        for (var i = 0; i < size; i++) {
            var v = msgModel.value(i);
            var id = v.msgId || "";
            if (id.length === 0 || id.indexOf("local_") === 0) continue;
            return v;
        }
        return null;
    }

    function requestOlderMessages() {
        if (!chatViewPage.initialized || !chatViewPage.olderArmed) return;
        if (new Date().getTime() < chatViewPage.scrollQuietUntil) return;
        if (rebuildFlushTimer.running || rebuildFlushTimer.pendingItems) return;
        if (chatViewPage.loadingOlder || !chatViewPage.hasMoreOlder) return;
        if (msgModel.size() === 0) return;
        if (msgModel.size() >= chatViewPage.historyMaxRows) {
            chatViewPage.hasMoreOlder = false;
            return;
        }
        chatViewPage.loadingOlder = true;
        olderLoadTimer.restart();
    }

    function doLoadOlderMessages() {
        if (!chatViewPage.initialized) { chatViewPage.loadingOlder = false; return; }
        // Must run before reading/replacing msgModel: see flushPendingRebuild().
        chatViewPage.flushPendingRebuild();

        var oldest = chatViewPage.windowOldestRow();
        var room = chatViewPage.historyMaxRows - msgModel.size();
        var want = Math.min(chatViewPage.historyPageSize, room);
        if (!oldest || want <= 0) {
            chatViewPage.loadingOlder = false;
            chatViewPage.hasMoreOlder = false;
            return;
        }

        var page = zService.dbLoadMessagesPage(chatViewPage.threadId, String(oldest.ts), want + 1);
        var existing = chatViewPage.buildExistingIds();
        var cache = chatViewPage.dbIsMineCache;
        var fresh = [];
        for (var i = 0; i < page.length; i++) {
            var c = page[i];
            if (!c.msgId || existing[c.msgId]) continue;
            c.selfName = chatViewPage.selfName || "Me";
            c.isMine = (c.isMine === "true" || c.isMine === 1 || c.isMine === true);
            cache[c.msgId] = c.isMine;
            c.reactions = msgList.summarizePills(c.msgId);
            fresh.push(c);

            var isPhoto = (c.msgType === 2 || c.msgType === "2");
            var hasLocal = (c.localImage && c.localImage.length > 0);
            if (isPhoto && !hasLocal) {
                var photoUrl = chatViewPage.extractPhotoUrl(c.content || "");
                if (photoUrl.length > 0)
                    chatViewPage.queueMediaDownload(c.msgId, photoUrl);
            }
            var isLink = (c.msgType === 6 || c.msgType === "6");
            if (isLink && !hasLocal) {
                var linkThumbUrl = chatViewPage.extractJsonField(c.content || "", "linkThumb");
                if (linkThumbUrl.length > 0)
                    chatViewPage.queueMediaDownload(c.msgId, linkThumbUrl);
            }
        }
        chatViewPage.dbIsMineCache = cache;

        var sqliteMore = (page.length >= want + 1) && (fresh.length > 0)
                         && (msgModel.size() + fresh.length < chatViewPage.historyMaxRows);
        // Local rows ran out: a group can keep going back through Zalo's cloud message service.
        var cloudMore = chatViewPage.isGroup && !chatViewPage.cloudOlderExhausted
                        && (msgModel.size() + fresh.length < chatViewPage.historyMaxRows);
        chatViewPage.hasMoreOlder = sqliteMore || cloudMore;
        if (fresh.length === 0) {
            if (cloudMore) {
                // loadingOlder stays true until onGroupCloudOlderDone (ChatMessageFlowConnections).
                zService.fetchGroupCloudOlder(chatViewPage.threadId);
                return;
            }
            chatViewPage.loadingOlder = false;
            return;
        }

        if (chatViewPage.searchVisible) {
            chatViewPage.searchMatches = [];
            chatViewPage.searchMatchPos = -1;
        }

        chatViewPage.rebuildGroups(false, fresh);
        if (!rebuildFlushTimer.running && !rebuildFlushTimer.pendingItems)
            chatViewPage.loadingOlder = false;
    }

    function rebuildGroups(scrollAfter, prependItems) {
        // A deferred update on rebuildFlushTimer must be applied before the next one is queued, otherwise the second
        // pendingItems overwrites the first and a message can vanish.
        chatViewPage.flushPendingRebuild();

        var prependCount = (prependItems && prependItems.length) ? prependItems.length : 0;
        var size = msgModel.size() + prependCount;
        if (size === 0) return;

        var items = [];
        var prevGrouped = [];
        var prevBubblePos = [];
        for (var pp = 0; pp < prependCount; pp++) {
            items.push(prependItems[pp]);
            prevGrouped.push(undefined);
            prevBubblePos.push(undefined);
        }
        var curSize = size - prependCount;
        for (var i = 0; i < curSize; i++) {
            var v = msgModel.value(i);
            items.push(v);
            prevGrouped.push(v.grouped);
            prevBubblePos.push(v.bubblePos);
        }

        function toMs(ts, isLocal) {
            var n = (ts || 0) * 1;
            if (n > 0 && n < 1e12) n *= 1000;
            if (isLocal && chatViewPage.clockOffsetSet) n += chatViewPage.clockOffsetMs;
            return n;
        }

        for (var i = 0; i < size; i++) {
            var cur  = items[i];
            var prev = (i > 0)        ? items[i - 1] : null;
            var next = (i < size - 1) ? items[i + 1] : null;

            var curMine  = chatViewPage.normMine(cur.isMine);
            var prevMine = prev ? chatViewPage.normMine(prev.isMine) : !curMine;
            var nextMine = next ? chatViewPage.normMine(next.isMine) : !curMine;

            var curSender  = cur.senderId  || "";
            var prevSender = prev ? (prev.senderId  || "") : "";
            var nextSender = next ? (next.senderId  || "") : "";

            var curIsPhoto  = (cur.msgType  === 2 || cur.msgType  === "2");
            var prevIsPhoto = prev ? (prev.msgType === 2 || prev.msgType === "2") : false;
            var nextIsPhoto = next ? (next.msgType === 2 || next.msgType === "2") : false;

            var curId  = cur.msgId  || "";
            var prevId = prev ? (prev.msgId || "") : "";
            var nextId = next ? (next.msgId || "") : "";
            var curLocal  = curId.indexOf("local_")  === 0;
            var prevLocal = prevId.indexOf("local_") === 0;
            var nextLocal = nextId.indexOf("local_") === 0;

            var curTs  = toMs(cur.ts,               curLocal);
            var prevTs = toMs(prev ? prev.ts : null, prevLocal);
            var nextTs = toMs(next ? next.ts : null, nextLocal);
            var withinPrev = false;
            var withinNext = false;

            var samePrev = !curIsPhoto && !prevIsPhoto && (prev !== null)
                           && (prevMine === curMine) && withinPrev
                           && (!chatViewPage.isGroup || curMine || curSender === prevSender);
            var sameNext = !curIsPhoto && !nextIsPhoto && (next !== null)
                           && (nextMine === curMine) && withinNext
                           && (!chatViewPage.isGroup || curMine || curSender === nextSender);

            var pos;
            if      ( samePrev &&  sameNext) pos = "middle";
            else if ( samePrev && !sameNext) pos = "bottom";
            else if (!samePrev &&  sameNext) pos = "top";
            else                             pos = "full";

            cur.bubblePos = pos;
            cur.grouped   = samePrev;
            cur.isMine    = curMine;
            cur.msgState  = curMine ? (chatViewPage.msgStates[curId] || 1) : 0;

            if (!sameNext) {
                cur.latestTs = cur.ts;
                if (cur.grouped) {
                    var k = i - 1;
                    while (k >= 0) {
                        items[k].latestTs = cur.ts;
                        if (!items[k].grouped) break;
                        k--;
                    }
                }
            }
        }

        // replace() only swaps data and does not re-measure, so a row whose grouped/bubblePos changed keeps a stale
        // height, and per-row removeAt+insert races. When a re-layout is needed, do one clear()+append(); unchanged
        // rows use the cheap in-place replace().
        var anyLayoutChanged = false;
        var undefPrev = 0;
        for (var i = 0; i < size; i++) {
            if (prevGrouped[i] === undefined && prevBubblePos[i] === undefined) {
                undefPrev++;
                if (items[i].grouped === true || items[i].bubblePos !== "full") {
                    anyLayoutChanged = true;
                    break;
                }
                continue;
            }
            if (prevGrouped[i] !== items[i].grouped || prevBubblePos[i] !== items[i].bubblePos) {
                anyLayoutChanged = true;
                break;
            }
        }
        if (undefPrev > 1) anyLayoutChanged = true;
        // Prepending changes the model size, so the in-place replace() path can't be used: always
        // clear() + deferred re-append.
        if (prependCount > 0) anyLayoutChanged = true;
        if (anyLayoutChanged) {
            // clear()+append() alone does not re-measure (the ListView reuses pooled Controls with stale heights), and a
            // synchronous dataModel bounce is a no-op. Deferring the re-append by one event-loop turn (zero-interval
            // Timer) gives Cascades a real empty-model layout pass.
            msgModel.clear();
            rebuildFlushTimer.pendingItems = items;
            rebuildFlushTimer.pendingScroll = !!scrollAfter;
            rebuildFlushTimer.pendingAnchor = (prependCount > 0) ? prependCount : -1;
            rebuildFlushTimer.start();
            return;
        } else {
            for (var i2 = 0; i2 < size; i2++) {
                chatViewPage.safeReplaceRow(i2, items[i2]);
            }
        }
        if (scrollAfter) {
            msgList.scrollToPosition(ScrollPosition.End, ScrollAnimation.Smooth);
        }

    }

    function buildExistingIds() {
        var ids = {};
        for (var i = 0; i < msgModel.size(); i++) {
            var mid = msgModel.value(i).msgId;
            if (mid && mid.indexOf("local_") !== 0)
                ids[mid] = true;
        }
        return ids;
    }
}
