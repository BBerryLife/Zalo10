import bb.cascades 1.4
import QtQuick 1.0
import "sticker"
import "emoji/EmojiData.js" as EmojiData

Container {
    id: emojiPanel
    background: isDark ? Color.create("#1f1f1f") : Color.create("#e8e8e8")

    signal emojiPicked(string charStr)
    signal stickerPicked(string path)
    signal stickerShopRequested()
    signal stickerSettingsRequested()
    signal zaloStickerPicked(int stickerId, int cateId, int type)

    property real   pageWidth:       0
    property bool   isDark:       false
    // "" = emoji keyboard, otherwise the id of the sticker pack on show.
    property string  activePackId: ""
    property variant packs:        []

    // Showing/hiding the emoji section and the sticker grid only toggles `visible`: Cascades'
    // built-in implicit animations do the sliding/fading, nothing is animated by hand here.
    function showEmoji() { emojiPanel.activePackId = ""; }
    function showPack(id) {
        emojiPanel.activePackId = id;
        stickerGrid.load(id);
    }
    function reloadPacks() {
        var list = stickerManager.enabledPacks();
        emojiPanel.packs = list;
        if (emojiPanel.activePackId === "" || emojiPanel.activePackId === "__zalo__") return;
        for (var i = 0; i < list.length; i++) {
            if (list[i].id === emojiPanel.activePackId) { stickerGrid.load(emojiPanel.activePackId); return; }
        }
        emojiPanel.showEmoji();   // the pack was disabled or removed
    }
    // BBM emoticons only, or with the Android 4.3 emoji too (Settings > General > More Emoji).
    property bool explorer: false
    property int  probePreset: 0
    property int  probeChunk: 0
    property int  probeSize: 63
    function rebuildEmoji() {
        emojiModel.clear();
        if (emojiPanel.explorer) emojiModel.append(EmojiData.probe(probePreset, probeChunk, probeSize));
        else emojiModel.append(EmojiData.all(app.getMoreEmoji()));
    }
    // Emoji Explorer navigation: presets (ranges) and chunks inside a range.
    function probeMove(dPreset, dChunk) {
        var n = EmojiData.probePresets.length;
        if (dPreset !== 0) {
            probePreset = (probePreset + dPreset + n) % n;
            probeChunk = 0;
        } else {
            var c = EmojiData.probeChunks(probePreset, probeSize);
            probeChunk = Math.max(0, Math.min(c - 1, probeChunk + dChunk));
        }
        rebuildEmoji();
    }
    onCreationCompleted: { reloadPacks(); explorer = app.getEmojiExplorer(); rebuildEmoji(); }

    attachedObjects: [
        Connections {
            target: stickerManager
            onInstalledChanged: { emojiPanel.reloadPacks(); }
        },
        Connections {
            target: app
            onMoreEmojiChanged: { emojiPanel.rebuildEmoji(); }
            onEmojiExplorerChanged: { emojiPanel.explorer = on; emojiPanel.rebuildEmoji(); }
        },
        LayoutUpdateHandler {
            id: panelLUH
            onLayoutFrameChanged: {
                if (layoutFrame.width > 0)
                    pageWidth = layoutFrame.width;
            }
        }
    ]

    StickerBar {
        id: stickerBar
        isDark: emojiPanel.isDark
        activePackId: emojiPanel.activePackId
        packs: emojiPanel.packs
        onEmojiTapped: { emojiPanel.showEmoji(); }
        onPackTapped: { emojiPanel.showPack(packId); }
        onZaloTapped: { emojiPanel.activePackId = "__zalo__"; zaloPanel.activate(); }
        onShopTapped: { emojiPanel.stickerShopRequested(); }
        onSettingsTapped: { emojiPanel.stickerSettingsRequested(); }
    }

    // The system emoji, one scrolling grid (as BBM's picker): the glyphs come from the OS emoji font.
    Container {
        id: emojiSection
        visible: emojiPanel.activePackId === ""
        horizontalAlignment: HorizontalAlignment.Fill
        layoutProperties: StackLayoutProperties { spaceQuota: 1 }
        layout: StackLayout { orientation: LayoutOrientation.TopToBottom }

        // Emoji Explorer controls: |< >| change the range, < > the 63 code points shown.
        Container {
            visible: emojiPanel.explorer
            horizontalAlignment: HorizontalAlignment.Fill
            layout: StackLayout { orientation: LayoutOrientation.LeftToRight }
            topPadding: ui.du(0.5); bottomPadding: ui.du(0.5)

            Label {
                text: "|<"
                textStyle.fontSize: FontSize.Large
                leftMargin: ui.du(2); rightMargin: ui.du(2)
                gestureHandlers: TapHandler { onTapped: emojiPanel.probeMove(-1, 0) }
            }
            Label {
                text: "<"
                textStyle.fontSize: FontSize.Large
                leftMargin: ui.du(2); rightMargin: ui.du(2)
                gestureHandlers: TapHandler { onTapped: emojiPanel.probeMove(0, -1) }
            }
            Label {
                layoutProperties: StackLayoutProperties { spaceQuota: 1 }
                text: EmojiData.probeTitle(emojiPanel.probePreset, emojiPanel.probeChunk, emojiPanel.probeSize)
                textStyle.fontSize: FontSize.XSmall
                textStyle.textAlign: TextAlign.Center
                verticalAlignment: VerticalAlignment.Center
                multiline: false
            }
            Label {
                text: ">"
                textStyle.fontSize: FontSize.Large
                leftMargin: ui.du(2); rightMargin: ui.du(2)
                gestureHandlers: TapHandler { onTapped: emojiPanel.probeMove(0, 1) }
            }
            Label {
                text: ">|"
                textStyle.fontSize: FontSize.Large
                leftMargin: ui.du(2); rightMargin: ui.du(2)
                gestureHandlers: TapHandler { onTapped: emojiPanel.probeMove(1, 0) }
            }
        }

        ListView {
            id: emojiList
            horizontalAlignment: HorizontalAlignment.Fill
            verticalAlignment: VerticalAlignment.Fill
            layoutProperties: StackLayoutProperties { spaceQuota: 1 }
            scrollIndicatorMode: ScrollIndicatorMode.Default
            dataModel: ArrayDataModel { id: emojiModel }
            layout: GridListLayout {
                columnCount: 7
                cellAspectRatio: 1.0
                headerMode: ListHeaderMode.None
            }
            onTriggered: {
                var d = emojiModel.data(indexPath);
                if (d) emojiPanel.emojiPicked(d.ch);
            }
            listItemComponents: [
                ListItemComponent {
                    type: ""
                    Container {
                        layout: DockLayout {}
                        horizontalAlignment: HorizontalAlignment.Fill
                        verticalAlignment: VerticalAlignment.Fill
                        Label {
                            horizontalAlignment: HorizontalAlignment.Center
                            verticalAlignment: VerticalAlignment.Center
                            text: ListItemData.ch
                            textStyle.fontSize: FontSize.XLarge
                            textStyle.textAlign: TextAlign.Center
                        }
                        // Emoji Explorer only: the code point under the glyph.
                        Label {
                            visible: ListItemData.label !== undefined
                            text: ListItemData.label !== undefined ? ListItemData.label : ""
                            horizontalAlignment: HorizontalAlignment.Center
                            verticalAlignment: VerticalAlignment.Bottom
                            textStyle.fontSize: FontSize.XXSmall
                            textStyle.color: Color.Gray
                        }
                    }
                }
            ]
        }
    }

    StickerGrid {
        id: stickerGrid
        visible: emojiPanel.activePackId !== "" && emojiPanel.activePackId !== "__zalo__"
        isDark: emojiPanel.isDark
        onStickerTapped: { emojiPanel.stickerPicked(path); }
    }

    ZaloStickerPanel {
        id: zaloPanel
        visible: emojiPanel.activePackId === "__zalo__"
        isDark: emojiPanel.isDark
        onStickerTapped: { emojiPanel.zaloStickerPicked(stickerId, cateId, type); }
    }

}
