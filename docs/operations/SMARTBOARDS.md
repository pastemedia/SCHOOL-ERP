# Smart classroom 1.6

Back up school data, install the Windows package and update each client. No new database migration is required for 1.6.

## Two-way sync on desktop

1. Configure an approved desktop application as described under Desktop private transfers below. Sign in to Smartboards and save a board on the school server.
2. Choose **Two-way cloud sync**, select the board and authorize Google Drive or OneDrive. This creates a separate Omega-Sync file keyed by school board ID. Use the same provider account and OAuth application on every device. Older one-time exports stay independent.
3. Keep Smartboards open. Saved changes sync every 30 seconds or on **Sync now**. The app checks file versions first. Downloaded changes become a new server revision. Reopen a board already on screen to load the revision. Drafts, deletion, archive operations and the live canvas are excluded.
4. If both copies change, choose whether to accept the cloud version while keeping the prior school revision in history. Cancel to preserve both. When editing, a conflict pauses sync. Return to Smartboards and reconnect to review it. A missing cloud file, unsupported version tag, expired login or transfer error pauses sync. **Stop cloud sync** closes the connection. One board can be linked per open Smartboards page. No login is retained after the session ends.

## Present a lesson

Choose **Teaching tools → Play animated PPTX**. Tap or press Space, Page Down or Right for the next effect. Swipe, Page Up or Left to go back. Replay resets the current slide. Esc exits. This player reads PPTX slide relationships, basic positioned text, solid fills, embedded JPEG/PNG images and common shape entrance and exit cues. Wipe, fade, zoom and slide effects are approximations. Motion paths use a simple fly-in. Transitions use a push or fade. Playback steps manually through cues, with one entrance and one exit per shape. Limits are 100 slides and 12 MB per deck.

Review the deck before class. Fonts, master layouts, paragraph builds, complex timing, charts, embedded media and macros are unsupported. Use **Present PowerPoint** with the original application for advanced decks.

## Native second-screen projection

* Windows — connect the wireless display with Win+K or attach HDMI, then select Extend with Win+P. Leave the teacher window on the private screen.
* Android — pair a display that Android exposes as a presentation display. Some panels offer screen mirroring only.
* In Teaching tools select **Project board**, or use **Project slides** inside the presentation. Select the intended display. Check that only the lesson appears. **Stop projection**, leaving the presentation or backgrounding the app stops output. Use the paired browser receiver when the display is unavailable.

Projection uses a native secondary window and sampled lesson frames. It excludes audio and teacher controls. Smoothness depends on hardware. The OS handles wireless pairing. This release has no independent Chromecast or AirPlay sender.


Upgrade the server and clients together after backing up. Version 1.5 uses the existing audit table. No additional schema changes are required.

## What to test

* End a poll and open **Activity history** in Live classroom. The last 100 explicitly ended sessions for your current assignments survive restarts. Compare responses, correct answers, contributors and strokes remaining at close. The school audit trail retains the instructor, section, times and totals. It excludes question text, individual votes and ink. Expired and interrupted sessions have no summary.
* On Android write one short English phrase on a clean page, then select **Recognize writing**. Allow the first ML Kit model download. Choose a candidate and tap to place it. Erasing visually does not remove the underlying pen data from recognition. A clear starts a new set. Test the pen while a palm is resting on the screen. The editor filters broad contacts and suppresses finger strokes during pen proximity and for half a second after pen use. Use **Stylus only** if the driver lacks proximity information.
* Use **Present PowerPoint** with a trusted PPTX on Windows or Android. The installed viewer controls animation, layout and compatibility. Import text or annotate a PDF for work inside the board.
* Windows tries wireless display discovery first. Use Win+K for Miracast. Android uses system Cast. With a local media file playing in the receiver, **Cast media** requests an AirPlay picker or browser Remote Playback route where available. Local blob media is often unsupported by remote devices. Fall back to OS mirroring. Test the actual route and disconnect it explicitly before leaving. The app does not implement its own Cast, Miracast or AirPlay protocol.

## Desktop private transfers

Use a school-owned OAuth registration and a school account. Enable the Drive API for a Google desktop client with drive.appdata. For Microsoft, configure a public desktop client with delegated Files.ReadWrite.AppFolder and the HTTP loopback redirect on 127.0.0.1 with a dynamic port. The Microsoft app must accept the common endpoint. Approve permissions under school policy.

Choose **Upload to Drive or OneDrive** in Teaching tools. Enter the application ID and, for Google only, the desktop client secret locally. Never enter a web server secret. Sign in within three minutes. **Restore Drive or OneDrive copy** on the signed-in Smartboards page shows up to 100 recent copies from that application. Files are private to the selected provider account and app, independent of ERP login. Use the same provider account and registration when restoring. Save the restored drawing under a new school file. Each transfer needs sign-in and writes a separate snapshot. There is no automatic provider merge, deletion or background reconciliation.

## Optional managed displays

A school IT administrator can configure Home Assistant scripts for supported panels. Test the scripts with a spare panel before connecting them. Put these settings in protected server configuration, using the school GUID and the display GUID returned by the displays API. Supply Token through secret storage only.

```json
{
  "ClassroomHardware": {
    "<school-guid>": {
      "Origin": "https://automation.school.example",
      "Panels": {
        "<display-guid>": {
          "power-on": "script.lab_on",
          "power-off": "script.lab_off",
          "hdmi-1": "script.lab_hdmi1",
          "hdmi-2": "script.lab_hdmi2",
          "firmware": "script.lab_update"
        }
      }
    }
  }
}
```

Set ClassroomHardware__<school-guid>__Token to a dedicated Home Assistant token. Omit unsupported commands. Principals and school administrators confirm each action in **Manage display**. Firmware requires maintenance mode. Configure the script to verify model, approved image, power and update status before installing. The API records requests and reports script acceptance only. Check the physical panel and Home Assistant logs before any retry. No commands are available on unconfigured installations.

## Changes in 1.4

Upgrade the server and app together. No new database migration is needed after ClassroomRecovery. Back up school data before upgrading. For classroom acceptance use synthetic materials and a test section first.

### Classroom participation

Start an activity in **Live classroom** and open **Shared board**. The instructor draws in dark ink and controls **Allow students**, **Lock board** and **Clear**. Students can draw in blue while invited. Every participant in the section sees the marks. Keep personal information off this surface. Submissions are visible after a stroke finishes. Each client fetches the new strokes roughly once per second. The server rejects unassigned users and stale writes after clearing. Stroke IDs deduplicate retries. The temporary board supports 400 strokes per round, 512 points per stroke and 32 concurrent classroom activities per API process. Clearing starts another round.

Return to the poll for option totals, practice answers, contributor count and current stroke count. Choose **Export anonymous report** before ending. The JSON omits names and individual votes but includes the question text. Polls, participation and ink expire together. They are independent of private teacher drawings.

### Materials and simulations

* **Annotate PDF** imports one numbered page from an unlocked PDF up to 12 MB. It becomes an image background, with the existing size and page limits. PDF rendering depends on platform support.
* **Import PowerPoint text** opens a selected PPTX slide as text on new pages. Slides are ordered by numbered XML part. Plain text excludes themes, diagrams and animations. For a faithful slide layout, export the presentation to PDF first.
* **Read EPUB** opens local, unencrypted XHTML chapters in spine order. Adjust type size and mark chapters read during the session. It does not execute book scripts or load external resources.
* **Pendulum lab** demonstrates the small-angle model at different lengths and gravitational accelerations. Pause to compare the predicted period on Earth, the Moon and Mars.
* **Stylus only** ignores finger drawing while retaining mouse and pen input. **Handwriting input** accepts text through a device keyboard that supports handwriting. It does not transcribe existing strokes.

### Desktop cloud copies

Choose **Automatic folder copies** on a signed-in desktop and select a private, school-approved Google Drive, OneDrive or local folder. After each successful server save the app writes a new readable JSON revision. The desktop provider handles uploading. Check the provider's own sync indicator before assuming a file reached the cloud. Use **Open from device or cloud drive** to bring a copy back. This is one-way export, without provider OAuth, delete propagation or automatic merging. If copying fails the server save remains valid. Choose the same control to turn it off. Manage the retention of exported files separately.

### Receiver and hardware

**System display settings** opens Android casting or Windows display settings. Windows also supports Win+K on compatible hardware. System mirroring can reveal notifications or private student information. Use QR casting when only the drawing should be shown. Available destinations depend on OS support and receiver hardware.

On Android, **Android device controls** shows model, OS version and free storage for the device running the app. App brightness and keep-awake affect the current window. The media slider affects the device volume and may be restricted by school policy. Remote power, HDMI switching and firmware updates require a compatible vendor interface.

On an active classroom receiver, **Media / board** plays a browser-supported local audio or video file. Select again to return. **Record tab** appears on supported secure browsers. Obtain consent and choose only the classroom tab in the browser picker. Audio requires browser support and explicit sharing. Stop to download a local WebM or MP4. Recording stops around 125 MB, on blanking or on connection loss. Check the file before closing the tab. Keep recordings in authorized storage and remove local copies according to school policy. The ERP does not upload them.
## Upgrading from versions before 1.3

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
