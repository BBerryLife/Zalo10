import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

CustomListItem {
    id: rowRoot
    highlightAppearance: HighlightAppearance.None
    dividerVisible: false

    // Multi-statement bindings must go through named functions: block-body bindings ({ var x; ...; return x; })
    // are a parse error on this QtQuick1/Cascades engine.
    // Zalo refuses to recall a message older than 24 h, so the Recall action is disabled after that.
    function canRecall(ts) {
        if (!ts) return true;
        var n = ts * 1;
        if (isNaN(n) || n <= 0) return true;
        if (n < 1e12) n *= 1000;
        return (new Date().getTime() - n) < 24 * 60 * 60 * 1000;
    }
    function timestampLabel(latestTs, ts) {
        var t = latestTs || ts;
        if (!t) return "";
        var n = t * 1;
        if (n > 0 && n < 1e12) n *= 1000;
        var d   = new Date(n);
        var dow = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"][d.getDay()];
        var h   = d.getHours();
        var m2  = d.getMinutes();
        var ap  = h >= 12 ? "PM" : "AM";
        var h12 = h % 12; if (h12 === 0) h12 = 12;
        return dow + " " + h12 + ":" + (m2 < 10 ? "0" : "") + m2 + " " + ap;
    }
    function bubbleText(content, msgType, searchQuery, isCurrentSearchMatch) {
        var raw = (typeof content === "string" && content.length > 0)
              ? content
              : ((msgType === 2 || msgType === "2")
                 ? "[Photo]"
                 : ((msgType === 6 || msgType === "6")
                    ? "[Sticker]" : "[Photo]"));
        if (searchQuery && searchQuery.length > 0) {
            var hlColor = isCurrentSearchMatch ? "#ff9800" : "#ffeb3b";
            return "<html>" + rowRoot.ListItem.view.highlightMatchesProxy(raw, searchQuery, hlColor) + "</html>";
        }
        return raw;
    }
    function hasCaption(content) {
        var c = content || "";
        if (c.length === 0 || c.charCodeAt(0) !== 123) return false;
        return c.indexOf('"caption":"') >= 0;
    }
    function extractCaption(content) {
        var c = content || "";
        if (c.length === 0) return "";
        var key = '"caption":"';
        var si = c.indexOf(key);
        if (si < 0) return "";
        si += key.length;
        var ei = si;
        while (ei < c.length) {
            var code = c.charCodeAt(ei);
            if (code === 92) { ei += 2; continue; }
            if (code === 34) break;
            ei++;
        }
        return c.substring(si, ei);
    }
    function photoStatusText(mine, msgId, failed) {
        var mid = msgId || "";
        if (mine && mid.indexOf("local_img_") === 0) return failed ? "Not sent" : "Sending...";
        return mine ? "Picture sent" : "Photo";
    }

    // Do not set preferredHeight on rowRoot (even bound to a child's layoutFrame.height or -1): it is
    // self-referential, locks the first measured height and clips later wrapped lines. CustomListItem has no
    // padding or background property; the divider gap is cancelled by a fixed negative bottomMargin on
    // rowContentRoot.

    // ActionItem has no "visible" property (it extends UIObject, not Control), so two full ActionSets are built
    // (member vs admin/owner) and one is picked; a failed bubble gets its own set with "Resend". The Hub reply
    // card (HubReplyCard.qml) shares this item but has a shorter menu (ListView.cardMode).
    contextActions: [
        ListItem.view.cardMode === true ? bubbleActionsCard
            : (rowRoot.sendFailed ? bubbleActionsFailed
                : (rowRoot.isAdminOrOwner ? bubbleActionsAdmin : bubbleActionsMember))
    ]

    attachedObjects: [
        BubbleActionsCard { id: bubbleActionsCard },
        BubbleActionsMember { id: bubbleActionsMember },
        BubbleActionsFailed { id: bubbleActionsFailed },
        BubbleActionsAdmin { id: bubbleActionsAdmin }
    ]

    property bool isDark: ListItem.view.isDark
    property bool isAdminOrOwner: ListItem.view.isAdminOrOwner

    property string searchQuery: ListItem.view.searchQuery
    property bool   isCurrentSearchMatch: rowRoot.searchQuery.length > 0
                                           && ListItem.view.searchCurrentMsgIndex === ListItem.indexPath[0]

    property bool mine: (ListItemData.isMine === true
                         || ListItemData.isMine === "true"
                         || ListItemData.isMine === 1)
    property string kind: ListItemData.kind || "message"
    property bool grouped: ListItemData.grouped === true
    onGroupedChanged: {
    }
    property bool recalled: (ListItemData.msgType === 99 || ListItemData.msgType === "99")
    property bool showRecalledSetting: ListItem.view.showRecalledMessages
    property string recalledOriginal: ListItemData.recalledOriginalContent || ""
    property bool recalledIsPhoto: (rowRoot.recalledOriginal.length > 0
                                     && rowRoot.recalledOriginal.charAt(0) === "{"
                                     && (rowRoot.recalledOriginal.indexOf("normalUrl") >= 0
                                         || rowRoot.recalledOriginal.indexOf("thumbUrl") >= 0
                                         || rowRoot.recalledOriginal.indexOf("thumb") >= 0
                                         || rowRoot.recalledOriginal.indexOf("href") >= 0))
                                    || !!(ListItemData.localImage && ListItemData.localImage !== "")
    property bool recalledHasOriginalText: rowRoot.recalledOriginal.length > 0 && !rowRoot.recalledIsPhoto
    property bool recalledHidden: rowRoot.recalled
                                   && !(rowRoot.showRecalledSetting
                                        && (rowRoot.recalledHasOriginalText || rowRoot.recalledIsPhoto))

    // BBM sticker message: no bubble, the state icon moves into the header (left of the name), artwork below.
    // BBM call event (missed / ended / canceled): no bubble, drawn by BubbleCall as a full-width row.
    property bool isCall: !rowRoot.recalled && (ListItemData.msgType === 4 || ListItemData.msgType === "4")
    property bool isSticker: !rowRoot.recalled && (ListItemData.msgType === 5 || ListItemData.msgType === "5")
    property string bubblePos: ListItemData.bubblePos || "full"
    // What the reaction pills (RowReactions) act on.
    property string rxMsgId: ListItemData.msgId || ""
    property string rxCliMsgId: ListItemData.cliMsgId || ""
    property variant rxMsgType: ListItemData.msgType
    property bool sendFailed: ListItemData.sendFailed === true
    property int outState: rowRoot.mine
        ? (rowRoot.sendFailed ? 4
            : ((String(ListItemData.msgId || "").indexOf("local_") === 0)
                ? 0 : (ListItemData.msgState || 1)))
        : -1
    onBubblePosChanged: {
    }
    // BBM bubble geometry. All values come from the list (computed once per list, not per row), so no per-row
    // LayoutUpdateHandler is needed to learn the row width.
    property int  padLeft:    rowRoot.mine ? ListItem.view.bubPadOutL : ListItem.view.bubPadInL
    property int  padRight:   rowRoot.mine ? ListItem.view.bubPadOutR : ListItem.view.bubPadInR
    property real bubbleMaxW: ListItem.view.bubbleFrameW
    // ListItem.view is only valid on the root node of a list item: nested nodes must read these root properties.
    property string bubbleDir: ListItem.view.bubbleDir
    property bool   swapped: ListItem.view.swapSides === true
    // Settings > General > Compact Mode (undefined in the Hub reply card's list = off).
    property bool   compact: false
    property int  innerL: ListItem.view.bubInnerL
    property int  innerR: ListItem.view.bubInnerR
    property int  innerT: ListItem.view.bubInnerT
    property int  innerB: ListItem.view.bubInnerB
    // BBM padding by place in a run: only the top/standalone bubble has the top inset and only the bottom/standalone
    // one has the bottom inset (the edge strip), so the pieces of a run join into one bubble.
    property int  segPadT: (rowRoot.bubblePos === "full" || rowRoot.bubblePos === "top") ? rowRoot.innerT : 0
    property int  segPadB: (rowRoot.bubblePos === "full" || rowRoot.bubblePos === "bottom") ? rowRoot.innerB : 0
    property int  thumbSize: ListItem.view.bubThumb
    property int  callIconSize: ListItem.view.callIconSize
    property real contentMaxW: Math.max(0, rowRoot.bubbleMaxW - rowRoot.innerL - rowRoot.innerR)

    property bool hasQuote: !!(ListItemData.quoteMsgId && ListItemData.quoteMsgId.length > 0)

    property bool quoteIsMine: !!(ListItemData.quoteOwnerId && ListItemData.quoteOwnerId === ListItem.view.selfUidProxy)
    property string quoteMemberName: (rowRoot.hasQuote && ListItem.view.isGroupChat)
        ? ListItem.view.memberDisplayNameProxy(ListItemData.quoteOwnerId || "")
        : ""
    property string quoteSenderResolved: !rowRoot.hasQuote ? "" : rowRoot.quoteIsMine
        ? "Me"
        : ((!ListItem.view.isGroupChat && ListItem.view.threadNameProxy.length > 0)
           ? ListItem.view.threadNameProxy
           : ((ListItem.view.isGroupChat && rowRoot.quoteMemberName.length > 0)
              ? rowRoot.quoteMemberName
              : (ListItemData.quoteSenderName || "Unknown")))

    // Zalo's WS dName can carry OUR OWN name. 1-1: use chatViewPage.threadName; group:
    // memberDisplayNameProxy (m_memberNames from getmg-v2 currentMems). Falls back to the wire dName.
    property string otherMemberName: (ListItem.view.isGroupChat && !rowRoot.mine)
        ? ListItem.view.memberDisplayNameProxy(ListItemData.senderId || "")
        : ""
    property string otherDisplayName: (!ListItem.view.isGroupChat && ListItem.view.threadNameProxy.length > 0)
        ? ListItem.view.threadNameProxy
        : ((ListItem.view.isGroupChat && rowRoot.otherMemberName.length > 0)
           ? rowRoot.otherMemberName
           : ((ListItemData.dName && !/^[0-9]+$/.test(ListItemData.dName)) ? ListItemData.dName : "Unknown"))

    property bool isJumpHighlighted: ListItem.view.jumpHighlightMsgId.length > 0
                                      && ListItem.view.jumpHighlightMsgId === (ListItemData.msgId || "")
    property bool isHighlighted: rowRoot.isCurrentSearchMatch || rowRoot.isJumpHighlighted

    Container {
        id: rowContentRoot
        horizontalAlignment: HorizontalAlignment.Fill
        layout: StackLayout { orientation: LayoutOrientation.TopToBottom }
        // Constant offsets cancelling CustomListItem's invisible divider gap, tuned per bubblePos. They must be plain
        // constants: bindings to a measured height clip long messages.
        property int gapCompensation: -12
        bottomMargin: rowRoot.kind === "message" ? gapCompensation : 0

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        visible: rowRoot.kind === "message" && !rowRoot.isCall
        topPadding:    rowRoot.grouped ? 0 : 10
        bottomPadding: 0
        leftPadding:   rowRoot.padLeft
        rightPadding:  rowRoot.padRight
        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

    // BBM message bubble: a nine-slice image (white/dark body with a coloured bottom edge: blue = theirs, grey =
    // mine) stretched behind the content. One ImageView per direction with a fixed source, toggled by visible,
    // because rebinding imageSource on a recycled row is unreliable (see applyImageUpdate).
    Container {
        id: bubbleWrap
        horizontalAlignment: HorizontalAlignment.Fill
        layoutProperties: StackLayoutProperties { spaceQuota: 1 }
        layout: DockLayout {}

        BubbleBg { mine: rowRoot.mine; pos: rowRoot.bubblePos; dir: rowRoot.bubbleDir; shown: !rowRoot.compact && !rowRoot.isSticker && !rowRoot.isCall }
        // Search / jump-to-message highlight: a translucent wash over the bubble image.
        Container {
            visible: rowRoot.isHighlighted && !rowRoot.isSticker
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill
            background: Color.create("#fff3b0")
            opacity: rowRoot.isDark ? 0.35 : 0.6
        }

        Container {
            background: Color.Transparent
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill
            topPadding:    rowRoot.isSticker ? 0 : rowRoot.segPadT
            bottomPadding: rowRoot.isSticker ? 10 : rowRoot.segPadB
            leftPadding:   rowRoot.isSticker ? 0 : rowRoot.innerL
            rightPadding:  rowRoot.isSticker ? 0 : rowRoot.innerR

        Container {
            visible: !rowRoot.grouped
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            horizontalAlignment: HorizontalAlignment.Fill
            bottomMargin: 2

            Container {
                visible: rowRoot.isSticker && rowRoot.mine
                verticalAlignment: VerticalAlignment.Top
                topPadding:   6
                rightPadding: 6
                Container {
                    layout: DockLayout {}
                    preferredWidth:  38
                    minWidth:        38
                    maxWidth:        38
                    preferredHeight: 38
                    minHeight:       38
                    ImageView {
                        visible: rowRoot.outState === 0
                        imageSource: "asset:///images/ChatView/bubble/message_states/sending.png"
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFit
                    }
                    ImageView {
                        visible: rowRoot.outState === 1
                        imageSource: "asset:///images/ChatView/bubble/message_states/sent.png"
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFit
                    }
                    ImageView {
                        visible: rowRoot.outState === 2
                        imageSource: "asset:///images/ChatView/bubble/message_states/delivered.png"
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFit
                    }
                    ImageView {
                        visible: rowRoot.outState === 3
                        imageSource: "asset:///images/ChatView/bubble/message_states/read.png"
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFit
                    }
                    ImageView {
                        visible: rowRoot.outState === 4
                        imageSource: "asset:///images/ChatView/bubble/message_states/failed.png"
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFit
                    }
                }
            }

            Label {
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                text: rowRoot.mine
                      ? "Me"
                      : rowRoot.otherDisplayName
                textStyle {
                    fontSize:   FontSize.Medium
                    fontWeight: FontWeight.W500
                    color: rowRoot.isDark ? Color.create("#ffd3d3d3") : Color.create("#ff262626")
                }
                topMargin: 0; bottomMargin: 0
            }

            Label {
                text: rowRoot.timestampLabel(ListItemData.latestTs, ListItemData.ts)
                horizontalAlignment: HorizontalAlignment.Right
                textStyle { fontSize: FontSize.XSmall; color: rowRoot.isDark ? Color.create("#ffd3d3d3") : Color.create("#ff323232") }
                topMargin: 0; bottomMargin: 0
            }
        }

        Container {
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            horizontalAlignment: HorizontalAlignment.Fill
            topMargin: 0; bottomMargin: 0

            // State icon: incoming = grey pellet; outgoing = sending, sent, delivered (D), read (R). One ImageView per state
            // toggled via visible, because rebinding imageSource on a replaced row is unreliable (see applyImageUpdate).
            Container {
                visible: !rowRoot.recalled && !rowRoot.isSticker
                verticalAlignment: VerticalAlignment.Top
                topPadding:   7
                rightPadding: 8
            Container {
                layout: DockLayout {}
                preferredWidth:  38
                minWidth:        38
                maxWidth:        38
                preferredHeight: 38
                minHeight:       38
                ImageView {
                    visible: rowRoot.outState === -1
                    imageSource: "asset:///images/ChatView/bubble/message_states/grey_pellet.png"
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    scalingMethod: ScalingMethod.AspectFit
                }
                ImageView {
                    visible: rowRoot.outState === 0
                    imageSource: "asset:///images/ChatView/bubble/message_states/sending.png"
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    scalingMethod: ScalingMethod.AspectFit
                }
                ImageView {
                    visible: rowRoot.outState === 1
                    imageSource: "asset:///images/ChatView/bubble/message_states/sent.png"
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    scalingMethod: ScalingMethod.AspectFit
                }
                ImageView {
                    visible: rowRoot.outState === 2
                    imageSource: "asset:///images/ChatView/bubble/message_states/delivered.png"
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    scalingMethod: ScalingMethod.AspectFit
                }
                ImageView {
                    visible: rowRoot.outState === 3
                    imageSource: "asset:///images/ChatView/bubble/message_states/read.png"
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    scalingMethod: ScalingMethod.AspectFit
                }
                ImageView {
                    visible: rowRoot.outState === 4
                    imageSource: "asset:///images/ChatView/bubble/message_states/failed.png"
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Fill
                    scalingMethod: ScalingMethod.AspectFit
                }
            }
            }

Container {
            id: msgContentRoot
            horizontalAlignment: HorizontalAlignment.Fill
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            topMargin: 0; bottomMargin: 0

            Label {
                visible: rowRoot.recalledHidden
                text: rowRoot.mine ? qsTr("You recalled a message") : qsTr("This message was recalled")
                textStyle {
                    base:       SystemDefaults.TextStyles.BodyText
                    fontStyle:  FontStyle.Italic
                    color: rowRoot.isDark ? Color.create("#888888") : Color.create("#999999")
                }
                topMargin: 0; bottomMargin: 0
            }

            Container {
                visible: rowRoot.recalled && !rowRoot.recalledHidden && !rowRoot.recalledIsPhoto
                topMargin: 0; bottomMargin: 0

                Label {
                    text: rowRoot.searchQuery.length > 0
                          ? "<html>" + rowRoot.ListItem.view.highlightMatchesProxy(rowRoot.recalledOriginal, rowRoot.searchQuery, rowRoot.isCurrentSearchMatch ? "#ff9800" : "#ffeb3b") + "</html>"
                          : rowRoot.recalledOriginal
                    textStyle {
                        base:  SystemDefaults.TextStyles.BodyText
                        fontWeight: FontWeight.W300
                        fontSize: FontSize.Medium
                        color: rowRoot.isDark ? Color.create("#ffd3d3d3") : Color.create("#ff262626")
                    }
                    multiline: true
                    topMargin: 0; bottomMargin: 0
                }
                Label {
                    text: qsTr("(This message was recalled)")
                    textStyle {
                        base:       SystemDefaults.TextStyles.SmallText
                        fontStyle:  FontStyle.Italic
                        color: rowRoot.isDark ? Color.create("#888888") : Color.create("#999999")
                    }
                    topMargin: 2; bottomMargin: 0
                }
            }

            Container {
                visible: rowRoot.recalled && !rowRoot.recalledHidden && rowRoot.recalledIsPhoto
                topMargin: 0; bottomMargin: 0

                ImageView {
                    visible: !!(ListItemData.localImage && ListItemData.localImage !== "")
                    horizontalAlignment: HorizontalAlignment.Left
                    preferredWidth:  (ListItemData.imgWidth  && ListItemData.imgWidth  > 0)
                                     ? Math.min(rowRoot.contentMaxW, ListItemData.imgWidth) : Math.min(rowRoot.contentMaxW, ui.du(30))
                    preferredHeight: (ListItemData.imgWidth  && ListItemData.imgWidth  > 0
                                      && ListItemData.imgHeight && ListItemData.imgHeight > 0)
                                     ? (Math.min(rowRoot.contentMaxW, ListItemData.imgWidth) * (ListItemData.imgHeight / ListItemData.imgWidth))
                                     : ui.du(30)
                    scalingMethod: ScalingMethod.AspectFit
                    imageSource: ListItemData.localImage
                }
                Label {
                    text: qsTr("(This message was recalled)")
                    textStyle {
                        base:       SystemDefaults.TextStyles.SmallText
                        fontStyle:  FontStyle.Italic
                        color: rowRoot.isDark ? Color.create("#888888") : Color.create("#999999")
                    }
                    topMargin: 2; bottomMargin: 0
                }
            }

            Container {
                visible: !rowRoot.recalled && rowRoot.hasQuote
                horizontalAlignment: HorizontalAlignment.Fill
                background: rowRoot.isDark
                    ? (rowRoot.mine ? Color.create("#3a3a3a") : Color.create("#1c3450"))
                    : (rowRoot.mine ? Color.create("#d9d9d9") : Color.create("#cfe3fa"))
                topPadding: 6; bottomPadding: 6; leftPadding: 8; rightPadding: 8
                bottomMargin: 4

                gestureHandlers: [
                    TapHandler {
                        onTapped: {
                            rowRoot.ListItem.view.jumpToMessageProxy(ListItemData.quoteMsgId || "");
                        }
                    }
                ]

                Label {
                    text: rowRoot.quoteSenderResolved
                    multiline: false
                    textStyle {
                        fontSize:   FontSize.XSmall
                        fontWeight: FontWeight.Bold
                        color: rowRoot.mine
                            ? (rowRoot.isDark ? Color.create("#cccccc") : Color.create("#444444"))
                            : (rowRoot.isDark ? Color.create("#8ec2ff") : Color.create("#0073BC"))
                    }
                    topMargin: 0; bottomMargin: 0
                }
                Label {
                    text: (ListItemData.quoteMsgType === 2 || ListItemData.quoteMsgType === "2")
                          ? "[Photo]" : (ListItemData.quoteContent || "")
                    multiline: false
                    textStyle {
                        fontSize: FontSize.XSmall
                        color: rowRoot.isDark ? Color.create("#bbbbbb") : Color.create("#555555")
                    }
                    topMargin: 0; bottomMargin: 0
                }
            }

            Label {
                visible: !rowRoot.recalled
                         && (ListItemData.msgType !== 2 && ListItemData.msgType !== "2")
                         && (ListItemData.msgType !== 3 && ListItemData.msgType !== "3")
                         && (ListItemData.msgType !== 4 && ListItemData.msgType !== "4")
                         && (ListItemData.msgType !== 5 && ListItemData.msgType !== "5")
                         && (ListItemData.msgType !== 6 && ListItemData.msgType !== "6")
                         && !(typeof ListItemData.content === "string"
                              && ListItemData.content.length > 1
                              && ListItemData.content.charAt(0) === "{"
                              && (ListItemData.content.indexOf("normalUrl") >= 0
                                  || ListItemData.content.indexOf("thumbUrl") >= 0
                                  || ListItemData.content.indexOf("thumb") >= 0
                                  || ListItemData.content.indexOf("href") >= 0))
                maxWidth: rowRoot.contentMaxW
                text: rowRoot.bubbleText(ListItemData.content, ListItemData.msgType,
                                          rowRoot.searchQuery, rowRoot.isCurrentSearchMatch)
                textStyle {
                    base:  SystemDefaults.TextStyles.BodyText
                    fontWeight: FontWeight.W300
                    fontSize: FontSize.Medium
                    color: rowRoot.isDark ? Color.create("#ffd3d3d3") : Color.create("#ff262626")
                }
                multiline: true
                topMargin: 0; bottomMargin: 0
            }

            BubblePhoto {}

            BubbleVideo {}

            BubbleLink {}

            BubbleSticker {}
        }
        }
    }
    }
    }

    BubbleCall {}

    // Reaction pills (kind === "message" only): one chip per distinct icon, "+N" for the count
    // (msgList.summarizePills()). 6 fixed slots, no Repeater in this QtQuick version.
    RowReactions {}

    }

}
