# highh dev — admin CLI

Local command-line tool to manage clients, projects, files, chat, and
invoices — no admin panel needed.

## Setup

1. Firebase Console → Project Settings → Service Accounts → **Generate new private key**
2. Save the downloaded file as `admin-cli/serviceAccountKey.json` (already gitignored)
3. Firebase Console → Storage → make sure a default bucket exists (needed for `add-file`)
4. `cd admin-cli && npm install`
5. Deploy [chat_backend](https://github.com/manish08k/chat_backend) somewhere reachable (docker compose on a small VPS, or its `/k8s` manifests). Copy `.env.example` to `.env` and set `CHAT_BACKEND_URL` to that host.
6. Run `node index.js chat-bootstrap-admin` once — creates/verifies highh dev's own chat account.
7. Run `node index.js doctor` — checks every piece above in one shot (service account key, Firestore, Storage, `.env`, chat_backend reachability, bootstrap status, and whether `functions/.env` is set up too) and tells you exactly what's still missing instead of failing partway through a real command later.

## Chat (live chat backend)

`create-client` automatically registers the client on your chat_backend and creates a direct conversation between them and your admin account. The credential is stored in a Firestore subdocument the client's own app can never read (`clients/{uid}/private/credentials`) — the app gets a chat session through the `getChatToken` Cloud Function instead, never holding the password itself.

```
node index.js chat-status --clientId <uid>
```
Shows whether a client's chat account + conversation are set up (useful if chat_backend wasn't reachable when they were created — rerun `create-client`'s chat step isn't separate yet, so for now: check `chat-status`, and if it's missing, register/connect them manually via chat_backend's own API). The chat_backend password is redacted by default (`(hidden — pass --reveal-password to show)`).

**Replying to clients:** open `admin-cli/chat-console/index.html` directly in a browser (double-click it, no server or build step needed). Log in with your admin chat username/password — you'll see every client conversation in a sidebar, WhatsApp-style: message bubbles, typing indicators, read receipts (✓✓), date separators. This is the fastest way to actually chat with clients day to day.

> The console's conversation-list labels and a couple of field names (e.g. what `GET /api/conversations` returns beyond `id`) are inferred from chat_backend's README spec, not its source — if your deployed version names fields differently, open the console's `<script>` block and adjust `conversationLabel()` / the `message.*` handlers to match. Everything else (login, WebSocket events, sending, typing, read receipts) follows the documented protocol exactly.

## Client accounts

**Create a client + their first project**

Every flag is optional — leave any of them out and you'll be prompted for it, so you don't need to remember the exact syntax:
```
node index.js create-client
```
walks you through name, company, project title, and password (press enter on password to auto-generate a strong one).

Or pass everything up front, same as before, for scripting:
```
node index.js create-client \
  --name "Jane Doe" --company "Acme Corp" --email jane@acme.com \
  --password "TempPass123!" --project "Acme Booking Platform" \
  --description "Web + mobile booking system" --delivery 2026-09-01
```
Prints the Login ID, password, and referral code — hand the ID + password to the client.

**List all clients**
```
node index.js list-clients
```

**Delete a client**
```
node index.js delete-client --clientId <uid>
```

## Multiple projects per client

```
node index.js add-project --clientId <uid> --project "Acme Mobile App" --delivery 2026-11-01
```
The client will see a project picker in the app automatically once they have more than one.

## Project status & milestones

```
node index.js update-status --projectId <id> --stage development --progress 40
node index.js add-milestone --projectId <id> --title "API integration done" --done --date 2026-07-15
node index.js post-update --projectId <id> --message "Backend deployed to staging"
```
Stage/progress changes and new updates automatically push a notification to the client's phone.

Clients can tap **Approve** on a completed milestone from their side — you'll see `approved: true` on that milestone in Firestore.

## Invoicing

```
node index.js set-invoice --projectId <id> --total 50000 --paid 0 --status unpaid \
  --link "https://rzp.io/l/your-payment-link"
```
Create the actual payment link in your Razorpay or Stripe dashboard first, then paste it here — the client's Invoice tab shows a "Pay Now" button that opens it.

## Files / deliverables

```
node index.js add-file --projectId <id> --path ./designs/homepage-v2.pdf
```
Uploads to Firebase Storage and attaches it to the project — the client sees it instantly in their Files tab.

## Sending chat attachments

Clients can already send photos/documents from the app (the 📎 button in chat). To send one back as the admin:
```
node index.js upload-attachment --clientId <uid> --path ./contract-draft.pdf
```
This uploads to Cloudinary (needs `CLOUDINARY_CLOUD_NAME`, `CLOUDINARY_API_KEY`, `CLOUDINARY_API_SECRET` in `.env`), then sends it as a chat message over a short-lived WebSocket connection (chat_backend has no REST endpoint for sending, so this opens one, sends, waits briefly for confirmation, and closes). It shows up in the client's chat immediately — an image renders inline, anything else shows as a downloadable file chip. Requires `chat-bootstrap-admin` to have been run already, same as any other admin chat action.

## Portfolio (public site content)

```
node index.js add-portfolio-item \
  --title "AutoFlow" --description "Workflow automation platform with 70+ integrations" \
  --stack "FastAPI,PostgreSQL,Celery,React" --order 1
```

## Stats

```
node index.js stats
```
Prints client count, project count, stage breakdown, and invoicing totals.

## Notes
- This tool uses the Admin SDK directly (full access) — keep `serviceAccountKey.json` private, never commit it or share it.
- All writes here bypass `firestore.rules` (Admin SDK has full access by design) and show up in the client's dashboard in real time.
- Push notifications require the client to have logged into the app at least once (their device token gets saved automatically on login).
