import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

Connections {
    target: zService

    // One cloud page of an older group history has been saved to SQLite (see fetchGroupCloudOlder).
    onGroupCloudOlderDone: {
        if (threadId !== chatViewPage.threadId || !chatViewPage.loadingOlder) return;
        if (saved > 0) {
            chatViewPage.doLoadOlderMessages();      // the new rows are in SQLite: page them in as usual
        } else if (hasMore) {
            zService.fetchGroupCloudOlder(chatViewPage.threadId);
        } else {
            chatViewPage.cloudOlderExhausted = true;
            chatViewPage.hasMoreOlder = false;
            chatViewPage.loadingOlder = false;
        }
    }

    onMessagesReady: {
        if (threadId !== chatViewPage.threadId) return;
        // Must run before any direct msgModel read/append: see flushPendingRebuild().
        chatViewPage.flushPendingRebuild();

        var existing = chatViewPage.buildExistingIds();
        var added = false;

        // Windowed history: a cloud fetch can return more than the window holds. Anything older than the oldest loaded
        // row belongs to an older page (already in SQLite) and must not be appended after newer rows.
        var winOldest = chatViewPage.windowOldestRow();
        var oldestMs = winOldest ? chatViewPage.msgTsMs(winOldest.ts) : 0;
        var candidates = [];
        for (var j0 = 0; j0 < messages.length; j0++) {
            var m0 = messages[j0];
            if (existing[m0.msgId]) continue;
            if (oldestMs > 0 && chatViewPage.msgTsMs(m0.ts) < oldestMs) continue;
            candidates.push(m0);
        }
        if (oldestMs === 0 && candidates.length > chatViewPage.historyPageSize) {
            candidates.sort(function(a, b) { return chatViewPage.msgTsMs(a.ts) - chatViewPage.msgTsMs(b.ts); });
            candidates = candidates.slice(candidates.length - chatViewPage.historyPageSize);
            chatViewPage.hasMoreOlder = true;
        }

        // dbIsMineCache / msgStates are `property variant`s that return a copy on every read: read them once here, not
        // once per message. The new rows are appended in one go below.
        var mineCache = chatViewPage.dbIsMineCache;
        var flowStates = chatViewPage.msgStates;
        var newRows = [];
        for (var j = 0; j < candidates.length; j++) {
            var msg = candidates[j];
            if (existing[msg.msgId]) continue;

            var nm = msg;
            nm.selfName = chatViewPage.selfName || "Me";
            var rawMine = (nm.isMine === true || nm.isMine === 1 || nm.isMine === "true" || nm.isMine === "1");
            var cachedMine = mineCache[nm.msgId];
            nm.isMine = (cachedMine !== undefined) ? cachedMine : rawMine;
            if (nm.msgId) mineCache[nm.msgId] = nm.isMine;
            chatViewPage.seedRow(nm, flowStates);

            if (chatViewPage.normMine(nm.isMine)) {
                // My own message coming back from a sync: it takes over its "sending" bubble in place (no fake bubble
                // removed and a real one appended). Anything else with the same text is left as it is.
                if (chatViewPage.adoptTextPlaceholder(nm)) {
                    existing[nm.msgId] = true;
                    continue;
                }
                chatViewPage.removeLocalPlaceholder(nm.content);
            }
            newRows.push(nm);
            added = true;
        }

        chatViewPage.dbIsMineCache = mineCache;
        if (added) {
            var firstNew = msgModel.size();   // after removeLocalPlaceholder() above, which can remove rows
            msgModel.append(newRows);
            chatViewPage.rebuildGroups(true, null, firstNew);

            // Picture downloads start only now that the rows are in the model, so a result that comes back at once
            // finds its row.
            for (var d = 0; d < newRows.length; d++) {
                var dn = newRows[d];
                if (dn.msgType === 2 || dn.msgType === "2") {
                    if (!dn.localImage || dn.localImage.length === 0) {
                        var photoUrl2 = chatViewPage.extractPhotoUrl(dn.content || "");
                        if (photoUrl2.length > 0)
                            zService.downloadImageMessage(dn.msgId, photoUrl2, chatViewPage.threadId);
                    }
                }
            }
        }
    }

    onMessageSent: {
        if (threadId !== chatViewPage.threadId) return;
        chatViewPage.flushPendingRebuild();
        msgList.uploadVideoActive = false;
        msgList.uploadVideoPercent = 0;
        msgList.uploadFileActive = false;
        msgList.uploadFilePercent = 0;
        if (!success) {
            chatViewPage.markSendFailed();
            chatViewPage.rebuildGroups();
        } else {
            // The confirmed message already took over its bubble in place (newMessage); nothing is removed here.
            chatViewPage.dropStalePlaceholder(chatViewPage.pendingMsg);
        }
        chatViewPage.pendingMsg = "";
        sendAction.enabled = true;
    }

    onNewMessage: {
        if (threadId !== chatViewPage.threadId) return;
        chatViewPage.flushPendingRebuild();

        var msg = message;
        msg.selfName = chatViewPage.selfName || "Me";
        var newMsgRaw = (msg.isMine === true || msg.isMine === 1 || msg.isMine === "true" || msg.isMine === "1");
        var newMsgCached = chatViewPage.dbIsMineCache[msg.msgId];
        msg.isMine = (newMsgCached !== undefined) ? newMsgCached : newMsgRaw;
        if (msg.msgId) {
            var updC = chatViewPage.dbIsMineCache;
            updC[msg.msgId] = msg.isMine;
            chatViewPage.dbIsMineCache = updC;
        }

        var handledInPlace = false;
        // Final derived fields from the start: the row is built (or replaced) once with them, and the rebuild below
        // then only has to look at the tail of the list.
        chatViewPage.seedRow(msg);

        if (chatViewPage.normMine(msg.isMine)) {
            chatViewPage.updateClockOffset(msg.cliMsgId, msg.ts);

            if (msg.msgType === 2 || msg.msgType === "2") {
                if (msg.msgId) {
                    for (var di0 = 0; di0 < msgModel.size(); di0++) {
                        var dv0 = msgModel.value(di0);
                        if (dv0.msgId === msg.msgId && dv0.msgId.indexOf("local_") !== 0) {
                            if (msg.localImage && msg.localImage.length > 0
                                && (!dv0.localImage || dv0.localImage.length === 0)) {
                                dv0.localImage = msg.localImage;
                                chatViewPage.safeReplaceRow(di0, dv0);
                            }
                            return;
                        }
                    }
                }

                var savedLocalImage = "";
                var savedImgWidth = 0, savedImgHeight = 0, savedFileSize = 0;
                var placeholderIdx = -1;
                for (var pi = msgModel.size() - 1; pi >= 0; pi--) {
                    var pitem = msgModel.value(pi);
                    if (pitem.msgId && pitem.msgId.indexOf("local_img_") === 0 && pitem.sendFailed !== true) {
                        savedLocalImage = pitem.localImage || "";
                        savedImgWidth  = pitem.imgWidth  || 0;
                        savedImgHeight = pitem.imgHeight || 0;
                        var fsM = (pitem.content || "").match(/"fileSize"\s*:\s*(\d+)/);
                        savedFileSize = fsM ? parseInt(fsM[1], 10) : 0;
                        placeholderIdx = pi;
                        break;
                    }
                }
                if (savedLocalImage.length > 0) msg.localImage = savedLocalImage;
                if (!msg.imgWidth  && savedImgWidth  > 0) msg.imgWidth  = savedImgWidth;
                if (!msg.imgHeight && savedImgHeight > 0) msg.imgHeight = savedImgHeight;
                // The server confirmation never carries fileSize, only the placeholder did: re-inject it or the
                // size disappears from the bubble.
                if (savedFileSize > 0 && (msg.content || "").indexOf('"fileSize"') < 0) {
                    if (msg.content && msg.content.charAt(0) === "{")
                        msg.content = msg.content.slice(0, -1) + ',"fileSize":' + savedFileSize + '}';
                    else
                        msg.content = '{"fileSize":' + savedFileSize + '}';
                }

                if (placeholderIdx >= 0) {
                    chatViewPage.promoteRow(placeholderIdx, msg);
                    handledInPlace = true;
                } else if (savedLocalImage.length === 0 && msg.localImage && msg.localImage.length > 0) {
                    for (var li = msgModel.size() - 1; li >= 0; li--) {
                        if (msgModel.value(li).localImage === msg.localImage) {
                            chatViewPage.safeReplaceRow(li, msg);
                            handledInPlace = true;
                            break;
                        }
                    }
                }

                if (!handledInPlace) {
                    var myTs = parseInt(msg.ts || "0", 10);
                    var myCap = chatViewPage.extractPhotoCaption(msg.content || "");
                    for (var di2 = msgModel.size() - 1; di2 >= 0; di2--) {
                        var dv2 = msgModel.value(di2);
                        if (!dv2.isMine) continue;
                        if (dv2.msgType !== 2 && dv2.msgType !== "2") continue;
                        if (dv2.msgId === msg.msgId) continue;
                        var otherTs = parseInt(dv2.ts || "0", 10);
                        if (Math.abs(otherTs - myTs) > 8000) continue;
                        if (chatViewPage.extractPhotoCaption(dv2.content || "") !== myCap) continue;
                        if ((!msg.localImage || msg.localImage.length === 0) && dv2.localImage && dv2.localImage.length > 0)
                            msg.localImage = dv2.localImage;
                        chatViewPage.safeReplaceRow(di2, msg);
                        handledInPlace = true;
                        break;
                    }
                }
            } else if (msg.msgType === 3 || msg.msgType === "3") {
                // Video counterpart of the photo dedup: match the confirmed video to its placeholder (empty href/fileSize:0)
                // instead of appending a second row.

                if (msg.msgId) {
                    for (var vdi0 = 0; vdi0 < msgModel.size(); vdi0++) {
                        var vdv0 = msgModel.value(vdi0);
                        if (vdv0.msgId === msg.msgId && vdv0.msgId.indexOf("local_") !== 0) {
                            return;
                        }
                    }
                }

                var vPlaceholderIdx = -1;
                for (var vpi = msgModel.size() - 1; vpi >= 0; vpi--) {
                    var vpitem = msgModel.value(vpi);
                    if (vpitem.msgId && (vpitem.msgId.indexOf("local_video_") === 0
                                      || vpitem.msgId.indexOf("local_file_") === 0)) {
                        vPlaceholderIdx = vpi;
                        break;
                    }
                }
                if (vPlaceholderIdx >= 0) {
                    chatViewPage.promoteRow(vPlaceholderIdx, msg);
                    handledInPlace = true;
                }
            } else if (msg.msgType === 6 || msg.msgType === "6") {
                // Link-share counterpart: the plain-text "local_..." placeholder never equals the WS echo, whose content the
                // server rewrites to {linkTitle, linkHref} JSON (mt==6). Replace the newest plain-text "local_" placeholder in
                // place (by recency, not string equality).

                if (msg.msgId) {
                    for (var ldi0 = 0; ldi0 < msgModel.size(); ldi0++) {
                        var ldv0 = msgModel.value(ldi0);
                        if (ldv0.msgId === msg.msgId && ldv0.msgId.indexOf("local_") !== 0) {
                            return;
                        }
                    }
                }

                var lPlaceholderIdx = -1;
                for (var lpi = msgModel.size() - 1; lpi >= 0; lpi--) {
                    var lpitem = msgModel.value(lpi);
                    if (lpitem.msgId && lpitem.msgId.indexOf("local_") === 0
                        && lpitem.msgId.indexOf("local_img_") !== 0
                        && lpitem.msgId.indexOf("local_video_") !== 0
                        && lpitem.msgId.indexOf("local_file_") !== 0) {
                        lPlaceholderIdx = lpi;
                        break;
                    }
                }
                if (lPlaceholderIdx >= 0) {
                    chatViewPage.promoteRow(lPlaceholderIdx, msg);
                    handledInPlace = true;
                }
            } else {
                if (chatViewPage.adoptTextPlaceholder(msg))
                    handledInPlace = true;
            }
        }

        if (!handledInPlace) {
            var dupIdx = -1;
            for (var di = 0; di < msgModel.size(); di++) {
                if (msgModel.value(di).msgId === msg.msgId) { dupIdx = di; break; }
            }
            if (dupIdx >= 0) {
                var existingRow = msgModel.value(dupIdx);
                if (msg.ts && String(msg.ts) !== String(existingRow.ts)) {
                    chatViewPage.safeReplaceRow(dupIdx, msg);
                    chatViewPage.rebuildGroups(true);
                }
                return;
            }
            msgModel.append(msg);
        }

        chatViewPage.rebuildGroups(true, null, msgModel.size() - 1);

        if (msg.msgType === 2 || msg.msgType === "2") {
            if (!msg.localImage || msg.localImage.length === 0) {
                var photoUrl3 = chatViewPage.extractPhotoUrl(msg.content || "");
                if (photoUrl3.length > 0)
                    zService.downloadImageMessage(msg.msgId, photoUrl3, chatViewPage.threadId);
            }
        } else if (msg.msgType === 6 || msg.msgType === "6") {
            // Link thumbnail: ImageView cannot load remote https:// URLs, so reuse downloadImageMessage() (-> imageMsgReady
            // -> applyImageUpdate() -> msg.localImage) instead of binding linkThumb to imageSource.
            if (!msg.localImage || msg.localImage.length === 0) {
                var linkThumbUrl3 = chatViewPage.extractJsonField(msg.content || "", "linkThumb");
                if (linkThumbUrl3.length > 0)
                    zService.downloadImageMessage(msg.msgId, linkThumbUrl3, chatViewPage.threadId);
            }
        }
    }
}
