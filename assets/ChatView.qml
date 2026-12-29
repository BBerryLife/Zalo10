import bb.cascades 1.4
import bb.cascades.pickers 1.0
import bb.system 1.0
import QtQuick 1.0
import "chat"

Page {
    id: chatViewPage

    property string threadId:    ""
    property string threadName:  ""
    property bool   isGroup:     false
    // TODO: no group-role data yet, so this is hardcoded false and "Delete for everyone" stays hidden.
    property bool   isCurrentUserAdminOrOwner: false
    property string avatarUrl:   ""
    property string selfName:    ""
    property string pendingMsg:  ""
    property bool   initialized: false
    property bool   emojiPanelOpen: false
    property variant emojiPanelRef: null
    // Heavy sheets are built the first time they are needed (get*Sheet() below), not when the chat opens: building
    // them all up front was a large part of the delay before a chat appeared.
    property variant forwardSheetRef: null
    property variant photoPreviewRef: null
    // The picture being looked at in the preview sheet. It is only kept when the user saves it (Save in the sheet or
    // Download in the bubble menu) or had saved it before; anything else is removed from downloads/zalo10/photos on close.
    property string viewedPhotoMsgId: ""
    property bool   viewedPhotoHadCopy: false
    property bool   viewedPhotoKept: false
    property variant shareSheetRef: null
    property variant inviteSheetRef: null
    property bool   attachPanelOpen: false
    property variant attachPanelRef: null
    // Set while this page waits for the camera card / a position (both signals reach every live page).
    property bool   cameraRequested: false
    property bool   locationRequested: false
    property variant captureSheetRef: null
    // This page asked for a screen capture and waits for app.screenCaptured (the singleton signals every live page).
    property bool   captureRequested: false
    property string pendingAttachPath: ""
    property string pendingAttachName: ""
    // "photo", "video", "music", "contact", "file" or "voice"
    property string pendingAttachKind: "photo"
    property string pendingReplyMsgId:      ""
    property string pendingReplyCliMsgId:   ""
    property string pendingReplyOwnerId:    ""
    property string pendingReplySenderName: ""
    property string pendingReplyContent:    ""
    property int    pendingReplyMsgType:    0
    property string pendingReplyTs:         ""
    property variant qmMatch: null
    property variant dbIsMineCache: ({})
    property variant msgStates: ({})
    property bool   isMuted: false
    property bool   isBlocked: false
    property bool   popRequested: false
    property bool   qmRequested: false
    // Same flip-a-bool contract as qmRequested: the owning NavigationPane pushes the page.
    property bool   stickerShopRequested: false
    property bool   stickerSettingsRequested: false
    // A group was created from this one-to-one chat: the owning Nav (Chats tab) opens it, same flip-a-bool contract.
    property bool   openGroupRequested: false
    property string createdGroupId:     ""
    property string createdGroupName:   ""
    property string createdGroupAvatar: ""
    // Flip a bool and let the owning Nav react (same as qmRequested): ChatView can't push into its
    // own NavigationPane.
    property bool   groupBoardRequested: false
    // Header tap (name / picture): the owning Nav pushes the group info page or the contact's profile
    // (same flip-a-bool contract as groupBoardRequested).
    property bool   groupInfoRequested: false
    property bool   profileRequested: false
    property variant boardItems: []
    property variant removedBoardIds: ({})
    property variant pendingImageUpdates: ([])
    property bool   pageVisible: false
    property bool   isDark: app.getDarkTheme()
    property bool   showRecalledMessages: app.getShowRecalledMessages()
    // Settings > General > Chat bubbles: "merged" joins runs of messages into one bubble, "separate" keeps one each.
    property bool   mergeBubbles: app.getBubbleStyle() !== "separate"
    // Settings > General > Compact Mode: no bubbles, tight spacing (rows read it through msgList.compactMode).
    property bool   compactMode: app.getCompactMode()
    property bool   showPinboard: app.getFlag("showPinboard", true)
    property bool   swapBubbles: app.getFlag("swapBubbles", false)
    property bool   slimChat: app.getFlag("slimChat", false)
    property variant pinboardRef: null
    property variant slimMenuRef: null
    property bool   searchVisible: false
    property string searchText: ""
    property variant searchMatches: []
    property int      searchMatchPos: -1
    property string jumpHighlightMsgId: ""

    // Windowed history: only a bounded slice lives in msgModel. The newest historyPageSize rows load on open;
    // scrolling to the top pages in more from SQLite (requestOlderMessages) up to historyMaxRows.
    property int  historyPageSize: 15
    property int  historyMaxRows:  240
    property bool loadingOlder:  false
    property bool hasMoreOlder:  true
    property bool cloudOlderExhausted: false   // groups: Zalo's cloud history has nothing older
    property double scrollQuietUntil: 0   // ms epoch: no "load older" right after the list was rebuilt (a rebuild resets the scroll to the top)
    property bool olderArmed:    false  // Set shortly after open so the initial scroll-to-end can't trigger a load.

    property string presenceText:   ""
    property bool   presenceOnline: false

    property real clockOffsetMs: 0
    property bool clockOffsetSet: false

    titleBar: ChatTitleBar {}
    actionBarVisibility: chatViewPage.slimChat ? ChromeVisibility.Hidden : ChromeVisibility.Default

    onBoardItemsChanged: { chatViewPage.syncPinboard(); }
    onIsDarkChanged: {
        if (chatViewPage.pinboardRef) chatViewPage.pinboardRef.isDark = chatViewPage.isDark;
        if (chatViewPage.attachPanelRef) chatViewPage.attachPanelRef.isDark = chatViewPage.isDark;
    }
    // The pinboard is only built while it is enabled and has something to show.
    function syncPinboard() {
        var bar = chatViewPage.pinboardRef;
        var items = chatViewPage.boardItems;
        if (!chatViewPage.showPinboard || (!bar && (!items || items.length === 0))) {
            if (bar) {
                pinboardCon.target = null;
                pinboardSlot.remove(bar);
                bar.destroy();
                chatViewPage.pinboardRef = null;
            }
            return;
        }
        if (!bar) {
            bar = pinboardDef.createObject();
            bar.isDark = chatViewPage.isDark;
            pinboardSlot.add(bar);
            pinboardCon.target = bar;
            chatViewPage.pinboardRef = bar;
        }
        bar.items = items;
    }
    function openSlimMenu() {
        if (!chatViewPage.slimMenuRef) chatViewPage.slimMenuRef = slimMenuDef.createObject();
        chatViewPage.slimMenuRef.open();
    }
    // Slim chat view is left by swiping (no Back button): say so once, the first time a chat opens that way.
    property variant swipeGuideRef: null
    onSlimChatChanged: { chatViewPage.syncSwipeGuide(); }
    function syncSwipeGuide() {
        if (!chatViewPage.slimChat || chatViewPage.swipeGuideRef || app.getFlag("slimGuideShown", false)) return;
        var guide = swipeGuideDef.createObject();
        if (!guide) return;
        app.setFlag("slimGuideShown", true);
        chatViewPage.swipeGuideRef = guide;
        swipeGuideCon.target = guide;
        chatRoot.add(guide);
    }
    function closeSwipeGuide() {
        var guide = chatViewPage.swipeGuideRef;
        if (!guide) return;
        chatViewPage.swipeGuideRef = null;
        swipeGuideCon.target = null;
        chatRoot.remove(guide);
        guide.destroy();
        chatViewPage.syncBubbleHint();
    }
    // Bubble settings hint, once; waits for the swipe guide so the two never stack.
    function syncBubbleHint() {
        if (chatViewPage.swipeGuideRef || app.getFlag("bubbleHintShown", false)) return;
        bubbleHint.visible = true;
    }
    // "Latest messages" button: shown once at least 10 messages lie below the top of the screen.
    function updateJumpButton() {
        var first = msgScrollState.firstVisibleItem;
        jumpButton.visible = !msgScrollState.atEnd && !!first && first.length > 0 && msgModel.size() - 1 - first[0] >= 10;
    }

    onThreadIdChanged: {
        if (app.squareScreen) inputField.loseFocus();
        jumpButton.visible = false;
        chatViewPage.initialized = false;
        chatViewPage.pageVisible = false;
        chatViewPage.pendingImageUpdates = [];
        chatViewPage.cancelMediaDownloads();
        msgModel.clear();
        chatViewPage.loadingOlder = false;
        chatViewPage.hasMoreOlder = true;
        chatViewPage.cloudOlderExhausted = false;
        chatViewPage.olderArmed   = false;
        olderLoadTimer.stop();
        chatViewPage.dbIsMineCache = {};
        chatViewPage.msgStates = {};
        chatViewPage.removedBoardIds = {};
        chatViewPage.boardItems = [];
    }

    content: Container {
        id: chatRoot
        layout: DockLayout {}
        horizontalAlignment: HorizontalAlignment.Fill
        verticalAlignment: VerticalAlignment.Fill

        Container {
            layout: StackLayout { orientation: LayoutOrientation.TopToBottom }
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill
            background: chatViewPage.isDark ? Color.black : Color.create("#d6d6d6")

            // Keeps the first focus away from the input bar on physical-keyboard devices.
            FocusSink { id: chatFocusSink }

            Container {
                id: pinboardSlot
                horizontalAlignment: HorizontalAlignment.Fill
            }

            Container {
                id: olderStrip
                visible: chatViewPage.loadingOlder
                horizontalAlignment: HorizontalAlignment.Fill
                background: chatViewPage.isDark ? Color.create("#262626") : Color.create("#c4c4c4")
                topPadding: ui.du(0.8)
                bottomPadding: ui.du(0.8)

                Container {
                    horizontalAlignment: HorizontalAlignment.Center
                    layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                    ActivityIndicator {
                        verticalAlignment: VerticalAlignment.Center
                        preferredWidth: ui.du(3.5)
                        preferredHeight: ui.du(3.5)
                        running: olderStrip.visible
                    }
                    Label {
                        verticalAlignment: VerticalAlignment.Center
                        leftMargin: ui.du(1)
                        text: qsTr("Loading older messages...")
                        textStyle.fontSize: FontSize.XSmall
                        textStyle.color: chatViewPage.isDark ? Color.create("#b0b0b0") : Color.create("#555555")
                    }
                }
            }

            Container {
            layout: DockLayout {}
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            horizontalAlignment: HorizontalAlignment.Fill
            // Physical keyboard: any touch on the message area, bubble or empty space, takes focus out of the input
            // bar so the keyboard can scroll the list again. Raw touch: a TapHandler misses the list's background.
            onTouch: {
                if (app.squareScreen && event.isDown()) {
                    inputField.loseFocus();
                    chatFocusSink.requestFocus();
                }
            }

            ListView {
                id: msgList
                scrollRole: ScrollRole.Main
                property real   widthHint: msgListLUH.layoutFrame.width
                property bool   isDark: chatViewPage.isDark
                // BBM bubble metrics (stock BBM list/inner paddings in px), computed once here and read by the row
                // delegates through ListItem.view. Phones: tall touch screens vs 720x720 vs 1440x1440 squares.
                // true = rebuild the whole model when a picture/sticker arrives (old behaviour, slower); false = patch one row.
                property bool   fullRebuildOnMedia: false
                property bool   bubSq1440:  app.squareScreen && app.screenWidthPx >= 1440
                property bool   bubTall:    !app.squareScreen
                // Compact mode: no bubble image, so no room is kept for its tail / edge strip: text uses the full width.
                property bool   compactMode: chatViewPage.compactMode
                property bool   swapSides:  chatViewPage.swapBubbles
                property int    farIn:      bubSq1440 ? 124 : 45
                property int    nearIn:     bubSq1440 ? 24 : (bubTall ? 13 : 8)
                property int    nearOut:    bubSq1440 ? 24 : (bubTall ? 15 : 10)
                property int    farOut:     bubSq1440 ? 124 : 43
                property int    bubPadInL:  swapSides ? nearIn : farIn
                property int    bubPadInR:  swapSides ? farIn : nearIn
                property int    bubPadOutL: swapSides ? farOut : nearOut
                property int    bubPadOutR: swapSides ? nearOut : farOut
                property int    bubInnerL:  (bubTall ? 20 : 12) + 5
                property int    bubInnerR:  (bubTall ? 20 : 12) + 7
                property int    bubInnerT:  (bubTall ? 20 : 12) + 4
                property int    bubInnerB:  (bubTall ? 20 : 12) + 26
                property int    bubThumb:   (bubSq1440 || bubTall) ? 160 : 139   // BBM picture cell size
                property int    callIconSize: bubSq1440 ? 152 : 82               // BBM videoVoiceBubbleIconSize
                property string bubbleDir:  isDark ? "dark/" : "bright/"
                property real   bubbleFrameW: widthHint > (bubPadInL + bubPadInR) ? (widthHint - bubPadInL - bubPadInR) : ui.du(40)
                property bool   showRecalledMessages: chatViewPage.showRecalledMessages
                property bool   isAdminOrOwner: chatViewPage.isCurrentUserAdminOrOwner
                property bool   isGroupChat: chatViewPage.isGroup
                property string threadNameProxy: chatViewPage.threadName
                property string selfUidProxy: zService.selfUid
                property string selfNameProxy: chatViewPage.selfName
                property string jumpHighlightMsgId: chatViewPage.jumpHighlightMsgId
                property string searchQuery: chatViewPage.searchVisible ? chatViewPage.searchText.toLowerCase().trim() : ""
                property int    searchCurrentMsgIndex: (chatViewPage.searchMatchPos >= 0 && chatViewPage.searchMatchPos < chatViewPage.searchMatches.length)
                                                         ? chatViewPage.searchMatches[chatViewPage.searchMatchPos] : -1
                // Proxies: ListItemComponent delegates are a separate scope, so calling chatViewPage.foo()
                // directly throws "Can't find variable: chatViewPage".
                function highlightMatchesProxy(text, query, color) { return chatViewPage.highlightMatches(text, query, color); }
                function jumpToMessageProxy(msgId) { chatViewPage.jumpToMessage(msgId); }
                // uid -> name lookup built from getmg-v2 currentMems (the wire dName is unreliable); "" if unknown.
                // Bumped when names arrive from the background lookup, so labels re-evaluate.
                property int namesVersion: 0
                function memberDisplayNameProxy(uid) { var v = msgList.namesVersion; return zService.memberDisplayName(uid); }
                property string pendingVideoOpenMsgId: ""
                property string videoProgressMsgId: ""
                property int    videoProgressPercent: 0
                function updateVideoBubbleProgress(msgId, percent, done) {
                    if (done) {
                        msgList.videoProgressMsgId = "";
                        msgList.videoProgressPercent = 0;
                    } else {
                        msgList.videoProgressMsgId = msgId;
                        msgList.videoProgressPercent = percent;
                    }
                }
                property int uploadVideoPercent: 0
                property bool uploadVideoActive: false
                property bool uploadFileActive: false
                property int  uploadFilePercent: 0
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill
                dataModel: msgModel
                bottomPadding: ui.du(1.5)
                flickMode: FlickMode.Momentum

                attachedObjects: [
                    LayoutUpdateHandler { id: msgListLUH },
                    ArrayDataModel { id: msgModel },
                    Timer {
                        id: rebuildFlushTimer
                        property variant pendingItems: null
                        property bool    pendingScroll: false
                        // Index of the row that was first before a "load older" prepend; scrolled back to so the view
                        // doesn't jump.
                        property int     pendingAnchor: -1
                        // Picture/sticker rebuilds keep the reading position: pendingScrollInstant = was at the bottom, return there
                        // without animation; pendingKeep = row that was first on screen, scroll back to it.
                        property bool    pendingScrollInstant: false
                        property int     pendingKeep: -1
                        interval: 0
                        repeat: false
                        onTriggered: {
                            if (rebuildFlushTimer.pendingItems) {
                                msgModel.append(rebuildFlushTimer.pendingItems);
                                rebuildFlushTimer.pendingItems = null;
                            }
                            if (rebuildFlushTimer.pendingScroll) {
                                msgList.scrollToPosition(ScrollPosition.End,
                                    rebuildFlushTimer.pendingScrollInstant ? ScrollAnimation.None : ScrollAnimation.Smooth);
                                rebuildFlushTimer.pendingScroll = false;
                                rebuildFlushTimer.pendingScrollInstant = false;
                            }
                            if (rebuildFlushTimer.pendingKeep >= 0) {
                                msgList.scrollToItem([rebuildFlushTimer.pendingKeep], ScrollAnimation.None);
                                rebuildFlushTimer.pendingKeep = -1;
                            }
                            if (rebuildFlushTimer.pendingAnchor >= 0) {
                                msgList.scrollToItem([rebuildFlushTimer.pendingAnchor], ScrollAnimation.None);
                                rebuildFlushTimer.pendingAnchor = -1;
                                chatViewPage.loadingOlder = false;
                            }
                            // The rebuild leaves the list at the top for a moment: that must not look like the user
                            // scrolled up to the beginning and trigger "load older" (which jumped the view around).
                            chatViewPage.scrollQuietUntil = new Date().getTime() + 900;
                        }
                    },
                    Timer {
                        id: olderLoadTimer
                        interval: 150
                        repeat: false
                        onTriggered: chatViewPage.doLoadOlderMessages()
                    },
                    Timer {
                        id: olderArmTimer
                        interval: 1500
                        repeat: false
                        onTriggered: chatViewPage.olderArmed = true
                    },
                    ListScrollStateHandler {
                        id: msgScrollState
                        onAtBeginningChanged: {
                            if (atBeginning) chatViewPage.requestOlderMessages();
                        }
                        onFirstVisibleItemChanged: {
                            if (firstVisibleItem && firstVisibleItem.length > 0 && firstVisibleItem[0] <= 2)
                                chatViewPage.requestOlderMessages();
                            chatViewPage.updateJumpButton();
                        }
                        onAtEndChanged: { chatViewPage.updateJumpButton(); }
                    }
                ]

                // Tap on a photo placeholder that never loaded: try the download again.
                function retryPhoto(msgId, content) {
                    var u = chatViewPage.extractPhotoUrl(content || "");
                    if (msgId && u.length > 0) zService.downloadImageMessage(String(msgId), u, chatViewPage.threadId);
                }

                function doCopy(content, isPhoto, localImage) {
                    if (isPhoto) {
                        errorToast.body = qsTr("Copy isn't available for photos");
                        errorToast.show();
                        return;
                    }
                    app.copyToClipboard(content);
                    copyToast.show();
                }
                function doReply(msgId, cliMsgId, senderId, isMine, rawDName, content, msgType, ts) {
                    if (chatViewPage.pendingAttachPath.length > 0) {
                        chatViewPage.pendingAttachPath = "";
                        chatViewPage.pendingAttachName = "";
                    }
                    var resolvedName;
                    if (isMine) {
                        resolvedName = chatViewPage.selfName || "Me";
                    } else if (!chatViewPage.isGroup && chatViewPage.threadName.length > 0) {
                        // 1-1 thread: wire dName is unreliable (it can carry our own name); use threadName.
                        resolvedName = chatViewPage.threadName;
                    } else if (chatViewPage.isGroup) {
                        var memName = zService.memberDisplayName(senderId || "");
                        resolvedName = (memName && memName.length > 0) ? memName : (rawDName || "Unknown");
                    } else {
                        resolvedName = rawDName || "Unknown";
                    }
                    chatViewPage.pendingReplyMsgId      = msgId || "";
                    chatViewPage.pendingReplyCliMsgId   = cliMsgId || "";
                    chatViewPage.pendingReplyOwnerId    = senderId || "";
                    chatViewPage.pendingReplySenderName = resolvedName;
                    chatViewPage.pendingReplyContent    = content || "";
                    chatViewPage.pendingReplyMsgType    = msgType || 0;
                    chatViewPage.pendingReplyTs         = String(ts || "");
                    sendAction.enabled = (inputField.text.trim().length > 0 || chatViewPage.pendingReplyMsgId.length > 0);
                    inputField.requestFocus();
                }
                // System emoji (no pictures): the OS emoji font draws them.
                property variant reactionEmoji: ({
                    "like":  "\ud83d\udc4d",
                    "heart": "\u2764\ufe0f",
                    "haha":  "\ud83d\ude04",
                    "wow":   "\ud83d\ude31",
                    "cry":   "\ud83d\ude2d",
                    "angry": "\ud83d\ude21"
                })
                property variant reactionRTypes: ({ "like": 0, "heart": 1, "haha": 2, "wow": 3, "cry": 4, "angry": 5 })
                function reactionEmojiFor(iconId) { return msgList.reactionEmoji[iconId] || ""; }
                function reactionRType(iconId)    { return (iconId in msgList.reactionRTypes) ? msgList.reactionRTypes[iconId] : 0; }

                property variant reactionsByMsg: ({})

                function findMsgRowIndexById(msgId) {
                    for (var i = 0; i < msgModel.size(); i++) {
                        var r = msgModel.value(i);
                        if (r && r.msgId === msgId) return i;
                    }
                    return -1;
                }

                // Pure: reactionsByMsg[msgId] -> [{icon, emoji, count, mine}] ordered by first reactor, so new
                // reactions add a pill on the right instead of reordering.
                // allOpt (optional): the reactionsByMsg map the caller already read once (the property returns a copy on
                // every read, so a per-row read at chat open copied the whole thread's reactions for each row).
                function summarizePills(msgId, allOpt) {
                    var all = allOpt ? allOpt : msgList.reactionsByMsg;
                    var byUid = all[msgId] || {};
                    var uids = Object.keys(byUid);
                    uids.sort(function(a, b) { return (byUid[a].ts || 0) - (byUid[b].ts || 0); });

                    var order = [];
                    var counts = {};
                    var mineIcon = "";
                    for (var i = 0; i < uids.length; i++) {
                        var uid = uids[i];
                        var icon = byUid[uid].icon;
                        if (!(icon in counts)) { counts[icon] = 0; order.push(icon); }
                        counts[icon]++;
                        if (uid === zService.selfUid) mineIcon = icon;
                    }

                    var pills = [];
                    for (var j = 0; j < order.length; j++) {
                        var ic = order[j];
                        pills.push({ icon: ic, emoji: msgList.reactionEmojiFor(ic), count: counts[ic], mine: (ic === mineIcon) });
                    }
                    return pills;
                }

                // Pills for a merged bubble: the reactions of all its messages added up per icon (counts summed, "mine" when
                // I reacted with it on any of them), in order of first appearance.
                function summarizeRun(ids, allOpt) {
                    var all = allOpt ? allOpt : msgList.reactionsByMsg;
                    var order = [];
                    var counts = {};
                    var mineIcons = {};
                    for (var i = 0; i < ids.length; i++) {
                        var pills = msgList.summarizePills(ids[i], all);
                        for (var j = 0; j < pills.length; j++) {
                            var p = pills[j];
                            if (!(p.icon in counts)) { counts[p.icon] = 0; order.push(p.icon); }
                            counts[p.icon] += p.count;
                            if (p.mine) mineIcons[p.icon] = true;
                        }
                    }
                    var out = [];
                    for (var k = 0; k < order.length; k++) {
                        var ic = order[k];
                        out.push({ icon: ic, emoji: msgList.reactionEmojiFor(ic), count: counts[ic], mine: !!mineIcons[ic] });
                    }
                    return out;
                }

                function refreshReactionsRow(msgId) {
                    var idx = msgList.findMsgRowIndexById(msgId);
                    if (idx < 0) return;
                    var cur = msgModel.value(idx);
                    var pos = cur.bubblePos || "full";
                    if (pos === "full") {
                        var row = JSON.parse(JSON.stringify(cur));
                        row.reactions = msgList.summarizePills(msgId);
                        chatViewPage.safeReplaceRow(idx, row);
                        return;
                    }
                    // Part of a merged bubble: every reaction of the bubble is shown under its last message.
                    var head = idx;
                    while (head > 0 && msgModel.value(head).bubblePos !== "top") head--;
                    var tail = idx;
                    var last = msgModel.size() - 1;
                    while (tail < last && msgModel.value(tail).bubblePos !== "bottom") tail++;
                    var ids = [];
                    for (var k = head; k <= tail; k++) ids.push(msgModel.value(k).msgId);
                    var tailRow = JSON.parse(JSON.stringify(msgModel.value(tail)));
                    tailRow.reactions = msgList.summarizeRun(ids);
                    chatViewPage.safeReplaceRow(tail, tailRow);
                }

                function applyReactionRecord(msgId, uid, icon) {
                    // `property variant` returns a fresh copy on every read on this engine, so mutating a nested
                    // path silently no-ops. Read into a local, mutate it, write back in one assignment.
                    var all = msgList.reactionsByMsg;
                    if (!all[msgId]) all[msgId] = {};
                    if (!icon || icon.length === 0) {
                        delete all[msgId][uid];
                    } else {
                        all[msgId][uid] = { icon: icon, ts: Date.now() };
                    }
                    msgList.reactionsByMsg = all;
                    msgList.refreshReactionsRow(msgId);
                }

                function doSendReaction(msgId, cliMsgId, msgType, iconId) {
                    if (!msgId || msgId.length === 0) return;
                    var mine = (msgList.reactionsByMsg[msgId] && msgList.reactionsByMsg[msgId][zService.selfUid])
                               ? msgList.reactionsByMsg[msgId][zService.selfUid].icon : "";
                    var removing = (mine === iconId);
                    var newIcon  = removing ? "" : iconId;
                    msgList.applyReactionRecord(msgId, zService.selfUid, newIcon);
                    zService.reactMessage(chatViewPage.threadId, chatViewPage.isGroup, msgId, cliMsgId || "",
                                           msgType || 0, removing ? -1 : msgList.reactionRType(iconId), newIcon);
                }

                function doReaction(msgId) {
                    var idx = msgList.findMsgRowIndexById(msgId);
                    var row = idx >= 0 ? msgModel.value(idx) : null;
                    var cliMsgId = row ? (row.cliMsgId || "") : "";
                    var msgType  = row ? (row.msgType || 0)  : 0;
                    var mine = (msgList.reactionsByMsg[msgId] && msgList.reactionsByMsg[msgId][zService.selfUid])
                               ? msgList.reactionsByMsg[msgId][zService.selfUid].icon : "";
                    reactionPickerSheet.openFor(msgId, cliMsgId, msgType, mine);
                }
                function doResend(msgId) { chatViewPage.resendMessage(msgId); }
                function doRecallMsg(msgId, cliMsgId, isMine) {
                    if (!isMine) {
                        errorToast.body = qsTr("You can only recall your own messages");
                        errorToast.show();
                        return;
                    }
                    zService.recallMessage(chatViewPage.threadId, chatViewPage.isGroup, msgId, cliMsgId);
                }
                function doForward(msgId, content, msgType, ts) { chatViewPage.getForwardSheet().openFor(content || "", msgType || 0, msgId || "", ts || ""); }
                function doPin(msgId, cliMsgId, senderId, isMine, rawDName, content, msgType) {
                    if (!chatViewPage.isGroup) {
                        errorToast.body = qsTr("Pinning is only available in group chats");
                        errorToast.show();
                        return;
                    }
                    var resolvedName;
                    if (isMine) {
                        resolvedName = chatViewPage.selfName || "Me";
                    } else {
                        var memName = zService.memberDisplayName(senderId || "");
                        resolvedName = (memName && memName.length > 0) ? memName : (rawDName || "Unknown");
                    }
                    var wireMsgType = (msgType === 2 || msgType === "2") ? 32 : 1;
                    var pinContent  = (msgType === 2 || msgType === "2") ? "[Photo]" : (content || "");
                    zService.pinGroupMessage(chatViewPage.threadId, msgId || "", cliMsgId || "",
                        senderId || "", resolvedName, pinContent, wireMsgType);
                }
                function openPhotoProxy(msgId, path) { chatViewPage.openPhotoPreview(msgId, path); }
                function fileSizeProxy(path) { return (path && path.length > 0) ? zService.getFileSize(path) : 0; }
                function doDownload(msgId, localImage) {
                    if (!localImage || localImage.length === 0) {
                        errorToast.body = qsTr("Photo not downloaded yet");
                        errorToast.show();
                        return;
                    }
                    var saved = zService.downloadPhotoToGallery(localImage, msgId);
                    if (saved && saved.length > 0) {
                        if (msgId === chatViewPage.viewedPhotoMsgId) chatViewPage.viewedPhotoKept = true;
                        downloadToast.show();
                    } else {
                        errorToast.body = qsTr("Failed to save photo");
                        errorToast.show();
                    }
                }
                function playVideoMsg(msgId, href, fileName) {
                    msgList.pendingVideoOpenMsgId = msgId;
                    zService.downloadVideoMessage(msgId, href, fileName);
                }
                function doDownloadVideo(msgId, href, fileName) {
                    if (!href || href.length === 0) {
                        errorToast.body = qsTr("Video not available");
                        errorToast.show();
                        return;
                    }
                    msgList.pendingVideoOpenMsgId = "";
                    zService.downloadVideoMessage(msgId, href, fileName);
                }
                // The sticker bubble does not start its download from QML (zService is not resolvable from the nested
                // delegate). The C++ side calls downloadSticker() when normalizing chat.sticker, and the bubble reads
                // ListItemData.stickerLocalPath once applyStickerUpdate() patches it.
                function doShare(content, isPhoto, localImage) {
                    if (isPhoto) {
                        errorToast.body = qsTr("Share isn't available for photos");
                        errorToast.show();
                        return;
                    }
                    var shareSh = chatViewPage.getShareSheet();
                    shareSh.pendingShareIsImage = false;
                    shareSh.pendingShareText = content;
                    shareDimDialog.open();
                }
                function doCreateEvent(msgId)  { createEventUnderDevDialog.show(); }
                function doDeleteForMe(msgId, cliMsgId, senderId) {
                    zService.deleteMessage(chatViewPage.threadId, chatViewPage.isGroup, msgId, cliMsgId, senderId, true);
                }
                function doDeleteMsg(msgId)    {}

                // One delegate per row kind, so a text row does not build the photo/video/call/link/sticker bubbles.
                // Mirrors the visible: conditions of those bubbles.
                function rowTypeFor(data) {
                    if (!data) return "text";
                    if (data.kind && data.kind !== "message") return "full";
                    var mt = String(data.msgType);
                    if (mt === "99") return "text";
                    if (mt === "3" || mt === "4" || mt === "5" || mt === "6") return "full";
                    if (mt === "2") return "photo";
                    var c = data.content;
                    if (typeof c === "string" && c.length > 1 && c.charAt(0) === "{"
                        && (c.indexOf("normalUrl") >= 0 || c.indexOf("thumbUrl") >= 0
                            || c.indexOf("thumb") >= 0 || c.indexOf("href") >= 0)) return "photo";
                    return "text";
                }
                // Text rows: a standalone message is "text". A merged bubble is ONE item: its first row is "run<N>"
                // (N = number of messages, ChatBubbleRun2 .. ChatBubbleRun8, built by attachRun() in ChatHistory) and
                // holds the texts of the whole bubble; the other rows of the bubble are "stub" (an empty, zero-height
                // item), so the model still has one row per message. The ListView recycles delegates per type, so a
                // delegate is never rebound to a row of another shape.
                function itemTypeFor(data) {
                    var t = msgList.rowTypeFor(data);
                    if (t === "text" && data) {
                        var bp = data.bubblePos;
                        if (bp === "middle" || bp === "bottom") return "stub";
                        if (bp === "top") {
                            var n = data.runCount ? data.runCount * 1 : 0;
                            if (n >= 2 && n <= 8) return "run" + n;
                        }
                    }
                    return t;
                }
                function itemType(data, indexPath) { return msgList.itemTypeFor(data); }

                listItemComponents: [
                    ListItemComponent {
                        type: "text"
                        ChatBubbleItemText {}
                    },
                    ListItemComponent {
                        type: "stub"
                        ChatBubbleStub {}
                    },
                    ListItemComponent {
                        type: "run2"
                        ChatBubbleRun2 {}
                    },
                    ListItemComponent {
                        type: "run3"
                        ChatBubbleRun3 {}
                    },
                    ListItemComponent {
                        type: "run4"
                        ChatBubbleRun4 {}
                    },
                    ListItemComponent {
                        type: "run5"
                        ChatBubbleRun5 {}
                    },
                    ListItemComponent {
                        type: "run6"
                        ChatBubbleRun6 {}
                    },
                    ListItemComponent {
                        type: "run7"
                        ChatBubbleRun7 {}
                    },
                    ListItemComponent {
                        type: "run8"
                        ChatBubbleRun8 {}
                    },
                    ListItemComponent {
                        type: "photo"
                        ChatBubbleItemPhoto {}
                    },
                    ListItemComponent {
                        type: "full"
                        ChatBubbleItem {}
                    }
                ]
            }

            Container {
                id: jumpButton
                visible: false
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Bottom
                bottomPadding: ui.du(1.5)
                Container {
                    layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                    background: Color.create("#2575fc")
                    topPadding: ui.du(1.2); bottomPadding: ui.du(1.2)
                    leftPadding: ui.du(2.5); rightPadding: ui.du(2.5)
                    gestureHandlers: TapHandler {
                        onTapped: {
                            jumpButton.visible = false;
                            msgList.scrollToPosition(ScrollPosition.End, ScrollAnimation.Default);
                        }
                    }
                    ImageView {
                        imageSource: "asset:///images/Guide/arrow_up.png"
                        rotationZ: 180
                        preferredWidth: ui.du(2.5); preferredHeight: ui.du(3.5)
                        scalingMethod: ScalingMethod.AspectFit
                        verticalAlignment: VerticalAlignment.Center
                        rightMargin: ui.du(1)
                    }
                    Label {
                        text: qsTr("Latest messages")
                        verticalAlignment: VerticalAlignment.Center
                        textStyle { color: Color.White; fontSize: FontSize.Small; fontWeight: FontWeight.Bold }
                    }
                }
            }
            }

            ChatQuickMessageBar {}

            Container {
                id: blockedBanner
                visible: false
                horizontalAlignment: HorizontalAlignment.Fill
                background: Color.create("#c0392b")
                topPadding: ui.du(1.2)
                bottomPadding: ui.du(1.2)
                leftPadding: ui.du(2)
                rightPadding: ui.du(2)
                Label {
                    text: qsTr("You have blocked this person. They cannot send you messages.")
                    textStyle { color: Color.White; fontSize: FontSize.Small }
                    multiline: true
                }
            }

            ChatAttachPreviewBar {}

            ChatReplyPreviewBar {}

            Container {
                id: inputBar
                horizontalAlignment: HorizontalAlignment.Fill
                background: chatViewPage.isDark ? Color.create("#272727") : Color.create("#FFFFFF")
                topPadding:    ui.du(1.2)
                bottomPadding: ui.du(1.2)
                leftPadding:   ui.du(1.0)
                rightPadding:  ui.du(1.0)
                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                ImageButton {
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth:  ui.du(8); preferredHeight: ui.du(8)
                    rightMargin: ui.du(0.8)
                    defaultImageSource: chatViewPage.isDark ? "asset:///images/ChatView/attach_icon.png" : "asset:///images/ChatView/ic_attach.png"
                    pressedImageSource: chatViewPage.isDark ? "asset:///images/ChatView/attach_icon.png" : "asset:///images/ChatView/ic_attach.png"
                    onClicked: { chatViewPage.setAttachPanel(true); }
                }

                TextField {
                    id: inputField
                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                    verticalAlignment: VerticalAlignment.Center
                    hintText: qsTr("Enter a message")
                    inputMode: TextFieldInputMode.Chat
                    minHeight: ui.du(7)
                    backgroundVisible: false
                    clearButtonVisible: false
                    textStyle.color: chatViewPage.isDark ? Color.create("#eeeeee") : Color.Black
                    input {
                        flags: TextInputFlag.SpellCheck | TextInputFlag.WordSubstitution
                        submitKey: SubmitKey.Send
                        onSubmitted: { doSend() }
                    }
                    gestureHandlers: [
                        TapHandler {
                            onTapped: {
                                if (chatViewPage.emojiPanelOpen) chatViewPage.setEmojiPanel(false);
                            }
                        }
                    ]
                    eventHandlers: [
                        TouchKeyboardHandler {
                            onTouch: { chatViewPage.keyboardSwipeScroll(event.touchType, event.screenY); }
                        }
                    ]
                    onTextChanging: {
                        sendAction.enabled = (text.trim().length > 0 || chatViewPage.pendingAttachPath.length > 0);
                        chatViewPage.refreshQuickMessageSuggestions(text);
                    }
                    // Physical-keyboard (square screen) devices start outside the input bar, so the keyboard scrolls
                    // the messages; tap the bar to type.
                    onCreationCompleted: {
                        if (!app.squareScreen) requestFocus();
                    }
                }

                ImageButton {
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth:  ui.du(11); preferredHeight: ui.du(9)
                    leftMargin: ui.du(0.6)
                    defaultImageSource: chatViewPage.isDark ? "asset:///images/ChatView/timemesswhite.png" : "asset:///images/ChatView/timemess.png"
                    pressedImageSource: chatViewPage.isDark ? "asset:///images/ChatView/timemesswhite.png" : "asset:///images/ChatView/timemess.png"
                    onClicked: { chatViewPage.qmRequested = true; }
                }

                ImageButton {
                    id: emoticonBtn
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth:  ui.du(8); preferredHeight: ui.du(8)
                    leftMargin: ui.du(0.5)
                    defaultImageSource: emojiPanelOpen
                        ? (chatViewPage.isDark ? "asset:///images/ChatView/ic_keyboard_enabled.png" : "asset:///images/ChatView/darkkeyboard.png")
                        : (chatViewPage.isDark ? "asset:///images/ChatView/ic_emoticon_enabled_white.png" : "asset:///images/ChatView/ic_emoticon_enabled.png")
                    pressedImageSource: emojiPanelOpen
                        ? (chatViewPage.isDark ? "asset:///images/ChatView/ic_keyboard_enabled.png" : "asset:///images/ChatView/darkkeyboard.png")
                        : (chatViewPage.isDark ? "asset:///images/ChatView/ic_emoticon_enabled_white.png" : "asset:///images/ChatView/ic_emoticon_enabled.png")
                    onClicked: { chatViewPage.setEmojiPanel(!emojiPanelOpen); }
                }

                ImageButton {
                    visible: chatViewPage.slimChat
                    enabled: sendAction.enabled
                    opacity: sendAction.enabled ? 1.0 : 0.4
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth: ui.du(8); preferredHeight: ui.du(8)
                    leftMargin: ui.du(1.0)
                    defaultImageSource: chatViewPage.isDark ? "asset:///images/ChatView/ConversationPaneSend.png" : "asset:///images/ChatView/ConversationPaneSendDark.png"
                    pressedImageSource: chatViewPage.isDark ? "asset:///images/ChatView/ConversationPaneSend.png" : "asset:///images/ChatView/ConversationPaneSendDark.png"
                    disabledImageSource: chatViewPage.isDark ? "asset:///images/ChatView/ConversationPaneSend.png" : "asset:///images/ChatView/ConversationPaneSendDark.png"
                    onClicked: { chatViewPage.doSend(); }
                }
            }

            // Takes the place of the keyboard: below the input bar, which is pushed up while it is open.
            Container {
                id: emojiPanelSlot
                horizontalAlignment: HorizontalAlignment.Fill
                visible: false
            }

            Container {
                id: attachPanelSlot
                horizontalAlignment: HorizontalAlignment.Fill
                visible: false
            }

        }

        HintOverlay {
            id: bubbleHint
            visible: false
            angles: [ 180, 90 ]
            texts: [
                qsTr("Chat bubbles can be split: Settings > General > Chat bubbles > Separate."),
                qsTr("Bubbles can switch sides: Settings > General > My Messages on the Right.")
            ]
            onFinished: { bubbleHint.visible = false; app.setFlag("bubbleHintShown", true); }
        }
    }

    // Physical keyboard, when the input bar is not focused: t = oldest loaded message, b = newest.
    shortcuts: [
        Shortcut {
            key: "t"
            onTriggered: { msgList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default); }
        },
        Shortcut {
            key: "b"
            onTriggered: { msgList.scrollToPosition(ScrollPosition.End, ScrollAnimation.Default); }
        }
    ]

    actions: [
        // Left of Send on the action bar (OnBar actions are laid out in declaration order).
        ActionItem {
            id: inviteMoreAction
            title: qsTr("Invite More")
            imageSource: "asset:///images/ChatView/ic_invite_to_bbm.png"
            ActionBar.placement: ActionBarPlacement.OnBar
            onTriggered: { chatViewPage.openInviteMore(); }
        },
        ActionItem {
            id: sendAction
            title: qsTr("Send")
            imageSource: "asset:///images/ChatView/ConversationPaneSend.png"
            ActionBar.placement: ActionBarPlacement.OnBar
            enabled: false
            onTriggered: { doSend() }
        },
        ActionItem {
            id: searchAction
            title: qsTr("Search")
            imageSource: "asset:///images/ChatView/action_icon_search.png"
            ActionBar.placement: ActionBarPlacement.InOverflow
            onTriggered: {
                chatViewPage.searchVisible = !chatViewPage.searchVisible;
                if (!chatViewPage.searchVisible) {
                    chatViewPage.searchText = "";
                    chatViewPage.searchMatches = [];
                    chatViewPage.searchMatchPos = -1;
                }
            }
        },
        ActionItem {
            id: muteAction
            title: chatViewPage.isMuted ? qsTr("Unmute") : qsTr("Mute notifications")
            imageSource: chatViewPage.isMuted ? "asset:///images/ChatView/ic_notifications_on.png" : "asset:///images/ChatView/ic_notifications_off.png"
            ActionBar.placement: ActionBarPlacement.InOverflow
            onTriggered: {
                zService.setMute(chatViewPage.threadId, chatViewPage.isGroup, !chatViewPage.isMuted);
            }
        }
    ]

    // Most overflow actions are added from script because some exist in one kind of chat only (an ActionItem
    // cannot be hidden). Group: Mute, Group board, Create today's event, Capture Screen, Clear history, Leave group.
    // Personal chat: Mute, Block user, Clear history, Create today's event, Capture Screen. Mute stays in actions.
    property bool tailBuilt: false
    property bool tailForGroup: false
    property variant tailList: []
    onIsGroupChanged: { chatViewPage.syncTailActions(); }
    onCreationCompleted: { chatViewPage.syncTailActions(); chatViewPage.syncSwipeGuide(); chatViewPage.syncBubbleHint(); }

    // Forwarders: other files call these through chatViewPage; the code lives in chat/ChatHistory, ChatSending and ChatSearch.
    function safeReplaceRow(idx, row) { return chatHistory.safeReplaceRow(idx, row); }
    function promoteRow(idx, msg) { return chatHistory.promoteRow(idx, msg); }
    function applyStatesChanged(newStates) { return chatHistory.applyStatesChanged(newStates); }
    function rebuildKeepingScroll(items) { return chatHistory.rebuildKeepingScroll(items); }
    function applyImageUpdate(msgId, localPath, imgWidth, imgHeight) { return chatHistory.applyImageUpdate(msgId, localPath, imgWidth, imgHeight); }
    function applyStickerUpdate(stickerId, localPath) { return chatHistory.applyStickerUpdate(stickerId, localPath); }
    function updateClockOffset(cliMsgId, serverTs) { return chatHistory.updateClockOffset(cliMsgId, serverTs); }
    function applyLocalDelete(msgId) { return chatHistory.applyLocalDelete(msgId); }
    function applyTsCorrection(msgId, newTs) { return chatHistory.applyTsCorrection(msgId, newTs); }
    function applyRecall(msgId) { return chatHistory.applyRecall(msgId); }
    function flushPendingImages() { return chatHistory.flushPendingImages(); }
    function queueMediaDownload(msgId, url) { return chatHistory.queueMediaDownload(msgId, url); }
    function cancelMediaDownloads() { return chatHistory.cancelMediaDownloads(); }
    function normMine(v) { return chatHistory.normMine(v); }
    function flushPendingRebuild() { return chatHistory.flushPendingRebuild(); }
    function msgTsMs(ts) { return chatHistory.msgTsMs(ts); }
    function windowOldestRow() { return chatHistory.windowOldestRow(); }
    function requestOlderMessages() { return chatHistory.requestOlderMessages(); }
    function doLoadOlderMessages() { return chatHistory.doLoadOlderMessages(); }
    function rebuildGroups(scrollAfter, prependItems, fromIndex) { return chatHistory.rebuildGroups(scrollAfter, prependItems, fromIndex); }
    function seedRow(r, statesOpt) { return chatHistory.seedRow(r, statesOpt); }
    function groupable(r) { return chatHistory.groupable(r); }
    function isReply(r) { return chatHistory.isReply(r); }
    function canJoin(a, b) { return chatHistory.canJoin(a, b); }
    function computeGroups(items, from, size, first, states) { return chatHistory.computeGroups(items, from, size, first, states); }
    function isRecalledPhoto(r) { return chatHistory.isRecalledPhoto(r); }
    function attachRun(items, h, t) { return chatHistory.attachRun(items, h, t); }
    function clearRun(r) { return chatHistory.clearRun(r); }
    function runStampOf(mem, reactions) { return chatHistory.runStampOf(mem, reactions); }
    function runHeadIndex(idx) { return chatHistory.runHeadIndex(idx); }
    function runHeadIndexIn(items, idx) { return chatHistory.runHeadIndexIn(items, idx); }
    function syncRunHead(idx) { return chatHistory.syncRunHead(idx); }
    function buildExistingIds() { return chatHistory.buildExistingIds(); }
    function activeSlashToken(text) { return chatSending.activeSlashToken(text); }
    function refreshQuickMessageSuggestions(text) { return chatSending.refreshQuickMessageSuggestions(text); }

    // Passport touch keyboard: the input field keeps the focus (so the trackpad highlight sits on the input bar and
    // not on a bubble), which means a swipe over the keys would only move the caret. The field forwards those
    // swipes here and the message list is stepped instead: a finger moving up shows newer messages, like a drag on
    // the screen. Only the vertical travel counts, in steps of kbScrollStepDu, so a tap or a typing slip does nothing.
    property double kbScrollLastY: -1
    property double kbScrollStepDu: 6
    function keyboardSwipeScroll(touchType, screenY) {
        if (touchType == TouchType.Down) { kbScrollLastY = screenY; return; }
        if (touchType != TouchType.Move) { kbScrollLastY = -1; return; }   // Up / Cancel end the swipe
        if (kbScrollLastY < 0) { kbScrollLastY = screenY; return; }
        var step = ui.du(kbScrollStepDu);
        var delta = screenY - kbScrollLastY;
        var rows = Math.floor(Math.abs(delta) / step);
        if (rows < 1) return;
        kbScrollLastY += (delta > 0 ? rows : -rows) * step;
        var count = msgModel.size();
        if (count < 1) return;
        var first = msgScrollState.firstVisibleItem;
        var cur = (first && first.length > 0) ? first[0] : 0;
        var target = delta < 0 ? cur + rows : cur - rows;
        if (target >= count - 1) { msgList.scrollToPosition(ScrollPosition.End, ScrollAnimation.None); return; }
        if (target < 0) target = 0;
        msgList.scrollToItem([target], ScrollAnimation.None);
    }
    function applyQuickMessage(content) { return chatSending.applyQuickMessage(content); }
    function doSend() { return chatSending.doSend(); }
    function extractPhotoUrl(content) { return chatSending.extractPhotoUrl(content); }
    function extractJsonField(content, key) { return chatSending.extractJsonField(content, key); }
    function extractPhotoCaption(content) { return chatSending.extractPhotoCaption(content); }
    function attachCapturedImage(path) { return chatSending.attachCapturedImage(path); }
    function stageAttachment(path, kind) { return chatSending.stageAttachment(path, kind); }
    function setAttachPanel(open) { return chatSession.setAttachPanel(open); }
    function isTextPlaceholderId(id) { return chatSending.isTextPlaceholderId(id); }
    function adoptTextPlaceholder(msg) { return chatSending.adoptTextPlaceholder(msg); }
    function markSendFailed() { return chatSending.markSendFailed(); }
    function resendMessage(msgId) { return chatSending.resendMessage(msgId); }
    function removeLocalPlaceholder(content) { return chatSending.removeLocalPlaceholder(content); }
    function dropStalePlaceholder(content) { return chatSending.dropStalePlaceholder(content); }
    function sendZaloSticker(stickerId, cateId, type) { return chatSending.sendZaloSticker(stickerId, cateId, type); }
    function sendStickerFile(path) { return chatSending.sendStickerFile(path); }
    function removeLocalImagePlaceholder() { return chatSending.removeLocalImagePlaceholder(); }
    function openPhotoPreview(msgId, path) {
        chatViewPage.viewedPhotoMsgId   = msgId || "";
        chatViewPage.viewedPhotoHadCopy = chatViewPage.viewedPhotoMsgId.length > 0 && zService.photoCopyExists(chatViewPage.viewedPhotoMsgId);
        chatViewPage.viewedPhotoKept    = false;
        chatViewPage.getPhotoPreviewSheet().openFor(msgId, path);
    }
    function finishPhotoView() {
        var id = chatViewPage.viewedPhotoMsgId;
        chatViewPage.viewedPhotoMsgId = "";
        if (id.length > 0 && !chatViewPage.viewedPhotoKept && !chatViewPage.viewedPhotoHadCopy)
            zService.discardPhotoCopy(id);
    }
    function openInviteMore() { return chatSession.openInviteMore(); }
    function startChat() { return chatSession.startChat(); }
    function syncTailActions() { return chatSession.syncTailActions(); }
    function setEmojiPanel(open) { return chatSession.setEmojiPanel(open); }
    function updateSearchMatches(resetToFirst) { return chatSearch.updateSearchMatches(resetToFirst); }
    function gotoSearchMatch(dir) { return chatSearch.gotoSearchMatch(dir); }
    function scrollToMsgIndex(idx) { return chatSearch.scrollToMsgIndex(idx); }
    function jumpToMessage(msgId) { return chatSearch.jumpToMessage(msgId); }
    function filterBoardItems(items) { return chatSearch.filterBoardItems(items); }
    function loadBoardItems() { return chatSearch.loadBoardItems(); }
    function highlightMatches(text, query, color) { return chatSearch.highlightMatches(text, query, color); }
    function applyPresence(lastMs) { return chatSearch.applyPresence(lastMs); }

    function getForwardSheet() {
        if (!chatViewPage.forwardSheetRef) chatViewPage.forwardSheetRef = forwardSheetDef.createObject();
        chatViewPage.forwardSheetRef.isDark = chatViewPage.isDark;
        return chatViewPage.forwardSheetRef;
    }
    function getPhotoPreviewSheet() {
        if (!chatViewPage.photoPreviewRef) {
            var pp = photoPreviewDef.createObject();
            photoPreviewCon.target = pp;
            chatViewPage.photoPreviewRef = pp;
        }
        return chatViewPage.photoPreviewRef;
    }
    function getShareSheet() {
        if (!chatViewPage.shareSheetRef) chatViewPage.shareSheetRef = shareSheetDef.createObject();
        return chatViewPage.shareSheetRef;
    }
    function getInviteSheet() {
        if (!chatViewPage.inviteSheetRef) {
            var gi = inviteSheetDef.createObject();
            inviteSheetCon.target = gi;
            chatViewPage.inviteSheetRef = gi;
        }
        chatViewPage.inviteSheetRef.isDark = chatViewPage.isDark;
        return chatViewPage.inviteSheetRef;
    }
    function getCaptureSheet() {
        if (!chatViewPage.captureSheetRef) {
            var cs = captureSheetDef.createObject();
            captureSheetCon.target = cs;
            chatViewPage.captureSheetRef = cs;
        }
        return chatViewPage.captureSheetRef;
    }

    attachedObjects: [
        ChatHistory { id: chatHistory },
        ChatSending { id: chatSending },
        ChatSession { id: chatSession },
        ChatSearch { id: chatSearch },
        Connections {
            target: zService
            onMemberNamesResolved: { msgList.namesVersion = msgList.namesVersion + 1; }
        },
        ComponentDefinition {
            id: emojiPanelDef
            source: "EmojiPanel.qml"
        },

        Connections {
            id: emojiSignalCon
            target: null
            onEmojiPicked: {
                inputField.text = inputField.text + charStr
            }
            onStickerPicked: { chatViewPage.sendStickerFile(path); }
            onZaloStickerPicked: { chatViewPage.sendZaloSticker(stickerId, cateId, type); }
            onStickerShopRequested:     { chatViewPage.stickerShopRequested = true; }
            onStickerSettingsRequested: { chatViewPage.stickerSettingsRequested = true; }
        },

        SystemToast {
            id: copyToast
            body: qsTr("Copied to clipboard")
            position: SystemUiPosition.MiddleCenter
        },

        // Fetched after the chat is on screen so it doesn't compete with message loading.
        Timer {
            id: presenceFetchTimer
            interval: 3000
            repeat: false
            onTriggered: { if (!chatViewPage.isGroup) zService.fetchProfileDetails(chatViewPage.threadId); }
        },

        Connections {
            target: zService
            onProfileDetailsReady: {
                if (uid !== chatViewPage.threadId || chatViewPage.isGroup) return;
                chatViewPage.applyPresence(profile.lastActionTime);
            }
        },

        Timer {
            id: jumpHighlightTimer
            interval: 2000
            repeat: false
            onTriggered: { chatViewPage.jumpHighlightMsgId = ""; }
        },

        SystemToast {
            id: errorToast
            position: SystemUiPosition.MiddleCenter
        },

        SystemToast {
            id: downloadToast
            body: qsTr("Saved to Downloads")
            position: SystemUiPosition.MiddleCenter
        },

        SystemToast {
            id: pinToast
            position: SystemUiPosition.MiddleCenter
        },

        ChatBoardConnections {},

        ChatMediaConnections {},

        ArrayDataModel { id: mediaDlModel },
        Timer {
            id: mediaDlTimer
            interval: 250
            repeat: true
            onTriggered: {
                var n = 0;
                while (n < 3 && mediaDlModel.size() > 0) {
                    var it = mediaDlModel.value(mediaDlModel.size() - 1);   // newest first
                    mediaDlModel.removeAt(mediaDlModel.size() - 1);
                    if (it.tid === chatViewPage.threadId)
                        zService.downloadImageMessage(it.mid, it.url, it.tid);
                    n++;
                }
                if (mediaDlModel.size() === 0) mediaDlTimer.stop();
            }
        },
        ComponentDefinition { id: pinboardDef; source: "PinboardBar.qml" },
        Connections {
            id: pinboardCon
            target: null
            onItemTapped: {
                // Pinned messages jump to the message; notes and polls live only in the Group Board.
                if (boardType === "pin") chatViewPage.jumpToMessage(itemId);
                else chatViewPage.groupBoardRequested = true;
            }
            onMoreRequested: { chatViewPage.groupBoardRequested = true; }
        },
        // Inline so the menu keeps this page's ids.
        ComponentDefinition { id: slimMenuDef; ChatSlimMenu {} },
        ComponentDefinition { id: swipeGuideDef; source: "asset:///chat/ChatSwipeGuide.qml" },
        Connections {
            id: swipeGuideCon
            target: null
            onFinished: { chatViewPage.closeSwipeGuide(); }
        },
        ComponentDefinition { id: forwardSheetDef; source: "ForwardPickerSheet.qml" },
        ComponentDefinition { id: photoPreviewDef; source: "PhotoPreviewSheet.qml" },
        Connections {
            id: photoPreviewCon
            target: null
            onSaveRequested: { msgList.doDownload(msgId, path); }
            onClosed: { chatViewPage.finishPhotoView(); }
        },
        // A QtObject (SystemListDialog wrapper), not a Sheet: ComponentDefinition cannot create it, and it is light.
        ReactionPickerSheet {
            id: reactionPickerSheet
            onReacted: { msgList.doSendReaction(msgId, cliMsgId, msgType, icon); }
        },

        ComponentDefinition { id: shareSheetDef; source: "SharePickerSheet.qml" },

        Connections {
            target: app
            onShareTargetsReady: {
                shareDimFadeOut.play();
                chatViewPage.getShareSheet().openWithTargets(targets);
            }
        },

        Dialog {
            id: shareDimDialog
            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                background: Color.create(0, 0, 0, 0.5)
                opacity: 0.0
                animations: [
                    FadeTransition {
                        id: shareDimFadeIn
                        duration: 150; toOpacity: 1.0
                        onEnded: {
                            var sp = chatViewPage.getShareSheet();
                            if (sp.pendingShareIsImage && sp.pendingShareImagePath.length > 0) {
                                app.queryShareTargetsForImage(sp.pendingShareImagePath);
                            } else {
                                app.queryShareTargets(sp.pendingShareText);
                            }
                        }
                    },
                    FadeTransition {
                        id: shareDimFadeOut
                        duration: 150; toOpacity: 0.0
                        onEnded: { shareDimDialog.close(); }
                    }
                ]
            }
            onOpened: { shareDimFadeIn.play(); }
        },

        ComponentDefinition { id: inviteSheetDef; source: "GroupInviteSheet.qml" },
        Connections {
            id: inviteSheetCon
            target: null
            onGroupCreated: {
                chatViewPage.createdGroupId     = newGroupId;
                chatViewPage.createdGroupName   = newName;
                chatViewPage.createdGroupAvatar = newAvatar;
                chatViewPage.openGroupRequested = true;
            }
            onGroupRenamed: { chatViewPage.threadName = newName; }
            onGroupAvatarUpdated: { chatViewPage.avatarUrl = newAvatar; }
        },

        SystemToast {
            id: videoCallUnavailableToast
            body: qsTr("Video calls are not supported yet")
            position: SystemUiPosition.MiddleCenter
        },

        Connections {
            target: app

            onShowRecalledMessagesChanged: {
                chatViewPage.showRecalledMessages = show;
            }
            onDarkThemeChanged: {
                chatViewPage.isDark = dark;
            }
            onBubbleStyleChanged: {
                chatViewPage.mergeBubbles = (style !== "separate");
                chatViewPage.rebuildGroups(false);
            }
            onFlagChanged: {
                if (key === "swapBubbles") chatViewPage.swapBubbles = value;
                else if (key === "slimChat") chatViewPage.slimChat = value;
                else if (key === "showPinboard") {
                    chatViewPage.showPinboard = value;
                    // Rebuild from the items already held first: a refetch that returns the same list does not fire
                    // onBoardItemsChanged, so without this the bar was never built again after being switched off.
                    chatViewPage.syncPinboard();
                    if (value) chatViewPage.loadBoardItems();
                }
            }
            onCompactModeChanged: {
                chatViewPage.compactMode = compact;
                chatViewPage.rebuildGroups(false);
            }
        },

        ChatMessageFlowConnections {},
        ChatThreadEventConnections {},

        ComponentDefinition { id: attachPanelDef; source: "asset:///chat/ChatAttachPanel.qml" },
        Connections {
            id: attachPanelCon
            target: null
            onKeyboardRequested: {
                chatViewPage.setAttachPanel(false);
                inputField.requestFocus();
            }
            onCameraRequested: {
                chatViewPage.cameraRequested = true;
                app.captureCameraPhoto();
            }
            onLocationRequested: {
                if (chatViewPage.locationRequested) return;
                chatViewPage.locationRequested = true;
                locationToast.body = qsTr("Getting your location...");
                locationToast.show();
                app.requestLocation();
            }
            onItemPicked: {
                chatViewPage.cameraRequested = false;
                if (key === "contact") {
                    chatViewPage.setAttachPanel(false);
                    zService.pickContact(chatViewPage.threadId);
                    return;
                }
                chatViewPage.setAttachPanel(false);
                if (key === "picture")    imagePicker.open();
                else if (key === "video") videoPicker.open();
                else if (key === "music") audioPicker.open();
                else                      filePicker.open();
            }
            // The note waits in the blue bar until Send. Slim chat has its Send button on the input bar, so it
            // needs that bar back.
            onVoiceRecorded: {
                chatViewPage.stageAttachment(path, "voice");
                if (chatViewPage.slimChat) chatViewPage.setAttachPanel(false);
            }
        },
        Connections {
            target: app
            onCameraPhotoCaptured: {
                if (!chatViewPage.cameraRequested) return;
                chatViewPage.cameraRequested = false;
                chatViewPage.stageAttachment(path, "photo");
            }
            // The position goes into the input bar as a map link, sent with Send like any text.
            onLocationReady: {
                if (!chatViewPage.locationRequested) return;
                chatViewPage.locationRequested = false;
                chatViewPage.setAttachPanel(false);
                var link = "https://maps.google.com/?q=" + latitude.toFixed(6) + "," + longitude.toFixed(6);
                var typed = inputField.text.trim();
                inputField.text = typed.length > 0 ? (typed + " " + link) : link;
                sendAction.enabled = true;
            }
            onLocationFailed: {
                if (!chatViewPage.locationRequested) return;
                chatViewPage.locationRequested = false;
                errorToast.body = qsTr("Could not get your location. Check Location Services.");
                errorToast.show();
            }
        },
        SystemToast {
            id: locationToast
            position: SystemUiPosition.MiddleCenter
        },

        // Group Board is pushed via groupBoardRequested (flip-a-bool, like qmRequested). Added to the page by
        // syncTailActions() in group chats only.
        ActionItem {
            id: groupBoardAction
            title: qsTr("Group board")
            imageSource: "asset:///images/ChatView/ic_sb_notes.png"
            onTriggered: { chatViewPage.groupBoardRequested = true; }
        },
        ActionItem {
            id: leaveGroupAction
            title: qsTr("Leave group")
            imageSource: "asset:///images/ChatView/ic_chat_leave.png"
            onTriggered: { leaveGroupDialog.show() }
        },

        ActionItem {
            id: blockAction
            title: chatViewPage.isBlocked ? qsTr("Unblock user") : qsTr("Block user")
            imageSource: "asset:///images/ChatView/ic_block.png"
            onTriggered: {
                if (chatViewPage.isBlocked)
                    zService.unblockUser(chatViewPage.threadId);
                else
                    blockDialog.show();
            }
        },
        ActionItem {
            id: clearHistoryAction
            title: qsTr("Clear history")
            imageSource: "asset:///images/ChatView/clear_chat.png"
            onTriggered: { clearHistoryDialog.show() }
        },
        ActionItem {
            id: createEventAction
            title: qsTr("Create today's event")
            imageSource: "asset:///images/ChatView/ic_create_event.png"
            onTriggered: {
                createEventDialog.eventSubject = "Meeting with " + chatViewPage.threadName;
                createEventDialog.show();
            }
        },
        // The timer lets the overflow menu close first, so it is not in the capture.
        ActionItem {
            id: captureAction
            title: qsTr("Capture Screen")
            imageSource: "asset:///images/ChatView/ic_camera.png"
            onTriggered: {
                chatViewPage.captureRequested = true;
                captureDelayTimer.start();
            }
        },

        Timer {
            id: captureDelayTimer
            interval: 700
            repeat: false
            onTriggered: { app.captureScreen(); }
        },

        ChatCaptureConnections {},

        ComponentDefinition { id: captureSheetDef; source: "ScreenCaptureSheet.qml" },
        Connections {
            id: captureSheetCon
            target: null
            onImageReady: { chatViewPage.attachCapturedImage(path); }
        },

        ChatImagePicker { id: imagePicker },

        ChatVideoPicker { id: videoPicker },

        // FileType.Other: the picker shows all formats. Content {fileName, href, fileSize} and msgType=3 are shared
        // with video, so one bubble and one reconcile/download pipeline serve both (the icon differs by extension).
        // Uses the chunked upload (<=512K) with progress via fileUploadProgress.
        FilePicker {
            id: filePicker
            type: FileType.Other
            mode: FilePickerMode.Picker
            title: qsTr("Select File")
            onFileSelected: {
                chatViewPage.stageAttachment(selectedFiles[0], "file");
            }
        },

        FilePicker {
            id: audioPicker
            type: FileType.Music
            mode: FilePickerMode.Picker
            title: qsTr("Select Audio")
            onFileSelected: {
                chatViewPage.stageAttachment(selectedFiles[0], "music");
            }
        },

        ConfirmDialog {
            id: blockDialog
            title: qsTr("Block user")
            body: qsTr("Block ") + chatViewPage.threadName + qsTr("? They won't be able to message you.")
            confirmLabel: qsTr("Block")
            onConfirmed: zService.blockUser(chatViewPage.threadId)
        },

        ConfirmDialog {
            id: clearHistoryDialog
            title: qsTr("Clear history")
            body: qsTr("Delete all messages in this conversation? This only removes them for you.")
            confirmLabel: qsTr("Clear")
            onConfirmed: zService.clearHistory(chatViewPage.threadId, chatViewPage.isGroup)
        },

        ConfirmDialog {
            id: leaveGroupDialog
            title: qsTr("Leave group")
            body: qsTr("Leave ") + chatViewPage.threadName + qsTr("? You won't be able to receive messages from this group.")
            confirmLabel: qsTr("Leave")
            onConfirmed: zService.leaveGroup(chatViewPage.threadId)
        },

        ConfirmDialog {
            id: createEventDialog
            property string eventSubject: ""
            title: qsTr("Create today's event")
            body: qsTr("Create \"") + eventSubject + qsTr("\" in your calendar for today?")
            confirmLabel: qsTr("Create")
            onConfirmed: {
                app.createTodayEvent(createEventDialog.eventSubject,
                "Create on Zalo10 - " + chatViewPage.threadName, 30);
            }
        }
    ]
}
