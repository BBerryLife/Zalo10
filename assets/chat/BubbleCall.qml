import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// BBM call event: no bubble. A full-width row with the call icon, the event text and the time, then a divider (as in
// BBM's BBMCallEventMessage). Sits next to the message container in ChatBubbleItem, which hides the bubble for calls.
Container {
    id: callBubble
    visible: rowRoot.isCall
    horizontalAlignment: HorizontalAlignment.Fill
    layout: StackLayout { orientation: LayoutOrientation.TopToBottom }

    function extractJsonStringField(content, key) {
        var c = content || "";
        if (c.length === 0 || c.charCodeAt(0) !== 123) return "";
        var k = '"' + key + '":"';
        var si = c.indexOf(k);
        if (si < 0) return "";
        si += k.length;
        var ei = si;
        while (ei < c.length) {
            var code = c.charCodeAt(ei);
            if (code === 92) { ei += 2; continue; }
            if (code === 34) break;
            ei++;
        }
        return c.substring(si, ei);
    }
    function extractJsonIntField(content, key) {
        var c = content || "";
        var k = '"' + key + '":';
        var si = c.indexOf(k);
        if (si < 0) return 0;
        si += k.length;
        var ei = si;
        while (ei < c.length && c.charAt(ei) >= '0' && c.charAt(ei) <= '9') ei++;
        var n = c.substring(si, ei);
        return n.length > 0 ? parseInt(n, 10) : 0;
    }
    property string cResult:   callBubble.extractJsonStringField(ListItemData.content, "callResult") || "ended"
    property string cKind:     callBubble.extractJsonStringField(ListItemData.content, "callKind") || "voice"
    property int    cDuration: callBubble.extractJsonIntField(ListItemData.content, "duration")
    property bool   cMissed:   callBubble.cResult === "missed"
    property bool   cVideo:    callBubble.cKind === "video"

    // BBM icons: missed = red, otherwise incoming/outgoing. An outgoing call nobody answered ("Canceled ...") keeps the
    // outgoing icon.
    function iconForCall(missed, mine, video) {
        var kind = video ? "video" : "voice";
        var dir  = (missed && !mine) ? "missed" : (mine ? "outgoing" : "incoming");
        return "asset:///images/ChatView/bubble/video_voice/ca_" + kind + "_chat_" + dir + ".png";
    }
    function pad2(n) { return n < 10 ? ("0" + n) : ("" + n); }
    // hh:mm:ss, as BBM prints "Duration:00:00:14".
    function formatDuration(sec) {
        var s = sec || 0;
        return callBubble.pad2(Math.floor(s / 3600)) + ":" + callBubble.pad2(Math.floor((s % 3600) / 60)) + ":" + callBubble.pad2(s % 60);
    }
    // The same sentences BBM uses.
    function titleForCall(missed, mine, video, dur, name) {
        if (missed) {
            if (mine) return video ? qsTr("Canceled video chat.") : qsTr("Canceled voice chat.");
            return (video ? qsTr("Missed a video chat with %1.") : qsTr("Missed a voice chat with %1.")).replace("%1", name);
        }
        return (video ? qsTr("Video chat ended. Duration:%1.") : qsTr("Voice chat ended. Duration:%1.")).replace("%1", callBubble.formatDuration(dur));
    }
    function timeOnly(ts) {
        if (!ts) return "";
        var n = ts * 1;
        if (n > 0 && n < 1e12) n *= 1000;
        var d = new Date(n);
        var h = d.getHours();
        var m = d.getMinutes();
        var h12 = h % 12; if (h12 === 0) h12 = 12;
        return h12 + ":" + (m < 10 ? "0" : "") + m + " " + (h >= 12 ? "PM" : "AM");
    }
    property string cIconSource: callBubble.iconForCall(callBubble.cMissed, rowRoot.mine, callBubble.cVideo)
    property string cTitle:      callBubble.titleForCall(callBubble.cMissed, rowRoot.mine, callBubble.cVideo,
                                                         callBubble.cDuration, rowRoot.otherDisplayName)

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
        topPadding: 10; bottomPadding: 10
        leftPadding: 20; rightPadding: 20

        ImageView {
            imageSource: callBubble.cIconSource
            scalingMethod: ScalingMethod.AspectFit
            verticalAlignment: VerticalAlignment.Center
            preferredWidth: rowRoot.callIconSize; preferredHeight: rowRoot.callIconSize
            minWidth: rowRoot.callIconSize
        }

        Container {
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            verticalAlignment: VerticalAlignment.Center
            horizontalAlignment: HorizontalAlignment.Fill
            leftPadding: 20
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

            Label {
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                text: callBubble.cTitle
                multiline: true
                textStyle {
                    fontSize: FontSize.Small
                    color: rowRoot.isDark ? Color.create("#ffd3d3d3") : Color.create("#ff323232")
                }
                topMargin: 0; bottomMargin: 0; leftMargin: 0
            }
            Label {
                text: callBubble.timeOnly(ListItemData.ts)
                textStyle {
                    fontSize: FontSize.XSmall
                    color: rowRoot.isDark ? Color.create("#ffd3d3d3") : Color.create("#ff323232")
                }
                topMargin: 0; bottomMargin: 0; rightMargin: 0
            }
        }
    }

    Divider { topMargin: 0; bottomMargin: 0 }
}
