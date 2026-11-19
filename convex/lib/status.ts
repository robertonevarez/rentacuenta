import type { Doc } from "../_generated/dataModel";

export type Badge = "Pagado" | "Pagado · sin CoDi" | "Pendiente" | "Atrasado";

export function badgeFor(charge: Pick<Doc<"charges">, "status" | "paidVia">): Badge {
  switch (charge.status) {
    case "paid":
      return charge.paidVia === "declared" ? "Pagado · sin CoDi" : "Pagado";
    case "late":
      return "Atrasado";
    default:
      return "Pendiente";
  }
}
