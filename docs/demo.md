# rentacuenta: demo video

Rewritten 2026-11-20. The demo is a recorded video submitted with the entry, not a live stage presentation. Submissions close Sat 2026-12-12 at 23:59 Mexico City time; record on Dec 11 and keep Dec 12 for retakes and the upload.

- **Length:** `decisions.md` and `plan.md` state no length limit, so the video is 2:00. Check the official rules before uploading, and cut to the 1:00 version below if they set a lower limit.
- **The working demo link is still required separately** (rule 6.3: a working production demo). The video does not replace it: the submission links to rentacuenta.com, with the sign-in code 123456 given there and in the submission text.
- **Language:** notes are in English. Voice-over and on-screen text are in Spanish and follow the copy rules in `decisions.md`: "arrendador" (never "casero"), "renta" (never "contrato"), "celular", "la app de tu banco", "un banco o una financiera".
- **Judging weights:** CoDi® and API use 30%, impact 25%, technical execution 15%, design 15%, originality 15%.

**[M3]** marks anything that depends on milestone 3, which is not built yet: the score, sharing with "un banco o una financiera", the tenant invite, and `/r/ejemplo`. **[M4]** marks milestone 4 items (`demo:reset`, the prod deploy). If a marked item is not ready on recording day, use the cut noted in the shot.

## Cast and data

| Role | Name | Celular | Rental | State on recording day |
| --- | --- | --- | --- | --- |
| Arrendador | Carlos Ramírez | 55 1111 0001 | collects 5 rentas | |
| Star tenant | Ana López | real celular of the tenant iPhone (seed default 55 2222 0002) | Depto 3, $12,500 | due today; 12 months of history (11 on time, 1 four days late) |
| Tenant | Luis Hernández | 55 3333 0003 | Depto 1, $9,800 | paid this month |
| Tenant | María Fernández | 55 3333 0004 | Depto 2, $11,000 | due later this month |
| Tenant | Jorge Ruiz | 55 3333 0005 | Casa Coyoacán, $15,000 | late this month |
| Tenant | Sofía Torres | 55 3333 0006 | Local 2, $8,500 | last month unpaid (overdue), this month pending |

Sign in with the celular and the code 123456. The live charge to Ana is stored as 1 centavo and shown as "$0.01 (demo)", because the backend refuses live requests over $100 and one-centavo mode is on. Her history months are $12,500.

## 1. Recording approach

- **Two screen recordings.** Record each iPhone with Control Center's Screen Recording (microphone off). Carlos's phone goes on the left and Ana's on the right, combined side by side in editing.
- **One continuous take that proves the payment is real.** Screen recordings alone cannot show that two phones moved together. Film both phones in one frame with a third camera (a phone on a stand, top-down, no cuts) from "Enviar a su celular" through the approval in Ana's bank app to Carlos's row turning green. Use it in shot 6, and as a small inset or a full-frame cut while the screen recordings play. Start every recording with a clap in view of the camera, so the three files can be synced.
- **Real money when possible.** Once the Pey key is active, record on prod with a real 0.01 peso CoDi® payment.
- **If the key is not active**, record on dev with fake Pey. There is no bank approval to show: the payment comes from the "Simular pago" button. Either show the button with the caption "Pago simulado: modo de prueba, sin dinero real", or trim the tap out and caption the moment "Pago simulado". Never cut the footage so that it looks like a real bank approval. Shots 4 and 5 are dropped in this case (see the cut in section 2).

## 2. Storyboard (2:00)

L = Carlos's screen recording, R = Ana's screen recording, L+R = both side by side, CAM = the continuous camera take.

| # | Time | On screen | Voice-over (Spanish) | On-screen text | Criterion |
| --- | --- | --- | --- | --- | --- |
| 1 | 0:00-0:10 | Title card on black, Lora type. | "En México, seis millones de hogares pagan renta cada mes. Y ese pago no les cuenta para nada cuando piden un crédito." | "6.1 millones de hogares rentan en México." Source in small type: "CONAVI con ENIGH 2024" | Impact |
| 2 | 0:10-0:28 | L: Carlos's Inicio. Slow scroll: the month, what has come in, "cobrado de $X", the bar; "Por cobrar" with Sofía (last month, late), Jorge (late), Ana ("vence hoy"), María; "Pagado" with Luis. | "Carlos es arrendador y cobra cinco rentas. En una sola pantalla ve quién ya pagó, quién va tarde y a quién le toca hoy." | "Carlos · arrendador" | Design, impact |
| 3 | 0:28-0:45 | L: tap Ana's row, the rental detail with "Por cobrar"; tap "Cobrar ahora": "¿Cómo quieres cobrar?", the amount, "Ana López · diciembre 2026"; tap "Enviar a su celular"; "Le enviamos la solicitud a Ana." and the countdown. | "Toca Cobrar ahora y a Ana le llega una solicitud de CoDi® a su celular. Sin comisiones y directo a la cuenta de Carlos: nosotros nunca tocamos el dinero." | "Cobro por CoDi® con la API de Pey" · "Pago real de $0.01 para la demo" | CoDi® and API |
| 4 | 0:45-0:55 | R: the CoDi® notification from Ana's bank arrives; she opens it. | "Ana recibe la solicitud en su celular." | "Ana · inquilina" | CoDi® and API |
| 5 | 0:55-1:05 | R: the request in la app de su banco (concept, $0.01), approve with Face ID. Blur the balance and account numbers. | "La aprueba en la app de su banco, como cualquier pago. No tiene que bajar nada." | "Aprobado en la app de su banco" | CoDi® and API |
| 6 | 1:05-1:18 | CAM, full frame, no cuts: Ana's approval on the right phone and, seconds later, the left phone turning to "Pagado"; Carlos taps "Listo" and the row slides into "Pagado" as the total counts up. | "El banco lo confirma en segundos y la renta queda pagada, en vivo." | "Toma continua, sin cortes" | CoDi® and API, technical |
| 7 | 1:18-1:30 | L: rental detail, tap this month in "Pagos", the PDF receipt in QuickLook. Slow zoom on "Pagado con CoDi®" and the Clave de rastreo. | "Con su recibo y su clave de rastreo. Ya no hay que revisar el estado de cuenta ni pedir capturas por WhatsApp." | "Clave de rastreo de CoDi®" | Technical, design |
| 8 | 1:30-1:50 | R: Ana's Inicio, "Tu renta": "Pagada el … · la próxima vence el …"; the rental detail with the month strip and "Pagos". **[M3]** Then her score turning from 79.8 Bueno to 83.0 Excelente with its explanation, and "Compartir" with un banco o una financiera. | "Cada mes que Ana pagó lo confirmó su banco, no la palabra de nadie. Con este pago, su calificación de renta sube de 79.8 a 83: Excelente. Y ella decide si la comparte con un banco o una financiera." | "79.8 Bueno → 83.0 Excelente" [M3] | Originality, impact |
| 9 | 1:50-2:00 | Closing card. | "Otras apps le creen al arrendador. Aquí cada pago lo confirma el banco. Tu renta ya es tu historial crediticio." | "Tu renta ya es tu historial crediticio." · "rentacuenta.com" | Originality, impact |

Notes on the shots:
- **Shot 8 without M3:** stop at the history and say instead: "Doce meses pagados, confirmados por su banco. Ese historial hoy no existe, y es lo que sigue: su calificación de renta." Show `/r/ejemplo` only if it exists and works. Never show a mockup as if it were the working app.
- **Keep the claims honest:** reporting to Buró de Crédito or Círculo de Crédito is pitch only. Say "la comparte con un banco o una financiera", never "la reportamos al Buró".
- **Simulated cut (no Pey key):** shot 3 with the caption "Modo de prueba: pago simulado", then a single L shot of the "Simular pago" tap and the row turning green, captioned "Pago simulado", then shots 7 to 9. The free 15 seconds go to shot 2 or shot 8.
- **1:00 version** (if the rules require it, and for the submission page): shots 1, 3, 6, 8 and 9, with the voice-over shortened.

## 3. Pre-recording checklist

The day before:
- [ ] Decide the deployment. If the live Pey key is active and both phones have received a 0.01 push: **prod**, with the Release build. Otherwise: **dev**, fake Pey, with the Debug build and the simulated cut.
- [ ] Both phones have CoDi® registered in their bank apps, and each has received and approved a 0.01 push from Pey this week.
- [ ] **Ana's tenant record must hold the tenant iPhone's real, CoDi®-registered celular**, not 55 2222 0002, or the push lands nowhere. Confirm how the seed or reset sets it. That number also appears in the "Cobrar ahora" sheet, so it will be visible in the video: blur it in editing, or accept it.
- [ ] Allow-list that number for live pushes (prod only; an empty list refuses every live push):
      `npx convex run --prod allowList:add '{"phone":"<10-digit celular>","label":"iPhone de Ana (demo)"}'`
      Check with `npx convex run --prod allowList:list`.
- [ ] The CLABE on the demo lease is ACTIVE in Pey. If Pey has not authorized third-party accounts in writing, it is Roberto's own CLABE (`decisions.md`, Pey fallback), and Roberto's name may appear in the bank app as the payee: decide whether to blur it.
- [ ] Voice-over script printed; the camera stand set up for the top-down shot.

The day of recording (Mexico City time):
- [ ] The 08:07 job never pushes Ana's demo charge (`demoLive`), so the time of day doesn't matter. Still, after the reset open Ana's rental detail on Carlos's phone and confirm that "Cobrar ahora" offers the two choices and does not resume a request.
- [ ] Reset the demo data on the chosen deployment with **today's date**, so Ana's charge is due today **[M4]**:
      dev: `npx convex run demo:reset '{"demoDate":"YYYY-MM-DD","anaPhone":"<tenant iPhone celular>"}'`
      prod: `npx convex run --prod demo:reset '{"demoDate":"YYYY-MM-DD","anaPhone":"<tenant iPhone celular>"}'`
      (`demo.reset` deletes only demo rows, then seeds again. `anaPhone` is optional: leave it out to keep 55 2222 0002, which is fine for simulated footage; a real push needs the tenant iPhone's real CoDi®-registered celular, which must not already have a non-demo account.) The midnight job overwrites the stored date, so the reset has to run on the recording day itself.
- [ ] Check after the reset: Carlos's Inicio shows Luis paid, Ana "vence hoy", María due later, Jorge late and Sofía late from last month, and Ana's charge reads "$0.01 (demo)". **[M3]** Ana's score reads 79.8 Bueno.
- [ ] The payment has to happen today: tomorrow the same payment gives 82.9, not 83.0.
- [ ] Sign in: Carlos's phone as 55 1111 0001, Ana's phone with her real celular, code 123456. Leave both on Inicio. Do not record the sign-in screen with the code.
- [ ] On dev, "Simular pago" appears on a pending request; on prod it must not.
- [ ] Both phones: Do Not Disturb on Carlos's phone; on Ana's, a Focus that lets only her bank app through (the CoDi® notification is part of shot 4). Hide notification previews from other apps. No messages, emails or names with personal data on screen.
- [ ] Clean status bar: full battery or charging, Wi-Fi connected, the same time on both phones. The screen-recording indicator in the status bar is cropped out in editing.
- [ ] Light mode, default text size, brightness up, Auto-Lock off.

## 4. Retake tips

- **Each live payment needs a reset first.** After any take where the payment went through, reset again (same date) before the next one. Each take costs 0.01 pesos.
- **A push that never arrives:** wait for it to expire (10 minutes, "La solicitud venció.") or reset. Do not tap "Cobrar ahora" again while one is pending; it resumes the same request.
- **Record shots 2, 7 and 8 separately** from the payment take; they don't need a reset as long as the data is in the right state (shot 2 before the payment, shots 7 and 8 after).
- **Record shot 6 (CAM) and the screen recordings in the same take**, so the payment in each file is the same payment.
- Tap slowly and pause about one second on each screen; editing can speed it up but cannot add a pause.
- Record two or three full takes on recording day, then pick the cleanest.
- Record the QR path ("Mostrar código QR" scanned by Ana's bank app) as an extra clip; it is useful for the 1:00 version or a judge question.

## 5. Editing notes

- 1080p or higher, side-by-side layout with Carlos left and Ana right, labeled "Carlos · arrendador" and "Ana · inquilina" under each phone.
- Spanish captions burned in for every line of voice-over; short on-screen text as in the storyboard, in Allo, white on dark.
- Voice-over recorded separately in a quiet room, natural pace. Music low, well under the voice, and royalty-free.
- Show the Clave de rastreo on the receipt long enough to read (zoom in).
- Blur the bank balance, account numbers, the real celular if it shows, and any personal names that are not demo data.
- Keep shot 6 uncut and say so on screen ("Toma continua, sin cortes").
- Label simulated footage as simulated. Never use a "Simular pago" tap as if it were a bank approval.
- End card: rentacuenta.com, plus where to sign in to try it ("Pruébalo en rentacuenta.com").
- Export a 2:00 version and a 1:00 version.

## 6. Q&A prep

Useful for the written submission and any judge questions.

1. **How are you different from Liv?** Liv reports leases to Círculo de Crédito, but it never sees the payment: each month counts as paid unless the landlord says otherwise, and it requires a Liv póliza from $3,500. Here every month is a payment confirmed by the bank through CoDi®, and the app is free. Liv could be a partner: we have the verified data, they have the bureau channel. ([Liv blog](https://www.liv.mx/es-MX/blog/buro-de-arrendamiento-reportar-inquilino/), [Liv pricing](https://help.liv.mx/es/articles/9959863-cuanto-cuesta-y-que-incluye-la-poliza-juridica-liv))
2. **Can you report to Buró de Crédito?** Not today, and we don't claim to. Only financial entities, commercial companies and SOFOMs with a bureau contract can report; a landlord who is a private person cannot. Our path is a partner (a SOFOM, Liv, or a provider like Moffin) or our own status. Today the tenant shares her report with un banco o una financiera, with her consent. ([Liv blog, citing the LRSIC](https://www.liv.mx/es-MX/blog/buro-de-arrendamiento-reportar-inquilino/))
3. **Almost nobody uses CoDi®. Why build on it?** True: 38% of adults know CoDi® and 12.8% of those have used it, with 4.4M operations in 2025. But there are 22.1M validated accounts, and Banxico's rules to make mobile transfers look the same in every bank app take effect on 2026-12-14. Rent is a monthly, recurring payment: a reason to use CoDi® every month. ([INEGI ENIF 2024](https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2025/enif/ENIF2024_CP.pdf), [Pagoralia](https://pagoralia.com/codi-2026-evolucion-de-los-pagos-electronicos-en-mexico/), [El Economista](https://www.eleconomista.com.mx/sectorfinanciero/codi-sistema-pagos-electronicos-repunta-busca-homologado-otros-20260412-808377.html), [InformaBTL](https://www.informabtl.com/pagos-qr-mexico-14-diciembre-2026-pey-codi/))
4. **Why CoDi® and not SPEI?** A SPEI transfer has to be matched by hand. A CoDi® request carries the charge, so the bank's confirmation marks the right month as paid, with no screenshots. That confirmation is what makes the history trustworthy.
5. **How do you make money if it's free?** Not from fees on rent. The value is the verified history: un banco o una financiera that gets a better signal on thin-file applicants, or a póliza company that can price a tenant with 12 good months, pays for that data, always with the tenant's consent each time. US comparison for scale only: Esusu, valued at $1B, built scores for 250,000 renters. ([CNBC](https://www.cnbc.com/2025/06/11/americans-pay-trillions-in-rent-but-few-get-credit-score-boost-for-it.html))
6. **Why no fees?** CoDi® has no fee for users and the money goes straight to the landlord's own CLABE; we never hold funds. Competitors charge card fees (Mi Renta App: 2.9% + $3 per card payment) or a póliza. Pey is free "por el momento"; if that changes, the landlord side can carry a small subscription. ([Mi Renta App](https://www.mirenta.app/), [InformaBTL](https://www.informabtl.com/pagos-qr-mexico-14-diciembre-2026-pey-codi/))
7. **Who is the user and how big is it?** About 6.1M households rent (15.7% of homes), and 51.4% of renters say they rent because they lack credit or money. Only 37.3% of adults have a formal credit, and 27% of rejections are for lack of history. We target the landlord with 1 to 10 departamentos. ([CONAVI/ENIGH 2024](https://siesco.conavi.gob.mx/doc/analisis/2025/Principales_caracter%C3%ADsticas_de_las_viviendas_en_M%C3%A9xico.pdf), [INEGI ENVI 2020](https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2021/envi/ENVI2020.pdf), [INEGI ENIF 2024](https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2025/enif/ENIF2024_CP.pdf), [CNBV ENIF 2024](https://www.cnbv.gob.mx/Inclusi%C3%B3n/Anexos%20Inclusin%20Financiera/Reporte_ENIF2024.pdf))
8. **Privacy: what does a bank see?** Only what the tenant shares, each time she consents. The report has her full name, months and score; no address, no phone numbers, no landlord details, no CLABE. Links expire in 30 days and can be revoked. Landlords never see the tenant's score. The privacy notice follows the LFPDPPP and needs a lawyer before real use. **[M3]**
9. **Why would a landlord want a traceable record?** He gets paid without chasing, a receipt for every month and no fees. Some landlords who collect in cash will prefer not to, so the tenant can also invite the landlord **[M3]**. About 46% of rentals had no current written agreement in 2020, so we start with the ones that already transfer. ([INEGI ENVI 2020](https://www.inegi.org.mx/contenidos/saladeprensa/boletines/2021/envi/ENVI2020.pdf))
10. **What if a bank or Mercado Pago copies it?** BBVA holds 59% of CoDi® accounts and could add a recurring charge. Our score covers all of a tenant's rentas across landlords and banks, which a single bank cannot see. ([El Economista](https://www.eleconomista.com.mx/sectorfinanciero/codi-sistema-pagos-electronicos-repunta-busca-homologado-otros-20260412-808377.html))

Do not cite the claimed June 2026 Buró de Crédito rule on rent data: it is unverified (`competition.md`).

Code written before kickoff (2026-11-14) must be declared in the submission. Have that declaration ready in case a judge asks.
