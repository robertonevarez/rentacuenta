import type { Doc } from "../_generated/dataModel";

export type Badge = "Pagado" | "Pagado · declarado" | "Pendiente" | "Atrasado";

export function badgeFor(charge: Pick<Doc<"charges">, "status" | "paidVia">): Badge {
  switch (charge.status) {
    case "paid":
      return charge.paidVia === "declared" ? "Pagado · declarado" : "Pagado";
    case "late":
      return "Atrasado";
    default:
      return "Pendiente";
  }
}
