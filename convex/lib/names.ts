/** "Ana López" -> "Ana": the web pages show first names only. */
export function firstName(name: string | undefined): string {
  return (name ?? "").trim().split(/\s+/)[0] ?? "";
}
