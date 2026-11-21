import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import NotFound, { metadata } from "./not-found";

describe("not found page", () => {
  const html = renderToStaticMarkup(<NotFound />);

  it("says so in Spanish, inside the site chrome, with a way home", () => {
    expect(html).toContain("Esta página no existe");
    expect(html).toContain("Volver al inicio");
    expect(html).toContain('href="/"');
    expect(html).toContain("Aviso de privacidad");
    expect(html).not.toContain("Ir a rentacuenta");
  });

  it("has its own title", () => {
    expect(metadata.title).toBe("Esta página no existe");
  });
});
