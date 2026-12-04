import bb.cascades 1.4
import bb.system 1.0
import QtQuick 1.0

// Group Board / pinned-message signals for ChatView (feeds the PinboardBar).
Connections {
    target: zService

    // Feeds PinboardBar. Polls are NOT rendered in the chat: they only live in the Group Board.
    // Filtered by groupId so a stale fetch for a thread we've left can't clobber this one.
    onGroupBoardReady: {
        if (groupId !== chatViewPage.threadId) return;
        chatViewPage.boardItems = chatViewPage.filterBoardItems(items);
    }

    onCreatePollDone: {
        if (success) {
            chatViewPage.loadBoardItems();
        }
    }

    onCreateNoteDone: {
        if (success) {
            chatViewPage.loadBoardItems();
        }
    }

    onBoardEventOccurred: {
        if (groupId !== chatViewPage.threadId) return;
        // isSelf events are not skipped: unpinning on another device of the same account arrives as a "self" event.
        // A duplicate refresh after our own action is harmless.
        var removedAct = (act === "unpin_topic" || act === "remove_topic" || act === "remove_board");
        if (topicId.length > 0) {
            var rem = chatViewPage.removedBoardIds || {};
            if (removedAct) rem[topicId] = true; else delete rem[topicId];
            chatViewPage.removedBoardIds = rem;
            if (removedAct) {
                chatViewPage.boardItems = chatViewPage.filterBoardItems(chatViewPage.boardItems);
            }
        }
        chatViewPage.loadBoardItems();
    }

    onPinMessageDone: {
        if (success) {
            pinToast.body = qsTr("Message pinned");
            pinToast.show();
            chatViewPage.loadBoardItems();
        } else {
            errorToast.body = (error && error.length > 0) ? (qsTr("Pin failed: ") + error) : qsTr("Pin failed");
            errorToast.show();
        }
    }
}
