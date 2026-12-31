# Zalo10 Features

[← Back to README](../README.md)

This list follows the current source on the `main` branch, so some items may not be in the latest released BAR yet. Features also depend on the Zalo service and the device.

## Available

### Account and sign-in

- QR-code sign-in with the official Zalo app on another phone; the session is saved on the device.
- Own profile: view, change the profile picture, edit the bio (status).
- Contact profiles: bio, gender, birthday, last active, join date, business information.
- Online status and last seen.
- Log out.

### Chats and messages

- One-to-one and group conversations; pinned conversations stay on top; filter by All, Chats, Groups or Unread.
- Text, reply with quote, forward, copy, share to other apps, reactions.
- Recall your own messages; delete for yourself; resend failed messages.
- Message states: sending, sent, delivered, read, failed.
- Read/unread sync with Zalo, Mark All as Read, delete conversation, clear history, mute.
- Search inside a chat; load older messages.
- Quick messages (including those loaded from your account).
- Optionally keep showing recalled messages with a "recalled" tag.

### Media and attachments

- Send photos, videos, files, music, GIFs and voice messages.
- Send your location as a Google Maps link and a device contact as a vCard file.
- Receive photos, videos, files, link cards, stickers and call logs; preview and save photos.
- Zalo stickers with search, extra packs from the Sticker Shop, emoji panel with BBM emoticons.
- Capture Screen with drawing and text tools.
- Share pictures, videos and audio from other apps into Zalo10.

### Contacts and groups

- Contacts list, find a person by phone number, send or cancel a friend request.
- Invites: accept, decline, accept all.
- Block and unblock.
- Create groups, add members, rename, change the group picture, leave, copy the group link.
- View members and group settings.
- Group board: pin messages, create notes and polls, vote, see voters.

### Calls (experimental)

- One-to-one voice and video calls, with mute and speaker controls.
- Incoming calls while the app is minimised, closed or the screen is locked; optional Speaker on Answer.

### BlackBerry 10 integration

- A headless service receives messages and calls while the app is closed.
- BlackBerry Hub: notifications, Reply card, mark read/unread, delete.
- Red LED alert, Active Frame with the newest messages, create a calendar event from a chat.
- Keyboard shortcuts: **T** top, **B** bottom, **S** search in lists; scroll messages with a physical keyboard.
- Swipe down from the top edge to open Settings, About and Feedback.

### Feeds, sync and data

- Feeds tab: changes to contacts' avatar, cover photo, bio and birthday, with optional Hub notifications.
- Sync messages from the phone, with manual matching for unmatched conversations.
- Export and import message history (JSON, text only), clear cache, export logs.

### Appearance and languages

- Dark theme, merged or separate BBM-style bubbles, Compact Mode, Slim Chat View, your messages on the right.
- Grid or list view and grid size for Contacts and Groups; Feeds and Pinboard can be turned off.
- English, Vietnamese, Simplified Chinese, Korean and Japanese.

## Incomplete or limited

- Calls are experimental; audio and video quality depend on the device. They need a rooted device with Python 3.2.
- Received voice messages appear as file attachments; there is no inline voice player.
- Location is sent as a link, not as a native Zalo location; contacts are sent as a file, not as a Zalo contact card.
- Group settings are read-only.
- Pinned conversations are read from Zalo, but you cannot pin or unpin them in Zalo10.
- Older history is limited by what Zalo's web services return; use phone sync for more. Some phone content becomes a short text label.
- Quick messages created in Zalo10 should not be assumed to sync back to your account.
- The WebSocket connection does not yet verify the server certificate chain.

## Not available yet

- Group voice and video calls.
- Typing indicators and @mentions.
- Removing friends and setting nicknames.
- Group administration: removing members, deputies, ownership transfer, member approval, blocking members, disbanding, deleting other members' messages.
- Joining a group from an invite link.
- Editing notes, locking polls, Zalo reminders.
- Editing your name, birthday or gender.
- Archived or hidden chats, conversation labels, auto-delete and auto-reply.
- Zalo Timeline posts and stories (the Feeds tab only tracks profile changes).
- Business catalogues and bank cards.
- Several accounts at once.

> "Not available yet" means Zalo10 does not offer it today. It is not a promise or a release plan.
