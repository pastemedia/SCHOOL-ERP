# School acceptance checks

## Panel

Open board.html in a modern browser on the physical panel. Choose BenQ, MAXHUB, Teachmint, ATVI or Samsung and enter the model and firmware before drawing. The counters show actual browser events. Run each listed activity in Omega School, record the observed outcome and export a report per device. Repeat with the actual OPS PC or casting receiver if in use. The brand selector labels reports. It does not identify or certify hardware. Use synthetic lessons and accounts.

## Manipur monthly payroll

Use a separate payroll reviewer and the school's signed monthly rules. This tool checks arithmetic and supplies an independent register for Validate deductions. It cannot determine eligibility, exemptions, employment classification, employer liabilities or current law. Verify the applicable EPFO, ESIC, income tax and Manipur professional tax requirements for the period. Hold approval until the school accountant confirms coverage, filings, reliefs and the actual payslip.

1. Copy policy.template.json to policy.json. Enter approved values and review every field. Use state Manipur, approval document reference, inclusive from and through months in YYYY-MM format, and a rules array. Give each deduction the exact payslip name. Use quoted decimal strings for all amounts and rates.
2. For percentage use rate in percent, ceiling as a wage limit or null, and round as nearest (half up) or up to whole INR. For slabs provide bands as ordered pairs of inclusive lower wage and fixed deduction starting at zero. For approved use the independently calculated deduction, e.g. monthly TDS after the annual projection.
3. Prepare a private UTF-8 CSV with columns period,code,gross followed by deduction names in policy order. Use one row per employee. Supply eligible wages for percentage and slab columns, exact amounts for approved columns and NA for excluded deductions. Exclude employer contributions. Never commit real data.
4. Run `python payroll.py policy.json YYYY-MM employees.csv > register.tsv` in a private folder. On success paste both columns into Payroll → Validate deductions. Review all exceptions, then independently reconcile employer contributions and remittances. Avoid sharing the register.

## Razorpay

Use Fees → Verify with Razorpay for an existing posted order. Confirm the returned mode reads Live. Compare the order, captured total, currency and processed refunds with the merchant dashboard. Investigate any exception before closing books. Check bank settlement separately. This lookup sends a read-only payment request and records the outcome in the ERP audit log. It does not charge a payer or issue a refund.
