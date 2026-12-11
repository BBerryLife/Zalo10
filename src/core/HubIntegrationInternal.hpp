#ifndef ZALO10_HUB_INTEGRATION_INTERNAL_HPP
#define ZALO10_HUB_INTEGRATION_INTERNAL_HPP

// Hub names, icon files and UDS helpers shared by HubIntegration.cpp and HubIntegration_Init.cpp.

#include <bb/pim/unified/unified_data_source.h>

#include <QDebug>

// Account icon (Hub tab). Must live in the asset dir passed to uds_register_client()
// (see publicAssetPath()) and be declared public="true" in bar-descriptor.xml.
static const char *HUB_ICON_FILE = "ic_hub.png";
// Account icon while something is unread (see setAccountUnread()).
static const char *HUB_ICON_UNREAD_FILE = "ic_hub_unread.png";
// The Zalo10 Feeds item has its own read / unread icons (the updates arrows, recoloured like ic_hub_*).
static const char *HUB_ICON_FEEDS_UNREAD_FILE = "ic_hub_feeds_unread.png";
static const char *HUB_ICON_FEEDS_READ_FILE   = "ic_hub_feeds_read.png";
// Per-item message state icons, identical to the chat list's message_states/*.png (yellow/grey pellet, sending, sent,
// delivered, read, failed); also need public="true" in bar-descriptor.xml, otherwise Hub silently shows an empty icon.
static const char *HUB_ICON_IN_UNREAD_FILE     = "ii_bbm_in_unread.png";
static const char *HUB_ICON_IN_READ_FILE       = "ii_bbm_in_read.png";
static const char *HUB_ICON_OUT_SENDING_FILE   = "ii_bbm_out_sending.png";
static const char *HUB_ICON_OUT_SENT_FILE      = "ii_bbm_out_sent.png";
static const char *HUB_ICON_OUT_DELIVERED_FILE = "ii_bbm_out_delivered.png";
static const char *HUB_ICON_OUT_READ_FILE      = "ii_bbm_out_read.png";
static const char *HUB_ICON_OUT_FAILED_FILE    = "ii_bbm_out_failed.png";
static const char *HUB_ICON_REPLY_FILE         = "ic_reply.png";
static const char *HUB_ICON_MARK_OPENED_FILE   = "ic_mark_opened.png";
static const char *HUB_ICON_MARK_UNOPENED_FILE = "ic_mark_unopened.png";
static const char *HUB_SERVICE_TARGET = "com.BerryLife.Zalo10.service";
static const char *HUB_SERVICE_URL = "com.BerryLife.Zalo10.hub";

// Short-tap needs Hub to match the item to the <invoke-target>: an app-specific mime type shared by items,
// item actions and the bar-descriptor <filter>, a filter with uris "pim:<mime type>", item action
// UDS_PLACEMENT_DEFAULT, and account target_name = the invoke-target id.
static const char *HUB_INVOKE_TARGET = "com.BerryLife.Zalo10.invoke";
// card.composer target (bar-descriptor.xml): the Hub "Reply" action opens it as a card over the Hub, in a second
// process of this app (InvokeCard startup, ApplicationUI loads HubReplyCard.qml).
static const char *HUB_REPLY_TARGET  = "com.BerryLife.Zalo10.reply";
// Must match bar-descriptor.xml (<mime-type> and pim: uris).
static const char *HUB_MIME_TYPE_MESSAGE = "application/vnd.zalo10.hub.chat";

// Context state bit; must match the context_mask of the "Reply" (open thread) action, otherwise Hub finds no
// action for the item.
static const unsigned int HUB_CONTEXT_STATE_READ   = 0x01;
static const unsigned int HUB_CONTEXT_STATE_UNREAD = 0x02;

inline int registerItemAction(void *udsHandle, long long accountId, const char *action,
                              const char *target, const char *icon,
                              const char *title, unsigned int contextMask,
                              uds_placement_type_t placement)
{
    uds_item_action_data_t *a = uds_item_action_data_create();
    uds_item_action_data_set_action(a, action);
    uds_item_action_data_set_target(a, target);
    uds_item_action_data_set_type(a, "service");
    uds_item_action_data_set_title(a, title);
    uds_item_action_data_set_image_source(a, icon);
    uds_item_action_data_set_mime_type(a, HUB_MIME_TYPE_MESSAGE);
    uds_item_action_data_set_placement(a, placement);
    uds_item_action_data_set_context_mask(a, contextMask);
    int rc = uds_register_item_context_action(static_cast<uds_context_t>(udsHandle), accountId, a);
    qDebug() << "[Hub] item action" << action << "rc=" << rc;
    uds_item_action_data_destroy(a);
    return rc;
}

// Saved in the app's settings (deleted by an uninstall) once the Hub account was set up: a missing value on a
// device that has no saved Hub item state means a fresh install, which gets a clean Hub start (see init()).
// Raise it to force one more clean start for everybody.
static const int HUB_SCHEMA = 1;
// uds_get_service_status(): 1 = NEW (Hub has no data of this service), 2 = EXISTS. uds_* error 505 = timeout.
static const int HUB_REGISTRATION_NEW = 1;
static const int HUB_ERROR_TIMEOUT = 505;

// category_id = 1 (a single category for all items). It was the only field missing compared to
// the official sample; a guess, NOT a confirmed cause of the short-tap bug.
static const long long HUB_CATEGORY_ID = 1;
// Own category for feed items (same account as chats).
static const long long HUB_CATEGORY_FEEDS_ID = 2;

#endif
