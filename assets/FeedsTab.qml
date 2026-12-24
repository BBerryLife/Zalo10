import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0
import "lists"

// Feeds tab, laid out like the BBM "Ribbons" screen. Zalo has no timeline API, so the feed shows
// what Zalo10 notices itself: contacts changing their profile picture, cover photo, bio or
// birthday (ZaloService compares each profile with the snapshot it stored earlier, see
// ZaloService_Contacts_Feeds.cpp). Events arrive as { id, uid, name, kind, oldValue, newValue,
// ts, seen, avatar } with kind = avatar | cover | bio | dob.
NavigationPane {
    id: feedsNav
    signal myProfileRequested()
    // Swipe back (the system peek / pop) only for a chat in slim view, which has no Back button.
    peekEnabled: feedsNav.top ? feedsNav.top.slimChat === true : false

    property string selfName: ""
    property string selfAvatar: ""
    property bool feedsOn: app.getFlag("feedsEnabled", true)
    property bool hintOn: !app.getFlag("feedsHintShown", false)   // new key, so updated installs see it too
    property int filterIndex: 0              // 0 = All, 1 = Info (bio, birthday), 2 = Photos
    property variant allPosts: []
    // Downloaded pictures: "p:<eventId>" (photo of a picture/cover event) and "a:<uid>" (the contact's avatar).
    // Kept outside allPosts because a `variant` property returns a copy of its array, so a path written into
    // allPosts[i] would be lost.
    property variant picMap: ({})

    function pad(n) { return n < 10 ? "0" + n : "" + n; }

    function formatTime(ts) {
        var t = Number(ts);
        if (!t) return "";
        var d = new Date(t);
        var diff = new Date().getTime() - t;
        if (diff < 60000) return "Just now";
        if (diff < 3600000) return Math.floor(diff / 60000) + " min ago";
        var hm = pad(d.getHours()) + ":" + pad(d.getMinutes());
        var now = new Date();
        if (now.getFullYear() === d.getFullYear() && now.getMonth() === d.getMonth()
                && now.getDate() === d.getDate()) return hm;
        if (diff < 6 * 86400000) {
            var days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
            return days[d.getDay()] + " " + hm;
        }
        return pad(d.getDate()) + "/" + pad(d.getMonth() + 1) + "/" + d.getFullYear();
    }

    function kindLabel(kind) {
        if (kind === "avatar") return "Changed profile picture";
        if (kind === "cover")  return "Changed cover photo";
        if (kind === "bio")    return "Updated bio";
        if (kind === "dob")    return "Updated birthday";
        return "Updated profile";
    }

    function eventText(ev) {
        if (ev.kind === "bio") return ev.newValue.length > 0 ? ev.newValue : "(bio removed)";
        if (ev.kind === "dob") {
            return ev.oldValue.length > 0
                ? "Birthday: " + ev.oldValue + " \u2192 " + ev.newValue
                : "Birthday: " + ev.newValue;
        }
        return "";
    }

    function loadEvents() {
        var evs = zService.getFeedEvents(200);
        var posts = [];
        for (var i = 0; i < evs.length; i++) {
            var ev = evs[i];
            var isPhoto = (ev.kind === "avatar" || ev.kind === "cover");
            posts.push({
                id: ev.id, uid: ev.uid, name: ev.name,
                kind: ev.kind, kindText: kindLabel(ev.kind),
                time: formatTime(ev.ts), text: eventText(ev),
                photoUrl: isPhoto ? ev.newValue : "", avatarUrl: ev.avatar,
                localAvatar: "", localPhoto: "", hasPhoto: false
            });
        }
        feedsNav.allPosts = posts;
        feedsNav.applyFilter();
        // Pictures last: cached ones answer at once through onAvatarReady and fill the rows.
        var asked = {};
        for (var j = 0; j < posts.length; j++) {
            var p = posts[j];
            // Own cache keys ("feedava_"/"feedimg_"): the chat lists use the friend list's link for the
            // same contact, and two different links under one key would keep overwriting each other.
            if (p.avatarUrl && p.avatarUrl.length > 0 && !asked[p.uid]) {
                asked[p.uid] = true;
                zService.downloadAvatar("feedava_" + p.uid, p.avatarUrl);
            }
            if (p.photoUrl.length > 0) zService.downloadAvatar("feedimg_" + p.id, p.photoUrl);
        }
    }

    // Fills a row's picture fields from picMap. Returns true when something changed.
    function decorate(p) {
        var photo = feedsNav.picMap["p:" + p.id] || "";
        var ava   = feedsNav.picMap["a:" + p.uid] || "";
        var nAvatar = (p.kind === "avatar") ? photo : ava;
        var changed = (p.localPhoto !== photo) || (p.localAvatar !== nAvatar) || (p.hasPhoto !== (photo.length > 0));
        p.localPhoto  = photo;
        p.hasPhoto    = photo.length > 0;
        p.localAvatar = nAvatar;
        return changed;
    }

    function applyFilter() {
        feedModel.clear();
        var list = feedsNav.allPosts;
        for (var i = 0; i < list.length; i++) {
            var p = list[i];
            var isPhoto = (p.kind === "avatar" || p.kind === "cover");
            if (feedsNav.filterIndex === 0
                    || (feedsNav.filterIndex === 1 && !isPhoto)
                    || (feedsNav.filterIndex === 2 && isPhoto)) {
                var row = {};
                for (var k in p) row[k] = p[k];
                feedsNav.decorate(row);
                feedModel.append(row);
            }
        }
        feedEmpty.visible = feedsNav.feedsOn && (feedModel.size() === 0);
    }

    // Pictures arrive under "feedimg_<eventId>" (the photo of a picture/cover event) or
    // "feedava_<uid>" (the contact's avatar in the row). A profile-picture event shows its photo
    // as the row avatar too.
    function applyPicture(id, path) {
        var isPhoto = (id.indexOf("feedimg_") === 0);
        var isAva = (id.indexOf("feedava_") === 0);
        if (!isPhoto && !isAva) return;
        var mapKey = (isPhoto ? "p:" : "a:") + id.substring(8);
        if (feedsNav.picMap[mapKey] === path) return;
        var m = {};
        for (var k in feedsNav.picMap) m[k] = feedsNav.picMap[k];
        m[mapKey] = path;
        feedsNav.picMap = m;
        for (var i = 0; i < feedModel.size(); i++) {
            var item = feedModel.value(i);
            if (feedsNav.decorate(item)) feedModel.replace(i, item);
        }
    }

    onCreationCompleted: {
        if (feedsNav.feedsOn) { zService.startFeedsWatch(); loadEvents(); }
        else feedEmpty.visible = false;
    }

    Page {
        shortcuts: [
            Shortcut {
                key: "t"
                onTriggered: { feedList.scrollToPosition(ScrollPosition.Beginning, ScrollAnimation.Default); }
            },
            Shortcut {
                key: "b"
                onTriggered: { feedList.scrollToPosition(ScrollPosition.End, ScrollAnimation.Default); }
            }
        ]

        actions: [
            DeleteActionItem {
                title: qsTr("Clear Feeds")
                ActionBar.placement: ActionBarPlacement.InOverflow
                onTriggered: { clearFeedsDialog.show(); }
            }
        ]
        titleBar: ProfileTitleBar {
            selfName:   feedsNav.selfName
            selfAvatar: feedsNav.selfAvatar
            profileHandled: true
            onProfileClicked: feedsNav.myProfileRequested()
        }

        content: Container {
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill

            FocusSink {}

            // All / Info / Photos
            Container {
                visible: feedsNav.feedsOn
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(1.0); bottomPadding: ui.du(1.0)
                leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)
                SegmentedControl {
                    horizontalAlignment: HorizontalAlignment.Fill
                    options: [
                        Option { text: qsTr("All") },
                        Option { text: qsTr("Info") },
                        Option { text: qsTr("Photos") }
                    ]
                    onSelectedIndexChanged: {
                        feedsNav.filterIndex = selectedIndex;
                        feedsNav.applyFilter();
                    }
                }
            }

            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                layout: DockLayout {}
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }

                Container {
                    visible: !feedsNav.feedsOn
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment: VerticalAlignment.Center
                    leftPadding: ui.du(5); rightPadding: ui.du(5); bottomPadding: ui.du(14)
                    Label {
                        text: qsTr("Feeds is disabled")
                        horizontalAlignment: HorizontalAlignment.Center
                        textStyle.base: SystemDefaults.TextStyles.BigText
                    }
                    Label {
                        text: qsTr("Turn it back on in Settings > General.")
                        multiline: true
                        horizontalAlignment: HorizontalAlignment.Center
                        textStyle.textAlign: TextAlign.Center
                        textStyle.color: Color.create("#7a7a7a")
                    }
                }

                ListView {
                    id: feedList
                    scrollRole: ScrollRole.Main
                    visible: feedsNav.feedsOn
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment:   VerticalAlignment.Fill
                    dataModel: feedModel
                    // Read by the row delegates through ListItem.view (they cannot see outer ids).
                    property bool isDark: app.getDarkTheme()

                    function itemType(data, indexPath) { return "post"; }

                    listItemComponents: [
                        ListItemComponent {
                            type: "post"
                            CustomListItem {
                                id: feedRow
                                // The thin system divider is replaced by a band as thick as the gap
                                // between tiles in the Contacts grid (2 du), drawn at the end of the row.
                                dividerVisible: false
                                Container {
                                    horizontalAlignment: HorizontalAlignment.Fill
                                    layout: StackLayout { orientation: LayoutOrientation.TopToBottom }
                                Container {
                                    horizontalAlignment: HorizontalAlignment.Fill
                                    topPadding: ui.du(1.5); bottomPadding: ui.du(1.5)
                                    leftPadding: ui.du(1.5); rightPadding: ui.du(1.5)

                                    Container {
                                        horizontalAlignment: HorizontalAlignment.Fill
                                        layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                                        ImageView {
                                            preferredWidth:  ui.du(9.0)
                                            preferredHeight: ui.du(9.0)
                                            minWidth:        ui.du(9.0)
                                            verticalAlignment: VerticalAlignment.Top
                                            scalingMethod: ScalingMethod.AspectFill
                                            imageSource: ListItemData.localAvatar ? ListItemData.localAvatar : "asset:///images/ChatsTab/default_avt.png"
                                        }

                                        Container {
                                            leftMargin: ui.du(1.5)
                                            verticalAlignment: VerticalAlignment.Center
                                            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                                            Label {
                                                text: ListItemData.name ? ListItemData.name : ""
                                                textStyle.fontWeight: FontWeight.Bold
                                                bottomMargin: 0
                                            }
                                            Label {
                                                text: ListItemData.kindText ? ListItemData.kindText : ""
                                                textStyle.base: SystemDefaults.TextStyles.SmallText
                                                textStyle.color: Color.create("#7a7a7a")
                                                topMargin: 0
                                            }
                                        }

                                        Label {
                                            text: ListItemData.time ? ListItemData.time : ""
                                            verticalAlignment: VerticalAlignment.Top
                                            textStyle.base: SystemDefaults.TextStyles.SmallText
                                            textStyle.color: Color.create("#7a7a7a")
                                        }
                                    }

                                    Label {
                                        text: ListItemData.text ? ListItemData.text : ""
                                        visible: text.length > 0
                                        multiline: true
                                        topMargin: ui.du(1.0)
                                    }

                                    ImageView {
                                        visible: ListItemData.hasPhoto === true
                                        horizontalAlignment: HorizontalAlignment.Left
                                        preferredWidth:  ui.du(24)
                                        preferredHeight: ui.du(24)
                                        topMargin: ui.du(1.0)
                                        scalingMethod: ScalingMethod.AspectFill
                                        imageSource: ListItemData.localPhoto ? ListItemData.localPhoto : ""
                                    }
                                }
                                    Container {
                                        horizontalAlignment: HorizontalAlignment.Fill
                                        preferredHeight: ui.du(2.0)
                                        background: feedRow.ListItem.view.isDark ? Color.create("#1a1a1a") : Color.create("#dcdcdc")
                                    }
                                }
                            }
                        }
                    ]
                }

                Container {
                    id: feedEmpty
                    visible: true
                    horizontalAlignment: HorizontalAlignment.Fill
                    verticalAlignment:   VerticalAlignment.Center
                    // Side padding gives the grey text room on both sides; the bottom padding lifts
                    // both lines a little above the centre.
                    leftPadding: ui.du(5); rightPadding: ui.du(5)
                    bottomPadding: ui.du(14)
                    Label {
                        text: qsTr("No updates yet")
                        horizontalAlignment: HorizontalAlignment.Center
                        textStyle.base: SystemDefaults.TextStyles.BigText
                    }
                    Label {
                        text: qsTr("Changes to your contacts' profile pictures, covers, bios and birthdays show up here.")
                        multiline: true
                        horizontalAlignment: HorizontalAlignment.Center
                        textStyle.textAlign: TextAlign.Center
                        textStyle.color: Color.create("#7a7a7a")
                    }
                }

                HintOverlay {
                    visible: feedsNav.feedsOn && feedsNav.hintOn
                    texts: [ qsTr("You can turn Feeds off in Settings > General.") ]
                    onFinished: { feedsNav.hintOn = false; app.setFlag("feedsHintShown", true); }
                }
            }
        }

        attachedObjects: [
            ArrayDataModel { id: feedModel },
            ConfirmDialog {
                id: clearFeedsDialog
                title: qsTr("Clear Feeds")
                body: qsTr("Remove all feed updates?")
                confirmLabel: qsTr("Clear")
                onConfirmed: { zService.clearFeedEvents(); }
            },
            Connections {
                target: app
                onDarkThemeChanged: { feedList.isDark = dark; }
                onFlagChanged: {
                    if (key !== "feedsEnabled") return;
                    feedsNav.feedsOn = value;
                    if (value) feedsNav.loadEvents(); else feedEmpty.visible = false;
                }
            },
            Connections {
                target: zService
                onFeedEventsChanged: { if (feedsNav.feedsOn) feedsNav.loadEvents(); }
                onAvatarReady: { feedsNav.applyPicture(threadId, localPath); }
            }
        ]
    }
}
