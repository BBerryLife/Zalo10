import bb.cascades 1.4
import QtQuick 1.0
import "settings"

// Settings, laid out like CrackBerry's: a list of categories (icon, title, one line), each opening a page with its
// own options inside the sheet's navigation pane. About stays where it was (the Info entry), not in here.
Sheet {
    id: settingsSheetRoot

    // Opens a category page (one fresh page per visit, so its switches always show the stored values).
    function openCategory(def) {
        var p = def.createObject();
        if (!p) return;
        p.sheet = settingsSheetRoot;
        settingsNav.push(p);
    }

    // Shortcut from the Chats / Groups tab overflow: open Data & Backup and ask to start phone sync.
    function openPhoneSync() {
        while (settingsNav.count() > 1) settingsNav.pop();
        var p = dataDef.createObject();
        if (!p) return;
        p.sheet = settingsSheetRoot;
        settingsNav.push(p);
        settingsSheetRoot.open();
        p.askPhoneSync();
    }

    // Sub-pages of a category (phone-sync matching).
    function pushPage(p) {
        p.sheet = settingsSheetRoot;
        settingsNav.push(p);
    }
    function popPage() {
        if (settingsNav.count() > 1) settingsNav.pop();
    }

    NavigationPane {
        id: settingsNav

        Page {
            id: settingsPage
            titleBar: SettingsTitleBar {
                heading: qsTr("Settings")
                closable: true
                onCloseRequested: { settingsSheetRoot.close(); }
            }

            ScrollView {
                scrollViewProperties.scrollMode: ScrollMode.Vertical
                horizontalAlignment: HorizontalAlignment.Fill
                verticalAlignment: VerticalAlignment.Fill

                Container {
                    horizontalAlignment: HorizontalAlignment.Fill

                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ic_sb_settings_active.png"
                        title: qsTr("General")
                        description: qsTr("Language and chat options")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(generalDef); } }
                    }
                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ic_picture.png"
                        title: qsTr("Appearance")
                        description: qsTr("Theme and display")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(appearanceDef); } }
                    }
                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ca_notification.png"
                        title: qsTr("Notifications")
                        description: qsTr("Feeds notifications in BlackBerry Hub")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(notificationsDef); } }
                    }
                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ca_data_management.png"
                        title: qsTr("Data & Backup")
                        description: qsTr("Export, import and sync messages")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(dataDef); } }
                    }
                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ca_storage_access.png"
                        title: qsTr("Cache Control")
                        description: qsTr("Cached photos and local message history")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(cacheDef); } }
                    }
                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ca_softwarelogtool.png"
                        title: qsTr("Support")
                        description: qsTr("Export the log file")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(supportDef); } }
                    }
                    StandardListItem {
                        imageSource: "asset:///images/SettingsSheet/ca_accounts.png"
                        title: qsTr("Account")
                        description: qsTr("Log out")
                        gestureHandlers: TapHandler { onTapped: { settingsSheetRoot.openCategory(accountDef); } }
                    }
                }
            }

            attachedObjects: [
                ComponentDefinition { id: generalDef;       source: "asset:///settings/GeneralPage.qml" },
                ComponentDefinition { id: appearanceDef;    source: "asset:///settings/AppearancePage.qml" },
                ComponentDefinition { id: notificationsDef; source: "asset:///settings/NotificationsPage.qml" },
                ComponentDefinition { id: dataDef;          source: "asset:///settings/DataPage.qml" },
                ComponentDefinition { id: cacheDef;         source: "asset:///settings/CachePage.qml" },
                ComponentDefinition { id: supportDef;       source: "asset:///settings/SupportPage.qml" },
                ComponentDefinition { id: accountDef;       source: "asset:///settings/AccountPage.qml" }
            ]
        }
    }
}
