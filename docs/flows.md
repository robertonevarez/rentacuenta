# Flows

Every flow in the app and backend as of 2026-11-20 (milestone 1 plus the main app overhaul). Screens use their on-screen Spanish names. Milestone 2 pieces (Cobrar ahora, Pagar, receipts) are not built yet and are marked as such.

## 1. App map

```mermaid
flowchart TD
  Launch([App launch]) --> Phase{Saved session?}
  Phase -- "no / expired" --> Welcome["Welcome: rentacuenta, Empezar, Iniciar sesión"]
  Phase -- yes --> Tabs
  Welcome --> SignIn[["Sign-in (2)"]]
  SignIn --> Tabs

  subgraph Tabs["Tab bar (same for everyone)"]
    Inicio["Inicio (3)"]
    Rentas["Rentas (6)"]
    Puntaje["Puntaje (11)"]
    Cuenta["Cuenta (7)"]
  end

  Inicio -- "row tap" --> Detail["Rental detail (8)"]
  Rentas -- "row tap" --> Detail
  Inicio -- "Nueva renta, Cobro una renta, setup step" --> NewRental[["Nueva renta (4)"]]
  Inicio -- "Agregar CLABE, Agregar otra CLABE" --> AddClabe[["Agregar CLABE (5)"]]
  Inicio -- "Pago una renta" --> PayingHelp["Tu arrendador te agrega"]
  Rentas -- "+ menu: Nueva renta, free property, Cobro una renta" --> NewRental
  Rentas -- "+ menu: Agregar propiedad" --> AddUnit[["Agregar propiedad"]]
  Rentas -- "+ menu: Agregar inquilino" --> AddTenant[["Agregar inquilino"]]
  Rentas -- "Pago una renta" --> PayingHelp
  Puntaje -- "Pago una renta (no rentals)" --> InviteLandlord[["Invitar a mi arrendador"]]
  Puntaje -- "Compartir mi puntaje" --> NewLink[["Nuevo enlace (11)"]]
  Puntaje -- "Lo que ve el banco" --> Preview["Lo que ve el banco (11)"]
  Cuenta -- "Agregar CLABE" --> AddClabe
  Cuenta -- "Cerrar sesión, confirm" --> Welcome
  PayingHelp -- "Invitar a mi arrendador" --> Share([Share sheet])
  AnyScreen([Any call returns NO_AUTORIZADO]) --> Welcome
```

## 2. Sign-in

Welcome has two buttons: "Empezar" (primary) and "Iniciar sesión" (secondary), with "Entra con tu celular. Sin contraseñas." under them. After a forced sign-out the notice reads "Tu sesión terminó. Vuelve a iniciar sesión." and the buttons stay the same.

**Empezar** is the one flow for new and returning people: phone, code, and a name only for a new phone. It still signs an existing number in.

**Iniciar sesión** depends on `auth.demoAccounts`, which the welcome screen loads as it opens:

```mermaid
flowchart TD
  Entry([Iniciar sesión]) --> Demo{"auth.demoAccounts (static SMS only, never prod)"}
  Demo -- "loading" --> Loading["Cargando…"] --> Demo
  Demo -- "accounts" --> Picker["¿Con qué cuenta entras? (Elige una cuenta de la demo.)"]
  Demo -- "empty (live SMS, prod, or failed to load)" --> SPhone
  Picker -- "tap an account (spinner on its row)" --> Auto{"requestCode, then verifyCode with demoCode"}
  Auto -- signedIn --> Done([Signed in: Tabs])
  Auto -- "isNewUser or needsName" --> StartFlow[["Empezar flow, celular filled in"]]
  Auto -- "no demoCode" --> SPhone
  Auto -- "error" --> PickErr["Error under the list"] --> Picker
  Picker -- "Otro celular" --> SPhone
  SPhone["¿Cuál es tu celular? (sign-in mode)"] -- "Enviar código" --> SReq{auth.requestCode}
  SReq -- "isNewUser" --> NoAccount["No hay una cuenta con este celular. Button becomes Crear cuenta"]
  NoAccount -- "edit the celular" --> SPhone
  NoAccount -- "Crear cuenta" --> StartFlow
  SReq -- "known phone" --> SCode["¿Cuál es el código? (same step as below)"] --> Done
```

The phone and code steps below are shared by both; sign-in mode only adds the stop for a celular without an account (`PhoneSignInViewModel.Mode`).

```mermaid
flowchart TD
  Phone["¿Cuál es tu celular?"] -- "Enviar código (10 valid digits)" --> Req{auth.requestCode}
  Req -- "DEMASIADOS_CODIGOS / SMS_NO_DISPONIBLE" --> PhoneErr["Error under the field"] --> Phone
  Req -- ok --> Code["¿Cuál es el código? (auto-submits at 6 digits)"]
  Code -- "Reenviar código (after countdown)" --> Req
  Code --> Verify{auth.verifyCode}
  Verify -- "wrong code" --> Left["Código incorrecto. Te quedan N intentos."] --> Code
  Verify -- "expired / 5 wrong tries" --> Expired["El código venció. Pide uno nuevo."] --> Code
  Verify -- "known phone" --> Done([Signed in: Tabs])
  Verify -- "new phone" --> Name["¿Cómo te llamas?"]
  Name -- "Crear cuenta" --> Complete{auth.completeSignUp}
  Complete -- "CODIGO_VENCIDO" --> NameErr["El código venció. Pide uno nuevo."]
  Complete -- ok --> Link["Link tenant rows with this phone"] --> Done
```

## 3. Inicio states

```mermaid
flowchart TD
  Load([Inicio loads me, leases, tenant rentals, charges]) --> Has{What does this person have?}
  Has -- "nothing" --> Choices["¿Cobras o pagas una renta? (Cobro una renta / Pago una renta)"]
  Has -- "pays only" --> TuRenta["Tu renta card(s)"]
  Has -- "collects, no lease yet" --> Setup["Empieza a cobrar: Tu CLABE, Tu primera renta; button = next step"]
  Has -- "collects with leases" --> Ledger["Cobros: total, Por cobrar, Pagado, Próximas; + toolbar"]
  Has -- "both" --> Both["Tu renta above Cobros"]
  Setup -- "CLABE in validation counts as done" --> Setup
  Setup -- "first lease created" --> Ledger
  Ledger -- "newest CLABE failed" --> Alert["Error line + Agregar otra CLABE"]
  Ledger -- "webhook marks a charge paid" --> Live["Row moves to Pagado, total counts up, money haptic only while the screen is watching (loads and 'sin CoDi' stay silent)"]
  Ledger -- "a charge in an earlier month" --> Tabs["Text tabs Este mes | Historial at the top (Este mes on launch)"]
  Tabs -- "Este mes" --> Ledger
  Tabs -- "Historial" --> Historial["Historial inline: Cobrado en 2026, de $X; one row per month, newest first (year labels only across years); no pinned button"]
  Historial -- "a month" --> Month["Octubre 2026: cobrado de $X + bar, Sin pagar, Pagado"]
  Month -- "a charge" --> ChargeDetail2["Charge detail"]
  TuRenta --> Status{"Earliest unpaid charge"}
  Status -- "before due" --> S1["Vence el 5 dic"]
  Status -- "due today" --> S2["Vence hoy"]
  Status -- "in grace (incl. expired CoDi request)" --> S3["Venció el 5 dic"]
  Status -- "late" --> S4["N días tarde (late color)"]
  Status -- "none unpaid" --> S5["Pagada el 3 nov · la próxima vence el 5 dic"]
  Status -- "no charges yet" --> S6["Tu primer pago vence el 5 dic"]
```

Historial (decided 2026-11-24): Cobros is the current month's ledger plus what only the current month has (earlier unpaid months first in "Por cobrar", "Próximas", "+"). Once the landlord has a charge in an earlier month (also when every rental ended), Inicio opens with the text tabs "Este mes" and "Historial" (decided 2026-11-24, replacing the "Historial" row and its screen): "Este mes" is the home as before, with "Tu renta" first for someone who also pays, and the pinned button; "Historial" shows the history inline. Every launch opens on "Este mes". Historial shows the current year's total ("Cobrado en 2026", the amount, "de $X"), then each month with charges through this one, newest first: "Octubre 2026" with what came in and "3 de 3 pagadas" or "2 de 3 pagadas · 1 atrasada" (the late color). With more than one year the months sit under "2026", "2025". A month opens the same ledger as Cobros for that month only: "cobrado de $X" with its bar, "Sin pagar" (or "Por cobrar" for the current month) and "Pagado"; each row opens the charge detail. Charges count in the month they were due, rent and extras, including ended rentals; rentals you pay never appear. Both screens update live.

## 4. Nueva renta

```mermaid
flowchart TD
  Open([Open Nueva renta]) --> Loaded{Units, tenants, accounts loaded}
  Loaded -- "no usable CLABE" --> NeedsAccount["Primero, tu CLABE"] -- "Agregar CLABE" --> AddClabe[["Agregar CLABE (5)"]] --> Loaded
  Loaded -- "free properties exist" --> Unit["¿Qué propiedad? (free ones + Otra propiedad)"]
  Loaded -- "no free properties" --> UnitLabel["¿Cómo se llama la propiedad?"]
  Unit -- "Otra propiedad" --> UnitLabel
  Unit -- "existing" --> TenantEntry
  UnitLabel --> TenantEntry{Any tenants?}
  TenantEntry -- yes --> Tenant["¿Quién la renta? (tenants + Otro inquilino)"]
  TenantEntry -- no --> TenantName["¿Cómo se llama tu inquilino?"]
  Tenant -- "Otro inquilino" --> TenantName
  Tenant -- "existing" --> Rent
  TenantName --> TenantPhone["¿Cuál es su celular?"]
  TenantPhone -- "own celular" --> Own["Ese es tu celular. Escribe el de tu inquilino."] --> TenantPhone
  TenantPhone -- "existing tenant's celular" --> Dup["Ya tienes a X con ese celular. Regresa y elígelo."] --> TenantPhone
  TenantPhone --> Rent["¿Cuánto paga al mes? (Cobrarás $X cada mes.)"]
  Rent --> DueDay["¿Qué día paga? (El primer cobro es el ...)"]
  DueDay -- "one usable account" --> Save
  DueDay -- "2+ usable accounts" --> Account["¿A qué cuenta llega la renta?"] --> Save
  Save{"Crear renta: units.create? then tenants.create? then leases.create"}
  Save -- ok --> Created([Sheet closes; this month's charge exists if covered])
  Save -- "fails after unit/tenant created" --> Retry["Error on last step; retry reuses them; editing an answer clears the error and recreates that one"]
  Retry --> Save
```

## 5. Agregar CLABE and its status

```mermaid
flowchart TD
  Clabe["¿Cuál es tu CLABE? (18 digits, check digit)"] --> Holder["¿A nombre de quién está la cuenta?"]
  Holder --> Entity["¿La cuenta es de una persona o de una empresa?"]
  Entity --> Alias["¿Cómo quieres llamarla? (Guardar)"]
  Alias --> Register{bankAccounts.register}
  Register -- "CLABE_INVALIDA" --> AliasErr["Error on last step"]
  Register -- ok --> Registering["Registrando"]
  Registering -- "Pey Register Bank Account ok" --> Validating["En validación (up to 5 business days)"]
  Registering -- "Pey 4xx" --> Invalid["No válida: CoDi no aceptó esta CLABE."]
  Validating -- "poll every 3 h (fake mode: active after 30 s)" --> Active["Activa"]
  Validating -- "poll ERROR" --> Invalid
  Active --> Usable([Leases can charge to it])
```

## 6. Rentas

```mermaid
flowchart TD
  RLoad([Rentas loads leases, tenant rentals, units]) --> Any{Anything?}
  Any -- no --> Empty["Todavía no tienes rentas (Cobro una renta / Pago una renta)"]
  Any -- yes --> List["Cobras rows, Pagas rows (labels only when both), Propiedades libres"]
  List -- "free property" --> NewRental[["Nueva renta with that property chosen"]]
  List -- "rental row" --> Detail["Rental detail (8)"]
  List -- "+ menu" --> Menu["Nueva renta / Agregar propiedad / Agregar inquilino / Pago una renta"]
```

## 7. Cuenta

```mermaid
flowchart TD
  C([Cuenta]) --> Who["Name and celular"]
  C --> Collects{Collects rent?}
  Collects -- yes --> Bank["Cuenta para cobrar: each CLABE + status; footer explains the first one"] --> AddClabe[["Agregar CLABE / Agregar otra CLABE"]]
  C --> Avisos["Avisos: Activados / Desactivados"]
  Avisos -- "iOS has not asked" --> AvisosSheet[["Activa los avisos: Activar avisos / Ahora no"]]
  Avisos -- "already answered" --> Settings(["iOS notification settings"])
  C --> Logout["Cerrar sesión, confirm"] --> Out([Welcome])
  C --> Version["Versión"]
```

## 8. Rental detail

```mermaid
flowchart TD
  D([Open from a row: title and subtitle shown at once]) --> Tabs["Text tabs Pagos | Renta, Pagos first"]
  Tabs -- "Pagos" --> PagosTab["Por cobrar / Por pagar, Últimos 12 meses, Otros cobros, Pagos; Cobrar ahora / Pagar pinned"]
  Tabs -- "Renta" --> RentaTab["Terms, Editar renta, Editar inquilino, Enlace para tu inquilino, Terminar renta (collected, active)"]
  D --> Kind{Collect or pay?}
  Kind -- collect --> Landlord["Tenant name / property; months strip; Contrato: renta, día, celular, llega a, desde; Pagos"]
  Kind -- pay --> Payer["Property / arrendador; months strip; Contrato: renta, día, arrendador, desde; Pagos"]
  Landlord -- "lease ended or removed" --> Gone["Esta renta ya no está activa (Ver mis rentas)"]
  Payer -- "lease ended or removed" --> Gone
  Landlord -. "milestone 2" .-> Cobrar["Cobrar ahora"]
  Payer -. "milestone 2" .-> Pagar["Pagar"]
  Landlord --> Otros["Otros cobros under the strip: extras newest first, Nuevo cobro (active rental)"]
  Otros -- "Nuevo cobro" --> NewExtra[["¿Qué vas a cobrar? (Depósito, Mantenimiento, Agua, Luz, Gas, Otro) → ¿Cómo se llama el cobro? (Otro only) → ¿Cuánto es? → ¿Para cuándo? (today) → Crear cobro"]]
  NewExtra -- "created" --> Otros
  Otros -- "an extra" --> ChargeDetail["Charge detail: Cobrar ahora, Marcar como pagado sin CoDi, Deshacer, Recibo, Eliminar cobro (unpaid, no open request, confirm)"]
  Payer --> OtrosPay["Otros cobros: an unpaid one opens Pagar cobro, a paid one its receipt"]
```

"Otros cobros" (decided 2026-11-24) are one-off charges next to the rent: the deposit, a water or electricity bill, or anything the landlord names (up to 24 characters). They read Pendiente, Atrasado or Pagado like rent and are paid with CoDi the same way, but never count toward the score, the lender report or the twelve-month strip, and never get the 08:07 pushes. After "Crear cobro" the sheet just closes: the new extra appears under "Otros cobros", one tap from "Cobrar ahora". In Cobros an extra due this month counts in the totals and the bar and reads "Agua · Depto 3 · vence el 20 nov" under the tenant's name. A tenant sees unpaid extras in Inicio under "Otros cobros" (below "Tu renta") and in the rental detail, and pays each from its row; the pinned "Pagar" stays the earliest unpaid rent. On `/t/<token>` unpaid extras sit under the rent, each with its own "Pagar", and paid ones get their own "Otros pagos" list after the months of rent.

## 9. Charges and payments (backend)

```mermaid
flowchart TD
  Midnight(["00:01 job"]) --> Ensure["Create this month's charge per active lease (scheduled)"]
  Midnight --> Late["Unpaid after 3 días de tolerancia: late"]
  Midnight --> Sweep["Expire stale attempts; charge expired when none pending"]
  Morning(["08:07 job"]) --> Push["Due today: CoDi push to tenant celular (sent)"]
  Push -- "request expires unpaid" --> Expired["expired (still Pendiente)"]
  Expired -- "M2: Cobrar ahora / Pagar" --> Push
  Webhook(["Pey webhook, verified"]) --> Paid["paid (codi), any prior state"]
  Declared(["Landlord declares (M2 UI)"]) --> PaidD["paid (declared): Pagado · sin CoDi"]
  Extra(["Landlord: Nuevo cobro"]) --> ExtraCharge["extra charge (scheduled, or late when back-dated past grace); late after grace like rent, no 08:07 pushes"]
  Poll(["Every 3 h"]) --> Accounts["Pending CLABEs: Activa or No válida"]
```

Avisos (APNs notifications, decided 2026-11-24) ride on these events, at most once per charge and person, and only to someone with a registered iPhone: the webhook's CoDi payment sends "Pago recibido" to the landlord; the 09:00 job sends "Renta por vencer" to the tenant the day before the due date; the midnight job's late marking sends "Renta atrasada" to both at 09:00 (dropped if paid by then); "Nuevo cobro" tells the tenant about a new extra. Declared payments send nothing. Tapping one opens Inicio, and a landlord's notification about a charge opens that charge's detail.

The permission sheet "Activa los avisos" comes up once per install on Inicio after sign-in, only while iOS has not asked; "Ahora no" leaves it for the Cuenta row.

## 10. Web

```mermaid
flowchart TD
  Home["rentacuenta.com: landing"] --> Sample["/r/ejemplo: sample lender report"]
  Home --> Privacy["/privacidad"]
  Tenant(["Tenant shares history (milestone 3)"]) -.-> Report["/r/token: real report, expires 30 days"]
```

## 11. Puntaje

The fourth tab, for everyone (decided 2026-11-21, rebuilt the same day; left-aligned since design-system version 19). One `score.mine` subscription decides the state; `reports.sample` feeds the explainer and `shareLinks.listMine` the "Enlaces" row. Each state opens with a left-aligned hero ("79.8/100" and the tier), at most one line under it, plain rows, and at most one primary button pinned at the bottom.

```mermaid
flowchart TD
  P([Puntaje loads score.mine, reports.sample, shareLinks.listMine]) --> Has{hasRentals?}
  Has -- "no (landlord only, or nobody yet)" --> Explainer["Tu renta puede ser tu historial; Ejemplo 83.0/100 Excelente; rows Lo que ve el banco, Cómo se calcula; Pago una renta (pinned)"]
  Explainer -- "Pago una renta" --> Invite[["Invitar a mi arrendador"]]
  Explainer -- "Lo que ve el banco" --> Sample["Reporte de ejemplo (in-app, usted)"]
  Explainer -- "Cómo se calcula" --> Calc["Cómo se calcula: four components, tiers in the footer"]
  Has -- yes --> Counted{Any counted month?}
  Counted -- no --> First["En construcción in the number-first hero, Faltan 3 meses para tu primer nivel; rows Cómo se calcula, Lo que ve el banco (sample)"]
  First -- "Lo que ve el banco" --> Sample
  First -- "Cómo se calcula" --> Calc
  Counted -- yes --> Page["Score/100 and tier, nothing else; chart (2+ points from the 3rd month); rows Lo que ve el banco, Cómo se calcula, Enlaces (once any link exists); Compartir mi puntaje (pinned)"]
  Page -- "Compartir mi puntaje" --> NewLink[["¿Con quién lo vas a compartir? → ¿Autorizas compartir tu historial? → Enlace listo"]]
  Page -- "Enlaces · 2 activos" --> AllLinks["Compartir con un banco o una financiera: Activos, Anteriores"]
  AllLinks -- "a link" --> LinkDetail["Link detail: share, copy, Desactivar enlace"]
  Page -- "Lo que ve el banco" --> Preview["Lo que ve el banco: preview of /r/token with Pagos verificados, nothing shared"]
  Page -- "Cómo se calcula" --> Calc
```
