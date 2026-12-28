# Remote school access (1.9)

Automatic setup runs on the installed Windows school server. Back up and update the server and clients together. Use an active Cloudflare DNS zone, a new subdomain and a short-lived API token. Domain fees, Cloudflare usage limits and school privacy rules still apply. This publishes a login endpoint on the internet. Decide whether your school permits public access before continuing.

1. Complete school bootstrap locally. Enable MFA for administrators. Sign in at https://127.0.0.1:54800 as a SchoolAdmin or Principal. In Server Manager open Health & Pairing → Cloudflare setup.
2. Enter an unused name such as erp.school.org. Select **Create Cloudflare API token**. Grant Account Cloudflare Tunnel Edit for the school account and Zone Read plus DNS Edit for the school zone. The token must be able to read tunnel state and DNS records. Use an expiry. Keep it out of chat, screenshots and support logs.
3. Review the publication notice and choose **Install, configure DNS and test**. Approve Windows elevation. Paste the token only into the hidden Windows prompt. The setup uses a pinned Windows x64 connector download and creates an automatic Cloudflared service. It keeps the connector credential in the administrator and SYSTEM restricted helper directory. The management token is used in memory only. Clear clipboard history and revoke the management token after setup.
4. The wizard checks HTTPS from the school PC through the published hostname. It compares the local certificate fingerprint and checks database readiness and forwarding safeguards. If DNS or certificate provisioning takes longer, use **Retry remote test**. Sign back in and choose **Test an existing tunnel** to run the checks again. A failed test can leave a live route. Remove the proxied DNS record immediately if the destination is unexpected.
5. Pair each device privately with a new code. Use mobile data to test one staff, one student and one guardian account. Confirm each account can access only authorized records. This off-network test is separate from the automated probe.

## Recovery and removal

* Setup refuses a conflicting DNS record, an unrelated Windows Cloudflared service or a tunnel owned by another installation. Use the manual wizard for shared infrastructure. Review any existing records or services with the school administrator.
* For retry, keep the same hostname and installation. A partial setup may leave a tunnel, connector or DNS record. The local school.json identifies the tunnel for retries. If it is missing, review the account before creating anything else.
* For origin errors check the school service, TLS certificate and cloudflare-origin.pem in ProgramData/Omega/SchoolERP/config. The service must have outbound access to Cloudflare (port 7844) and HTTPS. Do not open inbound ports or disable TLS verification.
* To shut down access remove the exact published DNS record and tunnel route first. Stop the dedicated Cloudflared service, revoke the connector credential and delete the dedicated tunnel in Cloudflare. Have Windows IT remove only the service and protected connector folder created by this installation. Uninstalling the ERP alone does not remove Cloudflare resources.
* The connector is pinned to release 2026.12.2. Review Cloudflare security advisories and coordinate updates with school IT. The wizard will refuse an unexpected binary hash.

## Pair by scanning a QR code

On the local server go to Server Manager → Health & Pairing → Remote pairing QR. With a saved Cloudflare address this opens the verification step. Otherwise complete Cloudflare setup first. Verify the address and issue a separate code for each authorized device. Tap the image to enlarge it. Each code is private and single use, and normally expires after 10 minutes.

On Android, open the ERP app and choose Pair QR → Scan school QR. Allow camera access and center the code. If the code is on the same phone or the camera is unavailable, use Open QR image with a PNG or JPEG of up to 8 MB. Windows users can open the QR image or paste the pairing text. Use a trusted delivery channel and delete the image after pairing.

Check the complete HTTPS address against the address supplied independently by the school. Cancel if it differs. Select Pair device, then sign in with the staff, student or guardian account. Pairing alone grants no account permissions. Test on mobile data with Wi-Fi off. If the code expired or was already used, request a new one. Codes pointing to 127.0.0.1 cannot connect another device to the school.

## Staying connected after pairing (1.10)

Update the school server and client together. Pair each remote device once and sign in with the school account. New and renewed paired sessions have no scheduled sign-out. Short-lived access tokens still rotate. Previously expired sessions need one sign-in. Unpaired local sessions keep the 14-day refresh limit. Remote sign-in requires a paired device.

The app keeps the school and credentials in platform-protected storage. On startup it checks the school before showing records. A temporary outage can leave the sign-in screen visible. Leave the app open for automatic retry or reopen it after reconnecting. Manual sign-out clears local account data but retains school pairing. Use Forget School on a shared device. Account suspension, account expiry and token reuse protection still apply.

In Server Manager, revoke a lost device under Health & Pairing. The server rejects its next authenticated API request even with an unexpired access token. The app checks on resume and each minute in the foreground. An offline device cannot receive revocation until it reconnects. The app clears local account data, including unsynced drafts, after confirmed device revocation. Protect the device with a screen lock.

### Restore a recovered device

In Server Manager → Health & Pairing → Paired Devices, verify the device and choose Restore. Only a school administrator or principal can restore a device registered to their school. The action is audited. The user must sign in again, including MFA if required. Previous access and refresh tokens stay invalid. Updated apps retain the pairing after revocation. If an older client removed it, or someone used Forget School or cleared app data, issue a new QR code. Restoration cannot recover deleted local drafts.

### Camera and restart checks

Choose Pair QR → Scan school QR. On Windows, allow desktop camera access in Windows Privacy settings, center the QR and choose Read QR code. On Android, grant camera permission and hold the code in view. Verify the displayed HTTPS address before approving. Open QR image remains available if a camera is unavailable.

The Device access workflow uses a disposable, synthetic school on a temporary Quick Tunnel. It exercises the app session code after an Android emulator reboot and a full Windows process restart. No production database, pairing codes or school credentials are used. For hardware acceptance, pair a test account on each device using a fresh QR per device, reboot and unlock, switch to an external network and check that the same school opens without a password. Revoke, verify the next request fails, then restore and require fresh sign-in.
