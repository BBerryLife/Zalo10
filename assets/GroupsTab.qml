import bb.cascades 1.4
import "lists"

// Groups tab, parked for now: no group list is fetched and nothing is built. Group conversations live in the
// Chats tab (a group is listed there once it has a message; Chats > pull down > Groups filters them).
// GroupsLogic.qml, lists/GroupsListItem.qml, lists/GroupsServiceConnections.qml and lists/GroupsTitleBar.qml are
// the previous implementation, kept as a base for the new tab and not loaded by anything at the moment.
NavigationPane {
    id: groupsNav
    signal myProfileRequested()
    signal phoneSyncRequested()
    peekEnabled: false

    property string selfName: ""
    property string selfAvatar: ""

    Page {
        id: groupsPage

        titleBar: ProfileTitleBar {
            selfName:   groupsNav.selfName
            selfAvatar: groupsNav.selfAvatar
            profileHandled: true
            onProfileClicked: groupsNav.myProfileRequested()
        }

        content: Container {
            layout: DockLayout {}
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill

            Label {
                text: qsTr("We're building a better Groups tab.")
                multiline: true
                horizontalAlignment: HorizontalAlignment.Center
                verticalAlignment: VerticalAlignment.Center
                textStyle.textAlign: TextAlign.Center
                textStyle.base: SystemDefaults.TextStyles.TitleText
                leftMargin: ui.du(5); rightMargin: ui.du(5)
            }
        }
    }
}
