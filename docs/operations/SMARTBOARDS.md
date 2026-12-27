# Smartboards 1.2

## Prepare the school

Back up the school server, upgrade it and the clients together, and confirm that the Smartboards migration ran. Use the same HTTPS school endpoint for every device. A receiver needs a reachable hostname with a trusted certificate. A loopback address on the host PC will point to the wrong machine on a TV. Have the school administrator provision the correct certificate and local DNS. Never bypass certificate warnings or expose PostgreSQL.

## Save and restore

Teachers, principals and school administrators can open Smartboards or present an unlocked course lesson. Ctrl+Shift+S saves the drawing pages under the signed-in account on the school's server. A revision check rejects stale updates. Save a copy to preserve both versions. Refresh the library to see changes from another device. Deletion removes the selected server copy after confirmation. A school's existing backup retention still applies.

The folder upload button saves an editable Omega JSON file through the device picker. Choose an approved cloud provider such as OneDrive on Windows or Drive on Android when installed and available. Use **Open from device or cloud drive** on another device to import a separate copy. The provider controls sync and permissions. These files contain readable drawings, so keep them private. Imported files cannot override server IDs or ownership. Use Ctrl+S for a single PNG. No autosave. Lesson text and undo history stay out of exports, saved files and casting.

Each board supports 100 pages, 5,000 strokes per page and 150,000 points overall. The editable file limit is 8 MB. For lengthy classes start a second board before reaching the limits.

## Connect a display

1. As principal or school administrator, choose **Register display**, enter the room and unique asset tag, and copy the private link. Store it securely. The server stores only its hash.
2. Open the link in a modern browser on the classroom display. Tap for full screen. A tab reload uses session storage. Reopen the original private link after closing the browser. Revoke and register again if the link is lost or disclosed.
3. Refresh the display list. As a teacher, open a board and choose **Cast drawing** and the room. All teaching staff at that school can see registered rooms. Verify the room before presenting. The link grants viewing access to that receiver only, including future sessions until revoked.
4. Move between pages, then choose **Stop casting**. Check that the display clears. The server expires inactive frames after ten seconds. Network loss can delay updates. Browser suspension can freeze the last image, so check the physical screen before leaving.
5. **Blank screen** temporarily conceals the drawing. **Resume** reveals the current frame. **Stop for maintenance** ends the session and prevents new casts until resumed. **Revoke and remove** invalidates the receiver link. These commands control the browser receiver. Electrical power, firmware and HDMI inputs require model-specific integration.

Casting uses a single API process and the receiver polls over HTTPS. It does not stream the desktop, audio or video. In a multi-server deployment route both ends to the same API process. Server restarts clear live frames. Verify a complete save, reopen, cast, blank, resume, maintenance and revoke cycle using synthetic drawings on each physical panel before classroom use.
