import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Message list window, paging, row patching and group layout for ChatView.
// Functions here are reached through the same-named forwarders on chatViewPage.
QtObject {
    // Rows use per-kind delegates (msgList.rowTypeFor). If a replace changes the kind, remove and re-insert so the
    // ListView builds the matching delegate. A message that is part of a merged bubble also refreshes the bubble's
    // first row (which holds the texts of the whole bubble), unless noSync is set (rebuildGroups() refreshes it itself).
    function safeReplaceRow(idx, row, noSync) {
        var old = msgModel.value(idx);
        if (old && msgList.itemTypeFor(old) !== msgList.itemTypeFor(row)) {
            msgModel.removeAt(idx);
            msgModel.insert(idx, row);
        } else {
            msgModel.replace(idx, row);
        }
        if (noSync !== true) chatViewPage.syncRunHead(idx);
    }

    // A confirmed message takes the place of its "sending" bubble. It inherits the bubble's piece / grouping / header
    // time / state flag, so (same delegate type) the row is updated in place with replace(): no remove + insert, no
    // delegate rebuild, no flicker. If the kind changed (e.g. a plain-text placeholder that became a link card) the
    // row is rebuilt as a standalone one instead.
    function promoteRow(idx, msg) {
        var old = msgModel.value(idx);
        if (old) {
            msg.bubblePos = old.bubblePos || "full";
            msg.grouped   = (old.grouped === true);
            msg.latestTs  = old.latestTs || msg.ts;
            msg.showState = (old.showState === true);
            if (old.reactions) msg.reactions = old.reactions;
            if (old.runCount) msg.runCount = old.runCount;
            if (old.runItems) msg.runItems = old.runItems;
            if (msgList.itemTypeFor(old) !== msgList.itemTypeFor(msg)) {
                msg.bubblePos = "full";
                msg.grouped   = false;
                msg.latestTs  = msg.ts;
                msg.showState = true;
                chatViewPage.clearRun(msg);
            }
        }
        chatViewPage.safeReplaceRow(idx, msg);
    }

    // Delivered / read events: only the rows whose state really changed are patched in place. No group recompute, no
    // other row is touched (the layout of a bubble does not depend on its state).
    function applyStatesChanged(newStates) {
        chatViewPage.flushPendingRebuild();
        var old = chatViewPage.msgStates;   // a copy: read once
        chatViewPage.msgStates = newStates;
        var changed = {};
        var left = 0;
        for (var id in newStates) {
            if (newStates[id] !== old[id]) { changed[id] = newStates[id]; left++; }
        }
        if (left === 0) return;
        // The newest rows are the ones that change, so walk from the end and stop once every changed id was found.
        for (var k = msgModel.size() - 1; k >= 0 && left > 0; k--) {
            var row = msgModel.value(k);
            var rid = row.msgId || "";
            var ns = changed[rid];
            if (ns === undefined) continue;
            left--;
            if (chatViewPage.normMine(row.isMine) !== true || row.msgState === ns) continue;
            row.msgState = ns;
            msgModel.replace(k, row);
            chatViewPage.syncRunHead(k);
        }
    }

    // clear() + deferred re-append of `items`, keeping the reading position: at the bottom -> back to the bottom,
    // otherwise back to the row that was first on screen (clear() alone resets the scroll to the top).
    function rebuildKeepingScroll(items) {
        var atEnd = !!msgScrollState.atEnd;
        var fv = msgScrollState.firstVisibleItem;
        var keep = (!atEnd && fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : -1;
        // The first row on screen can be an empty stub inside a run: keep the run's own item on screen instead.
        if (keep >= 0 && keep < msgModel.size()) keep = chatViewPage.runHeadIndex(keep);
        msgModel.clear();
        rebuildFlushTimer.pendingItems = items;
        rebuildFlushTimer.pendingScroll = atEnd;
        rebuildFlushTimer.pendingScrollInstant = atEnd;
        rebuildFlushTimer.pendingKeep = keep;
        rebuildFlushTimer.start();
    }

    // Re-bind one row whose picture/sticker path changed. replace() does not make the ImageView delegate re-bind
    // imageSource, so the row is removed and inserted again: only that row is rebuilt and the scroll position stays.
    // msgList.fullRebuildOnMedia = true restores the old whole-model rebuild (clear() + deferred append).
    function refreshRowFresh(idx, row) {
        msgModel.removeAt(idx);
        msgModel.insert(idx, row);
    }

    function applyImageUpdate(msgId, localPath, imgWidth, imgHeight) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        if (size === 0) return;
        if (!msgList.fullRebuildOnMedia) {
            var atEnd = !!msgScrollState.atEnd;
            var fv = msgScrollState.firstVisibleItem;
            var fvi = (fv && fv.length > 0 && fv[0] >= 0) ? fv[0] : -1;
            if (fvi >= 0 && fvi < size) fvi = chatViewPage.runHeadIndex(fvi);
            for (var k = size - 1; k >= 0; k--) {
                var row = msgModel.value(k);
                if ((row.msgId || "") !== msgId) continue;
                row.localImage = localPath;
                if (imgWidth  > 0) row.imgWidth  = imgWidth;
                if (imgHeight > 0) row.imgHeight = imgHeight;
                chatViewPage.refreshRowFresh(k, row);
                // The bubble height changes once the real picture size is known: keep the reading position.
                if (atEnd) {
                    rebuildFlushTimer.pendingScroll = true;
                    rebuildFlushTimer.pendingScrollInstant = true;
                    rebuildFlushTimer.start();
                } else if (fvi >= 0 && k <= fvi) {
                    rebuildFlushTimer.pendingKeep = fvi;
                    rebuildFlushTimer.start();
                }
                return;
            }
            return;
        }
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
        chatViewPage.rebuildKeepingScroll(items);
    }

    // Sticker counterpart of applyImageUpdate: patch the rows (a sticker can appear several times).
    // stickerBubble reads ListItemData.stickerLocalPath as a plain property.
    function applyStickerUpdate(stickerId, localPath) {
        chatViewPage.flushPendingRebuild();
        var size = msgModel.size();
        if (size === 0) return;
        var needle = '"stickerId":' + stickerId;
        if (!msgList.fullRebuildOnMedia) {
            // A sticker can appear several times: patch each matching row in place. Indexes do not shift because
            // removeAt()+insert() keeps the row count.
            for (var k = 0; k < size; k++) {
                var row = msgModel.value(k);
                if ((row.msgType === 5 || row.msgType === "5") && (row.content || "").indexOf(needle) >= 0
                    && row.stickerLocalPath !== localPath) {
                    row.stickerLocalPath = localPath;
                    chatViewPage.refreshRowFresh(k, row);
                }
            }
            return;
        }
        var items = [];
        var found = false;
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
        var allReactions = msgList.reactionsByMsg;   // one read: the property returns a copy each time
        var fresh = [];
        for (var i = 0; i < page.length; i++) {
            var c = page[i];
            if (!c.msgId || existing[c.msgId]) continue;
            c.selfName = chatViewPage.selfName || "Me";
            c.isMine = (c.isMine === "true" || c.isMine === 1 || c.isMine === true);
            cache[c.msgId] = c.isMine;
            c.reactions = msgList.summarizePills(c.msgId, allReactions);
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

    // The derived fields rebuildGroups() would compute for a row that has no neighbours yet. Rows appended with these
    // already in place are built once with their final data: no clear()+re-append pass (which rebuilt every delegate)
    // and no replace() of the row that was just added. Must stay in line with the loop in rebuildGroups().
    // statesOpt (optional): msgStates read once by the caller (the property returns a copy on every read).
    function seedRow(r, statesOpt) {
        var st = statesOpt ? statesOpt : chatViewPage.msgStates;
        var mine = chatViewPage.normMine(r.isMine);
        r.isMine    = mine;
        r.bubblePos = "full";
        r.grouped   = false;
        r.latestTs  = r.ts;
        r.msgState  = mine ? (st[r.msgId || ""] || 1) : 0;
        r.showState = mine;
        return r;
    }

    function isReply(r) { return !!(r && r.quoteMsgId && r.quoteMsgId.length > 0); }

    // BBM runs: consecutive text messages from the same sender on the same day merge into ONE bubble. The bubble is a
    // single list item (a "run" row, see attachRun()): its first message row carries the texts of the whole run, the
    // other rows of the run stay in the model as empty "stub" rows, so message indexes, search, jump-to-message,
    // reactions and the delivery states keep working per message. Media (pictures, files, video, links) keeps its own
    // bubble, as in BBM's sameRun(), and so do call events, stickers, system rows, failed sends and recalled pictures.
    // A recalled text message is just a (short) text line and joins the run. With Settings > Chat bubbles = Separate
    // nothing merges.
    function groupable(r) {
        if (!r || (!chatViewPage.mergeBubbles && !chatViewPage.compactMode)) return false;
        if (r.sendFailed === true) return false;
        if (msgList.rowTypeFor(r) !== "text") return false;
        return !chatViewPage.isRecalledPhoto(r);
    }

    // A recalled row whose original was a picture is drawn with the picture bubble content, which a run slot has no room for.
    function isRecalledPhoto(r) {
        if (String(r.msgType) !== "99") return false;
        var o = r.recalledOriginalContent || "";
        if (o.length > 0 && o.charAt(0) === "{"
            && (o.indexOf("normalUrl") >= 0 || o.indexOf("thumbUrl") >= 0 || o.indexOf("thumb") >= 0 || o.indexOf("href") >= 0))
            return true;
        return !!(r.localImage && r.localImage !== "");
    }

    // May `b` (the row below) share a bubble with `a` (the row above)? Besides groupable(): a reply joins the row above
    // only when that row is not mine and is not a reply itself, so a bubble never holds two replies (the later one
    // starts a new bubble). A plain message below a reply may join it.
    function canJoin(a, b) {
        if (!chatViewPage.groupable(a) || !chatViewPage.groupable(b)) return false;
        if (chatViewPage.isReply(b)) {
            if (chatViewPage.normMine(a.isMine) || chatViewPage.isReply(a)) return false;
        }
        return true;
    }

    // Fills bubblePos / grouped / isMine / msgState / latestTs of items[from .. size-1] (items[from-1] is the
    // neighbour above, already computed or read from the model), then attaches the run data to the first row of every
    // run (attachRun). `first` bounds the latestTs walk back through a run.
    function computeGroups(items, from, size, first, states) {
        function toMs(ts, isLocal) {
            var n = (ts || 0) * 1;
            if (n > 0 && n < 1e12) n *= 1000;
            if (isLocal && chatViewPage.clockOffsetSet) n += chatViewPage.clockOffsetMs;
            return n;
        }
        var dayOff = new Date().getTimezoneOffset() * 60000;
        function dayOf(ms) { return Math.floor((ms - dayOff) / 86400000); }

        // Pass 1: does row i share a bubble with the row above (sp[i])? The row below joins exactly when its own
        // sp is true, so sp[i + 1] is "sameNext" of row i. A run is cut at runCap rows.
        // Longest run one bubble (one list item) holds; a longer run continues in a second bubble. There is one row
        // delegate per run length (ChatBubbleRun2 .. ChatBubbleRun8).
        var runCap = 8;
        var sp = [];
        var runLen = 0;
        for (var i = from; i < size; i++) {
            var cur  = items[i];
            var prev = (i > 0) ? items[i - 1] : null;

            var curMine  = chatViewPage.normMine(cur.isMine);
            var prevMine = prev ? chatViewPage.normMine(prev.isMine) : !curMine;
            var curSender  = cur.senderId  || "";
            var prevSender = prev ? (prev.senderId  || "") : "";
            var curId  = cur.msgId  || "";
            var prevId = prev ? (prev.msgId || "") : "";
            var curDay  = dayOf(toMs(cur.ts, curId.indexOf("local_")  === 0));
            var prevDay = prev ? dayOf(toMs(prev.ts, prevId.indexOf("local_") === 0)) : -1;

            var samePrev = (prev !== null) && chatViewPage.canJoin(prev, cur)
                           && (prevMine === curMine) && (prevDay === curDay)
                           && (!chatViewPage.isGroup || curMine || curSender === prevSender);
            // `from` (> 0) is the first row of a run that was already cut there (rebuildGroups starts at a run's first
            // row): it stays the first row, whatever the length of the run above.
            if (i === from && from > 0) samePrev = false;
            if (samePrev) {
                runLen++;
                if (runLen > runCap) { samePrev = false; runLen = 1; }
            } else {
                runLen = 1;
            }
            sp[i] = samePrev;
        }
        sp[size] = false;

        for (var i1 = from; i1 < size; i1++) {
            var c1 = items[i1];
            var c1Id = c1.msgId || "";
            var c1Mine = chatViewPage.normMine(c1.isMine);
            var samePrev1 = sp[i1];
            var sameNext1 = sp[i1 + 1];

            var pos;
            if      ( samePrev1 &&  sameNext1) pos = "middle";
            else if ( samePrev1 && !sameNext1) pos = "bottom";
            else if (!samePrev1 &&  sameNext1) pos = "top";
            else                               pos = "full";

            c1.bubblePos = pos;
            c1.grouped   = samePrev1;
            c1.isMine    = c1Mine;
            c1.msgState  = c1Mine ? (states[c1Id] || 1) : 0;
            // Delivery state: a single message and the last piece of a merged bubble show it (see the pass below for
            // the piece above that).
            c1.showState = c1Mine && (pos === "full" || pos === "bottom");

            // The run's header shows the time of its last message.
            if (!sameNext1) {
                c1.latestTs = c1.ts;
                if (c1.grouped) {
                    // Only the run's first row shows a header (and so a time); walk up to it.
                    var k = i1 - 1;
                    while (k > first && items[k].grouped) k--;
                    items[k].latestTs = c1.ts;
                }
            }
        }

        // My merged bubble shows the state of its last TWO messages: the piece right above the bottom one gets its own
        // state icon too. Each message keeps its own msgState, so they can differ (upper read, lower only delivered).
        for (var sI = Math.max(from, 1); sI < size; sI++) {
            if (items[sI].bubblePos === "bottom" && chatViewPage.normMine(items[sI].isMine)) items[sI - 1].showState = true;
        }

        // Reactions: a merged bubble shows all of its reactions once, under its last message; the other pieces show none.
        var allR = msgList.reactionsByMsg;
        var q = from;
        while (q < size) {
            var qi = items[q];
            if (qi.bubblePos === "top") {
                var ids = [qi.msgId];
                var t = q + 1;
                while (t < size && items[t].bubblePos === "middle") { ids.push(items[t].msgId); t++; }
                if (t < size && items[t].bubblePos === "bottom") {
                    ids.push(items[t].msgId);
                    for (var z = q; z < t; z++) items[z].reactions = [];
                    items[t].reactions = msgList.summarizeRun(ids, allR);
                    q = t + 1;
                    continue;
                }
            }
            qi.reactions = msgList.summarizePills(qi.msgId || "", allR);
            q++;
        }

        // Run rows: the first row of every run carries the whole bubble (see attachRun).
        var rq = from;
        while (rq < size) {
            var rh = items[rq];
            if (rh.bubblePos === "top") {
                var rt = rq + 1;
                while (rt < size && items[rt].bubblePos === "middle") rt++;
                if (rt < size && items[rt].bubblePos === "bottom") {
                    chatViewPage.attachRun(items, rq, rt);
                    rq = rt + 1;
                    continue;
                }
            }
            chatViewPage.clearRun(rh);
            rq++;
        }
    }

    // A bubble's data as seen by its one list item: the run's first row (items[h]) gets copies of every message of the
    // run (runItems, oldest first), their count, the run's reactions and the ids the reaction pills act on (the last
    // message, as before). The other rows of the run keep their own data and are drawn as empty stubs.
    function attachRun(items, h, t) {
        var head = items[h];
        var mem = [];
        for (var m = h; m <= t; m++) {
            var src = items[m];
            var c = {};
            for (var key in src) {
                if (key !== "runItems" && key !== "runCount" && key !== "runStamp") c[key] = src[key];
            }
            mem.push(c);
        }
        var tail = items[t];
        head.runItems = mem;
        head.runCount = mem.length;
        head.reactions = tail.reactions || [];
        head.tailMsgId = tail.msgId || "";
        head.tailCliMsgId = tail.cliMsgId || "";
        head.tailMsgType = tail.msgType;
        head.runStamp = chatViewPage.runStampOf(mem, head.reactions);
    }

    function clearRun(r) {
        if (r.runItems !== undefined) delete r.runItems;
        if (r.runStamp !== undefined) delete r.runStamp;
        if (r.runCount !== undefined) delete r.runCount;
    }

    // Everything of a run that is drawn from runItems, flattened into one string: rebuildGroups() compares it to the
    // previous one to know whether the run's item must be refreshed.
    function runStampOf(mem, reactions) {
        var parts = [];
        for (var i = 0; i < mem.length; i++) {
            var r = mem[i];
            parts.push((r.msgId || "") + "," + r.msgType + "," + r.msgState + "," + (r.showState ? 1 : 0) + ","
                       + (r.content ? r.content.length : 0) + "," + (r.quoteMsgId || "") + "," + (r.ts || "") + ","
                       + (r.recalledOriginalContent ? r.recalledOriginalContent.length : 0));
        }
        var rx = [];
        var rr = reactions || [];
        for (var j = 0; j < rr.length; j++) rx.push(rr[j].icon + ":" + rr[j].count + ":" + (rr[j].mine ? 1 : 0));
        return parts.join("|") + "#" + rx.join(",");
    }

    // The first row index of the run that row `idx` belongs to (idx itself for a single row or a run's first row).
    function runHeadIndex(idx) {
        var h = idx;
        while (h > 0) {
            var bp = msgModel.value(h).bubblePos;
            if (bp !== "middle" && bp !== "bottom") break;
            h--;
        }
        return h;
    }

    // Same, for an array of rows that is not in the model yet.
    function runHeadIndexIn(items, idx) {
        var h = idx;
        while (h > 0 && (items[h].bubblePos === "middle" || items[h].bubblePos === "bottom")) h--;
        return h;
    }

    // A message of a merged bubble changed in the model (state, text, recall, reactions ...): rebuild the copies the
    // bubble's first row holds and push that row back. Does nothing for a single message.
    function syncRunHead(idx) {
        var size = msgModel.size();
        if (idx < 0 || idx >= size) return;
        var bp = msgModel.value(idx).bubblePos;
        if (bp !== "top" && bp !== "middle" && bp !== "bottom") return;
        var h = chatViewPage.runHeadIndex(idx);
        var rows = [];
        var k = h;
        while (k < size) {
            var r = msgModel.value(k);
            rows.push(r);
            if (r.bubblePos === "bottom") break;
            k++;
        }
        if (rows.length < 2 || rows[0].bubblePos !== "top" || rows[rows.length - 1].bubblePos !== "bottom") return;
        // attachRun() rewrites rows[0] in place: note what it was before.
        var oldStamp = rows[0].runStamp;
        var oldType = msgList.itemTypeFor(rows[0]);
        chatViewPage.attachRun(rows, 0, rows.length - 1);
        var head = rows[0];
        if (oldStamp === head.runStamp && oldType === msgList.itemTypeFor(head)) return;
        if (oldType !== msgList.itemTypeFor(head)) {
            msgModel.removeAt(h);
            msgModel.insert(h, head);
        } else {
            msgModel.replace(h, head);
        }
    }

    // fromIndex (optional): only the rows from fromIndex on were added or changed. Then only those rows, the run they
    // join (a new message can turn the row above it from full to top, or bottom to middle) and the row above the run
    // are read from the model and recomputed, instead of every row (up to historyMaxRows).
    function rebuildGroups(scrollAfter, prependItems, fromIndex) {
        // A deferred update on rebuildFlushTimer must be applied before the next one is queued, otherwise the second
        // pendingItems overwrites the first and a message can vanish.
        chatViewPage.flushPendingRebuild();

        var prependCount = (prependItems && prependItems.length) ? prependItems.length : 0;
        var size = msgModel.size() + prependCount;
        if (size === 0) return;

        var fast = (prependCount === 0 && fromIndex !== undefined && fromIndex > 0 && fromIndex < size);
        // Head of the run the first changed row belongs to (walk up while the row above is part of the same run).
        var head = 0;
        if (fast) {
            head = fromIndex;
            while (head > 0) {
                var above = msgModel.value(head - 1);
                head--;
                if (above.grouped !== true) break;
            }
        }
        var first = fast ? Math.max(0, head - 1) : 0;   // first row read from the model
        // `property variant` returns a fresh copy on every read on this engine: read the map once, not once per row.
        var states = chatViewPage.msgStates;

        var items = [];
        var prevGrouped = [];
        var prevBubblePos = [];
        // Derived fields as they were before this pass, so only rows that actually changed are replaced below.
        var prevMsgState = [];
        var prevLatestTs = [];
        var prevIsMine = [];
        var prevShowState = [];
        var prevRunCount = [];
        var prevRunStamp = [];
        for (var pp = 0; pp < prependCount; pp++) {
            items[pp] = prependItems[pp];
            prevGrouped[pp] = undefined;
            prevBubblePos[pp] = undefined;
            prevMsgState[pp] = undefined;
            prevLatestTs[pp] = undefined;
            prevIsMine[pp] = undefined;
            prevShowState[pp] = undefined;
            prevRunCount[pp] = undefined;
            prevRunStamp[pp] = undefined;
        }
        var curSize = size - prependCount;
        for (var i0 = first; i0 < curSize; i0++) {
            var v = msgModel.value(i0);
            var ix = prependCount + i0;
            items[ix] = v;
            prevGrouped[ix] = v.grouped;
            prevBubblePos[ix] = v.bubblePos;
            prevMsgState[ix] = v.msgState;
            prevLatestTs[ix] = v.latestTs;
            prevIsMine[ix] = v.isMine;
            prevShowState[ix] = v.showState;
            prevRunCount[ix] = v.runCount;
            prevRunStamp[ix] = v.runStamp;
        }

        chatViewPage.computeGroups(items, fast ? head : 0, size, first, states);

        // A row whose bubble piece (bubblePos), grouped flag or run length changed has a different height / delegate. A run
        // is one list item per run length (itemTypeFor: run2 .. run8) and its other rows are empty stubs, so removeAt()+
        // insert() of such a row builds a fresh delegate of the right type and measures it from scratch, and the scroll
        // position stays. Only a prepend, or many rows changing at once, goes through one clear() + deferred append():
        // clear() resets the scroll to the top, which is what made the list fly up and back down every time a message
        // joined a run.
        var layoutRows = [];
        var undefPrev = 0;
        for (var j = first; j < size; j++) {
            if (prevGrouped[j] === undefined && prevBubblePos[j] === undefined) {
                undefPrev++;
                if (items[j].grouped === true || items[j].bubblePos !== "full") layoutRows.push(j);
                continue;
            }
            if (prevGrouped[j] !== items[j].grouped || prevBubblePos[j] !== items[j].bubblePos
                || prevRunCount[j] !== items[j].runCount) layoutRows.push(j);
        }
        var fullRebuild = (prependCount > 0) || (undefPrev > 1) || (layoutRows.length > 4);
        if (fullRebuild) {
            // A partial pass has not read the rows before `first`: redo it over every row.
            if (fast) return chatViewPage.rebuildGroups(scrollAfter, prependItems);
            // clear()+append() alone does not re-measure (the ListView reuses pooled Controls with stale heights), and a
            // synchronous dataModel bounce is a no-op. Deferring the re-append by one event-loop turn (zero-interval
            // Timer) gives Cascades a real empty-model layout pass.
            msgModel.clear();
            rebuildFlushTimer.pendingItems = items;
            rebuildFlushTimer.pendingScroll = !!scrollAfter;
            // The list was just emptied and sits at the top: go to the end at once, not by animation from the top.
            rebuildFlushTimer.pendingScrollInstant = !!scrollAfter;
            // The row that was first before the prepend; if it now sits inside a run, the run's first row is the anchor.
            rebuildFlushTimer.pendingAnchor = (prependCount > 0) ? chatViewPage.runHeadIndexIn(items, prependCount) : -1;
            rebuildFlushTimer.start();
            return;
        }

        var isLayout = {};
        for (var q = 0; q < layoutRows.length; q++) {
            var li = layoutRows[q];
            isLayout[li] = true;
            msgModel.removeAt(li);
            msgModel.insert(li, items[li]);
        }
        // Rows whose other derived fields changed (state, time, side) are pushed back with the cheap in-place replace().
        for (var i2 = first; i2 < size; i2++) {
            if (isLayout[i2]) continue;
            var it2 = items[i2];
            if (prevMsgState[i2] !== it2.msgState || prevLatestTs[i2] !== it2.latestTs || prevIsMine[i2] !== it2.isMine
                || prevShowState[i2] !== it2.showState || prevRunStamp[i2] !== it2.runStamp) {
                // noSync: a run's first row was rebuilt from `items` above, which is already up to date.
                chatViewPage.safeReplaceRow(i2, it2, true);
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
