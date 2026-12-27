class ScreenGuide {
  final String title;
  final String summary;
  final List<String> steps;

  const ScreenGuide({
    required this.title,
    required this.summary,
    required this.steps,
  });
}

ScreenGuide guideForRoute(String route) {
  return switch (route) {
    '/dashboard' => const ScreenGuide(
        title: 'Dashboard Overview',
        summary: 'Your daily school snapshot and one-tap shortcuts.',
        steps: [
          'Check the status badges at the top for database and backup health.',
          'Use Quick Tasks to jump straight into attendance, fees, marks, or exports.',
          'Tap the Search icon in the top bar anytime to find a feature by everyday name (like "bus", "tally", or "quiz").',
        ],
      ),
    '/school' => const ScreenGuide(
        title: 'School Settings',
        summary: 'Configure school identity, academic years, classes, subjects, and staff logins.',
        steps: [
          'Set your School Name, Board, and UDISE+ code so they print cleanly on receipts and report cards.',
          'Create Academic Years, Grade Levels, Sections, and Subjects before adding students.',
          'Create user accounts with the least-privilege role each staff member needs.',
        ],
      ),
    '/admissions' => const ScreenGuide(
        title: 'Admissions',
        summary: 'Track walk-in or bulk CSV applicants and enroll approved students.',
        steps: [
          'Click New Walk-In Application to record a single student inquiry.',
          'Or use CSV Preview & Commit to import many applications safely.',
          'Click Approve & Enrol and pick the target class/section to generate an official admission number.',
        ],
      ),
    '/students' => const ScreenGuide(
        title: 'Students & Guardians',
        summary: 'Search student profiles, link parent portal accounts, download ID cards, or issue TCs.',
        steps: [
          'Search by name or admission number to open a student profile.',
          'Link a Guardian portal login and choose whether they can view Fee details.',
          'Use CR80 ID Card PDF for printing or Withdraw / TC with a clear reason.',
        ],
      ),
    '/attendance' => const ScreenGuide(
        title: 'Daily Attendance',
        summary: 'Mark P / A / L / E quickly, import biometric CSVs, or work offline.',
        steps: [
          'Pick the Section, Date (using the calendar button or Today chip), and Slot.',
          'Tap Mark All Present first, then tap A / L / E only for absent or late students.',
          'Use Biometric CSV to import eSSL/ZKTeco punch files with a dry-run preview before saving.',
        ],
      ),
    '/fees' => const ScreenGuide(
        title: 'Fees & Double-Entry Ledger',
        summary: 'Collect fees, issue numbered receipts, bill hostel/bus riders, and accept UPI payments.',
        steps: [
          'On Cashier Desk, pick the Student & Invoice, tap Exact Balance if paying in full, and choose Cash/UPI/Bank.',
          'Confirm the summary popup to post a balanced journal and download the A5 PDF receipt.',
          'Use Fee Heads & Runs for tuition, hostel-only, bus/van-only, and ad-hoc invoices.',
        ],
      ),
    '/exams' => const ScreenGuide(
        title: 'Exams, Question Papers & Report Cards',
        summary: 'Enter marks (keeping AB/EX separate from 0), manage question papers, and print report cards.',
        steps: [
          'Select the Exam, Subject, and Section to load the roster.',
          'Type numeric scores or tap AB (Absent) / EX (Exempt) — they are never treated as zero.',
          'Choose Standard A4, CBSE 8-Point, or NEP-2020 HPC before downloading PDF report cards.',
        ],
      ),
    '/timetable' => const ScreenGuide(
        title: 'Timetable & Events',
        summary: 'Build clash-free class schedules and publish school holidays.',
        steps: [
          'Select a section or teacher to inspect weekly period slots.',
          'Adding a slot automatically checks for teacher and room clashes.',
          'Import annual holidays in bulk via CSV or add single school events.',
        ],
      ),
    '/hr-payroll' => const ScreenGuide(
        title: 'HR & Payroll',
        summary: 'Manage staff profiles, approve leave requests, and post balanced monthly payroll.',
        steps: [
          'Add employees and review pending leave requests.',
          'Create and post a payroll run to generate immutable journals and A5 payslip PDFs.',
          'If a mistake is discovered after posting, use Reverse with an audit reason.',
        ],
      ),
    '/staff-self-service' => const ScreenGuide(
        title: 'My Leave & Payslips',
        summary: 'Request time off and download your own A5 monthly payslips.',
        steps: [
          'Submit a new leave request with dates and reason.',
          'Check approval status right inside this tab.',
          'Download any issued payslip directly as a PDF.',
        ],
      ),
    '/campus' || '/campus-transport' => const ScreenGuide(
        title: 'Campus Operations',
        summary: 'Run Library, Transport, Inventory, and Hostel operations with capacity checks.',
        steps: [
          'Switch tabs to manage Library loans, Bus/Van routes, Stock items, and Hostel rooms.',
          'Seat and bed capacity limits prevent over-allocation automatically.',
          'Active hostel and transport assignments power accurate monthly fee runs.',
        ],
      ),
    '/smartboards' => const ScreenGuide(
        title: 'Smartboards',
        summary: 'Teach on a connected screen using a pen, touch or mouse.',
        steps: [
          'Open a blank board or choose Present on smartboard inside a course lesson.',
          'Teaching tools include image annotation, PDF homework, page previews, plots and live questions.',
          'Use Ctrl+Z to undo, Ctrl+Y to redo and Ctrl+S to export the current page.',
          'Save all pages with Ctrl+Shift+S on the school server or use the folder icon for an editable cloud drive file. Cast sends only the current drawing.',
        ],
      ),
    '/lms' => const ScreenGuide(
        title: 'Homework & Assessments',
        summary: 'Assign homework, run auto-graded MCQ quizzes, and grade submissions.',
        steps: [
          'Use the Homework tab to post class assignments and grade student submissions.',
          'Use Assessments & Quizzes to create MCQ quizzes — answer keys are hidden from students automatically.',
          'Publish a quiz before students can take it; review and override scores anytime.',
        ],
      ),
    '/documents' => const ScreenGuide(
        title: 'Documents & Templates',
        summary: 'Inspect sanitized HTML print templates for receipts, report cards, ID cards, and TCs.',
        steps: [
          'Tap Inspect on any template to view its version and sanitized source HTML.',
          'All templates block scripts and external links to keep offline PDF generation safe.',
        ],
      ),
    '/notices' => const ScreenGuide(
        title: 'Notices & Announcements',
        summary: 'Send school-wide or class-specific notices and track acknowledgements.',
        steps: [
          'Pick School or a specific Section audience when posting a notice.',
          'Parents and students see notices in their portal and can tap Acknowledge.',
        ],
      ),
    '/reports' => const ScreenGuide(
        title: 'Reports & Statutory Exports',
        summary: 'Download Tally XML, UDISE+ CSV, APAAR readiness lists, and Excel reports.',
        steps: [
          'Use the top card for one-click Tally Prime XML, UDISE+ CSV, and APAAR Roster downloads.',
          'Check the badges to spot missing PEN numbers or APAAR consents quickly.',
          'All CSV/Excel exports neutralize spreadsheet formulas automatically.',
        ],
      ),
    '/server' => const ScreenGuide(
        title: 'Server Manager & Security',
        summary: 'Pair devices with QR codes, manage 2-step MFA, verify audit chain, and run encrypted backups.',
        steps: [
          'Generate a short-lived QR code to pair phones and office PCs with certificate pinning.',
          'Verify the audit hash chain anytime to confirm zero tampering.',
          'Run encrypted .obkp backups regularly and store a copy off the server PC.',
        ],
      ),
    '/parent' => const ScreenGuide(
        title: 'Parent & Student Portal',
        summary: 'See each child’s attendance, fees, grades, library books, bus, and hostel at a glance.',
        steps: [
          'Switch between siblings using the dropdown at the top.',
          'Download ID Card and Report Card PDFs directly with one tap.',
          'Use the side/bottom menu for Receipts, Homework, Quizzes, Timetable, and Notices.',
        ],
      ),
    _ => const ScreenGuide(
        title: 'Omega School ERP Help',
        summary: 'Use the menu on the left (or bottom on phones) to move between modules.',
        steps: [
          'Tap Search in the top bar to jump straight to any feature.',
          'Every financial action keeps a balanced, auditable double-entry trail.',
        ],
      ),
  };
}

List<String> keywordsForRoute(String route) {
  return switch (route) {
    '/dashboard' => ['home', 'summary', 'kpi', 'sync', 'overview'],
    '/school' => ['settings', 'board', 'udise', 'academic year', 'class', 'section', 'subject', 'users', 'roles', 'password'],
    '/admissions' => ['apply', 'applicant', 'walk-in', 'enroll', 'enrol', 'csv import'],
    '/students' => ['student', 'guardian', 'parent', 'id card', 'cr80', 'tc', 'transfer certificate', 'withdraw', 'pen', 'apaar'],
    '/attendance' => ['attendance', 'present', 'absent', 'late', 'biometric', 'essl', 'zkteco', 'roll call', 'register'],
    '/fees' => ['fee', 'tuition', 'hostel', 'bus', 'van', 'transport', 'upi', 'razorpay', 'qr', 'receipt', 'cash', 'payment', 'invoice', 'ledger', 'trial balance', 'concession'],
    '/exams' => ['exam', 'marks', 'grade', 'result', 'report card', 'cbse', 'nep', 'hpc', 'question paper', 'pdf', 'absent', 'exempt'],
    '/timetable' => ['timetable', 'schedule', 'period', 'holiday', 'event', 'calendar', 'clash'],
    '/hr-payroll' => ['staff', 'employee', 'salary', 'payroll', 'payslip', 'leave', 'hr'],
    '/staff-self-service' => ['my leave', 'my payslip', 'salary slip', 'teacher portal'],
    '/campus' || '/campus-transport' => ['library', 'book', 'loan', 'bus', 'van', 'route', 'vehicle', 'inventory', 'stock', 'hostel', 'room', 'bed'],
    '/smartboards' => ['whiteboard', 'draw', 'present', 'classroom', 'polls', 'graph', 'cast'],
    '/lms' => ['homework', 'assignment', 'quiz', 'assessment', 'mcq', 'test', 'submission'],
    '/documents' => ['template', 'html', 'print', 'pdf', 'receipt format'],
    '/notices' => ['notice', 'announcement', 'circular', 'message', 'acknowledge'],
    '/reports' => ['report', 'export', 'tally', 'xml', 'udise', 'apaar', 'csv', 'excel', 'xlsx', 'dues'],
    '/server' => ['server', 'backup', 'obkp', 'restore', 'qr', 'pair', 'device', 'mfa', 'totp', 'audit', 'offline', 'health'],
    '/parent' => ['parent', 'child', 'sibling', 'portal', 'guardian', 'id card'],
    _ => const [],
  };
}
