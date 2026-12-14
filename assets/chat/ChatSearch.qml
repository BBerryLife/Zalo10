import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// In-chat search, jump-to-message, board items and presence helpers for ChatView.
// Functions here are reached through the same-named forwarders on chatViewPage.
QtObject {
    function updateSearchMatches(resetToFirst) {
        var q = (chatViewPage.searchText || "").toLowerCase().trim();
        var found = [];
        if (q.length > 0) {
            var size = msgModel.size();
            for (var i = 0; i < size; i++) {
                var d = msgModel.value(i);
                var hay = "";
                if (typeof d.content === "string") hay += d.content.toLowerCase();
                if (typeof d.recalledOriginalContent === "string" && d.recalledOriginalContent.charAt(0) !== "{")
                    hay += " " + d.recalledOriginalContent.toLowerCase();
                if (hay.indexOf(q) !== -1) found.push(i);
            }
        }
        chatViewPage.searchMatches = found;
        if (resetToFirst) {
            chatViewPage.searchMatchPos = found.length > 0 ? 0 : -1;
            if (found.length > 0) chatViewPage.scrollToMsgIndex(found[0]);
        } else if (chatViewPage.searchMatchPos >= found.length) {
            chatViewPage.searchMatchPos = found.length > 0 ? 0 : -1;
        }
    }

    function gotoSearchMatch(dir) {
        var n = chatViewPage.searchMatches.length;
        if (n === 0) return;
        var pos = chatViewPage.searchMatchPos + dir;
        if (pos < 0) pos = n - 1;
        if (pos >= n) pos = 0;
        chatViewPage.searchMatchPos = pos;
        chatViewPage.scrollToMsgIndex(chatViewPage.searchMatches[pos]);
    }

    function scrollToMsgIndex(idx) {
        if (idx < 0 || idx >= msgModel.size()) return;
        // A message inside a merged bubble is drawn by the bubble's first row.
        msgList.scrollToItem([chatViewPage.runHeadIndex(idx)], ScrollAnimation.Default);
    }

    function jumpToMessage(msgId) {
        if (!msgId || msgId.length === 0) return;
        var size = msgModel.size();
        for (var i = 0; i < size; i++) {
            if ((msgModel.value(i).msgId || "") === msgId) {
                msgList.scrollToItem([chatViewPage.runHeadIndex(i)], ScrollAnimation.Default);
                chatViewPage.jumpHighlightMsgId = msgId;
                jumpHighlightTimer.restart();
                return;
            }
        }
    }

    function filterBoardItems(items) {
        var rem = chatViewPage.removedBoardIds || {};
        var out = [];
        var src = items || [];
        for (var i = 0; i < src.length; i++) {
            if (rem[String(src[i].id)]) continue;
            if (src[i].boardType === "poll" && src[i].closed === true) continue;
            out.push(src[i]);
        }
        return out;
    }

    function loadBoardItems() {
        if (!chatViewPage.showPinboard || !chatViewPage.isGroup || chatViewPage.threadId.length === 0) {
            chatViewPage.boardItems = [];
            return;
        }
        zService.fetchGroupBoard(chatViewPage.threadId, 1, 50);
    }

    function highlightMatches(text, query, color) {
        var esc = String(text)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;");
        var q = (query || "").trim();
        if (q.length === 0) return esc;
        var qEsc = q.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        var lowerEsc = esc.toLowerCase();
        var lowerQ = qEsc.toLowerCase();
        var hl = color || "#ffeb3b";
        var out = "";
        var pos = 0;
        var idx;
        while ((idx = lowerEsc.indexOf(lowerQ, pos)) !== -1) {
            out += esc.substring(pos, idx);
            out += "<span style='background-color:" + hl + ";color:#000000;'>" + esc.substring(idx, idx + qEsc.length) + "</span>";
            pos = idx + qEsc.length;
        }
        out += esc.substring(pos);
        return out;
    }

    // lastMs is Zalo's lastActionTime (seconds or milliseconds); 0/empty means the user hides it.
    function applyPresence(lastMs) {
        lastMs = Number(lastMs);
        if (lastMs > 0 && lastMs < 100000000000) lastMs = lastMs * 1000;
        if (!lastMs || lastMs <= 0 || isNaN(lastMs)) {
            chatViewPage.presenceText = "Status hidden";
            chatViewPage.presenceOnline = false;
            return;
        }
        var mins = Math.floor((Date.now() - lastMs) / 60000);
        if (mins < 0) mins = 0;
        if (mins < 5) {
            chatViewPage.presenceOnline = true;
            chatViewPage.presenceText = "Online";
            return;
        }
        chatViewPage.presenceOnline = false;
        var t;
        if (mins < 60)            t = mins + " min ago";
        else if (mins < 60 * 24)  t = Math.floor(mins / 60) + " h ago";
        else                      t = Math.floor(mins / 1440) + " d ago";
        chatViewPage.presenceText = "Active " + t;
    }
}
