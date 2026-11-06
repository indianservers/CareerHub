# Placement communication

Open **Communication center** (`/communications`) for the WhatsApp-style workspace. The screen uses live institution data, with Chats, Broadcasts, student/HR/TPO filters, unread counts, message history and read receipts. The three desktop panels collapse into Inbox, Chat and Studio tabs on phones.

Placement staff can create conversations with active portal accounts, TPO-only groups, and portal broadcasts with up to 200 selected recipients. Students can start a conversation with one placement staff member, reply to conversations they belong to, and read broadcasts. Broadcast recipients cannot post or see other student recipient identities. Search the account picker by name to find people beyond its first 100 results.

The reminder studio provides editable placement templates, a message preview, and a review step. Schedules use the device timezone and are stored in UTC. The existing communications worker publishes due messages once, blocks inactive institutions/accounts, and supports cancellation before publication. Portal messages and attached files are visible only to conversation members; scheduled messages and their files are visible only to their sender until publication.

Share up to five PDF, PNG, JPEG or text attachments per message, up to 10 MB each. Uploads use the college's connected cloud storage and its default destination or a `communications` routing override in Files & Storage. Downloads are authorized through the owning conversation; cloud credentials and public file links are not exposed.

HR conversations link to Company CRM recruiter contacts and hold **private TPO coordination notes**. **Open WhatsApp** launches the recruiter's configured international WhatsApp number. Recruiter replies remain in WhatsApp; inbound HR message synchronization is not implemented. Portal notes are never labeled as WhatsApp delivery.

**WhatsApp / email broadcast** uses the existing approved provider templates, student audience preview, consent checks, delivery worker and delivery history. Optional future delivery times are supported. Attachments in this release belong to portal messages, not provider broadcasts. External delivery still requires deployment credentials and enabled channel configuration. With external delivery disabled, WhatsApp/email messages remain local previews.

Templates, provider configuration, draft operations and delivery history remain at `/communications/manage` and `/communications/drafts`.

## Deployment

Apply Alembic revision `0039_placement_conversations` before starting the updated API and worker, then deploy the Flutter web build. The migration creates the conversation, membership, message and attachment tables, tenant-integrity triggers and service-role grants. Private chat operations use `/api/auth/messaging` through the existing auth database gateway. Every operation checks the active institution, actor permission and conversation membership; raw student database credentials have no chat-table access. Mandatory college setup remains enforced for staff.

The conversations endpoint returns the most recent 200 threads; each thread loads 50 messages at a time with an older-message cursor. Draft text, pending attachment selections and schedules survive thread switches while the workspace is open; drafts are not retained after leaving or reloading the page.
