<!--
  This is a drafting template, not legal advice. It's structured around
  what this specific app actually collects (see the "Data we collect"
  section below, which should stay in sync with reality as features
  change). Have an actual lawyer review this before publishing it —
  requirements vary by where your clients are located (GDPR, India's
  DPDP Act, CCPA, etc. all impose different obligations), and this
  template doesn't attempt to satisfy any of them specifically.
-->

# Privacy Policy — highh dev

**Last updated: [DATE]**

## Who we are
highh dev ("we", "us") builds software products and provides this app to showcase our work and let clients track active projects.

## Data we collect

**From anyone using the public side of the app:**
- Contact form: name, email, message
- "Request a Call" button: name, phone number

**From logged-in clients:**
- Name, company name, email (provided by us when we set up your account)
- Project details, milestones, and messages related to work we're doing for you
- Chat messages sent through the in-app chat
- Device push-notification token (to send you project update notifications)
- Referral code usage, if you use one

**Automatically:**
- Crash and error reports (via Firebase Crashlytics) — technical details about what went wrong, not the content of your data
- Basic app usage signals needed to keep the app secure (via Firebase App Check)

## How we use it
- To deliver the service: tracking your project, notifying you of updates, letting you chat with us, showing you your invoice status
- To follow up on "Request a Call" submissions, including placing an automated phone call
- To fix bugs (crash reports)
- We do not sell your data, and we do not use it for advertising

## Where it's stored
- Google Firebase (Firestore, Authentication, Cloud Messaging, Storage, Crashlytics) — [specify region if you've configured one]
- Chat messages are stored on our self-hosted chat server at [your chat_backend host]
- Lead/callback requests are also logged to a local file we control

## Who can see it
- Only you can see your own project data, logged in with credentials we issue you (see our Firestore security rules — access is enforced server-side, not just hidden in the UI)
- Our team can see client data as needed to deliver the work

## Your rights
- You can ask us to correct or delete your data at any time by contacting us at [EMAIL]
- [Add specific rights here based on applicable law — e.g. GDPR's right to erasure/portability, India's DPDP Act rights, etc.]

## Retention
- We keep project data for the duration of our engagement and [X months/years] afterward for our own records, unless you ask us to delete it sooner
- Lead/callback requests are kept for [X months] and then deleted if they don't convert to a client relationship

## Children
This app isn't directed at children and we don't knowingly collect data from anyone under [13/16, depending on jurisdiction].

## Changes to this policy
We'll update the "Last updated" date above if this changes materially.

## Contact
[YOUR EMAIL / BUSINESS ADDRESS]
