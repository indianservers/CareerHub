# Mobile UI corrections — 30 October 2026

Five concrete UI issues were corrected:

1. Login content did not reserve the phone's status/navigation bar insets. Its scrollable body now uses `SafeArea`.
2. The shared workspace header could appear under the status bar. Its body now reserves system insets; the existing bottom navigation retains its own bottom inset handling.
3. The independent student directory bypasses the shared shell, so it needed its own safe area.
4. Company, contact and follow-up workspaces also bypass the shared shell. Their shared CRM body now reserves system insets.
5. Selecting students on a narrow screen added a fixed bulk-action bar that could cover the directory's next-page control. Below 700 pixels, the bulk actions now scroll with results. Wider layouts retain the fixed toolbar.

The login and workspace inset failures were reproduced with new failing regression tests before correction. The existing directory test reproduced the pagination defect at 390 pixels; it now passes at 390, 900 and 1586 pixels. CRM tests also assert that mobile navigation clears a 44-pixel status inset.

Keyboard login testing uses a 390×844 viewport with 320 pixels of keyboard inset. It scrolls to and submits the real login control contract. This tests layout and request construction with a test adapter; it does not substitute for a native keyboard test on the user's phone.

Native emulator observation: the login page renders correctly and scrolls, but its spacious introductory content places sign-in below the initial fold on a short phone viewport. This is usable through scrolling; a denser mobile introduction remains a possible improvement after physical-device review. Desktop reference styling was retained.

Evidence and remaining limitations are recorded in [TEST_RESULTS.md](TEST_RESULTS.md) and [REMAINING_ISSUES.md](REMAINING_ISSUES.md).

One additional functional defect was corrected: native CRM call, email and website actions only copied their links to the clipboard. They now request an external app through Flutter's `url_launcher`, accept only HTTP(S), telephone and email schemes, and show a CRM error if no handler exists. Three channel-contract tests verify handoff, scheme rejection and missing-handler failure. This opens a dialer/composer; it does not place a call or send an email. Physical app handoff remains pending.
