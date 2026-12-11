import bb.cascades 1.4

Page {
    id: page
    property variant sheet
    titleBar: SettingsTitleBar { heading: qsTr("Appearance") }

    ScrollView {
        Container {
            horizontalAlignment: HorizontalAlignment.Fill
            SettingsToggleRow {
                id: darkRow
                title: qsTr("Dark Theme")
                description: qsTr("Enabling dark mode at night reduces eye strain and saves battery on OLED displays.")
                onUserToggled: { app.setDarkTheme(value); }
            }
            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(2); leftPadding: ui.du(2); rightPadding: ui.du(2)
                DropDown {
                    id: groupsViewDrop
                    title: qsTr("Groups View")
                    property bool ready: false
                    Option { text: qsTr("Grid"); value: "grid" }
                    Option { text: qsTr("List"); value: "list" }
                    onSelectedOptionChanged: {
                        if (ready && selectedOption) app.setViewMode("groups", selectedOption.value);
                    }
                }
            }
            Container {
                horizontalAlignment: HorizontalAlignment.Fill
                topPadding: ui.du(2); leftPadding: ui.du(2); rightPadding: ui.du(2)
                DropDown {
                    id: gridDrop
                    title: qsTr("Grid Layout")
                    property bool ready: false
                    Option { text: qsTr("4 tiles per row"); value: 4 }
                    Option { text: qsTr("3 tiles per row"); value: 3 }
                    Option { text: qsTr("2 wide tiles per row"); value: 2 }
                    onSelectedOptionChanged: {
                        if (ready && selectedOption) app.setGridColumns(selectedOption.value);
                    }
                }
                Label {
                    text: qsTr("How many tiles the Contacts and Groups tabs show per row in grid view.")
                    multiline: true
                    textStyle { base: SystemDefaults.TextStyles.SmallText; color: Color.Gray }
                }
            }
        }
    }

    onCreationCompleted: {
        darkRow.checked = app.getDarkTheme();
        var cols = app.getGridColumns();
        for (var i = 0; i < gridDrop.count(); i++) {
            if (gridDrop.at(i).value === cols) { gridDrop.selectedIndex = i; break; }
        }
        gridDrop.ready = true;
        var gv = app.getViewMode("groups");
        for (var g = 0; g < groupsViewDrop.count(); g++) {
            if (groupsViewDrop.at(g).value === gv) { groupsViewDrop.selectedIndex = g; break; }
        }
        groupsViewDrop.ready = true;
    }
}
