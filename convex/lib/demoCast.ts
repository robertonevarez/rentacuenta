/**
 * The demo cast: who `demo.seed` creates, and how the static-mode account picker
 * (`auth.demoAccounts`) names them. Kept apart from `demo.ts` so auth code can read it without
 * importing the seed and everything it pulls in.
 */

export const DEMO_LANDLORD = { name: "Carlos Ramírez", phone: "5511110001" } as const;

export const DEMO_TENANTS = {
  ana: { name: "Ana López", phone: "5522220002", unitLabel: "Depto 3", rentCentavos: 1_250_000, title: "Inquilina" },
  luis: { name: "Luis Hernández", phone: "5533330003", unitLabel: "Depto 1", rentCentavos: 980_000, title: "Inquilino" },
  maria: { name: "María Fernández", phone: "5533330004", unitLabel: "Depto 2", rentCentavos: 1_100_000, title: "Inquilina" },
  jorge: { name: "Jorge Ruiz", phone: "5533330005", unitLabel: "Casa Coyoacán", rentCentavos: 1_500_000, title: "Inquilino" },
  sofia: { name: "Sofía Torres", phone: "5533330006", unitLabel: "Local 2", rentCentavos: 850_000, title: "Inquilina" },
} as const;

export type DemoTenantKey = keyof typeof DEMO_TENANTS;

export const DEMO_PHONES: readonly string[] = [
  DEMO_LANDLORD.phone,
  ...Object.values(DEMO_TENANTS).map((t) => t.phone),
];

export type DemoRole = "arrendador" | "inquilino" | "sin_rentas";

/**
 * The role word for a seeded account, in the person's grammatical gender when they are in the cast
 * (the database has no gender; Ana's phone can change with `anaPhone`, so the name is the key).
 */
export function demoRoleTitle(name: string, role: Exclude<DemoRole, "sin_rentas">): string {
  if (role === "arrendador") return "Arrendador";
  return Object.values(DEMO_TENANTS).find((t) => t.name === name)?.title ?? "Inquilino";
}
