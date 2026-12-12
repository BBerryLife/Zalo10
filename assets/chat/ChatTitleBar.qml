import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

TitleBar {
    // Tapping the picture or the name opens the group info (groups) or the contact's profile (one-to-one).
    function titleBarTapped() {
        if (chatViewPage.isGroup) chatViewPage.groupInfoRequested = true;
        else chatViewPage.profileRequested = true;
    }

    scrollBehavior: TitleBarScrollBehavior.Sticky
    kind: TitleBarKind.FreeForm
    kindProperties: FreeFormTitleBarKindProperties {
        content: Container {
            background: Color.create("#2575fc")
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment:   VerticalAlignment.Fill
            layout: DockLayout {}

            Container {
                implicitLayoutAnimationsEnabled: false
                visible: !chatViewPage.searchVisible
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Fill
                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
                // The avatar's width is learned from the header height after the first layout pass (titleBarLUH); the
                // implicit layout animation turned that correction into a visible slide to the right once the chat had
                // loaded. Header geometry must settle without animating: every control of the header (also the picture
                // inside the block, which is resized with it) has the animation off, not only the containers.

                Container {
                    implicitLayoutAnimationsEnabled: false
                    id: avatarBlock
                    verticalAlignment: VerticalAlignment.Fill
                    layout: DockLayout {}
                    preferredWidth: titleBarLUH.layoutFrame.height > 0 ? titleBarLUH.layoutFrame.height : ui.du(7)
                    minWidth:       titleBarLUH.layoutFrame.height > 0 ? titleBarLUH.layoutFrame.height : ui.du(7)

                    ImageView {
                        implicitLayoutAnimationsEnabled: false
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment:   VerticalAlignment.Fill
                        scalingMethod: ScalingMethod.AspectFill
                        imageSource: chatViewPage.avatarUrl
                        visible: chatViewPage.avatarUrl.length > 0
                    }
                    Container {
                        implicitLayoutAnimationsEnabled: false
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment:   VerticalAlignment.Fill
                        background: Color.create("#1a5fc8")
                        layout: DockLayout {}
                        visible: chatViewPage.avatarUrl.length === 0
                        Label {
                            implicitLayoutAnimationsEnabled: false
                            text: chatViewPage.threadName.length > 0 ? chatViewPage.threadName.charAt(0).toUpperCase() : "?"
                            horizontalAlignment: HorizontalAlignment.Center
                            verticalAlignment:   VerticalAlignment.Center
                            textStyle { color: Color.White; fontSize: FontSize.XXLarge; fontWeight: FontWeight.Bold }
                        }
                    }
                    gestureHandlers: TapHandler { onTapped: titleBarTapped() }
                    attachedObjects: [ LayoutUpdateHandler { id: titleBarLUH } ]
                }

                Container {
                    implicitLayoutAnimationsEnabled: false
                    verticalAlignment: VerticalAlignment.Center
                    leftPadding: ui.du(1.5)
                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                    gestureHandlers: TapHandler { onTapped: titleBarTapped() }
                    Label {
                        implicitLayoutAnimationsEnabled: false
                        text: chatViewPage.threadName.length > 0 ? chatViewPage.threadName : "..."
                        textStyle { color: Color.White; base: SystemDefaults.TextStyles.TitleText; fontWeight: FontWeight.Bold }
                        topMargin: 0; bottomMargin: 0
                    }
                    Label {
                        implicitLayoutAnimationsEnabled: false
                        text: chatViewPage.isGroup ? qsTr("Group")
                              : (chatViewPage.presenceText.length > 0 ? chatViewPage.presenceText : "Zalo Contact")
                        textStyle { color: chatViewPage.presenceOnline ? Color.create("#7dff9b") : Color.create("#b3d4ff"); fontSize: FontSize.XSmall }
                        topMargin: ui.du(0.2); bottomMargin: 0
                    }
                }

                ImageButton {
                    implicitLayoutAnimationsEnabled: false
                    visible: !chatViewPage.isGroup
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth: ui.du(8); preferredHeight: ui.du(8)
                    defaultImageSource: "asset:///images/ChatView/ic_bbm_voice_answer.png"
                    pressedImageSource: "asset:///images/ChatView/ic_bbm_voice_answer.png"
                    rightMargin: ui.du(0.8)
                    onClicked: { if (!voice.active) voice.dial(chatViewPage.threadId, chatViewPage.threadName) }
                }
                // Shown in groups too (the voice icon isn't); group calls aren't supported yet.
                ImageButton {
                    implicitLayoutAnimationsEnabled: false
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth: ui.du(8); preferredHeight: ui.du(8)
                    defaultImageSource: "asset:///images/ChatView/ic_bbm_video_answer.png"
                    pressedImageSource: "asset:///images/ChatView/ic_bbm_video_answer.png"
                    onClicked: {
                        if (chatViewPage.isGroup) {
                            videoCallUnavailableToast.body = qsTr("Video calls are not available in groups yet");
                            videoCallUnavailableToast.show();
                        } else if (!voice.active) {
                            voice.dialVideo(chatViewPage.threadId, chatViewPage.threadName);
                        }
                    }
                }
                ImageButton {
                    implicitLayoutAnimationsEnabled: false
                    visible: chatViewPage.slimChat
                    verticalAlignment: VerticalAlignment.Center
                    preferredWidth: ui.du(7); preferredHeight: ui.du(7)
                    leftMargin: ui.du(1.5)
                    defaultImageSource: "asset:///images/ChatView/ic_menu_white.png"
                    pressedImageSource: "asset:///images/ChatView/ic_menu_white.png"
                    onClicked: { chatViewPage.openSlimMenu(); }
                }
                Container {
                    implicitLayoutAnimationsEnabled: false
                    preferredWidth: ui.du(1.0)
                }
            }

            Container {
                implicitLayoutAnimationsEnabled: false
                visible: chatViewPage.searchVisible
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment:   VerticalAlignment.Center
                leftPadding: ui.du(1.5)
                rightPadding: ui.du(1.5)
                layout: StackLayout { orientation: LayoutOrientation.LeftToRight }

                TextField {
                    implicitLayoutAnimationsEnabled: false
                    id: chatSearchField
                    hintText: qsTr("Search in this chat...")
                    verticalAlignment: VerticalAlignment.Center
                    textStyle { color: Color.create("#FFFFFF") }
                    layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                    onTextChanging: {
                        chatViewPage.searchText = text;
                        chatViewPage.updateSearchMatches(true);
                    }
                    onCreationCompleted: {
                        inputMode.type = TextInputFlag.AutoCapitalizationOff | TextInputFlag.AutoCorrectionOff | TextInputFlag.SpellCheckOff | TextInputFlag.PredictionOff;
                    }
                }
                Label {
                    implicitLayoutAnimationsEnabled: false
                    text: chatViewPage.searchMatches.length > 0
                          ? (chatViewPage.searchMatchPos + 1) + "/" + chatViewPage.searchMatches.length
                          : (chatViewPage.searchText.length > 0 ? "0/0" : "")
                    verticalAlignment: VerticalAlignment.Center
                    rightMargin: ui.du(0.8)
                    textStyle { color: Color.create("#cfe2ff"); fontSize: FontSize.Small }
                }
                Button {
                    implicitLayoutAnimationsEnabled: false
                    text: "\u25B2"
                    preferredWidth: ui.du(7)
                    verticalAlignment: VerticalAlignment.Center
                    enabled: chatViewPage.searchMatches.length > 0
                    onClicked: chatViewPage.gotoSearchMatch(-1)
                }
                Button {
                    implicitLayoutAnimationsEnabled: false
                    text: "\u25BC"
                    preferredWidth: ui.du(7)
                    verticalAlignment: VerticalAlignment.Center
                    rightMargin: ui.du(0.8)
                    enabled: chatViewPage.searchMatches.length > 0
                    onClicked: chatViewPage.gotoSearchMatch(1)
                }
                Button {
                    implicitLayoutAnimationsEnabled: false
                    text: qsTr("Cancel")
                    preferredWidth: ui.du(12)
                    verticalAlignment: VerticalAlignment.Center
                    onClicked: {
                        chatSearchField.text = "";
                        chatViewPage.searchText = "";
                        chatViewPage.searchVisible = false;
                        chatViewPage.searchMatches = [];
                        chatViewPage.searchMatchPos = -1;
                    }
                }
            }
        }
    }
}
