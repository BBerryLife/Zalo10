import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// BBM-style picture message, merged into the message bubble: optional caption, a dotted rule, then a small square
// thumbnail cell with the picture's name / size / dimensions beside it. A picture that is not square keeps its own
// proportions inside the cell and the rest of the cell shows a faded copy of it, so any aspect ratio fits the cell
// (a picture Zalo already squashed to a square simply fills it). Tapping the cell opens the preview sheet.
Container {
    id: photoBubble
    visible: !rowRoot.recalled
             && (ListItemData.msgType !== 3 && ListItemData.msgType !== "3")
             && (ListItemData.msgType !== 5 && ListItemData.msgType !== "5")
             && ((ListItemData.msgType === 2 || ListItemData.msgType === "2")
                 || (typeof ListItemData.content === "string"
                     && ListItemData.content.length > 1
                     && ListItemData.content.charAt(0) === "{"
                     && (ListItemData.content.indexOf("normalUrl") >= 0
                         || ListItemData.content.indexOf("thumbUrl") >= 0
                         || ListItemData.content.indexOf("thumb") >= 0
                         || ListItemData.content.indexOf("href") >= 0)))
    horizontalAlignment: HorizontalAlignment.Fill
    topMargin: 2; bottomMargin: 2

    // Plain functions with the content passed explicitly (no IIFE bindings), as in the other bubbles.
    function jsonString(content, key) {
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
        return c.substring(si, ei).replace(/\\"/g, '"').replace(/\\\\/g, "\\");
    }
    function jsonNumber(content, key) {
        var m = (content || "").match(new RegExp('"' + key + '"\\s*:\\s*(\\d+)'));
        return m ? parseInt(m[1], 10) : 0;
    }
    function fileExt(path) {
        var p = path || "";
        var dot = p.lastIndexOf(".");
        if (dot < 0 || p.length - dot > 6) return "";
        return p.substring(dot + 1).toUpperCase();
    }
    function formatSize(bytes) {
        if (!bytes || bytes <= 0) return "";
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1048576) return Math.round(bytes / 1024) + " KB";
        return (bytes / 1048576).toFixed(1) + " MB";
    }
    function sizeBytes(content, localImage) {
        var n = photoBubble.jsonNumber(content, "fileSize");
        if (n > 0) return n;
        if (!localImage || localImage === "") return 0;
        return rowRoot.ListItem.view.fileSizeProxy(localImage);
    }
    function infoLine(w, h, localImage) {
        var parts = [];
        if (w > 0 && h > 0) parts.push(w + " \u00d7 " + h);
        var ext = photoBubble.fileExt(localImage);
        if (ext.length > 0) parts.push(ext);
        return parts.join(" \u00b7 ");
    }

    property bool hasImage: !!(ListItemData.localImage && ListItemData.localImage !== "")
    property bool hasDims: !!(ListItemData.imgWidth  && ListItemData.imgWidth  > 0
                              && ListItemData.imgHeight && ListItemData.imgHeight > 0)
    property real aspect: hasDims ? (ListItemData.imgHeight / ListItemData.imgWidth) : 1
    // Only a picture that does not fill the square cell needs the faded copy behind it.
    property bool needBars: hasImage && hasDims && (aspect < 0.92 || aspect > 1.08)
    property string pName: photoBubble.jsonString(ListItemData.content, "fileName")
    property variant secondary: rowRoot.isDark ? Color.create("#ff9e9e9e") : Color.create("#ff555555")

    Label {
        id: photoCaptionLbl
        horizontalAlignment: HorizontalAlignment.Fill
        visible: rowRoot.hasCaption(ListItemData.content)
        text: rowRoot.extractCaption(ListItemData.content)
        textStyle {
            base:  SystemDefaults.TextStyles.BodyText
            fontWeight: FontWeight.W300
            fontSize: FontSize.Medium
            color: photoBubble.secondary
        }
        multiline: true
        topMargin: 0; bottomMargin: 4
    }

    ImageView {
        visible: photoCaptionLbl.visible && !rowRoot.compact
        imageSource: "asset:///images/ChatView/bubble/bbm/Dotted_grey.png"
        horizontalAlignment: HorizontalAlignment.Fill
        scalingMethod: ScalingMethod.Fill
        preferredHeight: 2
        bottomMargin: 8
    }

    Container {
        horizontalAlignment: HorizontalAlignment.Fill
        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

        Container {
            id: photoTile
            preferredWidth:  rowRoot.thumbSize
            minWidth:        rowRoot.thumbSize
            maxWidth:        rowRoot.thumbSize
            preferredHeight: rowRoot.thumbSize
            minHeight:       rowRoot.thumbSize
            maxHeight:       rowRoot.thumbSize
            layout: DockLayout {}
            background: photoBubble.hasImage ? Color.Transparent
                        : (rowRoot.isDark ? Color.create("#3a3a3a") : Color.create("#e0e0e0"))
            gestureHandlers: [
                TapHandler {
                    onTapped: {
                        if (photoBubble.hasImage)
                            rowRoot.ListItem.view.openPhotoProxy(ListItemData.msgId, ListItemData.localImage);
                        else
                            rowRoot.ListItem.view.retryPhoto(ListItemData.msgId, ListItemData.content);
                    }
                }
            ]

            ImageView {
                visible: photoBubble.needBars
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                scalingMethod: ScalingMethod.AspectFill
                opacity: 0.35
                imageSource: photoBubble.needBars ? ListItemData.localImage : ""
            }
            ImageView {
                visible: photoBubble.hasImage
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                scalingMethod: ScalingMethod.AspectFit
                imageSource: ListItemData.localImage || ""
            }
            Label {
                visible: !photoBubble.hasImage
                text: "..."
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment:   VerticalAlignment.Center
                textStyle {
                    fontSize: FontSize.Small
                    color: rowRoot.isDark ? Color.create("#888888") : Color.create("#808080")
                }
            }
        }

        Container {
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            horizontalAlignment: HorizontalAlignment.Fill
            leftPadding: 10

            Label {
                text: photoBubble.pName.length > 0 ? photoBubble.pName : qsTr("Photo")
                textFormat: TextFormat.Plain
                multiline: false
                horizontalAlignment: HorizontalAlignment.Fill
                textStyle { fontSize: FontSize.Small; color: photoBubble.secondary }
                topMargin: 0; bottomMargin: 0; leftMargin: 0
            }
            Label {
                text: photoBubble.infoLine(ListItemData.imgWidth, ListItemData.imgHeight, ListItemData.localImage)
                visible: text.length > 0
                horizontalAlignment: HorizontalAlignment.Fill
                textStyle { fontSize: FontSize.Small; color: photoBubble.secondary }
                topMargin: 0; bottomMargin: 0; leftMargin: 0
            }
            Label {
                text: photoBubble.formatSize(photoBubble.sizeBytes(ListItemData.content, ListItemData.localImage))
                visible: text.length > 0
                horizontalAlignment: HorizontalAlignment.Fill
                textStyle { fontSize: FontSize.Small; color: photoBubble.secondary }
                topMargin: 0; bottomMargin: 0; leftMargin: 0
            }
            Label {
                text: rowRoot.mine ? rowRoot.photoStatusText(true, ListItemData.msgId, rowRoot.sendFailed) : ""
                visible: text.length > 0
                horizontalAlignment: HorizontalAlignment.Fill
                textStyle { fontSize: FontSize.Small; fontStyle: FontStyle.Italic; color: photoBubble.secondary }
                topMargin: 2; bottomMargin: 0; leftMargin: 0
            }
        }
    }
}
