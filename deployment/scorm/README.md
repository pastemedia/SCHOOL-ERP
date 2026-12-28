# Hosted SCORM player for Omega School

This companion runs on the school’s lesson host. Only use school-reviewed packages. Content scripts share the player’s origin. Use a dedicated HTTPS origin isolated from ERP, payment systems, other schools and sensitive cookies. Serve static files only, restrict access to the intended learners and disable directory listing. Avoid content requiring student identifiers.

1. Unpack the course into a folder containing imsmanifest.xml. Use Python 3.10 or later and run `python prepare.py my-course prepared`. Choose a new output folder outside the source.
2. Publish the entire prepared folder on the dedicated lesson host. Test its URL on the classroom network.
3. In LMS choose an empty draft course, select Import SCORM, choose the generated top-level imsmanifest.xml and enter the prepared HTTPS folder URL ending with a slash. Check every activity before publishing.
4. Create an assignment for collecting each report. Learners launch from the lesson, save progress, use Copy result and paste it into their ERP assignment. Verify performance independently before grading. Learner reports are editable and cannot authenticate results.
5. Progress is scoped to the browser tab. Reload that tab to resume. Use Export progress and Import progress to transfer an attempt to the same lesson on another device. Keep these files private because they may include answers. Use Start over to erase the current attempt and close all lesson tabs before handing a shared computer to another student.

Supported fields include location, suspend data, raw score and completion for SCORM 1.2 and 2004, plus scaled score, progress and success for 2004. Indexed interactions and objectives support identifiers, responses, results and objective scores. Record identifiers must be unique and added in order. Exported files include responses and should be treated as confidential. Imports accept up to 8 MiB. Unsupported data elements return an error. This is a limited player. It does not implement sequencing, nested interaction response patterns, automatic cross-device sync, automatic grade posting or full SCORM conformance. Use the original hosted import for packages with their own runtime.

Run `node --test runtime.test.js` to check both API variants and storage failure handling.
