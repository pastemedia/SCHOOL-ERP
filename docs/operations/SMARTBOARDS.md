# Smart classroom 1.3

## Upgrade

Back up the school server and upgrade the API, Windows and Android clients together. Apply the Smartboards and ClassroomRecovery migrations. Old links expire on upgrade. An existing display has no assigned section and stays manager-only after renewal. To grant teachers access, revoke it and register it again with a section. Older clients do not preserve new stroke attributes.

Use the same reachable HTTPS school endpoint on each device. A loopback address on a PC points to the wrong machine on a TV. Provision a trusted certificate and school DNS. Do not bypass certificate warnings or expose PostgreSQL.

## Teach a lesson

1. Open **Smartboards → My timetable today** for the signed-in teacher's weekly periods on the current device day. Match the room, section and period. Use the attendance icon to open the roster. Review marks before saving. Substitutions and holidays are not applied here.
2. Select an attached lesson planned for today or an undated lesson. Alternatively open a course in Homework and choose **Present on smartboard**. The lesson panel stays on the teacher's device.
3. Open **Teaching tools** to set pen thickness, select a highlighter or shape, choose a hex colour, or place a text label. The calculator accepts expressions such as sqrt(81). Plot function adds a new page with 40 pixels per unit. Trigonometric functions use radians.
4. Use **All pages** for previews, **Move page earlier/later** to reorder pages, and **Zoom and pan** to navigate. Tap the hand to resume drawing. The focus mode button hides drawing tools. Use the expand icon to restore them.
5. **Prepare homework** renders all drawings to a PDF and opens the LMS draft. Verify the attachment, section, subject, due date and maximum score before publishing. The homework limit is 10 MB. The drawing and the PDF are independent after publishing.

Use **Annotate image** to add a PNG or JPEG worksheet as a new page. Source files must be at most 12 MB and 24 megapixels. The app resizes them and stores up to four backgrounds with a combined encoded limit of 3 MB. Clear page removes ink while preserving the image. Images are included in exports, saved copies and the active cast. Avoid sensitive photos.

## Save and recover

Ctrl+Shift+S saves all drawing pages on the school server under the signed-in account. Ctrl+S exports one PNG. The tools menu also exports a multi-page PDF. Neither lesson text nor undo history is included. Save a copy after a revision conflict. Use Board options for version history, the recycle bin or restoration. Opening an earlier version creates a separate copy. Deleting a recycled file permanently removes its versions from the active database. Backup retention still applies.

A signed-in editor checkpoints one private device draft per school and account about two seconds after changes and on backgrounding. Opening another board offers recovery as a copy. A successful server save or intentional discard clears the draft. Recovery depends on available platform secure storage. Recent changes may be lost on a crash. Save to the server before signing out, uninstalling or switching devices.

The folder button writes readable JSON through the OS picker. Select an approved connected drive if available. Use **Open from device or cloud drive** to import an independent copy. Protect these files with the provider's sharing permissions. Provider background sync is outside this app.

Limits are 100 pages, 5,000 strokes per page, 150,000 coordinate pairs per board and 8 MB per editable file. A low-capacity warning appears near the point limit. Leave space for additional marks or start a second file.

## Live participation

Start **Live classroom** in Homework or the teaching tools. Choose an assigned section and enter two to four options. Set a correct choice for immediate practice feedback or leave the poll unscored. A student needs an individual login linked to an active enrolment. Open Homework → Live classroom to vote once or raise a hand. The presenter sees totals and raised hands. No grade book entry is created.

One activity runs per section. End it to release the section. Closing the view leaves it active for up to one hour. A server restart clears results. Use LMS assessments for permanent records. The random student picker uses the section roster.

## Connect a classroom display

1. A principal or school administrator registers a room and unique asset tag. Choose a section for teacher access. Blank means managers only. Record manufacturer, model and service notes as needed.
2. Open the private link or scan the QR on the receiver. Anyone with the link can view that screen for eight hours. Keep it out of shared photos, chats and recordings. Tap the receiver for full screen. The browser keeps the token in session storage. **Renew pairing QR** invalidates the old token and ends the previous session.
3. Check the room before casting. The list refreshes every 15 seconds. Select **Cast drawing**. Only the current drawing is transmitted. The receiver polls the school API, and the presenter retries transient connection failures. There is no audio, desktop video or native casting protocol.
4. Stop casting and check the screen clears. Backgrounding the teacher app requests a stop. The server expires inactive frames after ten seconds. A suspended browser can freeze the last image.
5. **Blank screen** temporarily hides the drawing. **Resume** reveals it. Maintenance ends the session and blocks casting until resumed. Revocation removes the registration and invalidates the link. These controls affect the browser receiver only.

Route the teacher and receiver to the same API process. Live polls and cast frames are memory-only. Before classroom rollout test secure draft recovery, PDF export, teacher assignment, student voting, QR expiry, network loss, reconnect, blank, resume and revocation on each physical panel and operating system.
