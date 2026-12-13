# Testing notes for agents

## Web pages: use Roberto's Chrome
- Start it with `scripts/chrome-testing.sh`. Agent tool calls stop processes a command leaves behind when the call returns, so run it as a background job (Execute with `fireAndForget: true`), not as a normal command, or Chrome exits right after printing "ready". It runs Google Chrome headless on CDP port 9333 with a throwaway profile in `/tmp/rc-chrome-profile`, so it never touches Roberto's own Chrome profile.
- Drive it with `agent-browser --cdp 9333 ...`, for example:
  - `agent-browser --cdp 9333 open http://localhost:3100`
  - `agent-browser --cdp 9333 set viewport 390 844` (phone) or `1280 900` (desktop)
  - `agent-browser --cdp 9333 screenshot --full /tmp/<name>.png`
- Do not use Safari or the Factory browser pane for checks; the pane can't change the viewport.
- Stop it with `scripts/chrome-testing.sh stop` when done.
- Screenshots go in `/tmp`, never in the repo.

## iOS
- One simulator and one build at a time (8 GB RAM). Shut the simulator down when done.
- Simulator automation with AXe; the fake backend is enabled with `-useFakeBackend -fakeSeed empty|landlord|landlordWithLease|tenant|both|landlordHistory`.
- Historial: `landlordWithLease` already has five paid months, so the row shows; `landlordHistory` adds thirteen months across two years (Luis in Depto 5 with a deposit, a water bill, a month paid without CoDi®, one paid late and last month unpaid, and Sofía's Estudio 2, which ended), for the year labels, "Sin pagar" and the late wording. On the dev backend Carlos has about 13 months after `demo.reset`.
- Real phone: `ios/scripts/install-device.sh` (Debug, dev backend).
- Otros cobros: no fake seed has an extra. To see one, open the rental in `landlordWithLease` and use "Nuevo cobro"; for the tenant side use `both` and create the extra as María (5587654321), or use the dev backend after `demo.reset`, where Ana's lease has a paid Depósito in its first month.
- Avisos (notifications): the fake backend and the demo build never show the sheet; add the launch argument `-showAvisosPrompt` to see it. Test real notifications on a phone: install with `ios/scripts/install-device.sh`, sign in, tap "Activar avisos" and allow, then send a test with `npx convex run push:sendTest '{"phone":"<10-digit celular>"}'` and check the outcome with `npx convex run push:recent '{"userId":"<id>"}'` (status `sent`, or `fake` while the `APNS_*` variables are not set, or `failed` with APNs' reason). Never print `APNS_PRIVATE_KEY`. To ask again, delete and reinstall the app (iOS remembers the answer per install).

## Ports
- Web dev server: 3100. Chrome CDP: 9333. Never use 5000, 7000 or 5432.
