# Hosted SCORM player for Omega School

This companion runs on the school’s lesson host. Only use school-reviewed packages. Content scripts share the player’s origin. Use a dedicated HTTPS origin isolated from ERP, payment systems, other schools and sensitive cookies. Serve static files only, restrict access to the intended learners and disable directory listing. Avoid content requiring student identifiers.

1. Unpack the course into a folder containing imsmanifest.xml. Use Python 3.10 or later and run `python prepare.py my-course prepared`. Choose a new output folder outside the source.
2. Publish the entire prepared folder on the dedicated lesson host. Test its URL on the classroom network.
3. In LMS choose an empty draft course, select Import SCORM, choose the generated top-level imsmanifest.xml and enter the prepared HTTPS folder URL ending with a slash. Check every activity before publishing.
4. Create an assignment for collecting each report. Learners launch from the lesson, save progress, use Copy result and paste it into their ERP assignment. Verify performance independently before grading. Learner reports are editable and cannot authenticate results.
5. Progress is scoped to the browser tab. Reload that tab to resume. Use Export progress and Import progress to transfer an attempt to the same lesson on another device. Keep these files private because they may include answers. Use Start over to erase the current attempt and close all lesson tabs before handing a shared computer to another student.

New attempts run on the bundled scorm-again 3.9.4 runtime (MIT, see scorm-again.LICENSE). Existing progress files use the previous compatibility runtime until reset. SCORM 1.2 and 2004 lessons receive launch parameters and data. New attempts replay accepted CMI writes, including nested interaction responses, on resume. Exported files include learner answers. Protect them as confidential. Import limit is 8 MiB and 50,000 writes.

The ERP catalog lists launchable items from the default organization. The player reads the nested activity tree for sequenced content, including control modes, attempt limits, conditions, objective mappings and rollup rules. Sequencing state stays in the current tab. The activity export does not transfer course state. Unsupported cases include external sequencing collections, XML base paths and automatic grade return. Validate each package before assignment. No ADL certification is claimed.

Run node --test runtime.test.js for the compatibility API. Install Playwright for Python and its Chromium browser, then run python test_browser.py for both runtime versions at desktop and mobile widths.
