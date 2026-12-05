# Sync Vocabulary across Agent Bridge

Open **Vocabulary** in the Agent Flow sidebar to add or remove transcription hints. Manage **Word Replacements** separately in **Settings**.

**Settings → Vocabulary → Sync Vocabulary across Agent Bridge** is on by default in standalone Agent Flow. Sync starts at launch, when Vocabulary changes, and when a Mac wakes. Background retries pick up paired Macs that return after being offline. Turning the checkbox off stops new sync passes and closes this Mac's receiving endpoint. Vocabulary remains editable locally.

## Which Macs participate

Both Macs need a compatible, running Agent Flow with sync enabled. Agent Flow reads the existing Agent Bridge pairings and uses their configured SSH endpoints and identities. SSH must authenticate the paired account by public key and verify the recipient against a trusted host key. Unreachable Macs, devices without the compatible endpoint, and untrusted or changed host keys are skipped. Check the host identity through the normal SSH setup before trusting a new or changed key.

The endpoint is a private Unix socket accessible to the Agent Flow user's account. It uses the same trust boundary as a Bridge pairing with SSH access to that account. A versioned readiness check sends no terms. Only a compatible responder on that verified pairing receives the subsequent vocabulary exchange. Agent Flow opens no network listener and uses no external sync service. The exchange carries Vocabulary terms and the revisions needed to reconcile them.

## Local edits and conflicts

The first exchange merges terms already present on each Mac and keeps one entry per spelling. Independently edited terms are preserved. After a Mac has seen a term, deleting it records the deletion so stale copies cannot restore it when a Mac comes back online. A later deliberate re-add wins. An equal-revision add and delete resolves to the delete. Concurrent spellings remain available for review in Vocabulary.

The term list and its revisions save together. Repeated delivery of an unchanged snapshot creates no new local edit. Word Replacements, transcriptions and recordings are outside this sync.
