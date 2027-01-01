# Share to NutriPlanr (iOS review branch)

1. Share a single full Instagram post, reel or legacy video permalink as a URL or plain text from a compatible host. The extension does not open the network. An Instagram redirect, profile, collection, generic website, missing payload, mixed caption or multiple attachments is not supported. Use the original permalink or the app’s manual recipe import instead.
2. Inspect the canonical source and choose **Queue for review**. Cancel makes no write. The queue keeps up to 32 distinct pending post IDs in one bounded, atomic, protected, backup-excluded App Group file. It drops tracking parameters. A duplicate does not consume another slot. A shared device’s pending links are **not private to a profile**.
3. Open **Recipes** in the intended local profile. Review the link and choose **Save link to this profile**, **Not now**, or **Discard shared link**. Already-saved drafts keep their edited title, ingredients and notes. If saving or acknowledging fails, the receipt remains retryable; picking a link or opening the app alone never creates a draft.
4. The extension’s only entitlement is the shared application group. It has no account, HealthKit, network-fetch, media, or clipboard integration. The existing app uses the same group on iOS; other platform entitlements are unchanged.

## Testing and device gate

The shared queue tests use temporary synthetic directories. Debug-only simulator UI tests cover a cancellable host review and the real system Share sheet with a synthetic URL. These do not establish which representation Instagram sends on a particular iPhone.

For an approved physical build later, the containing app and extension need matching provisioning for the app group in their entitlement files. Registering or changing capabilities in an Apple Developer account and installing a device build are separate decisions. Once configured, the owner can share a chosen Instagram link, cancel once, then queue and confirm a single draft. No private export, creator media, account login, identifiers or logs need to be shared.
