import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Composing and sending messages, attachments and stickers for ChatView.
// Functions here are reached through the same-named forwarders on chatViewPage.
QtObject {
    function activeSlashToken(text) {
        var slashIdx = text.lastIndexOf("/");
        if (slashIdx === -1) return null;
        if (slashIdx > 0) {
            var prevCh = text.charAt(slashIdx - 1);
            if (prevCh !== " " && prevCh !== "\n" && prevCh !== "\t") return null;
        }
        var rest = text.substring(slashIdx + 1);
        if (rest.indexOf(" ") !== -1 || rest.indexOf("\n") !== -1) return null;
        return { start: slashIdx, token: rest };
    }

    function refreshQuickMessageSuggestions(text) {
        var tok = chatViewPage.activeSlashToken(text);
        if (tok === null) {
            chatViewPage.qmMatch = null;
            return;
        }
        var all = zService.getQuickMessages();
        var q = tok.token.toLowerCase();
        if (q.length === 0) {
            chatViewPage.qmMatch = null;
            return;
        }
        // Best match: an exact name wins, otherwise the shortest prefix match.
        var best = null;
        for (var i = 0; i < all.length; i++) {
            var name = all[i].name.toLowerCase();
            if (name === q) { best = all[i]; break; }
            if (name.indexOf(q) === 0) {
                if (best === null || name.length < best.name.length) best = all[i];
            }
        }
        chatViewPage.qmMatch = best;
    }

    function applyQuickMessage(content) {
        var tok = chatViewPage.activeSlashToken(inputField.text);
        inputField.text = (tok !== null) ? (inputField.text.substring(0, tok.start) + content) : content;
        chatViewPage.qmMatch = null;
        inputField.requestFocus();
    }

    function doSend() {
        var txt = inputField.text.trim();
        var hasPhoto = (chatViewPage.pendingAttachPath.length > 0);
        if (txt.length === 0 && !hasPhoto) return;
        if (!chatViewPage.threadId || chatViewPage.threadId === "") return;
        sendAction.enabled = false;
        var caption = txt;
        inputField.text = "";
        chatViewPage.qmMatch = null;

        if (hasPhoto && chatViewPage.pendingAttachKind !== "photo") {
            var filePath = chatViewPage.pendingAttachPath;
            var fileKind = chatViewPage.pendingAttachKind;
            chatViewPage.pendingAttachPath = "";
            chatViewPage.pendingAttachName = "";
            chatViewPage.pendingAttachKind = "photo";
            sendLocalFile(filePath, fileKind);
            // Files carry no caption: typed text follows as its own message.
            if (txt.length === 0) return;
        } else if (hasPhoto) {
            var imgPath = chatViewPage.pendingAttachPath;
            var imgName = chatViewPage.pendingAttachName;
            chatViewPage.pendingAttachPath = "";
            chatViewPage.pendingAttachName = "";
            var dim = zService.getImageDimensions(imgPath);
            var fsize = zService.getFileSize(imgPath);
            var baseContent = caption.length > 0 ? JSON.stringify({caption: caption}) : "";
            var localContent = baseContent;
            if (fsize > 0) {
                if (localContent.length > 0)
                    localContent = localContent.slice(0, -1) + ',"fileSize":' + fsize + '}';
                else
                    localContent = '{"fileSize":' + fsize + '}';
            }
            if (imgName.length > 0) {
                if (localContent.length > 0)
                    localContent = localContent.slice(0, -1) + ',"fileName":' + JSON.stringify(imgName) + '}';
                else
                    localContent = '{"fileName":' + JSON.stringify(imgName) + '}';
            }
            var imgPlaceholder = {
                msgId:      "local_img_" + new Date().getTime(),
                content:    localContent,
                msgType:    2,
                localImage: "file://" + imgPath,
                imgWidth:   dim.width  || 0,
                imgHeight:  dim.height || 0,
                isMine:     true,
                isGroup:    chatViewPage.isGroup,
                senderId:   "self",
                dName:      chatViewPage.selfName,
                ts:         String(new Date().getTime()),
                selfName:   chatViewPage.selfName
            };
            chatViewPage.seedRow(imgPlaceholder);
            msgModel.append(imgPlaceholder);
            chatViewPage.rebuildGroups(true, null, msgModel.size() - 1);
            zService.sendPhoto(chatViewPage.threadId, imgPath, chatViewPage.isGroup, caption);
            return;
        }

        var isReply = chatViewPage.pendingReplyMsgId.length > 0;
        var placeholder = {
            msgId:    "local_" + new Date().getTime(),
            content:  txt,
            isMine:   true,
            isGroup:  chatViewPage.isGroup,
            senderId: "self",
            dName:    chatViewPage.selfName,
            ts:       String(new Date().getTime()),
            selfName: chatViewPage.selfName
        };
        if (isReply) {
            placeholder.quoteMsgId      = chatViewPage.pendingReplyMsgId;
            placeholder.quoteContent    = (chatViewPage.pendingReplyMsgType === 2 || chatViewPage.pendingReplyMsgType === "2")
                                           ? "[Photo]" : chatViewPage.pendingReplyContent;
            placeholder.quoteSenderName = chatViewPage.pendingReplySenderName;
            placeholder.quoteMsgType    = chatViewPage.pendingReplyMsgType;
            placeholder.quoteOwnerId    = chatViewPage.pendingReplyOwnerId;
            placeholder.quoteCliMsgId   = chatViewPage.pendingReplyCliMsgId;
            placeholder.quoteTs         = chatViewPage.pendingReplyTs;
        }
        chatViewPage.seedRow(placeholder);
        msgModel.append(placeholder);
        chatViewPage.rebuildGroups(true, null, msgModel.size() - 1);

        chatViewPage.pendingMsg = txt;

        if (isReply) {
            var qServerType = (chatViewPage.pendingReplyMsgType === 2 || chatViewPage.pendingReplyMsgType === "2") ? 32 : 1;
            var qContent = (chatViewPage.pendingReplyMsgType === 2 || chatViewPage.pendingReplyMsgType === "2")
                           ? "[Photo]" : chatViewPage.pendingReplyContent;
            zService.sendMessageQuote(chatViewPage.threadId, txt, chatViewPage.isGroup,
                chatViewPage.pendingReplyMsgId, chatViewPage.pendingReplyCliMsgId,
                chatViewPage.pendingReplyOwnerId, qContent, qServerType, chatViewPage.pendingReplyTs,
                chatViewPage.pendingReplySenderName);
            chatViewPage.pendingReplyMsgId      = "";
            chatViewPage.pendingReplyCliMsgId   = "";
            chatViewPage.pendingReplyOwnerId    = "";
            chatViewPage.pendingReplySenderName = "";
            chatViewPage.pendingReplyContent    = "";
            chatViewPage.pendingReplyMsgType    = 0;
            chatViewPage.pendingReplyTs         = "";
        } else {
            zService.sendMessage(chatViewPage.threadId, txt, chatViewPage.isGroup);
        }
    }

    function extractPhotoUrl(content) {
        if (typeof content !== "string" || content.length === 0) return "";
        if (content.charAt(0) === "{") {
            var keys = ["thumbUrl", "normalUrl", "hdUrl", "href", "thumb", "oriUrl"];
            for (var k = 0; k < keys.length; k++) {
                var re = new RegExp("\"" + keys[k] + "\"\\s*:\\s*\"([^\"]+)\"");
                var m = content.match(re);
                if (m && m[1] && m[1].length > 0) return m[1];
            }
        }
        if (content.indexOf("http") === 0) return content;
        return "";
    }

    function extractJsonField(content, key) {
        if (typeof content !== "string" || content.length === 0) return "";
        var re = new RegExp("\"" + key + "\"\\s*:\\s*\"([^\"]*)\"");
        var m = content.match(re);
        return (m && m[1]) ? m[1] : "";
    }

    function extractPhotoCaption(content) {
        if (typeof content !== "string" || content.length === 0) return "";
        if (content.charAt(0) !== "{") return "";
        var m = content.match(/"caption"\s*:\s*"((?:[^"\\]|\\.)*)"/);
        if (!m || !m[1]) return "";
        return m[1].replace(/\\n/g, "\n").replace(/\\r/g, "\r")
                   .replace(/\\t/g, "\t").replace(/\\"/g, "\"").replace(/\\\\/g, "\\");
    }

    // Edited screen capture from ScreenCaptureSheet: staged like a picked picture, sent with Send.
    function attachCapturedImage(path) {
        var cachedPath = zService.cacheLocalImage(path);
        if (cachedPath !== path) zService.deleteLocalFile(path);
        var fname = cachedPath.substring(cachedPath.lastIndexOf('/') + 1);
        chatViewPage.pendingReplyMsgId      = "";
        chatViewPage.pendingReplyCliMsgId   = "";
        chatViewPage.pendingReplyOwnerId    = "";
        chatViewPage.pendingReplySenderName = "";
        chatViewPage.pendingReplyContent    = "";
        chatViewPage.pendingReplyMsgType    = 0;
        chatViewPage.pendingReplyTs         = "";
        chatViewPage.pendingAttachKind = "photo";
        chatViewPage.pendingAttachPath = cachedPath;
        chatViewPage.pendingAttachName = fname;
        inputField.requestFocus();
        sendAction.enabled = true;
    }

    // Puts a file in the blue bar above the input; nothing is uploaded until Send.
    function stageAttachment(path, kind) {
        var p = String(path).replace(/^file:\/\//, "");
        if (kind === "video" && p.substring(p.lastIndexOf('.') + 1).toLowerCase() !== "mp4") {
            errorToast.body = qsTr("Only .mp4 videos are supported");
            errorToast.show();
            return;
        }
        var name = p.substring(p.lastIndexOf('/') + 1);
        if (kind === "photo") p = zService.cacheLocalImage(p);
        if (chatViewPage.pendingAttachKind === "voice" && chatViewPage.pendingAttachPath.length > 0
            && chatViewPage.pendingAttachPath !== p)
            zService.deleteLocalFile(chatViewPage.pendingAttachPath);
        clearPendingReply();
        chatViewPage.pendingAttachKind = kind;
        chatViewPage.pendingAttachName = name;
        chatViewPage.pendingAttachPath = p;
        sendAction.enabled = true;
    }

    function clearPendingReply() {
        chatViewPage.pendingReplyMsgId      = "";
        chatViewPage.pendingReplyCliMsgId   = "";
        chatViewPage.pendingReplyOwnerId    = "";
        chatViewPage.pendingReplySenderName = "";
        chatViewPage.pendingReplyContent    = "";
        chatViewPage.pendingReplyMsgType    = 0;
        chatViewPage.pendingReplyTs         = "";
    }

    function sendLocalFile(path, kind) {
        var fname = path.substring(path.lastIndexOf('/') + 1);
        var mf = {
            msgId:    (kind === "video" ? "local_video_" : "local_file_") + new Date().getTime(),
            content:  JSON.stringify({ fileName: fname, href: "", fileSize: 0 }),
            msgType:  3,
            isMine:   true,
            isGroup:  chatViewPage.isGroup,
            senderId: "self",
            dName:    chatViewPage.selfName,
            ts:       String(new Date().getTime()),
            selfName: chatViewPage.selfName
        };
        chatViewPage.seedRow(mf);
        msgModel.append(mf);
        chatViewPage.rebuildGroups(true, null, msgModel.size() - 1);
        if (kind === "video") {
            msgList.uploadVideoActive = true;
            msgList.uploadVideoPercent = 0;
            zService.sendVideo(chatViewPage.threadId, path, chatViewPage.isGroup);
            return;
        }
        msgList.uploadFileActive = true;
        msgList.uploadFilePercent = 0;
        if (kind === "voice") zService.sendVoice(chatViewPage.threadId, path, chatViewPage.isGroup);
        else                  zService.sendFile(chatViewPage.threadId, path, chatViewPage.isGroup);
    }

    function isTextPlaceholderId(id) {
        return !!id && id.indexOf("local_") === 0
            && id.indexOf("local_img_") !== 0
            && id.indexOf("local_video_") !== 0
            && id.indexOf("local_file_") !== 0;
    }

    // One bubble per outgoing message: when the server confirms a plain-text/reply message, turn the "sending"
    // placeholder into the confirmed message in place (new msgId/ts). Returns true if a placeholder was adopted.
    // Failed bubbles are never adopted (they wait for Resend).
    function adoptTextPlaceholder(msg) {
        if (!msg || msg.content === undefined) return false;
        var k, it;
        if (msg.msgId) {
            for (k = 0; k < msgModel.size(); k++) {
                var ex = msgModel.value(k);
                if (ex.msgId === msg.msgId) return false;
            }
        }
        var hasQuote = !!(msg.quoteMsgId && String(msg.quoteMsgId).length > 0);
        var byQuote = -1;
        var target = -1;
        // Oldest first: two identical messages sent one after the other are confirmed in the same order.
        for (k = 0; k < msgModel.size(); k++) {
            it = msgModel.value(k);
            if (!chatViewPage.isTextPlaceholderId(it.msgId) || it.sendFailed === true) continue;
            if (it.content === msg.content) { target = k; break; }
            if (byQuote < 0 && hasQuote && it.quoteMsgId === msg.quoteMsgId) byQuote = k;
        }
        if (target < 0) target = byQuote;
        if (target < 0) return false;
        it = msgModel.value(target);
        if (!msg.quoteMsgId && it.quoteMsgId) {
            msg.quoteMsgId      = it.quoteMsgId;
            msg.quoteContent    = it.quoteContent;
            msg.quoteSenderName = it.quoteSenderName;
            msg.quoteMsgType    = it.quoteMsgType;
            msg.quoteOwnerId    = it.quoteOwnerId;
        }
        chatViewPage.promoteRow(target, msg);
        return true;
    }

    // Safety net after messageSent(true): the confirmed message normally took over its placeholder in place already
    // (adoptTextPlaceholder). Only if a confirmed copy of the same text exists next to a placeholder that is still
    // waiting (the real row was added by a history sync first) is that stale placeholder dropped. Never removes a
    // placeholder just because another message has the same text.
    function dropStalePlaceholder(content) {
        if (!content || content.length === 0) return;
        var ph = -1, k, it;
        for (k = 0; k < msgModel.size(); k++) {
            it = msgModel.value(k);
            if (chatViewPage.isTextPlaceholderId(it.msgId) && it.sendFailed !== true && it.content === content) { ph = k; break; }
        }
        if (ph < 0) return;
        var phTs = chatViewPage.msgTsMs(msgModel.value(ph).ts);
        for (k = msgModel.size() - 1; k >= 0; k--) {
            it = msgModel.value(k);
            if (k === ph || String(it.msgId || "").indexOf("local_") === 0) continue;
            if (chatViewPage.normMine(it.isMine) && it.content === content
                && Math.abs(chatViewPage.msgTsMs(it.ts) - phTs) < 30000) {
                msgModel.removeAt(ph);
                chatViewPage.rebuildGroups(false, null, Math.max(1, Math.min(ph, msgModel.size() - 1)));
                return;
            }
        }
    }

    // messageSent(false): keep the unsent bubble flagged as failed (red X + Resend in its
    // hold-menu). Video/file uploads can't be replayed yet, so they are removed.
    function markSendFailed() {
        for (var k = msgModel.size() - 1; k >= 0; k--) {
            var it = msgModel.value(k);
            var id = it.msgId || "";
            if (id.indexOf("local_") !== 0 || it.sendFailed === true) continue;
            if (id.indexOf("local_video_") === 0 || id.indexOf("local_file_") === 0) {
                msgModel.removeAt(k);
                return;
            }
            it.sendFailed = true;
            chatViewPage.safeReplaceRow(k, it);
            return;
        }
    }

    function resendMessage(msgId) {
        var idx = -1;
        for (var i = 0; i < msgModel.size(); i++) {
            if (msgModel.value(i).msgId === msgId) { idx = i; break; }
        }
        if (idx < 0) return;
        var it = msgModel.value(idx);
        if (it.sendFailed !== true) return;
        if (!chatViewPage.threadId || chatViewPage.threadId === "") return;
        chatViewPage.flushPendingRebuild();

        it.sendFailed = false;
        it.ts = String(new Date().getTime());
        msgModel.removeAt(idx);
        msgModel.append(it);
        chatViewPage.rebuildGroups(true);

        sendAction.enabled = false;
        chatViewPage.pendingMsg = it.content || "";
        var isImg = (String(it.msgId).indexOf("local_img_") === 0);
        if (isImg) {
            var path = String(it.localImage || "").replace(/^file:\/\//, "");
            zService.sendPhoto(chatViewPage.threadId, path, chatViewPage.isGroup,
                               chatViewPage.extractPhotoCaption(it.content || ""));
        } else if (it.quoteMsgId && String(it.quoteMsgId).length > 0) {
            var qType = (it.quoteMsgType === 2 || it.quoteMsgType === "2") ? 32 : 1;
            zService.sendMessageQuote(chatViewPage.threadId, it.content, chatViewPage.isGroup,
                it.quoteMsgId, it.quoteCliMsgId || "", it.quoteOwnerId || "",
                it.quoteContent || "", qType, it.quoteTs || "", it.quoteSenderName || "");
        } else {
            zService.sendMessage(chatViewPage.threadId, it.content, chatViewPage.isGroup);
        }
    }

    function removeLocalPlaceholder(content) {
        for (var k = msgModel.size() - 1; k >= 0; k--) {
            var item = msgModel.value(k);
            // Never touch a failed bubble: it is waiting for Resend.
            if (item.msgId && item.msgId.indexOf("local_") === 0 && item.content === content
                && item.sendFailed !== true) {
                msgModel.removeAt(k);
                return;
            }
        }
    }

    // A real Zalo sticker (EmojiPanel > Zalo tab); the sent message arrives through newMessage.
    function sendZaloSticker(stickerId, cateId, type) {
        if (!chatViewPage.threadId || chatViewPage.threadId === "") return;
        if (chatViewPage.isBlocked) return;
        zService.sendZaloSticker(chatViewPage.threadId, stickerId, cateId, type, chatViewPage.isGroup);
    }

    // Sends a sticker file from an installed pack. It shows up as an image bubble with the same "local_img_"
    // placeholder as the photo flow, so the WS echo / messageSent replace it the same way.
    function sendStickerFile(path) {
        if (!chatViewPage.threadId || chatViewPage.threadId === "") return;
        if (chatViewPage.isBlocked) return;
        var sysPath = String(path).replace(/^file:\/\//, "");
        var dim = zService.getImageDimensions(sysPath);
        var fsize = zService.getFileSize(sysPath);
        var name = sysPath.substring(sysPath.lastIndexOf("/") + 1);
        var content = '{"fileSize":' + fsize + ',"fileName":' + JSON.stringify(name) + '}';
        var stickerRow = {
            msgId:      "local_img_" + new Date().getTime(),
            content:    content,
            msgType:    2,
            localImage: "file://" + sysPath,
            imgWidth:   dim.width  || 0,
            imgHeight:  dim.height || 0,
            isMine:     true,
            isGroup:    chatViewPage.isGroup,
            senderId:   "self",
            dName:      chatViewPage.selfName,
            ts:         String(new Date().getTime()),
            selfName:   chatViewPage.selfName
        };
        chatViewPage.seedRow(stickerRow);
        msgModel.append(stickerRow);
        chatViewPage.rebuildGroups(true, null, msgModel.size() - 1);
        zService.sendSticker(chatViewPage.threadId, sysPath, chatViewPage.isGroup);
    }

    function removeLocalImagePlaceholder() {
        for (var k = msgModel.size() - 1; k >= 0; k--) {
            var item = msgModel.value(k);
            if (item.msgId && item.msgId.indexOf("local_img_") === 0) {
                msgModel.removeAt(k);
                return;
            }
        }
    }
}
