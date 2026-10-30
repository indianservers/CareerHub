# 50 student data-entry improvements

These changes extend the existing fixed parent/contact/address/academic rows. No student data is prefilled with invented values.

1. Main Settings has a dedicated Student branches panel.
2. Branches can be maintained as one name per line.
3. Starter buttons add CSE, ECE, EEE, IT, MECH, CIVIL, AIML and DS without retyping.
4. Branch names are trimmed and normalized to uppercase.
5. Duplicate branch names produce a validation error.
6. Version checks prevent one Settings operator overwriting another's changes.
7. Add Student uses configured branch dropdown choices and preserves existing legacy values.
8. Directory branch filters include configured choices before students are entered.
9. Bulk branch edits use those same configured choices.
10. Find field / section searches familiar terms such as father, CGPA, SSC and PIN.
11. Search results jump to the relevant form tab.
12. A step counter identifies the current section out of 15.
13. Compact spacing reduces vertical scrolling in ordinary two-column field groups.
14. Operators can show or hide the entry tips.
15. Check this section highlights invalid visible entries without submitting a student.
16. Email inputs explain malformed addresses inline.
17. Indian PIN-code inputs validate six digits inline.
18. Numeric inputs explain nonnumeric values inline.
19. Numeric minimum and maximum constraints show inline errors.
20. Date inputs explain the expected format inline.
21. Name and city keyboards request word capitalization.
22. Text inputs use the Next keyboard action.
23. Identifier/email fields disable unwanted autocorrection; sensitive identifiers disable suggestions.
24. Blood group uses fixed choices rather than free typing.
25. Nationality uses explicit choices while preserving legacy values.
26. Mother tongue uses common choices while preserving legacy values.
27. Qualification CGPA scales offer common choices.
28. Common identity, address and academic fields show concrete entry examples.
29. Sections started uses all 15 sections, preventing percentages over 100%.
30. Manage entry choices opens Settings from the student form.
31. Bulk edit details offers 12 common fields with contextual dropdowns.
32. Fill empty values only is the default; replacement requires an explicit choice.
33. A reviewed before/after preview shows changed and skipped counts; confirmation is scoped, audited, atomic, version checked, expiring and safe to retry.
34. Filter students missing a branch.
35. Filter students missing a department.
36. Filter students missing a course.
37. Filter students missing a batch.
38. Filter students missing a graduation year.
39. Filter students missing a study year.
40. Filter students missing a current semester.
41. Filter students missing a 10th percentage.
42. Filter students missing a 12th percentage.
43. Filter students missing a diploma percentage.
44. Filter students missing a current CGPA.
45. Filter students missing a profile photo.
46. Filter students without any active contact records.
47. Filter students without any active parent/guardian records.
48. Filter students without any active address records.
49. Filter students without any active skill records.
50. Filter students without any active documents.

Missing-data filters support **Any** and **All**, combine with other directory filters, and persist in saved searches. Missing numeric values remain unknown; confirmed zero is not missing. Missing diploma/12th scores can be legitimate: combine with the applicable academic cohort before treating results as incomplete. Section filters indicate no records, not validation of every field inside a record.

## Usage

Settings → Student branches → Manage branches → Save branches. Reopen Add Student to load changed choices.

Students → Advanced filters → Missing information. Select missing fields and Any/All. Select matching students → Bulk edit details → choose field/value → Preview changes → Apply reviewed changes. Bulk edits allow up to 500 students; all-matching selection snapshots are supported within this bound. Master edits reset verification to Pending and preserve the existing history and eligibility freshness mechanisms.

## Storage and access

Branch choices use the existing institution JSON configuration (`student_branches`, `branches_version`), so no destructive migration is needed. Student values remain in existing normalized master columns. Reviewed edit proposals use existing owner/college-scoped GridToken records with a 15-minute expiry. Branch settings and bulk edits require `admin.write`; missing-data directory filters require staff directory access and respect confidential-section restrictions.

## Verification

81 Flutter tests passed, including field-finder navigation, configured branch selection and small-screen directory selection/pagination. Flutter analyzer reports no issues. 19 isolated PostgreSQL tests passed across data-entry, directory and intake workflows, including bulk preview/replay/conflicts, tenant and role restrictions, Any/All missing filters and confirmed-zero scores. The release web build succeeded. The live browser verified field-finder navigation and branch shortcut entry; the sample Settings dialog was cancelled without changing institution configuration.
